#!/usr/bin/env python3
"""Painel ao vivo dos benchmarks VCD (só biblioteca padrão).

  python3 dashboard/server.py [--port 8080] [--results results]     -> http://localhost:8080

- Lê continuamente todos os results/**/*.log (incluindo os que ainda estão a ser
  escritos) e extrai as linhas RESULT,...
- Recolhe a cada 2 s a utilização do host (/proc), da GPU (nvidia-smi) e de cada container (API do Docker).
- Envia tudo ao browser por Server-Sent Events (/api/stream).

Outros endereços: /snapshot.html (página autónoma com os dados embutidos; ?panel inclui o painel de
controlo), /api/results.csv (todas as medições), /api/control (estado e ações, ver control.py).
"""
import argparse
import csv
import glob
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import control
import docker_api

sys.path.insert(0, os.path.join(control.ROOT, "scripts"))
from summarize import ler_linha, resumir  # noqa: E402  (o formato dos logs é definido em scripts/)

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = {"results": [], "new": [], "static": [], "host": {}, "containers": [], "docker_error": None,
         "files": {}, "updated": 0}
COND = threading.Condition()   # protege STATE e avisa os browsers ligados de que há dados novos
OFFSETS = {}                   # até onde já foi lido cada log


# ------------------------------------------------------------------ resultados
def scan_results(root):
    """Lê o que foi acrescentado a cada log desde a última leitura e devolve as medições novas.

    Como: guarda a posição (seek) de cada ficheiro e só processa linhas já completas.
    """
    new = []
    for path in glob.glob(os.path.join(root, "**", "*.log"), recursive=True):
        try:
            size = os.path.getsize(path)
        except OSError:
            continue
        rel = os.path.relpath(path, root)
        # derivados das outras pastas (contariam duas vezes) e ensaios de validação, analisados à parte
        if rel.startswith(("consolidado" + os.sep, "validacao" + os.sep)):
            continue
        off = OFFSETS.get(path, 0)
        if size < off:            # ficheiro recriado: reler do início, sem contar as medições duas vezes
            off = 0
            STATE["results"] = [r for r in STATE["results"] if r["file"] != rel]
        if size == off:
            continue
        with open(path, "rb") as f:
            f.seek(off)
            chunk = f.read()
        chunk = chunk[:chunk.rfind(b"\n") + 1]
        OFFSETS[path] = off + len(chunk)
        status = None
        for line in chunk.decode(errors="replace").splitlines():
            m = ler_linha(line)
            if m:
                new.append({"file": rel, "t": time.time(), **m})
            elif "###" in line or ">>>" in line:
                status = line[line.find("#" if "###" in line else ">"):].strip("#> ").strip()
        if status:
            STATE["files"][rel] = {"status": status, "mtime": os.path.getmtime(path)}
    return new


def static_summaries(root):
    """Resumos já agregados em results/*.csv, sem logs (os das VMs do projeto 1)."""
    out = []
    for path in glob.glob(os.path.join(root, "*.csv")):
        try:
            with open(path) as f:
                for r in csv.DictReader(f):
                    m, sd = float(r["mean"]), float(r["stdev"] or 0)
                    if m == 0:
                        continue
                    out.append({"label": r["label"], "test": r["test"], "metric": r["metric"], "unit": r["unit"],
                                "n": int(r["n"] or 0), "mean": m, "stdev": sd, "cv": 100 * sd / m})
        except (OSError, KeyError, ValueError):
            continue
    return out


# ------------------------------------------------------------------ métricas do host e dos containers
_prev_cpu = None


def host_metrics():
    """CPU, memória e carga do host. Como: /proc/stat (diferença entre duas leituras), meminfo e loadavg."""
    global _prev_cpu
    with open("/proc/stat") as f:
        lines = f.readlines()
    vals = list(map(int, lines[0].split()[1:]))
    idle, total = vals[3] + vals[4], sum(vals)      # idle + iowait
    cpu = None
    if _prev_cpu:
        dt = total - _prev_cpu[1]
        cpu = 100 * (1 - (idle - _prev_cpu[0]) / dt) if dt else 0
    _prev_cpu = (idle, total)
    with open("/proc/meminfo") as f:
        mem = {k: int(v.split()[0]) for k, v in (line.split(":") for line in f)}
    used = mem["MemTotal"] - mem["MemAvailable"]
    return {"cpu_pct": cpu, "mem_pct": 100 * used / mem["MemTotal"],
            "mem_used_gb": used / 2**20, "mem_total_gb": mem["MemTotal"] / 2**20,
            "gpu": nvidia_metrics(), "load1": os.getloadavg()[0],
            "ncpu": sum(1 for l in lines if l.startswith("cpu") and l[3].isdigit())}


