"""Botões do painel: lançam e param os scripts de scripts/ e cloud/, um de cada vez.

O painel não mede nem cria containers por si: as cargas vêm de scripts/carga.sh, os testes das suites e
os cenários de `stress_suite.sh lista`.
"""
import functools
import os
import signal
import subprocess
import time

import docker_api

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
RESULTS = os.path.join(ROOT, "results")

# tipo de scripts/carga.sh -> texto do botão
LOADS = {
    "cpu100": "CPU (todos os núcleos)",
    "mem": "Memória (4 workers)",
    "io": "Disco (8 escritores + I/O misto)",
    "net": "Rede (iperf3, 16 streams)",
    "gpu-nvidia": "GPU NVIDIA (burn 100%)",
    "gpu-intel": "GPU Intel Arc (burn)",
}

# botão -> (descrição, comando)
SUITES = {
    "tudo":       ("TESTAR TUDO neste PC: VMs vs. containers, CPU, RAM, disco, rede, GPU, stress (~13 h)", ["scripts/run_all.sh"]),
    "stress-all": ("Todos os cenários de stress (~3 h)",         ["scripts/stress_suite.sh"]),
    "gpu":        ("GPU: nativo vs. container vs. sob stress",   ["scripts/gpu_suite.sh"]),
    "local":      ("CPU/mem/disco/rede: nativo + 6 configs (~3 h)", ["scripts/local_suite.sh"]),
    "projeto1":   ("Containers vs VMs do projeto 1 (mesmos parâmetros, 2 vCPU/4 GB)", ["scripts/p1_suite.sh"]),
    "azure":      ("Cloud: Azure ACI 1/2/4 vCPU + custo (~1h30)", ["cloud/azure_aci.sh"]),
}
for _linha in subprocess.run(["scripts/stress_suite.sh", "lista"], cwd=ROOT, capture_output=True, text=True,
                             check=True).stdout.splitlines():
    _nome, _desc = _linha.split("|")
    SUITES[_nome] = (_desc, ["scripts/stress_suite.sh", _nome])

# medições curtas com botão próprio; ficam em results/ui, que as figuras do relatório não leem
CURTAS = {"RESULTADOS": "results/ui", "DURATION": "10", "D": "10"}

RUN = {"proc": None, "id": None, "started": None, "console": None, "ended": None, "rc": None}   # script atual


def running_loads():
    """Cargas ativas. Como: a etiqueta vcd-carga, posta pelo carga.sh, diz o tipo de cada container."""
    return sorted({c["Labels"]["vcd-carga"] for c in docker_api.containers("vcd-carga")})


@functools.cache
def available_loads():
    """Cargas que este PC suporta (verificado uma vez). Como: gpu_args.sh falha se a GPU não existir."""
    def tem_gpu(placa):
        """Há esta GPU?"""
        return subprocess.run(["scripts/gpu_args.sh", placa], cwd=ROOT, capture_output=True).returncode == 0
    return [a for a in LOADS if not a.startswith("gpu-") or tem_gpu(a.removeprefix("gpu-"))]


def start_load(tipo, seconds):
    """Arranca uma carga durante `seconds` (0 = até parar) com scripts/carga.sh."""
    if tipo not in LOADS:
        raise ValueError(f"carga desconhecida: {tipo}")
    r = subprocess.run(["scripts/carga.sh", tipo, str(int(seconds))], cwd=ROOT, capture_output=True, text=True,
                       env=dict(os.environ, VCD_RUN=f"painel-{time.time_ns()}"))
    if r.returncode:
        raise RuntimeError(r.stderr.strip() or f"a carga {tipo} falhou")


def remove(containers):
    """Apaga containers à força. Como: DELETE na API do Docker, sem falhar se entretanto já terminaram."""
    for c in containers:
        try:
            docker_api.api("DELETE", f"/containers/{c['Id']}?force=true")
        except RuntimeError:      # removido pelo --rm
            pass


def stop_load(tipo):
    """Desliga só uma carga. Como: remove os containers cuja etiqueta vcd-carga é este tipo."""
    remove(docker_api.containers(f"vcd-carga={tipo}", todos=True))


def start_script(sid, cmd, env):
    """Corre um script do projeto como processo do host, com a saída em results/consola/.

    Como: subprocess com uma sessão própria (start_new_session), para se poder parar o grupo todo.
    """
    if RUN["proc"] and RUN["proc"].poll() is None:
        raise RuntimeError(f"já está a correr: {RUN['id']}")
    os.makedirs(os.path.join(RESULTS, "consola"), exist_ok=True)
    console = os.path.join(RESULTS, "consola", f"{time.strftime('%Y%m%d-%H%M%S')}-{sid}.txt")   # .txt: não é relido como log
    with open(console, "w") as f:
        proc = subprocess.Popen(cmd, cwd=ROOT, stdout=f, stderr=subprocess.STDOUT, env={**os.environ, **env},
                                start_new_session=True)
    RUN.update(proc=proc, id=sid, started=time.time(), console=console, ended=None, rc=None)


def start_suite(sid, quick):
    """Botões dos testes completos; `quick` usa o modo RAPIDO de scripts/comum.sh."""
    start_script(sid, SUITES[sid][1], {"RAPIDO": "1"} if quick else {})


def start_battery():
    """Mede em repouso e sob cada carga. Como: cenário underload com as cargas do painel e 1 repetição."""
    start_script("bateria", ["scripts/stress_suite.sh", "underload"],
                 {**CURTAS, "REPS": "1", "LOAD_LEVELS": " ".join(["idle", *available_loads(), "all"])})


def start_bench():
    """Mede um container sob as cargas que estiverem ligadas, que ficam escritas no nome da configuração."""
    cargas = [c for c in running_loads() if c in LOADS]
    start_script("medir", ["scripts/local_suite.sh", "docker-default"],
                 {**CURTAS, "REPS": "2", "TESTS": "cpu,mem,ram,fileio,net,inet", "LABEL_SUFFIX": "@" + ("+".join(cargas) or "repouso")})


def stop():
    """Pára o script em curso e todos os containers do projeto.

    Como: SIGTERM ao grupo de processos (SIGKILL ao fim de 15 s) e remoção pela etiqueta vcd.
    """
    p = RUN["proc"]
    if p and p.poll() is None:
        os.killpg(p.pid, signal.SIGTERM)
        try:
            p.wait(15)
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGKILL)
    remove(docker_api.containers("vcd", todos=True))


def status():
    """Estado para o site: cargas, testes disponíveis e progresso do script atual (fim da sua consola)."""
    p = RUN["proc"]
    if p and p.poll() is not None and RUN["ended"] is None:
        RUN.update(ended=time.time(), rc=p.returncode)
    lines = []
    if RUN["console"]:
        with open(RUN["console"], errors="replace") as f:
            lines = [l for l in f.read().splitlines() if not l.startswith("RESULT,")]
    try:
        loads = running_loads()
    except (OSError, RuntimeError):      # sem acesso ao Docker: o site já o mostra nos containers
        loads = []
    return {"loads": LOADS, "available": available_loads(), "running": loads,
            "suites": {k: v[0] for k, v in SUITES.items()},
            "suite_running": RUN["id"] if p and p.poll() is None else None, "last": RUN["id"],
            "started": RUN["started"], "ended": RUN["ended"], "rc": RUN["rc"],
            "step": next((l for l in reversed(lines) if l.startswith((">>>", "==", "### carga", "### cenário"))), None),
            "tail": lines[-8:]}
