#!/usr/bin/env python3
"""Figuras do relatório IEEE a partir dos summary.csv finais.

Uso:  .venv/bin/python scripts/report_figs.py            (escreve report/figs/*.pdf e *.png)
Lê todos os results/<suite>/<data>/summary.csv e results/vm_project1.csv.
"""
import csv
import glob
import os
import re

import matplotlib
matplotlib.use("Agg")   # desenhar para ficheiro, sem precisar de ecrã
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

OUT = "report/figs"
# paleta categórica (ordem fixa; nunca reciclada)
C = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17", "#6a4ce2", "#ec4647"]
TXT, GRID = "#191919", "#d9d9d9"

plt.rcParams.update({
    "font.size": 7, "axes.titlesize": 7.5, "axes.labelsize": 7, "legend.fontsize": 6.3,
    "xtick.labelsize": 6.5, "ytick.labelsize": 6.5, "axes.edgecolor": "#999999",
    "axes.labelcolor": TXT, "text.color": TXT, "xtick.color": TXT, "ytick.color": TXT,
    "axes.spines.top": False, "axes.spines.right": False, "pdf.fonttype": 42,
})


def load():
    """Lê todos os resumos para {(label, teste, métrica): (média, desvio)}. Como: csv.DictReader sobre results/."""
    d = {}
    files = sorted(glob.glob("results/*/*/summary.csv")) + ["results/vm_project1.csv"]
    for p in files:
        with open(p) as f:
            for r in csv.DictReader(f):
                d[(r["label"], r["test"], r["metric"])] = (float(r["mean"]), float(r["stdev"] or 0))
    return d


D = load()
# threads do PC medido: o maior N das métricas events_per_sec_tN do nativo
NT = max(int(m.rsplit("_t", 1)[1]) for (lab, t, m) in D if lab == "host" and t == "cpu")


def v(label, test, metric):
    """Média e desvio de uma métrica (dá KeyError se o teste não tiver sido feito)."""
    return D[(label, test, metric)]


def bars(ax, groups, series, colors, getter, ref=100):
    """Barras agrupadas: groups no eixo x e series lado a lado, com barras de erro.

    Como: desloca cada série uma fração da largura e pede os valores a getter(série, grupo).
    """
    n = len(series)
    w = 0.8 / n
    for i, s in enumerate(series):
        ys, es = zip(*(getter(s, g) for g in groups))
        xs = [j + (i - (n - 1) / 2) * w for j in range(len(groups))]
        ax.bar(xs, ys, w * 0.9, yerr=es, color=colors[i], label=s, capsize=1.2,
               error_kw={"elinewidth": 0.6, "capthick": 0.6, "ecolor": "#555555"}, zorder=2)
    ax.set_xticks(range(len(groups)), groups)
    if ref is not None:
        ax.axhline(ref, color="#555555", lw=0.7, ls="--", zorder=1)
    ax.yaxis.grid(True, color=GRID, lw=0.5, zorder=0)
    ax.set_axisbelow(True)


def rel(x, base):
    """Converte (média, desvio) em percentagem da média de referência."""
    (m, s), (b, _) = x, base
    return 100 * m / b, 100 * s / b


def save(fig, name):
    """Grava a figura em PDF (relatório) e PNG (pré-visualização) e liberta a memória."""
    fig.tight_layout(pad=0.3)
    for ext in ("pdf", "png"):
        fig.savefig(os.path.join(OUT, f"{name}.{ext}"), dpi=200)
    plt.close(fig)
    print("figura:", name)


def fig_vms():
    """Mesmo teste do projeto 1, 2 vCPU/4 GB, relativo ao nativo medido agora (modo performance)."""
    metr = [("cpu_t1_evps", "CPU 1 thr"), ("cpu_t2_evps", "CPU 2 thr"), ("mem_MiBps", "Mem. 1 KiB"),
            ("disk_read_MiBps", "Disco leit."), ("disk_write_MiBps", "Disco escr.")]
    ser = [("VM Proxmox", "p1-proxmox"), ("VM VMware*", "p1-vmware"),
           ("Container local", "p1-docker-2cpu-4g"), ("Container Azure", "p1-azure-2cpu-4g")]
    fig, ax = plt.subplots(figsize=(3.5, 2.1))
    lab = dict(ser)
    key = {nome: metrica for metrica, nome in metr}
    bars(ax, [m[1] for m in metr], [s[0] for s in ser], C,
         lambda s, g: rel(v(lab[s], "projeto1", key[g]), v("p1-agora-nativo", "projeto1", key[g])))
    ax.set_ylabel("% do nativo")
    ax.set_ylim(0, 225)
    ax.legend(ncol=2, frameon=False, loc="upper left")
    ax.text(1, -0.14, "*VM sobre Windows; dispositivo do disco virtual não documentado", transform=ax.transAxes,
            ha="right", fontsize=5)
    save(fig, "vms")