def nvidia_metrics():
    """Utilização, temperatura, potência e memória da GPU NVIDIA (None se não houver). Como: CSV do nvidia-smi."""
    smi = shutil.which("nvidia-smi")
    if not smi:
        return None

    def num(x):
        """Número, ou None quando o driver responde [N/A]."""
        try:
            return float(x)
        except ValueError:
            return None
    try:
        out = subprocess.run([smi, "--query-gpu=name,utilization.gpu,temperature.gpu,power.draw,clocks.sm,"
                              "memory.used,memory.total", "--format=csv,noheader,nounits"],
                             capture_output=True, text=True, timeout=3, check=True).stdout
        name, *v = [x.strip() for x in out.splitlines()[0].split(",")]
        return {"name": name, **dict(zip(("util", "temp", "power", "clock", "vram_used", "vram_total"), map(num, v)))}
    except (OSError, subprocess.SubprocessError, IndexError):
        return None


def container_stats(c):
    """Consumo de um container (None se entretanto desapareceu).

    Como: o endpoint /stats da API do Docker dá os contadores do cgroup; 100 % = 1 núcleo, como no `docker stats`.
    """
    try:
        s = docker_api.api("GET", f"/containers/{c['Id']}/stats?stream=false")
        cpu_d = s["cpu_stats"]["cpu_usage"]["total_usage"] - s["precpu_stats"]["cpu_usage"]["total_usage"]
        sys_d = s["cpu_stats"].get("system_cpu_usage", 0) - s["precpu_stats"].get("system_cpu_usage", 0)
        m = s.get("memory_stats", {})
        nets = (s.get("networks") or {}).values()
        return {"name": c["Names"][0].lstrip("/"), "image": c["Image"], "status": c["Status"],
                "cpu_pct": 100 * cpu_d / sys_d * s["cpu_stats"].get("online_cpus", 1) if sys_d > 0 else 0,
                "mem_mb": (m.get("usage", 0) - m.get("stats", {}).get("inactive_file", 0)) / 2**20,
                "net_rx_mb": sum(n["rx_bytes"] for n in nets) / 2**20,
                "net_tx_mb": sum(n["tx_bytes"] for n in nets) / 2**20}
    except (OSError, RuntimeError, KeyError, TypeError):
        return None


def collector(root):
    """Ciclo de recolha, numa thread própria: logs, host e containers do projeto a cada 2 s.

    Como: pede as métricas dos containers em paralelo (cada /stats demora ~1 s) e acorda os browsers (notify_all).
    """
    pool = ThreadPoolExecutor(16)
    host_metrics()      # primeira leitura, só para haver referência
    while True:
        t0 = time.time()
        with COND:
            new = scan_results(root)
        host = host_metrics()
        try:
            containers, err = [r for r in pool.map(container_stats, docker_api.containers("vcd")) if r], None
        except (OSError, RuntimeError) as e:
            containers, err = [], f"{type(e).__name__}: {e}"
        with COND:
            STATE["results"].extend(new)
            STATE.update(new=new, host=host, containers=containers, docker_error=err,
                         static=static_summaries(root), updated=time.time())
            COND.notify_all()
        time.sleep(max(0.2, 2 - (time.time() - t0)))


def snapshot(full):
    """Estado a enviar ao browser; com full=True inclui as últimas 200 medições em vez de só as novas."""
    return {"host": STATE["host"], "containers": STATE["containers"], "docker_error": STATE["docker_error"],
            "files": STATE["files"], "updated": STATE["updated"],
            "summary": resumir(STATE["results"]) + STATE["static"], "n_results": len(STATE["results"]),
            "new": STATE["results"][-200:] if full else STATE["new"]}


