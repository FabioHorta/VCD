#!/usr/bin/env python3
"""Estatísticas e figuras dos ensaios de validação (IOzone, memória, VMs, migração, energia, cache).

Uso:  .venv/bin/python scripts/analise_extra.py
Lê results/validacao/ sem alterar os registos; grava results/validacao/estatisticas_extra.csv
e as figuras em results/validacao/figs/ (PDF e PNG).
"""
import csv
import statistics as st
import sys
from collections import defaultdict
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, str(Path(__file__).resolve().parent))
import analise  # noqa: E402
import analise_campanha  # noqa: E402

RAIZ = Path(__file__).resolve().parent.parent
BASE = RAIZ / "results/validacao"
OUT = BASE / "figs"

C = ["#257de0", "#f47230", "#00b894"]  # as mesmas de report_figs.py
M = ["o", "s", "^"]
TXT, GRID = "#191919", "#d9d9d9"
plt.rcParams.update({
    "font.size": 7, "axes.titlesize": 7.5, "axes.labelsize": 7, "legend.fontsize": 6.5,
    "xtick.labelsize": 6.5, "ytick.labelsize": 6.5, "axes.edgecolor": "#999999",
    "axes.labelcolor": TXT, "text.color": TXT, "xtick.color": TXT, "ytick.color": TXT,
    "axes.spines.top": False, "axes.spines.right": False, "pdf.fonttype": 42,
})
COLUNA = 3.5  # largura de uma coluna IEEE, em polegadas


def ler(padrao):
    """{(label, métrica): [valores]} das linhas RESULT dos ficheiros que casam com o padrão."""
    d = defaultdict(list)
    for f in sorted(BASE.glob(padrao)):
        for linha in f.read_text(errors="replace").splitlines():
            m = analise.ler_linha(linha)
            if m:
                d[m["label"], m["metric"]].append(float(m["value"]))
    return d


def media_ic(v):
    """Média e meia-largura do IC 95 %."""
    n, m = len(v), st.mean(v)
    if n < 2:
        return m, 0.0
    lo, hi = analise.ic95(n, m, st.stdev(v))
    return m, (hi - lo) / 2


def gravar(fig, nome):
    for ext in ("pdf", "png"):
        fig.savefig(OUT / f"{nome}.{ext}", dpi=300, bbox_inches="tight")
    plt.close(fig)


def legenda(fig, ax, ncol):
    h, rot = ax.get_legend_handles_labels()
    fig.legend(h, rot, loc="lower center", bbox_to_anchor=(0.5, 1.0), ncol=ncol, frameon=False)


def pontos(ax, categorias, series, valores):
    """Gráfico de pontos horizontal: uma linha por categoria, um marcador por série, IC 95 %."""
    for i, (chave, nome) in enumerate(series):
        ys = [j + (i - (len(series) - 1) / 2) * 0.22 for j in range(len(categorias))]
        xs, es = zip(*(media_ic(valores(chave, c)) for c in categorias))
        ax.errorbar(xs, ys, xerr=es, fmt=M[i], ms=4, color=C[i], mec="white", mew=0.5,
                    elinewidth=0.8, capsize=0, label=nome)
    ax.grid(axis="x", color=GRID, lw=0.5)
    ax.set_axisbelow(True)


OPS = [("initial_writers", "escrita inicial"), ("rewriters", "reescrita"), ("readers", "leitura"),
       ("re_readers", "releitura"), ("random_readers", "leit. aleatória"),
       ("random_writers", "escr. aleatória"), ("reverse_readers", "leit. inversa"),
       ("stride_readers", "leit. com salto"), ("mixed_workload", "carga mista")]


def fig_iozone(d):
    fig, axs = plt.subplots(2, 1, figsize=(COLUNA, 5.0))
    for ax, modo, titulo in zip(axs, ("direct", "buffered"),
                                ("Direto (O_DIRECT)", "Com cache do sistema")):
        pontos(ax, [o for o, _ in OPS], [("nativo", "Nativo"), ("docker", "Docker"), ("aci", "Azure ACI")],
               lambda e, o, modo=modo: [v / 1024 for v in d[e, f"iozone_{modo}_{o}_kBps"]])
        ax.set_yticks(range(len(OPS)), [n for _, n in OPS])
        ax.invert_yaxis()
        ax.set_xscale("log")
        ax.set_xlim(40, 30000)
        ax.set_title(titulo)
    axs[1].set_xlabel("MiB/s (escala logarítmica)")
    fig.tight_layout()
    legenda(fig, axs[0], 3)
    gravar(fig, "iozone_ops")


