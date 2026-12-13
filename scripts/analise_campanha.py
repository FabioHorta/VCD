#!/usr/bin/env python3
"""Estatísticas da campanha D (results/validacao/campanha_d) e comparação com o projeto 1.

Uso: scripts/analise_campanha.py [pasta]
Grava <pasta>/estatisticas.csv e mostra as tabelas. Não altera os registos originais. As medições
contaminadas continuam nos logs; são excluídas aqui, com o motivo em EXCLUIDAS.
"""
import csv
import statistics as st
import sys
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import analise  # noqa: E402

RAIZ = Path(__file__).resolve().parent.parent
PASTA = Path(sys.argv[1]) if len(sys.argv) > 1 else RAIZ / "results/validacao/campanha_d"

# (grupo, label, repetição, início da métrica) -> motivo. Ver docs/resultados-campanha-d.md.
EXCLUIDAS = {
    ("energia", "power-saver", "3", "cpu_"): "CPU a 4,8 GHz a meio da medição em power-saver (causa não apurada)",
    ("disco", "docker-16G", "2", "buffered_read_segunda"): "cache ocupada pelo IOzone da volta anterior: veio do disco",
    ("disco", "docker-16G", "4", "buffered_read_segunda"): "cache ocupada pelo IOzone da volta anterior: veio do disco",
    ("disco", "nativo-64G", "2", "iozone_buffered"): "atualizações automáticas do sistema em curso",
    ("disco", "nativo-64G", "3", "iozone_"): "atualizações automáticas do sistema em curso",
}


def ler():
    fontes = {"energia": sorted(PASTA.glob("energia/2*/energia.log")),
              "cpu": sorted(PASTA.glob("cpu/2*/cpu/volta*/projeto1/*/*.log")),
              "ram": [PASTA / "ram.log"],
              "disco": sorted(p for p in PASTA.glob("disco/*.log") if "_bw" not in p.name)}
    dados, excluidas = defaultdict(list), []
    for grupo, ficheiros in fontes.items():
        for f in ficheiros:
            volta = next((p.removeprefix("volta") for p in f.parts if p.startswith("volta")), None)
            for linha in f.read_text(errors="replace").splitlines():
                m = analise.ler_linha(linha)
                if not m:
                    continue
                rep = volta or str(m["rep"])
                motivo = next((v for (g, lab, r, pre), v in EXCLUIDAS.items()
                               if (g, lab, r) == (grupo, m["label"], rep) and m["metric"].startswith(pre)), None)
                if motivo:
                    excluidas.append((grupo, m["label"], rep, m["metric"], m["value"], motivo))
                else:
                    dados[grupo, m["label"], m["metric"], m["unit"]].append(float(m["value"]))
    return dados, excluidas


def main():
    dados, excluidas = ler()
    linhas = []
    for (grupo, label, metrica, unidade), v in sorted(dados.items()):
        n, media = len(v), st.mean(v)
        sd = st.stdev(v) if n > 1 else None
        lo, hi = analise.ic95(n, media, sd)
        linhas.append({"grupo": grupo, "label": label, "metrica": metrica, "unidade": unidade, "n": n,
                       "media": media, "mediana": st.median(v), "desvio": sd,
                       "cv_pct": 100 * sd / media if sd is not None and media else None,
                       "min": min(v), "max": max(v), "ic95_inf": lo, "ic95_sup": hi,
                       "atipicos": len(analise.outliers(v))})
    with (PASTA / "estatisticas.csv").open("w", newline="") as h:
        w = csv.DictWriter(h, linhas[0].keys())
        w.writeheader()
        w.writerows(linhas)
    for e in linhas:
        if "_disco_" in e["metrica"] or e["metrica"].endswith(("_iops", "_seg", "_ms")):
            continue
        cv = "-" if e["cv_pct"] is None else f"{e['cv_pct']:.1f}"
        print(f"{e['grupo']:7} {e['label']:16} {e['metrica']:42} n={e['n']} {e['media']:12.1f} CV={cv:>5} "
              f"[{e['min']:.1f}; {e['max']:.1f}]")
    print(f"\n{len(linhas)} grupos; {len(excluidas)} valores excluídos")


if __name__ == "__main__":
    main()