def fig_config():
    """Configurações Docker relativas ao nativo: disco (fio) e rede (iperf3)."""
    metr = [("fileio", "seqread_MiBps", "Leit. seq."), ("fileio", "seqwrite_MiBps", "Escr. seq."),
            ("fileio", "randread_iops", "Leit. 4K"), ("fileio", "randwrite_iops", "Escr. 4K"),
            ("net", "tcp_Mbps", "TCP envio"), ("net", "tcp_rev_Mbps", "TCP rec.")]
    ser = [("overlayfs (default)", "docker-default"), ("volume", "docker-volume"),
           ("bind mount", "docker-bind"), ("rede host", "docker-hostnet")]
    lab = dict(ser)
    groups = [m[2] for m in metr]
    key = {m[2]: m[:2] for m in metr}

    def get(s, g):
        """Valor relativo ao nativo; NaN (sem barra) se a configuração não mede a métrica: ausente não é zero."""
        t, m = key[g]
        k = (lab[s], t, m)
        return rel(D[k], v("host", t, m)) if k in D else (float("nan"), float("nan"))
    fig, ax = plt.subplots(figsize=(3.5, 1.9))
    bars(ax, groups, [s[0] for s in ser], C, get)
    ax.set_ylabel("% do nativo")
    ax.set_ylim(0, 125)
    ax.legend(ncol=4, frameon=False, loc="upper center", bbox_to_anchor=(0.5, 1.17),
              handlelength=1, columnspacing=0.8)
    save(fig, "config")


def fig_load():
    """Benchmark em container enquanto o sistema está sob carga, relativo a repouso."""
    lv = [("cpu50", "CPU\n50%"), ("cpu100", "CPU\n100%"), ("mem", "Memória"), ("io", "Disco"),
          ("gpu", "GPU\nburn"), ("all", "Tudo")]
    metr = [("cpu", f"events_per_sec_t{NT}", f"CPU ({NT} thr)"), ("mem", f"read_MiBps_t{NT}", "Memória leit."),
            ("fileio", "randwrite_iops", "Disco escr. 4K"), ("net", "tcp_Mbps", "Rede TCP")]
    fig, ax = plt.subplots(figsize=(3.5, 2.0))
    lvd = dict((b, a) for a, b in lv)
    md = {m[2]: m[:2] for m in metr}
    bars(ax, [l[1] for l in lv], [m[2] for m in metr], C,
         lambda s, g: rel(v("carga-" + lvd[g], *md[s]), v("carga-idle", *md[s])))
    ax.set_ylabel("% do valor em repouso")
    ax.set_ylim(0, 115)
    ax.legend(ncol=4, frameon=False, loc="upper center", bbox_to_anchor=(0.5, 1.17),
              handlelength=1, columnspacing=0.8)
    save(fig, "carga")


def fig_scale():
    """K containers de 1 thread em simultâneo: débito agregado vs. linear ideal."""
    ks = [1, 2, 4, 8, 16]
    agg = [v(f"scale-{k:02d}", "scale", "aggregate_events_per_sec")[0] for k in ks]
    fig, ax = plt.subplots(figsize=(3.5, 1.7))
    ax.plot(ks, [agg[0] * k for k in ks], color="#888888", lw=1, ls="--", label="linear ideal")
    ax.plot(ks, agg, color=C[0], lw=2, marker="o", ms=4, label="agregado medido",
            markeredgecolor="white", markeredgewidth=1)
    for k, a in zip(ks, agg):
        if k in (8, 16):
            ax.annotate(f"{a:,.0f}".replace(",", " "), (k, a), textcoords="offset points",
                        xytext=(4, -10) if k == 8 else (-6, 3), ha="left" if k == 8 else "right",
                        fontsize=6)
    ax.set_xticks(ks)
    ax.set_xlabel("containers em simultâneo (1 thread cada)")
    ax.set_ylabel("eventos/s (sysbench)")
    ax.yaxis.grid(True, color=GRID, lw=0.5)
    ax.legend(frameon=False, loc="upper left")
    save(fig, "escala")