NUCLEOS = [("copy", "Copy"), ("scale", "Scale"), ("add", "Add"), ("triad", "Triad")]


def fig_ram(d):
    fig, axs = plt.subplots(2, 1, figsize=(COLUNA, 3.6), sharex=True)
    series = [("nativo-limitado", "Nativo 2 CPU"), ("docker-2cpu-4g", "Docker 2 CPU"), ("aci", "Azure ACI")]
    for ax, tipo, titulo in zip(axs, ("int", "float"), ("Inteiros (int64)", "Vírgula flutuante (double)")):
        for i, (chave, nome) in enumerate(series):
            ys, es = zip(*(media_ic([v / 1000 for v in d[chave, f"{tipo}_{n}_MBps"]]) for n, _ in NUCLEOS))
            ax.bar([j + (i - 1) * 0.26 for j in range(4)], ys, 0.24, yerr=es, color=C[i], label=nome,
                   error_kw={"elinewidth": 0.7})
        ax.set_xticks(range(4), [n for _, n in NUCLEOS])
        ax.set_ylabel("GB/s")
        ax.set_title(titulo)
        ax.grid(axis="y", color=GRID, lw=0.5)
        ax.set_axisbelow(True)
    fig.tight_layout()
    legenda(fig, axs[0], 3)
    gravar(fig, "ram_nucleos")


VM_METRICAS = [("cpu_t1_evps", "CPU, 1 thread"), ("cpu_t2_evps", "CPU, 2 threads"),
               ("mem_MiBps", "memória sysbench"), ("disk_read_MiBps", "leitura direta"),
               ("int_copy_MBps", "núcleo Copy (int)"), ("float_triad_MBps", "núcleo Triad (double)")]


def fig_vm(d):
    fig, ax = plt.subplots(figsize=(COLUNA, 2.4))
    for i, (chave, nome) in enumerate([("vm-nativo", "VM, nativo"), ("vm-docker", "Docker dentro da VM")]):
        xs = [100 * st.mean(d[chave, m]) / st.mean(d["host-docker", m])
              for m, _ in VM_METRICAS]
        ys = [j + (i - 0.5) * 0.24 for j in range(len(VM_METRICAS))]
        ax.plot(xs, ys, M[i], ms=4.5, color=C[i], mec="white", mew=0.5, label=nome)
    ax.axvline(100, color="#666666", lw=0.8)
    ax.set_yticks(range(len(VM_METRICAS)), [n for _, n in VM_METRICAS])
    ax.invert_yaxis()
    ax.set_xlim(80, 105)
    ax.set_xlabel("% do Docker no anfitrião (linha = 100 %)")
    ax.grid(axis="x", color=GRID, lw=0.5)
    ax.set_axisbelow(True)
    fig.tight_layout()
    legenda(fig, ax, 2)
    gravar(fig, "vm_aninhada")


def fig_migracao(d):
    fig, ax = plt.subplots(figsize=(COLUNA, 1.4))
    for j, (metrica, cor, marca) in enumerate([("tempo_s", C[0], "o"),
                                                ("indisponivel_s", C[1], "s")]):
        v = [x for (lab, m), vs in d.items() if m == metrica for x in vs]
        ax.plot(v, [j + (k % 5 - 2) * 0.07 for k in range(len(v))], marca, ms=4, color=cor,
                mec="white", mew=0.5)
        ax.text(st.mean(v), j - 0.28, f"média {st.mean(v):.2f} s".replace(".", ","), ha="center", va="bottom")
    ax.set_yticks([0, 1], ["até ficar a correr\nno outro nó", "serviço\nindisponível"])
    ax.set_ylim(1.4, -0.6)
    ax.set_xlim(0, 4.5)
    ax.set_xlabel("segundos (10 migrações)")
    ax.grid(axis="x", color=GRID, lw=0.5)
    ax.set_axisbelow(True)
    gravar(fig, "migracao")


