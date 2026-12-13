#!/usr/bin/env bash
# Copy, Scale, Add e Triad (scripts/ramkernels.c) no Azure Container Instances, 2 vCPU e 4 GB, 2 threads.
# Compila dentro do container com as mesmas opções do teste local. Apaga o container no fim.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source scripts/comum.sh
source cloud/azure_comum.sh
exigir_azure
REPS=${REPS:-5} ACI_TIMEOUT=${ACI_TIMEOUT:-2400}
CPU=2 MEM=4 NOME=${NAME:-aci-ram-2cpu-4g}
OUT=$RESULTADOS/validacao/ram_azure/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
DENTRO=$(cat <<EOF
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null && apt-get install -y -qq gcc libc6-dev >/dev/null || { echo "ERRO: instalar gcc"; exit 1; }
echo "### kernel=\$(uname -r) cpu=\$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2) \$(gcc --version | head -1)"
echo $(base64 -w0 scripts/ramkernels.c) | base64 -d > /tmp/r.c
gcc -O2 -fno-tree-vectorize -fopenmp -static /tmp/r.c -o /tmp/r && OMP_NUM_THREADS=2 /tmp/r aci $REPS && echo "=== fim"
EOF
)
trap 'aci_apagar "$NOME"' EXIT
trap 'exit 130' INT TERM HUP
criar_grupo
t0=$(date +%s)
aci_criar "$NOME" "$CPU" "$MEM" --environment-variables S="$(base64 -w0 <<<"$DENTRO")" \
  --command-line "/bin/bash -c 'echo \$S | base64 -d | bash'"
until aci_terminou "$NOME"; do sleep 30; done
az container logs -g "$RG" -n "$NOME" > "$OUT/ram.log"
{ echo "$COSTS_HEADER"; custo "$NOME" $(( $(date +%s) - t0 )) "$CPU" "$MEM"; } | tee "$OUT/costs.csv"
aci_descricao "$NOME" > "$OUT/$NOME.json"
grep -q '^=== fim' "$OUT/ram.log" || { echo "ERRO: o teste não terminou (ver $OUT/ram.log)"; exit 1; }
echo "Feito: $(grep -c '^RESULT' "$OUT/ram.log") resultados em $OUT"
