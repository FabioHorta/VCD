#!/usr/bin/env bash
# Azure Container Instances com os MESMOS recursos e testes das VMs do projeto 1:
# 2 vCPU, 4 GB, 600 s de CPU/memória, 60 s de disco, 5 repetições, pausa de 5 s.
# Pré-requisitos: `az login` e jq.
# Uso: cloud/azure_p1.sh          (~2h45; custo estimado no fim)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
source cloud/azure_comum.sh
exigir_azure

NAME=${NAME:-aci-p1-2cpu-4g}
OUT=$RESULTADOS/projeto1-azure/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
LOG=$OUT/azure-2cpu-4g.log
trap 'aci_apagar "$NAME"' EXIT   # mesmo com erro, não deixar o container a gastar crédito
criar_grupo

echo ">>> $NAME em $LOC ($IMAGE)"
t0=$(date +%s)
aci_criar "$NAME" 2 4 --environment-variables LABEL=p1-azure-2cpu-4g TESTS=p1 REPS=5 \
  P1_DURATION=600 P1_DISK_DURATION=60 P1_PAUSE=5 P1_ORDER=projeto1   # P1_ORDER: pedido pela imagem publicada 1.1
until aci_terminou "$NAME"; do
  az container logs -g "$RG" -n "$NAME" > "$LOG" 2>/dev/null || true   # cópia parcial, para o painel mostrar o progresso
  sleep 60
done
{ echo "$COSTS_HEADER"; custo "$NAME" $(( $(date +%s) - t0 )) 2 4; } | tee "$OUT/costs.csv"
az container logs -g "$RG" -n "$NAME" > "$LOG"
aci_descricao "$NAME" > "$OUT/$NAME.json"
resumir