def fig_isol():
    """Container vítima (--cpus=2) com um vizinho ruidoso, relativo a sem vizinho."""
    nb = [("cpu", "vizinho CPU"), ("vm", "vizinho memória"), ("hdd", "vizinho disco"), ("sock", "vizinho rede")]
    metr = [("victim_cpu", "CPU"), ("victim_mem", "Memória"), ("victim_io", "Disco 4K"), ("victim_net", "Rede")]
    nbd = dict((b, a) for a, b in nb)
    md = dict((b, a) for a, b in metr)
    fig, ax = plt.subplots(figsize=(3.5, 1.9))
    bars(ax, [m[1] for m in metr], [n[1] for n in nb], C,
         lambda s, g: rel(v("vizinho-" + nbd[s], "isolation", md[g]),
                          v("vizinho-none", "isolation", md[g])))
    ax.set_ylabel("% sem vizinho")
    ax.set_ylim(0, 125)
    ax.legend(ncol=4, frameon=False, loc="upper center", bbox_to_anchor=(0.5, 1.17),
              handlelength=1, columnspacing=0.8)
    save(fig, "isolamento")


def series(prefix, test, metric):
    """Série temporal a partir de rótulos '<prefix>-t+NNNs' (ou '<prefix>t+NNNs')."""
    pts = []
    for (lab, t, m), (val, _) in D.items():
        if t == test and m == metric and lab.startswith(prefix):
            mm = re.fullmatch(re.escape(prefix) + r"t\+(\d+)s", lab)
            if mm:
                pts.append((int(mm.group(1)), val))
    return sorted(pts)


def fig_cpu_escala():
    """(a) stress-ng com N workers num container; (b) --cpus: débito vs. quota."""
    fig, (a, b) = plt.subplots(1, 2, figsize=(3.5, 1.75))
    ws = sorted(int(lab[8:]) for (lab, _, m) in D if lab.startswith("workers-") and m == "total_bogops")
    tot = [v(f"workers-{w:02d}", "cpuramp", "total_bogops")[0] / 1000 for w in ws]
    a.plot(ws, [tot[0] * w for w in ws], color="#888888", lw=1, ls="--")
    a.plot(ws, tot, color=C[0], lw=2, marker="o", ms=3.5, markeredgecolor="white", markeredgewidth=0.8)
    a.set_ylim(0, 36)
    a.set_xticks([w for w in ws if w not in (2, 6)])
    a.set_xlabel("workers stress-ng")
    a.set_ylabel("mil bogo-ops/s")
    a.set_title("(a) carga crescente", loc="left")
    cs = [0.5, 1, 2, 4, 8]
    lim = [v(f"cpus-{c:g}", "cpulimit", "total_bogops")[0] / 1000 for c in cs]
    per = lim[2] / 2
    b.plot(cs, [per * c for c in cs], color="#888888", lw=1, ls="--", label="proporcional")
    b.plot(cs, lim, color=C[1], lw=2, marker="o", ms=3.5, markeredgecolor="white",
           markeredgewidth=0.8, label="medido")
    b.set_xscale("log", base=2)
    b.set_yscale("log", base=2)
    b.set_xticks(cs, ["0,5", "1", "2", "4", "8"])
    b.set_yticks([1, 2, 4, 8], ["1", "2", "4", "8"])
    b.minorticks_off()
    b.set_xlabel("--cpus")
    b.set_title("(b) limite --cpus", loc="left")
    b.legend(frameon=False, loc="upper left", handlelength=1.5)
    for ax in (a, b):
        ax.yaxis.grid(True, color=GRID, lw=0.5)
        ax.set_axisbelow(True)
    save(fig, "cpu_escala")


