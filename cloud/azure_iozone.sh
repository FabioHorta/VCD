#!/usr/bin/env bash
# IOzone com as 9 operações (como scripts/iozone_ops.sh) no Azure Container Instances, 2 vCPU e 4 GB.
# A imagem não traz o IOzone: instala-se no arranque do próprio container. Apaga o container no fim.
# Pré-requisito: `az login`. Custo estimado de poucos cêntimos de dólar.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source scripts/comum.sh
source cloud/azure_comum.sh
eval "$(sed -n '/^parse_iozone()/,/^}/p' scripts/storage_suite.sh)"
exigir_azure
REPS=${REPS:-5} TAM=${TAM:-256m} ACI_TIMEOUT=${ACI_TIMEOUT:-2400}
CPU=2 MEM=4 NOME=${NAME:-aci-iozone-2cpu-4g}
OUT=$RESULTADOS/validacao/iozone_azure/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"

# o que corre dentro do container
DENTRO=$(cat <<EOF
export LC_ALL=C DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null && apt-get install -y -qq iozone3 >/dev/null || { echo "ERRO: instalar iozone3"; exit 1; }
echo "### kernel=\$(uname -r) cpu=\$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2) nproc=\$(nproc)"
mkdir -p /data
for r in \$(seq $REPS); do
  for modo in direct buffered; do
    extra=; [ \$modo = direct ] && extra=-I
    cmd="iozone -t 2 -s $TAM -r 1m -e -c \$extra -i 0 -i 1 -i 2 -i 3 -i 5 -i 8 -F /data/a /data/b"
    echo "=== r\$r \$modo \$cmd"
    \$cmd 2>&1
  done
done
echo "=== fim"
EOF
)

trap 'aci_apagar "$NOME"' EXIT
trap 'exit 130' INT TERM HUP
criar_grupo
echo ">>> $NOME em $LOC"
t0=$(date +%s)
aci_criar "$NOME" "$CPU" "$MEM" --environment-variables S="$(base64 -w0 <<<"$DENTRO")" \
  --command-line "/bin/bash -c 'echo \$S | base64 -d | bash'"
until aci_terminou "$NOME"; do sleep 30; done
az container logs -g "$RG" -n "$NOME" > "$OUT/iozone-saida.log"
{ echo "$COSTS_HEADER"; custo "$NOME" $(( $(date +%s) - t0 )) "$CPU" "$MEM"; } | tee "$OUT/costs.csv"
aci_descricao "$NOME" > "$OUT/$NOME.json"

# separa a saída por execução e converte para linhas RESULT; recusa erros e zeros
grep -q '^=== fim' "$OUT/iozone-saida.log" || { echo "ERRO: o teste não terminou (ver $OUT/iozone-saida.log)"; exit 1; }
! grep -qE 'Error in file|ERRO|Children see throughput.*=[[:space:]]+0\.00 ' "$OUT/iozone-saida.log" ||
  { echo "ERRO: o IOzone devolveu erro ou zero (ver $OUT/iozone-saida.log)"; exit 1; }
awk -v d="$OUT" '/^=== r/{f=d "/parte-" substr($2,2) "-" $3} /^=== fim/{f=""} f{print > f}' "$OUT/iozone-saida.log"
for f in "$OUT"/parte-*; do
  IFS=- read -r _ r modo <<<"$(basename "$f")"
  LABEL=aci parse_iozone "$r" "$modo" < "$f" >> "$OUT/aci.log"
done
rm -f "$OUT"/parte-*
echo "Feito: $(grep -c '^RESULT' "$OUT/aci.log") resultados em $OUT"
