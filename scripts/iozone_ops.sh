#!/usr/bin/env bash
# As 9 operações do IOzone da dissertação de referência (escrita, reescrita, leitura, releitura, leitura
# inversa, leitura com saltos, leitura e escrita aleatórias, carga mista), no nativo e no Docker, com acesso
# direto e com page cache. 2 processos x 256 MiB, registos de 1 MiB; 5 repetições com a ordem alternada.
# Escreve cerca de 40 GiB no total. Os ficheiros são criados e apagados pelo IOzone numa pasta própria.
# Com page cache todos os valores são "quentes" (o ficheiro acabou de ser escrito e cabe na RAM).
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source scripts/comum.sh
eval "$(sed -n '/^parse_iozone()/,/^}/p' scripts/storage_suite.sh)"

REPS=${REPS:-5}; TAM=${TAM:-256m}
IOZONE=$PWD/tools/iozone/usr/bin/iozone
command -v iozone >/dev/null && IOZONE=$(command -v iozone)
C=vcd-iozone-ops
OUT=$(realpath -m "${DESTINO:-results/validacao/iozone_ops}/$(date +%Y%m%d-%H%M%S)")
DISCO=$(basename "$(df -P results | awk 'NR==2{print $1}')")
escritos() { awk -v d="$DISCO" '$3 == d {printf "%d", $10 / 2048}' /proc/diskstats; }
erro() { echo "ERRO: $*" >&2; exit 1; }

[[ $(corrente) != 0 && $(perfil_energia) == performance ]] || erro "ligar à corrente e usar o perfil performance"
exigir_imagem "$BENCH_IMAGE"
[[ -z $(docker ps -q) ]] || erro "há containers a correr"
mkdir -p "$OUT"
TRAB=$(mktemp -d "$PWD/results/.iozone_ops.XXXXXX")
trap 'docker rm -f "$C" >/dev/null 2>&1; rm -rf -- "$TRAB"' EXIT
trap 'exit 130' INT TERM HUP
docker run -d --pull=never --name "$C" --network none -v "$IOZONE":/usr/local/bin/iozone:ro \
  --entrypoint sleep "$BENCH_IMAGE" infinity >/dev/null
docker exec "$C" mkdir -p /data
ambiente 2>&1 | anonimizar > "$OUT/environment.txt"
INICIO=$(escritos)

for r in $(seq "$REPS"); do
  ordem=(nativo docker); (( r % 2 )) || ordem=(docker nativo)
  for amb in "${ordem[@]}"; do
    for modo in direct buffered; do
      extra=(); [[ $modo == direct ]] && extra=(-I)
      pre=(); dir=$TRAB; [[ $amb == docker ]] && { pre=(docker exec "$C"); dir=/data; }
      cmd=(iozone -t 2 -s "$TAM" -r 1m -e -c "${extra[@]}" -i 0 -i 1 -i 2 -i 3 -i 5 -i 8 -F "$dir/a" "$dir/b")
      [[ $amb == nativo ]] && cmd[0]=$IOZONE
      (( $(escritos) - INICIO < 80 * 1024 )) || erro "mais de 80 GiB escritos: parado"
      sync; antes=$(escritos)
      echo "$(date -Is) r$r $amb $modo temp=$(cat /sys/class/thermal/thermal_zone*/temp | sort -n | tail -1) load=$(cut -d' ' -f1 /proc/loadavg) ${cmd[*]//$PWD/.}" >> "$OUT/comandos.log"
      out=$("${pre[@]}" "${cmd[@]}" 2>&1) || erro "iozone falhou: $(tail -3 <<<"$out")"
      ! grep -qE 'Error in file|Children see throughput.*=[[:space:]]+0\.00 ' <<<"$out" || erro "o IOzone devolveu erro ou zero"
      sync
      printf '=== r%s %s %s\n%s\n' "$r" "$amb" "$modo" "${out//$PWD/.}" >> "$OUT/iozone-saida.log"
      LABEL=$amb parse_iozone "$r" "$modo" <<<"$out" >> "$OUT/$amb.log"
      echo "RESULT,$amb,$r,storage,iozone_${modo}_disco_escrito_MiB,$(( $(escritos) - antes )),MiB" >> "$OUT/$amb.log"
      echo "r$r $amb $modo: $(grep -c 'Children see' <<<"$out") operações; total $(( ($(escritos) - INICIO) / 1024 )) GiB"
    done
  done
done
echo "Feito: $(( ($(escritos) - INICIO) / 1024 )) GiB escritos. Resultados em $OUT"
