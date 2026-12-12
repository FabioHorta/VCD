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


def agregar_repeticoes(medicoes):
    """Uma medição por repetição: (grupos, duplicados).

    Valores repetidos para o mesmo (ficheiro, label, teste, métrica, rep) são pseudo-repetições, não
    repetições independentes (ex.: THREADS=1 corria o mesmo teste duas vezes por repetição): fica a média
    de cada repetição. Os logs não são alterados. `duplicados` conta as linhas a mais por grupo.
    Recusa (ValueError) misturar unidades diferentes na mesma métrica.
    """
    grupos, unidades = {}, {}
    for m in medicoes:
        chave = (m["label"], m["test"], m["metric"])
        unidade = unidades.setdefault(chave, m["unit"])
        if unidade != m["unit"]:
            raise ValueError(f"unidades inconsistentes em {chave}: {unidade} e {m['unit']}")
        grupos.setdefault(chave, {}).setdefault((m.get("file"), m["rep"]), []).append(m["value"])
    duplicados = {c: sum(len(v) - 1 for v in reps.values()) for c, reps in grupos.items()}
    valores = {c: [st.mean(v) for v in reps.values()] for c, reps in grupos.items()}
    return [(c, unidades[c], valores[c]) for c in sorted(grupos)], {c: n for c, n in duplicados.items() if n}


def resumir(medicoes):
    """Média, desvio-padrão e CV por (label, teste, métrica), com n = número de repetições.

    Com n = 1 não há desvio-padrão nem CV (None), em vez de um zero que pareceria estabilidade perfeita.
    """
    resumo = []
    for (label, teste, metrica), unidade, v in agregar_repeticoes(medicoes)[0]:
        media = st.mean(v)
        desvio = st.stdev(v) if len(v) > 1 else None
        resumo.append({"label": label, "test": teste, "metric": metrica, "unit": unidade, "n": len(v),
                       "mean": media, "stdev": desvio,
                       "cv": 100 * desvio / media if media and desvio is not None else None,
                       "min": min(v), "max": max(v)})
    return resumo


def main():
    """Resume os logs indicados na linha de comandos e escreve o CSV no stdout; os avisos vão para o stderr."""
    medicoes, invalidas = [], 0
    for caminho in sys.argv[1:]:
        with open(caminho, errors="replace") as f:
            for linha in f:
                m = ler_linha(linha)
                if m:
                    medicoes.append({**m, "file": caminho})
                elif "RESULT," in linha:
                    invalidas += 1
    if invalidas:
        print(f"AVISO: {invalidas} linhas RESULT sem valor válido (dados em falta, não contam como zero)",
              file=sys.stderr)
    try:
        duplicados = agregar_repeticoes(medicoes)[1]
        resumo = resumir(medicoes)
    except ValueError as e:
        sys.exit(f"ERRO: {e}")
    for chave, n in duplicados.items():
        print(f"AVISO: {'/'.join(chave)}: {n} linhas com repetição duplicada; usada a média de cada repetição",
              file=sys.stderr)
    w = csv.writer(sys.stdout)
    w.writerow(["label", "test", "metric", "unit", "n", "mean", "stdev", "cv_pct", "min", "max"])
    opcional = lambda x, casas: "" if x is None else f"{x:.{casas}f}"
    for r in resumo:
        w.writerow([r["label"], r["test"], r["metric"], r["unit"], r["n"], f"{r['mean']:.3f}",
                    opcional(r["stdev"], 3), opcional(r["cv"], 2), f"{r['min']:.3f}", f"{r['max']:.3f}"])


if __name__ == "__main__":
    main()
