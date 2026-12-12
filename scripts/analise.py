#!/usr/bin/env python3
"""Recalcula as estatísticas a partir dos logs originais e gera as tabelas comparativas.

Uso: python3 scripts/analise.py [--verificar]
Escreve results/consolidado/{medicoes,estatisticas,indices,verificacoes}.csv e docs/comparacao-resultados.md.
Só lê os ficheiros originais; nunca os altera. Com --verificar não escreve nada e termina com erro se algum
valor de um summary.csv não coincidir com o recalculado. Só usa a biblioteca padrão.
"""
import csv
import io
import re
import statistics as st
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from summarize import agregar_repeticoes, ler_linha  # noqa: E402

RAIZ = Path(__file__).resolve().parent.parent
RES = RAIZ / "results"
# t de Student bilateral a 95 %, por graus de liberdade (1 a 30).
# Pastas de results/ que não são medições das suites (derivados, ensaios, painel, perfil de disco, validação).
IGNORADAS = ("consolidado", "consola", "ensaios", "ui", "storage", "validacao")
T95 = [12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, 2.306, 2.262, 2.228, 2.201, 2.179, 2.160, 2.145, 2.131,
       2.120, 2.110, 2.101, 2.093, 2.086, 2.080, 2.074, 2.069, 2.064, 2.060, 2.056, 2.052, 2.048, 2.045, 2.042]
# Preço de tabela ACI (Linux, Spain Central), consultado a 2026-12-12 na Azure Retail Prices API.
USD_VCPU_H, USD_GB_H = 0.0466, 0.00511


# ------------------------------------------------------------------ leitura

def ler_logs():
    """Todas as medições dos logs, agrupadas por execução (pasta); e o número de linhas inválidas."""
    medicoes, invalidas = [], {}
    for f in sorted(RES.rglob("*.log")):
        rel = f.relative_to(RES)
        if rel.parts[0] in IGNORADAS:
            continue
        for linha in f.read_text(errors="replace").splitlines():
            m = ler_linha(linha)
            if m:
                medicoes.append({**m, "conjunto": rel.parent.as_posix(), "file": rel.as_posix()})
            elif "RESULT," in linha:
                invalidas[rel.as_posix()] = invalidas.get(rel.as_posix(), 0) + 1
    return medicoes, invalidas


def ler_geekbench():
    """Pontuações single/multi-core dos logs do Geekbench, pela ordem das execuções no ficheiro."""
    medicoes = []
    for f in sorted(RES.glob("geekbench/*/*.log")):
        texto, rel = f.read_text(errors="replace"), f.relative_to(RES)
        for metrica, padrao in (("single_core", r"Single-Core Score\s+(\d+)"), ("multi_core", r"Multi-Core Score\s+(\d+)")):
            for rep, v in enumerate(re.findall(padrao, texto), 1):
                medicoes.append({"conjunto": rel.parent.as_posix(), "file": rel.as_posix(), "label": f.stem,
                                 "rep": str(rep), "test": "geekbench", "metric": metrica, "value": float(v), "unit": "pontos"})
    return medicoes


def ler_nativo_anterior():
    """Dados brutos do nativo do projeto 1 (formato próprio), com os nomes de métricas de bench.sh p1."""
    nomes = {("cpu_1_thread", "eventos_por_segundo"): ("cpu_t1_evps", "ev/s"),
             ("cpu_2_threads", "eventos_por_segundo"): ("cpu_t2_evps", "ev/s")}
    medicoes = []
    for f in sorted(RES.glob("projeto1-anterior/*/resultados.csv")):
        rel = f.relative_to(RES)
        with f.open() as h:
            for r in csv.DictReader(h):
                teste, m = r["teste"], r["metrica"]
                if (teste, m) in nomes:
                    nome, unidade = nomes[(teste, m)]
                elif teste.startswith("memoria") and m.startswith("largura"):
                    nome, unidade = "mem_MiBps", "MiB/s"
                elif teste.startswith("disco") and ("debito" in m or "largura" in m or "MiB" in r["unidade"]):
                    nome, unidade = ("disk_read_MiBps" if "leitura" in teste else "disk_write_MiBps"), "MiB/s"
                elif teste.startswith("disco") and "latencia" in m and r["unidade"] == "ms":
                    nome, unidade = ("disk_read_lat_ms" if "leitura" in teste else "disk_write_lat_ms"), "ms"
                else:
                    continue
                if r["estado"] != "ok":
                    continue
                medicoes.append({"conjunto": rel.parent.as_posix(), "file": rel.as_posix(), "label": "p1-nativo-anterior",
                                 "rep": r["repeticao"], "test": "projeto1", "metric": nome, "value": float(r["valor"]), "unit": unidade})
    return medicoes


def ler_vm():
    """Agregados das VMs do projeto 1 (média, desvio e n apenas; os dados brutos não estão no repositório)."""
    linhas = {}
    with (RES / "vm_project1.csv").open() as h:
        for r in csv.DictReader(h):
            n, media = int(r["n"]), float(r["mean"])
            desvio = float(r["stdev"]) if r["stdev"] else None
            linhas[(r["label"], r["metric"])] = {"n": n, "mean": media, "median": None, "sd": desvio,
                                                "cv": float(r["cv_pct"]) if r["cv_pct"] else None, "unit": r["unit"],
                                                "min": None, "max": None, "lo": None, "hi": None, "outliers": 0}
    for e in linhas.values():
        e["lo"], e["hi"] = ic95(e["n"], e["mean"], e["sd"])
    return linhas


