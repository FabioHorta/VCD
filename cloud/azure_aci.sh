#!/usr/bin/env bash
# Azure Container Instances: corre a imagem do Docker Hub com 1, 2 e 4 vCPU, recolhe os logs e estima o custo.
# Pré-requisitos: `az login` e jq. Gasta crédito (a nossa campanha toda custou ≈0,50 USD).
# Uso: cloud/azure_aci.sh
#      DOCKERHUB_USER=<user> cloud/azure_aci.sh     com a própria imagem (publicada pelo build_push.sh)
# Variáveis: REPS (3), DURATION (20), CONFIGS ("nome:vCPU:GB[:testes[:label]] ...") + as de azure_comum.sh
# Os testes do projeto 1 têm script próprio: azure_p1.sh. O custo do servidor iperf3 também entra em costs.csv.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
source cloud/azure_comum.sh
exigir_azure

REPS=${REPS:-3}
DURATION=${DURATION:-20}
CONFIGS=${CONFIGS:-"aci-1cpu:1:1.5 aci-2cpu:2:4 aci-4cpu:4:8"}
OUT=$RESULTADOS/azure/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"

CRIADOS=()
trap 'aci_apagar "${CRIADOS[@]}"' EXIT   # mesmo com erro, não deixar containers a gastar crédito
criar_grupo

# Servidor iperf3 com IP público (o cliente corre noutro container group)
SRV=vcd-iperf-$RANDOM; t_srv=$(date +%s)
CRIADOS+=("$SRV")
aci_criar "$SRV" 1 1.5 --ports 5201 --ip-address Public --environment-variables SERVER_MODE=1
SRV_IP=$(az container show -g "$RG" -n "$SRV" --query ipAddress.ip -o tsv)

echo "$COSTS_HEADER" > "$OUT/costs.csv"
for cfg in $CONFIGS; do
  IFS=: read -r name cpu mem tests label <<<"$cfg"
  echo ">>> $name ($cpu vCPU, $mem GB)"
  t0=$(date +%s)
  CRIADOS+=("$name")
  aci_criar "$name" "$cpu" "$mem" --environment-variables LABEL="${label:-$name}" \
    TESTS="${tests:-cpu,mem,ram,fileio,net,inet,stress}" REPS="$REPS" DURATION="$DURATION" \
    THREADS="$cpu" IPERF_SERVER="$SRV_IP"
  until aci_terminou "$name"; do sleep 30; done
  custo "$name" $(( $(date +%s) - t0 )) "$cpu" "$mem" | tee -a "$OUT/costs.csv"
  az container logs -g "$RG" -n "$name" > "$OUT/$name.log"
  aci_descricao "$name" > "$OUT/$name.json"
  aci_apagar "$name"
done
custo iperf-servidor $(( $(date +%s) - t_srv )) 1 1.5 | tee -a "$OUT/costs.csv"
resumir
echo "Para apagar tudo no Azure: az group delete -n $RG -y"