# ------------------------------------------------------------------ servidor HTTP
class Handler(BaseHTTPRequestHandler):
    """Páginas, dados e ações do painel (um pedido = uma thread, com ThreadingHTTPServer)."""

    def log_message(self, *a):
        """Silencia o registo de cada pedido no terminal."""

    def _send(self, code, body, ctype="application/json"):
        """Responde com `body` (str) e sem cache."""
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body.encode())

    def do_GET(self):
        """Encaminha os pedidos de leitura para a página, os dados ou o fluxo ao vivo."""
        path, _, query = self.path.partition("?")
        if path in ("/", "/index.html", "/snapshot.html"):
            self._send(200, self.page(path == "/snapshot.html", "panel" in query), "text/html; charset=utf-8")
        elif path == "/api/control":
            self._send(200, json.dumps(control.status()))
        elif path == "/api/results.csv":
            cols = ("file", "label", "rep", "test", "metric", "value", "unit")
            with COND:
                rows = [",".join(cols)] + [",".join(str(r[c]) for c in cols) for r in STATE["results"]]
            self._send(200, "\n".join(rows), "text/csv; charset=utf-8")
        elif path == "/api/stream":
            self.stream()
        else:
            self._send(404, "not found", "text/plain")

    @staticmethod
    def page(static, panel):
        """index.html; na versão autónoma os dados vão embutidos em window.__STATE__, sem ligação ao vivo."""
        with open(os.path.join(HERE, "index.html"), encoding="utf-8") as f:
            html = f.read()
        if not static:
            return html
        with COND:
            snap = snapshot(True)
        if panel:
            snap["control"] = control.status()
        data = json.dumps(snap).replace("</", "<\\/")       # não fechar o <script> a meio
        return html.replace("<script>", f"<script>window.__STATE__ = {data};</script>\n<script>", 1)

    def stream(self):
        """Dados ao vivo. Como: Server-Sent Events, uma linha `data:` por atualização até o browser sair."""
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        last, full = -1, True
        try:
            while True:
                with COND:
                    COND.wait_for(lambda: STATE["updated"] > last, timeout=15)
                    last = STATE["updated"]
                    msg = json.dumps(snapshot(full))
                full = False
                self.wfile.write(f"data: {msg}\n\n".encode())
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass

    def pedido_local_json(self):
        """O pedido vem da própria página do painel?

        Como: exige Content-Type application/json (uma página de outro site precisaria de um preflight CORS,
        que o servidor não aceita), Origin igual ao Host e, a escutar em loopback, um Host local (DNS rebinding).
        """
        host = self.headers.get("Host", "")
        origin = self.headers.get("Origin")
        if self.headers.get_content_type() != "application/json":
            return False
        if origin and origin.split("://", 1)[-1] != host:
            return False
        if self.server.server_address[0] in ("127.0.0.1", "::1"):
            nome = host.rsplit(":", 1)[0].strip("[]")
            return nome in ("localhost", "127.0.0.1", "::1")
        return True

    def do_POST(self):
        """Ações dos botões do painel, em JSON; um erro volta como {"error": ...} para o site o mostrar."""
        if not self.pedido_local_json():
            return self._send(403, '{"error":"pedido recusado: origem não autorizada"}')
        try:
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
            if self.path == "/api/control/load":          # {"tipo": "cpu100", "seconds": 300}
                control.start_load(body["tipo"], body["seconds"])
            elif self.path == "/api/control/unload":        # {"tipo": "cpu100"}
                control.stop_load(body["tipo"])
            elif self.path == "/api/control/suite":       # {"id": "cpuramp", "quick": false}
                control.start_suite(body["id"], body["quick"])
            elif self.path == "/api/control/battery":
                control.start_battery()
            elif self.path == "/api/control/bench":
                control.start_bench()
            elif self.path == "/api/control/stop":
                control.stop()
            else:
                return self._send(404, "{}")
            self._send(200, '{"ok":true}')
        except Exception as e:  # noqa: BLE001
            self._send(400, json.dumps({"error": str(e)}))


def main():
    """Lê os argumentos, arranca a recolha em segundo plano e serve o site."""
    ap = argparse.ArgumentParser(description="Painel ao vivo dos benchmarks VCD")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--host", default="127.0.0.1")   # o painel lança containers: só localhost
    ap.add_argument("--results", default=control.RESULTS)
    a = ap.parse_args()
    root = os.path.abspath(a.results)
    threading.Thread(target=collector, args=(root,), daemon=True).start()
    print(f"Painel em http://localhost:{a.port}  (resultados: {root})")
    ThreadingHTTPServer((a.host, a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