# ------------------------------------------------------------------ estatística

def ic95(n, media, desvio):
    """Intervalo de confiança a 95 % da média (t de Student). Sem intervalo com n < 3 ou sem desvio."""
    if n < 3 or desvio is None:
        return None, None
    h = (T95[n - 2] if n - 1 <= len(T95) else 1.96) * desvio / n ** 0.5
    return media - h, media + h


def outliers(v):
    """Valores atípicos: z modificado (mediana/MAD) > 3,5 e desvio > 5 % da mediana. São só assinalados."""
    if len(v) < 4:
        return []
    med = st.median(v)
    mad = st.median(abs(x - med) for x in v)
    if not mad or not med:
        return []
    return [x for x in v if 0.6745 * abs(x - med) / mad > 3.5 and abs(x - med) / abs(med) > 0.05]


def estatisticas(valores):
    """n, média, mediana, desvio-padrão amostral, CV, extremos, IC 95 % e número de atípicos."""
    n, media = len(valores), st.mean(valores)
    desvio = st.stdev(valores) if n > 1 else None
    lo, hi = ic95(n, media, desvio)
    return {"n": n, "mean": media, "median": st.median(valores), "sd": desvio,
            "cv": 100 * desvio / abs(media) if media and desvio is not None else None,
            "min": min(valores), "max": max(valores), "lo": lo, "hi": hi, "outliers": len(outliers(valores))}


def por_execucao(medicoes):
    """{(execução, label, teste, métrica): estatísticas} e os duplicados, sem juntar execuções diferentes."""
    conjuntos = {}
    for m in medicoes:
        conjuntos.setdefault(m["conjunto"], []).append(m)
    tabela, duplicados = {}, {}
    for c, ms in sorted(conjuntos.items()):
        grupos, dup = agregar_repeticoes(ms)
        for (label, teste, metrica), unidade, v in grupos:
            tabela[(c, label, teste, metrica)] = {**estatisticas(v), "unit": unidade}
        for chave, k in dup.items():
            duplicados[(c, *chave)] = k
    return tabela, duplicados


def verificar_summaries(tabela):
    """Diferenças entre cada summary.csv original e o recálculo a partir dos logs da mesma pasta."""
    problemas = []
    for f in sorted(RES.rglob("summary.csv")):
        pasta = f.parent.relative_to(RES).as_posix()
        if pasta.split("/")[0] in IGNORADAS:
            continue
        with f.open() as h:
            for r in csv.DictReader(h):
                chave = (pasta, r["label"], r["test"], r["metric"])
                e = tabela.get(chave)
                if e is None:
                    problemas.append(("sem-logs", *chave, r["mean"], ""))
                elif abs(e["mean"] - float(r["mean"])) > max(0.002, abs(e["mean"]) * 1e-6):
                    problemas.append(("media-diferente", *chave, r["mean"], f"{e['mean']:.3f}"))
                elif int(r["n"]) != e["n"]:
                    problemas.append(("n-diferente", *chave, r["n"], str(e["n"])))
    return problemas


def repeticoes_em_falta(tabela):
    """Métricas com menos repetições do que as restantes do mesmo teste na mesma execução."""
    maximos = {}
    for (c, label, teste, _), e in tabela.items():
        maximos[(c, label, teste)] = max(e["n"], maximos.get((c, label, teste), 0))
    return [("poucas-repeticoes", c, label, teste, m, str(maximos[(c, label, teste)]), str(e["n"]))
            for (c, label, teste, m), e in sorted(tabela.items()) if e["n"] < maximos[(c, label, teste)]]


def geo(valores):
    """Média geométrica, ou None se não houver valores."""
    return st.geometric_mean(valores) if valores else None


# ------------------------------------------------------------------ formatação

def num(x, casas=None):
    """Número em formato português, com casas decimais adequadas à grandeza; '—' quando não há valor."""
    if x is None:
        return "—"
    if casas is None:
        casas = 0 if abs(x) >= 1000 else 1 if abs(x) >= 100 else 2 if abs(x) >= 1 else 3
    return f"{x:,.{casas}f}".replace(",", " ").replace(".", ",")


def md(cabecalho, linhas):
    """Tabela Markdown."""
    s = ["| " + " | ".join(cabecalho) + " |", "|" + "|".join("---" for _ in cabecalho) + "|"]
    s += ["| " + " | ".join(str(c) for c in linha) + " |" for linha in linhas]
    return "\n".join(s) + "\n"


class Dados:
    """Acesso às estatísticas por (área, label, métrica). Como em report_figs.py, conta a execução mais recente."""

    def __init__(self, tabela):
        # por ordem do nome da pasta (a data): a execução posterior substitui a anterior
        self.t = {(c.split("/")[0], label, metrica): e
                  for (c, label, _, metrica), e in sorted(tabela.items(), key=lambda x: x[0])}

    def e(self, area, label, metrica):
        """Estatísticas ou None."""
        return self.t.get((area, label, metrica))

    def m(self, area, label, metrica):
        e = self.e(area, label, metrica)
        return e["mean"] if e else None


