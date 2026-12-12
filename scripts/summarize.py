#!/usr/bin/env python3
"""Lê e resume as medições RESULT,label,rep,teste,métrica,valor,unidade dos logs.

Uso: python3 scripts/summarize.py results/local/<data>/*.log > summary.csv
É o único sítio que conhece este formato: o painel importa `ler_linha` e `resumir`. Só usa a biblioteca padrão.
"""
import csv
import math
import statistics as st
import sys


def ler_linha(linha):
    """Medição de uma linha de log, ou None se não for uma medição válida.

    Como: procura RESULT, em qualquer ponto, porque os logs da cloud podem ter prefixos; as medições
    falhadas chegam vazias, "null" ou "nan" e não contam.
    """
    i = linha.find("RESULT,")
    campos = linha[i:].strip().split(",") if i >= 0 else []
    if len(campos) != 7:
        return None
    _, label, rep, teste, metrica, valor, unidade = campos
    try:
        numero = float(valor)
    except ValueError:
        return None
    if not math.isfinite(numero):
        return None
    return {"label": label, "rep": rep, "test": teste, "metric": metrica, "value": numero, "unit": unidade}


def resumir(medicoes):
    """Média, desvio-padrão e CV por (label, teste, métrica). Como: agrupa num dicionário e usa statistics."""
    grupos = {}
    for m in medicoes:
        grupos.setdefault((m["label"], m["test"], m["metric"]), []).append(m)
    resumo = []
    for (label, teste, metrica), ms in sorted(grupos.items()):
        v = [m["value"] for m in ms]
        media = st.mean(v)
        desvio = st.stdev(v) if len(v) > 1 else 0.0
        resumo.append({"label": label, "test": teste, "metric": metrica, "unit": ms[-1]["unit"], "n": len(v),
                       "mean": media, "stdev": desvio, "cv": 100 * desvio / media if media else None,
                       "min": min(v), "max": max(v)})
    return resumo


def main():
    """Resume os logs indicados na linha de comandos e escreve o CSV no stdout."""
    medicoes = []
    for caminho in sys.argv[1:]:
        with open(caminho, errors="replace") as f:
            medicoes += filter(None, map(ler_linha, f))
    w = csv.writer(sys.stdout)
    w.writerow(["label", "test", "metric", "unit", "n", "mean", "stdev", "cv_pct", "min", "max"])
    for r in resumir(medicoes):
        w.writerow([r["label"], r["test"], r["metric"], r["unit"], r["n"], f"{r['mean']:.3f}", f"{r['stdev']:.3f}",
                    "" if r["cv"] is None else f"{r['cv']:.2f}", f"{r['min']:.3f}", f"{r['max']:.3f}"])


if __name__ == "__main__":
    main()