def fig_termica():
    """(a) CPU a 100% durante 180 s; (b) temperatura da NVIDIA em burn: host, container, 2 GPUs."""
    fig, (a, b) = plt.subplots(1, 2, figsize=(3.5, 1.75))
    th = series("", "thermal", "bogops")
    a.plot([t for t, _ in th], [x / 1000 for _, x in th], color=C[0], lw=2)
    a.set_ylim(20, 31)
    a.set_xlabel("tempo (s)")
    a.set_ylabel("mil bogo-ops/s")
    a.set_title(f"(a) CPU 100%, {NT} threads", loc="left")
    for i, (pre, nome) in enumerate([("host-nvidia-burn-", "nativo"), ("docker-gpu-nvidia-burn-", "container"),
                                     ("duas-gpus-nvidia-burn-", "+ Intel Arc")]):
        pts = series(pre, "gpuburn", "temp_C")
        b.plot([t for t, _ in pts], [x for _, x in pts], color=C[i], lw=1.5, label=nome)
    b.set_xlabel("tempo (s)")
    b.set_ylabel("°C")
    b.set_ylim(55, 80)
    b.set_title("(b) NVIDIA em burn", loc="left")
    b.legend(frameon=False, loc="lower right", handlelength=1.2)
    for ax in (a, b):
        ax.yaxis.grid(True, color=GRID, lw=0.5)
        ax.set_axisbelow(True)
    save(fig, "termica")


def fig_arquitetura():
    """Diagrama da montagem experimental."""
    fig, ax = plt.subplots(figsize=(3.5, 2.05))
    ax.set_xlim(0, 100); ax.set_ylim(0, 60); ax.axis("off")

    def box(x, y, w, h, txt, fc="#ffffff", ec="#999999", fs=6):
        """Caixa arredondada com texto centrado (FancyBboxPatch)."""
        ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0.3,rounding_size=1.2",
                                    fc=fc, ec=ec, lw=0.8))
        ax.text(x + w / 2, y + h / 2, txt, ha="center", va="center", fontsize=fs)

    def arrow(x1, y1, x2, y2, txt=None):
        """Seta entre dois pontos, com legenda opcional a meio (annotate com arrowprops)."""
        ax.annotate("", (x2, y2), (x1, y1), arrowprops=dict(arrowstyle="->", lw=0.8, color="#555555"))
        if txt:
            ax.text((x1 + x2) / 2 + 1, (y1 + y2) / 2, txt, fontsize=5.5, color="#555555", va="center")
    # portátil
    box(1, 1, 60, 57, "", fc="#f4f8fd", ec=C[0])
    ax.text(3, 55, "Portátil (Ubuntu 26.04, kernel 7.0)", fontsize=6.2, fontweight="bold", va="center")
    box(4, 36, 54, 15, "", fc="#ffffff")
    ax.text(31, 48.3, "Docker Engine 29 (containerd, runc, cgroup v2)", fontsize=5.2, ha="center", va="center")
    for i, t in enumerate(["vcd-bench\n(teste)", "iperf3\nservidor", "stress-ng\n(carga)", "vcd-gpu\n(clpeak)"]):
        box(6 + i * 13, 38, 11, 7.5, t, fc="#e9f2fc", ec=C[0], fs=5.3)
    box(4, 20, 25, 12, "bench.sh nativo\n(mesmos comandos)", fs=5.6)
    box(33, 20, 25, 12, "painel web ao vivo\n(/proc, Docker API,\nnvidia-smi, logs)", fs=5.5)
    box(4, 4, 54, 12, "SSD USB 10 Gbit/s · Intel Arc · RTX 4060\n22 threads (6P+8E+2LPE) · 32 GB", fs=5.6)
    # cloud
    box(67, 33, 32, 25, "", fc="#fff4ec", ec=C[1])
    ax.text(83, 55, "Azure (Spain Central)", fontsize=6.2, fontweight="bold", ha="center", va="center")
    box(69, 44, 28, 7, "ACI: vcd-bench\n1 / 2 / 4 vCPU", fc="#ffffff", ec=C[1], fs=5.5)
    box(69, 35, 28, 7, "ACI: iperf3 (IP público)", fc="#ffffff", ec=C[1], fs=5.5)
    box(67, 12, 32, 10, "Docker Hub\nfabiohorta10/vcd-bench", fc="#effaf6", ec=C[2], fs=5.8)
    arrow(58, 17, 66.5, 17)
    ax.text(59.5, 19, "push", fontsize=5.5, color="#555555")
    arrow(83, 22.5, 83, 32.5, "pull")
    arrow(69, 47.5, 58.5, 30)
    ax.text(60.5, 41, "logs", fontsize=5.5, color="#555555")
    save(fig, "arquitetura")


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    fig_vms(); fig_config(); fig_load(); fig_scale(); fig_isol()
    fig_cpu_escala(); fig_termica(); fig_arquitetura()