def celula(e):
    """'média ± desvio' de uma estatística."""
    if not e:
        return "—"
    return num(e["mean"]) + (f" ± {num(e['sd'])}" if e["sd"] is not None else "")


def rel(valor, ref):
    """Valor relativo à referência, em %."""
    return 100 * valor / ref if valor is not None and ref else None


# ------------------------------------------------------------------ tabelas

P1 = [("cpu_t1_evps", "CPU 1 thread", "ev/s", True), ("cpu_t2_evps", "CPU 2 threads", "ev/s", True),
      ("mem_MiBps", "sysbench memory 1 KiB¹", "MiB/s", True), ("disk_read_MiBps", "Leitura seq. 1 MiB", "MiB/s", True),
      ("disk_write_MiBps", "Escrita seq. 1 MiB", "MiB/s", True), ("disk_read_lat_ms", "Latência leitura", "ms", False),
      ("disk_write_lat_ms", "Latência escrita", "ms", False)]
AMB = [("nativo", "Nativo atual"), ("anterior", "Nativo anterior"), ("docker", "Docker 2 CPU/4 GB"),
       ("proxmox", "Proxmox"), ("vmware", "VMware"), ("azure", "ACI 2 vCPU/4 GB")]


def tabela_p1(d, vm):
    """{(ambiente, métrica): estatísticas} do protocolo do projeto 1."""
    fontes = {"nativo": ("projeto1", "p1-agora-nativo"), "anterior": ("projeto1-anterior", "p1-nativo-anterior"),
              "docker": ("projeto1", "p1-docker-2cpu-4g"), "azure": ("projeto1-azure", "p1-azure-2cpu-4g")}
    t = {}
    for metrica, *_ in P1:
        for amb, (area, label) in fontes.items():
            t[(amb, metrica)] = d.e(area, label, metrica)
        # O nativo anterior só com os agregados, quando o CSV bruto não tem a métrica.
        t[("anterior", metrica)] = t[("anterior", metrica)] or vm.get(("p1-nativo", metrica))
        t[("proxmox", metrica)] = vm.get(("p1-proxmox", metrica))
        t[("vmware", metrica)] = vm.get(("p1-vmware", metrica))
    return t


def tabelas_1_a_4(p1):
    s = ["## Tabela 1 — Resultados absolutos (protocolo do projeto 1; média ± desvio-padrão)\n",
         md(["Métrica", "Unid."] + [n for _, n in AMB],
            [[nome, u] + [celula(p1[(a, m)]) for a, _ in AMB] for m, nome, u, _ in P1]),
         "¹ Um único bloco de 1 KiB na cache; **não mede largura de banda da RAM** (ver "
         "[validacao-cientifica.md](validacao-cientifica.md)). Proxmox e VMware: apenas agregados de "
         "`results/vm_project1.csv`. O nativo atual não tem limites (22 threads, 30 GiB).\n"]
    outros = AMB[1:]
    linhas2, linhas3 = [], []
    for m, nome, _, maior in P1:
        ref = p1[("nativo", m)]["mean"]
        vals = [p1[(a, m)]["mean"] if p1[(a, m)] else None for a, _ in outros]
        linhas2.append([nome + ("" if maior else " (latência)")] +
                       [num(rel(v, ref) if maior else rel(ref, v), 1) if v else "—" for v in vals])
        linhas3.append([nome + (" — overhead" if maior else " — aumento de latência")] +
                       [num(100 - rel(v, ref) if maior else rel(v, ref) - 100, 1) if v else "—" for v in vals])
    s += ["## Tabela 2 — Desempenho relativo ao nativo atual (%)\n",
          "Maior-é-melhor: `100 × ambiente / nativo`. Latência: `100 × nativo / ambiente`.\n",
          md(["Métrica"] + [n for _, n in outros], linhas2),
          "## Tabela 3 — Overhead e aumento de latência (%)\n",
          "Overhead: `100 × (1 − ambiente/nativo)`. Aumento de latência: `100 × (ambiente/nativo − 1)`. "
          "Valores negativos = melhor que o nativo. **Só o Docker é uma comparação de overhead no mesmo "
          "hardware**; as colunas das VMs e do ACI misturam hardware, armazenamento, SO anfitrião e data.\n",
          md(["Métrica"] + [n for _, n in outros], linhas3)]
    linhas4 = []
    for m, nome, u, _ in P1:
        for a, n in AMB:
            e = p1[(a, m)]
            if e:
                ic = f"[{num(e['lo'])}; {num(e['hi'])}]" if e["lo"] is not None else "—"
                linhas4.append([nome, n, e["n"], num(e["mean"]), num(e["median"]), num(e["sd"]), num(e["cv"], 2),
                                num(e["min"]), num(e["max"]), ic, e["outliers"] if e["median"] is not None else "—"])
    s += ["## Tabela 4 — Estatística descritiva e IC 95 %\n",
          "IC 95 % com t de Student sobre as repetições. As repetições são consecutivas na mesma sessão: o IC "
          "descreve a variabilidade dentro da sessão, não entre dias ou máquinas. «Atípicos» são assinalados "
          "(z modificado > 3,5 e > 5 % da mediana) e **não foram removidos**.\n",
          md(["Métrica", "Ambiente", "n", "Média", "Mediana", "DP", "CV %", "Mín.", "Máx.", "IC 95 %", "Atípicos"], linhas4)]
    return s