def fig_energia(dados):
    fig, ax = plt.subplots(figsize=(COLUNA, 2.0))
    proj = analise.ler_nativo_anterior()
    series = [("power-saver", "Poupança de energia"), ("performance", "Desempenho"),
              ("projeto1", "Nativo do projeto 1")]
    for i, (chave, nome) in enumerate(series):
        ys, es = [], []
        for t in (1, 2):
            if chave == "projeto1":
                v = [x["value"] for x in proj if x["metric"] == f"cpu_t{t}_evps"]
            else:
                v = [x for (g, lab, m, _), vs in dados.items()
                     if g == "energia" and lab == chave and m == f"cpu_t{t}_evps" for x in vs]
            med = st.median(v)
            ys.append(med)
            es.append((med - min(v), max(v) - med))
        ax.bar([j + (i - 1) * 0.26 for j in range(2)], ys, 0.24, color=C[i], label=nome,
               yerr=list(zip(*es)), error_kw={"elinewidth": 0.7})
    ax.set_xticks([0, 1], ["1 thread", "2 threads"])
    ax.set_ylabel("eventos/s (mediana)")
    ax.grid(axis="y", color=GRID, lw=0.5)
    ax.set_axisbelow(True)
    fig.tight_layout()
    legenda(fig, ax, 2)
    gravar(fig, "energia")


def fig_cache(dados):
    fig, ax = plt.subplots(figsize=(COLUNA, 2.0))
    for i, (metrica, nome) in enumerate([("buffered_read_frio_MiBps", "1.ª leitura"),
                                          ("buffered_read_segunda_MiBps", "2.ª leitura")]):
        ys = []
        for lab in ("nativo-16G", "nativo-64G"):
            v = [x for (g, l, m, _), vs in dados.items()
                 if g == "disco" and l == lab and m == metrica for x in vs]
            ys.append(st.mean(v) / 1024)
        barras = ax.bar([j + (i - 0.5) * 0.34 for j in range(2)], ys, 0.32, color=C[i], label=nome)
        ax.bar_label(barras, [f"{y:.2f}".replace(".", ",") for y in ys], fontsize=6.5, padding=1)
    ax.set_xticks([0, 1], ["ficheiro de 16 GiB\n(cabe na RAM)", "ficheiro de 64 GiB\n(não cabe)"])
    ax.set_ylabel("GiB/s")
    fig.tight_layout()
    legenda(fig, ax, 2)
    gravar(fig, "cache")


def main():
    OUT.mkdir(exist_ok=True)
    iozone = ler("iozone_ops/*/nativo.log")
    for extra in ("iozone_ops/*/docker.log", "iozone_azure/*/aci.log"):
        iozone.update(ler(extra))
    ram = ler("ram_kernels/*/*.log")
    ram.update(ler("ram_azure/*/ram.log"))
    vm = ler("vm/*/vm-nativo.log")
    for extra in ("vm/*/vm-docker.log", "vm/*/host-docker.log"):
        vm.update(ler(extra))
    mig = ler("vm/*/migracao.log")
    campanha, _ = analise_campanha.ler()

    linhas = []
    for grupo, d in (("iozone", iozone), ("ram", ram), ("vm", vm), ("migracao", mig)):
        for (label, metrica), v in sorted(d.items()):
            media, ic = media_ic(v)
            sd = st.stdev(v) if len(v) > 1 else 0.0
            linhas.append({"grupo": grupo, "label": label, "metrica": metrica, "n": len(v),
                           "media": round(media, 3), "mediana": round(st.median(v), 3),
                           "desvio": round(sd, 3), "cv_pct": round(100 * sd / media, 2) if media else 0,
                           "min": min(v), "max": max(v), "ic95_meia_largura": round(ic, 3)})
    with (BASE / "estatisticas_extra.csv").open("w", newline="") as h:
        w = csv.DictWriter(h, linhas[0].keys())
        w.writeheader()
        w.writerows(linhas)

    fig_iozone(iozone)
    fig_ram(ram)
    fig_vm(vm)
    fig_migracao(mig)
    fig_energia(campanha)
    fig_cache(campanha)
    print(f"{len(linhas)} grupos; figuras em {OUT.relative_to(RAIZ)}")


if __name__ == "__main__":
    main()