LOCAIS = [("local", "host", "Nativo"), ("local", "docker-default", "Docker"), ("local", "docker-volume", "Docker volume"),
          ("local", "docker-bind", "Docker bind"), ("local", "docker-limited", "Docker 2 CPU/4 GB")]
ACI = [("azure", "aci-1cpu", "ACI 1 vCPU/1,5 GB"), ("azure", "aci-2cpu", "ACI 2 vCPU/4 GB"),
       ("azure", "aci-4cpu", "ACI 4 vCPU/8 GB")]


def tabela_envs(d, envs, metricas):
    """Tabela métrica × ambiente com 'média ± desvio (n)'."""
    linhas = []
    for metrica, nome in metricas:
        cs = []
        for area, label, _ in envs:
            e = d.e(area, label, metrica)
            cs.append(f"{celula(e)} ({e['n']})" if e else "—")
        linhas.append([nome] + cs)
    return md(["Métrica"] + [e[2] for e in envs], linhas)


def tabelas_5_a_8(d, vm):
    s = ["## Tabela 5 — CPU e escalabilidade\n", "Entre parênteses: número de repetições.\n",
         tabela_envs(d, LOCAIS + ACI, [("events_per_sec_t1", "sysbench CPU 1 thread (ev/s)"),
                                       ("events_per_sec_t2", "sysbench CPU 2 threads (ev/s)"),
                                       ("events_per_sec_t4", "sysbench CPU 4 threads (ev/s)"),
                                       ("events_per_sec_t22", "sysbench CPU 22 threads (ev/s)"),
                                       ("cpu_bogops", "stress-ng cpu (bogo-ops/s)")])]
    linhas = []
    for area, label, nome, n in [("local", "host", "Nativo", 22), ("local", "docker-default", "Docker", 22),
                                 ("azure", "aci-2cpu", "ACI 2 vCPU", 2),
                                 ("azure", "aci-4cpu", "ACI 4 vCPU", 4)]:
        um, varios = d.m(area, label, "events_per_sec_t1"), d.m(area, label, f"events_per_sec_t{n}")
        linhas.append([nome, n, num(varios / um, 2), num(100 * varios / um / n, 1)])
    s += [md(["Ambiente", "Threads", "Speedup", "Eficiência paralela %"], linhas),
          "Nos núcleos híbridos do 155H as threads não são equivalentes, pelo que a eficiência não é comparável "
          "à de uma máquina homogénea.\n"]
    base = d.m("stress", "workers-01", "total_bogops")
    linhas = []
    for k in (1, 2, 4, 6, 8, 12, 16, 22):
        e = d.e("stress", f"workers-{k:02d}", "total_bogops")
        linhas.append([k, celula(e), num(e["mean"] / base, 2), num(100 * e["mean"] / base / k, 1)])
    s += ["Rampa de *workers* do stress-ng em container (bogo-ops/s totais):\n",
          md(["Workers", "bogo-ops/s", "Speedup", "Eficiência %"], linhas)]
    s += ["## Tabela 6 — Memória\n",
          "O `sysbench memory` desta suite usa um bloco de 1 MiB partilhado, que cabe na cache do CPU (o protocolo do projeto 1 usa 1 KiB, Tabela 1); "
          "o STREAM do stress-ng é a medida de largura de banda da RAM.\n",
          tabela_envs(d, LOCAIS + ACI, [("read_MiBps_t1", "sysbench 1 MiB leitura, 1 thread (MiB/s, cache)"),
                                        ("write_MiBps_t1", "sysbench 1 MiB escrita, 1 thread (MiB/s, cache)"),
                                        ("rnd4k_read_MiBps_t1", "sysbench 4 KiB aleatório (MiB/s, cache)"),
                                        ("stream_read_MBps_t1", "STREAM leitura 1 thread (MB/s)"),
                                        ("stream_write_MBps_t1", "STREAM escrita 1 thread (MB/s)"),
                                        ("stream_read_MBps_t2", "STREAM leitura 2 threads (MB/s)"),
                                        ("stream_read_MBps_t22", "STREAM leitura 22 threads (MB/s)"),
                                        ("stream_write_MBps_t22", "STREAM escrita 22 threads (MB/s)")])]
    s += ["## Tabela 7 — Armazenamento (fio, `--direct=1`, `libaio`, ficheiro de 1 GB; sequencial 1 MiB com QD16, aleatório 4 KiB com QD32)\n",
          "`direct=1` contorna a page cache do sistema que corre o fio, não a cache do anfitrião numa VM nem a "
          "do dispositivo. O ACI não usa o mesmo dispositivo que o portátil.\n",
          tabela_envs(d, LOCAIS + ACI, [(f"{t}_{k}", f"{n} ({u})") for t, n in
                                        (("seqread", "Leitura seq. 1 MiB"), ("seqwrite", "Escrita seq. 1 MiB"),
                                         ("randread", "Leitura aleat. 4 KiB"), ("randwrite", "Escrita aleat. 4 KiB"))
                                        for k, u in (("MiBps", "MiB/s"), ("iops", "IOPS"), ("lat_us", "µs"))])]
    redes = [("local", "host", "Nativo (loopback)"), ("local", "docker-default", "Docker bridge"),
             ("local", "docker-hostnet", "Docker host net"), ("local", "docker-limited", "Docker 2 CPU bridge")]
    lan = [("lan", "lan-nativo-srvwsl", "LAN nativo"), ("lan", "lan-bridge-srvwsl", "LAN bridge"),
           ("lan", "lan-hostnet-srvwsl", "LAN host net")]
    cloud = [("azure", "aci-1cpu", "ACI 1 vCPU"), ("azure", "aci-2cpu", "ACI 2 vCPU"), ("azure", "aci-4cpu", "ACI 4 vCPU")]
    redem = [("tcp_Mbps", "TCP envio (Mbit/s)"), ("tcp_rev_Mbps", "TCP receção (Mbit/s)"), ("tcp_rtt_us", "RTT TCP (µs)"),
             ("tcp_retrans", "Retransmissões"), ("udp_jitter_ms", "Jitter UDP (ms)"), ("udp_loss_pct", "Perdas UDP (%)")]
    inet = [("download_Mbps", "Internet download (Mbit/s)"), ("upload_Mbps", "Internet upload (Mbit/s)"),
            ("tcp_latency_ms", "Latência TCP (ms)")]
    s += ["## Tabela 8 — Rede\n",
          "Cada bloco tem um **caminho diferente** e não se compara com os outros.\n",
          "**8a. No próprio portátil** (nativo: loopback; bridge: container↔container):\n", tabela_envs(d, redes, redem),
          "**8b. Dois computadores, Wi-Fi 2,4 GHz:**\n", tabela_envs(d, lan, redem),
          "**8c. ACI ↔ servidor iperf3 na mesma região:**\n", tabela_envs(d, cloud, redem),
          "**8d. Acesso à Internet** (depende da ligação e do servidor remoto):\n",
          tabela_envs(d, [("local", "host", "Nativo"), ("local", "docker-default", "Docker")] + cloud, inet),
          "**8e. VM ↔ anfitrião (projeto 1, só agregados; Gbit/s):**\n",
          md(["Ambiente", "Envio", "Receção"],
             [[n, celula(vm.get((f"p1-{a}", "net_vmhost_send_Gbps"))), celula(vm.get((f"p1-{a}", "net_vmhost_recv_Gbps")))]
              for a, n in (("proxmox", "Proxmox"), ("vmware", "VMware"))])]
    return s


def tabelas_9_a_11(d):
    s = ["## Tabela 9 — GPU (clpeak)\n"]
    linhas = []
    for gpu, metr in (("nvidia", ("sp_GFLOPS", "dp_GFLOPS", "int_GIOPS", "mem_GBps", "h2d_GBps", "d2h_GBps", "launch_latency_us")),
                      ("intel", ("sp_GFLOPS", "hp_GFLOPS", "int_GIOPS", "mem_GBps", "h2d_GBps", "d2h_GBps", "launch_latency_us"))):
        for m in metr:
            h, c, x = (d.e("gpu", lab, f"{gpu}_{m}") for lab in ("host", "docker-gpu", "docker-gpu@stress"))
            linhas.append([f"{gpu} {m}", celula(h), celula(c), celula(x),
                           num(rel(c["mean"], h["mean"]) - 100, 1) if h and c else "—",
                           num(rel(x["mean"], c["mean"]) - 100, 1) if x and c else "—"])
    s += [md(["Métrica", "Nativo", "Container", "Container sob stress de CPU", "Δ container/nativo %", "Δ stress/container %"], linhas),
          "Na latência de lançamento um valor maior é pior. n = 3.\n"]
    gb = [("nativo", "Nativo"), ("docker", "Docker"), ("docker-limited", "Docker `--cpus=2`"), ("docker-cpuset", "Docker cpuset 2 núcleos P")]
    linhas = []
    nat = {m: d.m("geekbench", "nativo", m) for m in ("single_core", "multi_core")}
    for lab, n in gb:
        sc, mc = d.e("geekbench", lab, "single_core"), d.e("geekbench", lab, "multi_core")
        linhas.append([n, celula(sc), num(rel(sc["mean"], nat["single_core"]), 1), celula(mc),
                       num(rel(mc["mean"], nat["multi_core"]), 1), num(mc["mean"] / sc["mean"], 2)])
    s += ["## Tabela 10 — Geekbench 6.7.2\n",
          md(["Ambiente", "Single-core", "% nativo", "Multi-core", "% nativo", "Multi/single"], linhas),
          "A execução com cpuset foi feita cerca de 40 min depois das outras, numa pasta separada.\n"]
    s += ["## Tabela 11 — Stress e isolamento\n", "**11a. Vítima com vizinho ruidoso** (% da vítima sozinha; CV % entre parênteses):\n"]
    viz = ["none", "cpu", "vm", "hdd", "sock"]
    linhas = []
    for m, n in (("victim_cpu", "CPU"), ("victim_mem", "Memória (sysbench 1 MiB, cache)"), ("victim_io", "IOPS"), ("victim_net", "Rede")):
        base = d.m("stress", "vizinho-none", m)
        linha = [n]
        for v in viz:
            e = d.e("stress", f"vizinho-{v}", m)
            linha.append(f"{num(rel(e['mean'], base), 0)} ({num(e['cv'], 0)})" if e else "—")
        linhas.append(linha)
    s.append(md(["Vítima"] + ["sem vizinho", "cpu", "vm", "hdd", "sock"], linhas))
    cargas = ["idle", "cpu50", "cpu100", "mem", "io", "gpu", "all"]
    linhas = []
    for m, n in (("events_per_sec_t1", "CPU 1 thread"), ("events_per_sec_t22", "CPU 22 threads"),
                 ("read_MiBps_t22", "sysbench 1 MiB leitura 22 threads"), ("seqread_MiBps", "Leitura seq."),
                 ("randwrite_iops", "IOPS escrita aleat."), ("tcp_Mbps", "TCP")):
        base = d.m("stress", "carga-idle", m)
        linhas.append([n] + [num(rel(d.m("stress", f"carga-{c}", m), base), 0) for c in cargas])
    s += ["**11b. Desempenho sob carga** (% do sistema em repouso):\n", md(["Métrica"] + cargas, linhas)]
    linhas = []
    for area, lab, m, n in [("stress", f"cpus-{c}", "bogops_per_cpu", f"--cpus={c}: bogo-ops/s por CPU") for c in ("0.5", "1", "2", "4", "8")] + \
            [("stress", f"core-{c}", "bogops_1worker", f"cpuset núcleo {c}") for c in ("P", "E", "LPE")] + \
            [("stress", "shares-ratio", "ratio_1024_over_512", "cpu-shares 1024/512")] + \
            [("stress", f"io-{c}", f"seq{o}_MiBps", f"io.max {c}: {o} MiB/s") for c in ("none", "200mb", "50mb") for o in ("read", "write")] + \
            [("stress", f"alloc-{c}", "oom_kills", f"limite 512 MiB, aloca {c}: OOM kills") for c in ("256M", "448M", "640M")] + \
            [("stress", f"pids-{c}", "fork_bogops", f"pids-limit {c}: fork bogo-ops/s") for c in ("none", "64")]:
        e = d.e(area, lab, m)
        linhas.append([n, celula(e), e["n"] if e else "—"])
    s += ["**11c. Limites de recursos:**\n", md(["Ensaio", "Resultado", "n"], linhas)]
    return s


def tabelas_12_e_13(d):
    s = ["## Tabela 12 — Azure Container Instances: 1, 2 e 4 vCPU\n",
         "Uma instância por tamanho: a diferença entre tamanhos inclui o CPU físico atribuído a cada instância.\n",
         tabela_envs(d, ACI, [("events_per_sec_t1", "CPU 1 thread (ev/s)"), ("events_per_sec_t2", "CPU 2 threads (ev/s)"),
                              ("events_per_sec_t4", "CPU 4 threads (ev/s)"), ("cpu_bogops", "stress-ng cpu"),
                              ("stream_read_MBps_t1", "STREAM leitura 1 thread (MB/s)"), ("seqread_MiBps", "Leitura seq. (MiB/s)"),
                              ("randwrite_iops", "IOPS escrita aleat.")])]
    linhas = []
    for label, nome, cpu, gb, n in (("aci-1cpu", "1 vCPU/1,5 GB", 1, 1.5, 1), ("aci-2cpu", "2 vCPU/4 GB", 2, 4, 2),
                                    ("aci-4cpu", "4 vCPU/8 GB", 4, 8, 4)):
        preco = cpu * USD_VCPU_H + gb * USD_GB_H
        ev, stream = d.m("azure", label, f"events_per_sec_t{n}"), d.m("azure", label, "stream_read_MBps_t1")
        linhas.append([nome, num(preco, 4), n, num(ev), num(ev / preco, 0), num(stream / preco, 0)])
    s += ["## Tabela 13 — Custo e desempenho por preço (ACI)\n",
          f"Preço de tabela em 2026-12-12 (Spain Central, Linux): {num(USD_VCPU_H, 4)} USD/vCPU·h e "
          f"{num(USD_GB_H, 5)} USD/GB·h. Não são valores faturados.\n",
          md(["Tamanho", "USD/h", "Threads", "sysbench CPU (ev/s)", "ev/s por USD/h", "STREAM MB/s por USD/h"], linhas),
          "Não há custo por hora do portátil nem das VMs, por isso não se calcula preço/desempenho local.\n"]
    return s


T14_15 = """## Tabela 14 — Comparação com a literatura

Síntese; detalhe, ligações e a dissertação de Louro em [validacao-cientifica.md](validacao-cientifica.md).

| Fonte | O que mediu | Resultado relevante | Este trabalho | Comparabilidade |
|---|---|---|---|---|
| Felter et al., ISPASS 2015 | Docker 1.0 e KVM, 2×Xeon E5-2665 | Docker ≈ nativo em CPU, STREAM e disco; KVM −2 % a −22 % em CPU | Docker ≈ nativo em CPU, STREAM e disco sem limites | Média (tendência) |
| GhatrehSamani et al., 2020 | Quota vs *pinning*, servidor de 112 threads | Containers pequenos com quota têm o maior overhead; o *pinning* reduz | Geekbench multi: quota 2226–2277, cpuset 3808–4024 | Média |
| Li et al., 2017 | VMware Workstation 12 e Docker, portátil com HDD | O overhead depende da tarefa | Idem | Muito baixa |
| Louro, UBI 2018 | Hyper-V e Docker Swarm, i7-7700 com HDD | Docker > Hyper-V nas quatro categorias | Parcialmente concordante | Baixa |

## Tabela 15 — Esperado e observado

| Observação | Expectativa | Classificação | Nota |
|---|---|---|---|
| CPU: Docker sem limites ≈ nativo | Sim | Coerente | |
| STREAM e disco: Docker sem limites ≈ nativo | Sim | Coerente | Diferenças dentro da variabilidade |
| `--cpus` limita o débito proporcionalmente | Sim | Coerente | 0,5–8 CPUs |
| Geekbench multi muito mais baixo com quota do que com cpuset | Possível | Plausível | Causa não demonstrada (sem `cpu.stat`) |
| Bridge custa alguns % a débitos altos | Sim | Coerente | Não detetável por Wi-Fi |
| VMware lê/escreve mais depressa que o nativo | Não | Anómalo / Inconclusivo | Localização do disco virtual não documentada; repetir |
| Proxmox escrita 502 ± 235 MiB/s | Não | Requer repetição | CV 46,7 % |
| Nativo anterior 2 threads 1855 ± 542 ev/s | Não | Anómalo | Frequência limitada no início da sessão; há nova medição |
| sysbench «memória» com 1 KiB | Não mede RAM | Inconclusivo como métrica de RAM | |
| ACI escrita muito mais lenta que o SSD local | Plausível | Inconclusivo quanto à causa | Uma instância; CV 49–99 % |
| ACI 2 vCPU ≈ 1 thread de 1 vCPU em 2 threads | Plausível se forem threads SMT | Plausível, não demonstrado | |
| GPU em container ≈ nativo | Sim | Coerente | |
| GPU sob stress de CPU com transferências mais lentas | Plausível | Plausível | |
| Vizinho ruidoso degrada CPU e rede da vítima | Sim | Coerente (CPU, rede) | Memória: CV 78 %, inconclusivo |
"""


def indices(p1, d):
    """Índices por média geométrica de desempenho relativo (100 = referência). Ver critérios no documento."""
    linhas = []
    for amb, nome in AMB[2:]:
        r = {m: rel(p1[(amb, m)]["mean"], p1[("nativo", m)]["mean"]) for m, *_ in P1 if "lat" not in m}
        cv = {m: max(p1[(amb, m)]["cv"], p1[("nativo", m)]["cv"]) for m in r}
        cpu = geo([r["cpu_t1_evps"], r["cpu_t2_evps"]])
        disco = geo([r["disk_read_MiBps"], r["disk_write_MiBps"]])
        # Excluídas: métricas com CV > 20 %, o sysbench de 1 KiB (não mede RAM) e o disco fora do mesmo
        # dispositivo e caminho de acesso (VMs e ACI).
        fiaveis = [geo([r[m] for m in ("cpu_t1_evps", "cpu_t2_evps") if cv[m] <= 20])]
        if amb == "docker":
            x = geo([r[m] for m in ("disk_read_MiBps", "disk_write_MiBps") if cv[m] <= 20])
            fiaveis += [x] if x else []
        linhas.append({"protocolo": "projeto1", "ambiente": nome, "cpu": cpu, "cpu_memoria": geo([cpu, r["mem_MiBps"]]),
                       "armazenamento": disco, "global": geo([cpu, r["mem_MiBps"], disco]),
                       "global_so_comparaveis": geo([v for v in fiaveis if v])})
    for label, nome in (("docker-default", "Docker (suite local)"), ("docker-volume", "Docker volume (suite local)"),
                        ("docker-bind", "Docker bind (suite local)")):
        def g(metricas):
            return geo([rel(d.m("local", label, m), d.m("local", "host", m)) for m in metricas])
        cpu = g(["events_per_sec_t1", "events_per_sec_t22"])
        mem = g(["stream_read_MBps_t1", "stream_write_MBps_t1", "stream_read_MBps_t22", "stream_write_MBps_t22"])
        disco = g(["seqread_MiBps", "seqwrite_MiBps", "randread_MiBps", "randwrite_MiBps"])
        linhas.append({"protocolo": "local", "ambiente": nome, "cpu": cpu, "cpu_memoria": geo([cpu, mem]),
                       "armazenamento": disco, "global": geo([cpu, mem, disco]), "global_so_comparaveis": geo([cpu, mem, disco])})
    return linhas


def tabela_16(ind):
    cols = ["cpu", "cpu_memoria", "armazenamento", "global", "global_so_comparaveis"]
    return ["## Tabela 16 — Índices globais (nativo = 100)\n",
            "Média geométrica de razões de desempenho (maior é melhor). Hierárquico, para não contar duas vezes "
            "métricas redundantes: CPU = G(1 thread, 2 ou N threads); CPU+memória = G(CPU, memória); "
            "armazenamento = G(débitos); global = G(CPU, memória, armazenamento), com pesos iguais. Latências e "
            "IOPS ficam de fora (redundantes com o débito) e a rede também (caminhos não equivalentes). "
            "«Só comparáveis» exclui métricas com CV > 20 % no ambiente ou na referência, o sysbench de 1 KiB "
            "como memória e o disco quando o dispositivo ou o caminho não é o mesmo (VMs e ACI).\n",
            "No protocolo do projeto 1 a «memória» é o sysbench de 1 KiB (cache); na suite local é o STREAM. "
            "Os índices resumem estas cargas neste hardware: **não são uma classificação universal**.\n",
            md(["Protocolo", "Ambiente", "CPU", "CPU+mem", "Armaz.", "Global", "Global só comparáveis"],
               [[r["protocolo"], r["ambiente"]] + [num(r[c], 1) for c in cols] for r in ind]),
            "Para as VMs e o ACI, «só comparáveis» reduz-se à CPU, e mesmo essa razão mistura o hardware "
            "virtual ou físico atribuído com o custo da virtualização.\n"]


# ------------------------------------------------------------------ principal

def calcular():
    """Lê tudo e devolve (medições, tabela por execução, verificações, ficheiros gerados)."""
    medicoes, invalidas = ler_logs()
    medicoes += ler_geekbench() + ler_nativo_anterior()
    tabela, duplicados = por_execucao(medicoes)
    vm = ler_vm()
    d = Dados(tabela)

    verif = verificar_summaries(tabela)
    verif += repeticoes_em_falta(tabela)
    verif += [("linhas-invalidas", f, "", "", "", "", str(n)) for f, n in sorted(invalidas.items())]
    verif += [("repeticao-duplicada", c, label, teste, m, "", str(n)) for (c, label, teste, m), n in sorted(duplicados.items())]

    def texto_csv(cabecalho, linhas):
        s = io.StringIO()
        w = csv.writer(s, lineterminator="\n")
        w.writerow(cabecalho)
        w.writerows(linhas)
        return s.getvalue()

    campos = ["n", "mean", "median", "sd", "cv", "min", "max", "lo", "hi", "outliers"]
    f6 = lambda x: "" if x is None else (x if isinstance(x, int) else round(x, 6))
    estat = [[c, label, teste, m, e["unit"], "bruto"] + [f6(e[k]) for k in campos] for (c, label, teste, m), e in sorted(tabela.items())]
    estat += [["vm_project1.csv", label, "projeto1", m, e["unit"], "agregado"] + [f6(e[k]) for k in campos]
              for (label, m), e in sorted(vm.items())]
    p1 = tabela_p1(d, vm)
    ind = indices(p1, d)
    doc = ["# Comparação de resultados\n",
           "Gerado por `python3 scripts/analise.py` a partir dos logs originais. **Não editar à mão.** "
           "Todos os valores são de medições existentes (históricas); nenhuma foi alterada ou removida.\n"]
    doc += tabelas_1_a_4(p1) + tabelas_5_a_8(d, vm) + tabelas_9_a_11(d) + tabelas_12_e_13(d) + [T14_15] + tabela_16(ind)
    ficheiros = {
        "results/consolidado/medicoes.csv": texto_csv(
            ["conjunto", "ficheiro", "label", "rep", "test", "metric", "value", "unit"],
            [[m["conjunto"], m["file"], m["label"], m["rep"], m["test"], m["metric"], m["value"], m["unit"]] for m in medicoes]),
        "results/consolidado/estatisticas.csv": texto_csv(
            ["conjunto", "label", "test", "metric", "unit", "origem", "n", "mean", "median", "sd", "cv_pct", "min", "max",
             "ic95_inf", "ic95_sup", "atipicos"], estat),
        "results/consolidado/verificacoes.csv": texto_csv(
            ["tipo", "conjunto", "label", "test", "metric", "original_ou_esperado", "recalculado_ou_obtido"], verif),
        "results/consolidado/indices.csv": texto_csv(
            list(ind[0]), [[f6(v) if isinstance(v, float) else v for v in r.values()] for r in ind]),
        "docs/comparacao-resultados.md": "\n".join(doc),
    }
    return medicoes, tabela, verif, ficheiros


def main():
    medicoes, tabela, verif, ficheiros = calcular()
    diferentes = [v for v in verif if v[0] in ("media-diferente", "sem-logs")]
    print(f"{len(medicoes)} medições, {len(tabela)} grupos; {len(diferentes)} diferenças face aos summary.csv",
          file=sys.stderr)
    if "--verificar" in sys.argv[1:]:
        sys.exit(1 if diferentes else 0)
    for nome, texto in ficheiros.items():
        destino = RAIZ / nome
        destino.parent.mkdir(parents=True, exist_ok=True)
        destino.write_text(texto)


if __name__ == "__main__":
    main()
