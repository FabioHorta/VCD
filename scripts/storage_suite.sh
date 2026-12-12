#!/usr/bin/env bash
# Perfil de VALIDAÇÃO de armazenamento, complementar ao fio do projeto 1 (128 MiB, que se mantém no
# bench.sh). Não substitui resultados anteriores: grava em results/storage/<data>/.
#
# Uso: scripts/storage_suite.sh [diretório]          diretório a medir (por omissão results/)
# Correr o mesmo script dentro de cada ambiente (nativo, container, VM, ACI) para os comparar.
# Variáveis:
#   TAMANHO     tamanho do ficheiro (default 8G; idealmente >= 2x a RAM do ambiente ou do anfitrião da VM)
#   REPS (5)    repetições      DURATION (60) segundos por ensaio      RAMPA (5) segundos descartados
#   PROFUNDIDADES ("1 16 32")   filas do libaio
#   FERRAMENTA  fio (default) | iozone | ambas
#   IOZONE_REG (1m)             tamanho de registo do IOzone
#   LABEL       nome do ambiente nos resultados (default nativo)
#   RESULTADOS  pasta onde gravar (default results/)
# Só escreve em ficheiros temporários criados por ele dentro do diretório, e apaga só esses.
set -euo pipefail
export LC_ALL=C

TAMANHO=${TAMANHO:-8G}
REPS=${REPS:-5}
DURATION=${DURATION:-60}
RAMPA=${RAMPA:-5}
PROFUNDIDADES=${PROFUNDIDADES:-1 16 32}
FERRAMENTA=${FERRAMENTA:-fio}
IOZONE_REG=${IOZONE_REG:-1m}
LABEL=${LABEL:-nativo}
RAIZ=$(cd "$(dirname "$0")/.." && pwd)
ALVO=${1:-$RAIZ/results}

erro() { echo "ERRO: $*" >&2; exit 2; }
[[ -d $ALVO ]] || erro "'$ALVO' não é um diretório (este script nunca mede dispositivos de bloco)"
[[ $(readlink -f "$ALVO") != /dev && $(readlink -f "$ALVO") != /dev/* ]] || erro "não se mede dentro de /dev"
[[ $TAMANHO =~ ^([1-9][0-9]*)([MG])$ ]] || erro "TAMANHO inválido: $TAMANHO (ex.: 512M, 8G)"
MULT=$((1024 * 1024)); [[ ${BASH_REMATCH[2]} == M ]] || MULT=$((1024 * 1024 * 1024))
BYTES=$(( BASH_REMATCH[1] * MULT ))
for v in REPS DURATION; do [[ ${!v} =~ ^[1-9][0-9]*$ ]] || erro "$v tem de ser um inteiro positivo"; done
[[ $FERRAMENTA == fio || $FERRAMENTA == iozone || $FERRAMENTA == ambas ]] || erro "FERRAMENTA: fio, iozone ou ambas"

# espaço: o ficheiro mais 2 GiB de margem (o IOzone usa um segundo ficheiro do mesmo tamanho)
LIVRE=$(( $(df -Pk "$ALVO" | awk 'NR==2{print $4}') * 1024 ))
COPIAS=1; [[ $FERRAMENTA == fio ]] || COPIAS=2
PRECISO=$(( BYTES * COPIAS + 2 * 1024 * 1024 * 1024 ))
(( LIVRE > PRECISO )) || erro "pouco espaço em $ALVO: $((LIVRE / 1048576)) MiB livres, são precisos $((PRECISO / 1048576))"
[[ $FERRAMENTA == iozone ]] || command -v fio >/dev/null || erro "falta o fio (sudo apt install fio)"
[[ $FERRAMENTA == fio ]] || command -v iozone >/dev/null || erro "falta o iozone (sudo apt install iozone3)"
command -v jq >/dev/null || erro "falta o jq (sudo apt install jq)"
[[ $(df -PT "$ALVO" | awk 'NR==2{print $2}') != tmpfs ]] || erro "$ALVO é tmpfs (memória): não mede armazenamento"

TRABALHO=$(mktemp -d "$ALVO/vcd-storage.XXXXXXXX")
trap 'rm -rf -- "$TRABALHO"' EXIT      # apaga apenas o diretório criado acima
trap 'exit 130' INT TERM
F=$TRABALHO/dados

emit() { echo "RESULT,$LABEL,$1,storage,$2,$3,$4"; }

info() {
  echo "### storage LABEL=$LABEL date=$(date -Is) kernel=$(uname -r) ferramenta=$FERRAMENTA"
  echo "### tamanho=$TAMANHO reps=$REPS duration=$DURATION rampa=$RAMPA profundidades=$PROFUNDIDADES"
  echo "### fs=$(df -PT "$ALVO" | awk 'NR==2{print "tipo="$2" origem="$1}')"
  echo "### montagem=$(findmnt -no OPTIONS --target "$ALVO" 2>/dev/null || echo desconhecida)"
  local dev; dev=$(df -P "$ALVO" | awk 'NR==2{print $1}')
  command -v lsblk >/dev/null && [[ -b $dev ]] && echo "### dispositivo=$(lsblk -sno NAME,TYPE,TRAN,MODEL "$dev" | tr '\n' ';')"
  echo "### mem_total_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)"
  command -v fio >/dev/null && echo "### $(fio --version)"
  return 0
}

# Um ensaio fio: ensaio <rep> <nome> <read|write> [args...]. Regista débito, IOPS e latências (média, p50,
# p95, p99 do tempo total por operação, `lat_ns`; percentis do tempo de conclusão, `clat_ns`).
ensaio() {
  local r=$1 nome=$2 sentido=$3 out err; shift 3
  err=$TRABALHO/fio.err
  if ! out=$(fio --name="$nome" --filename="$F" --size="$TAMANHO" --output-format=json "$@" 2>"$err"); then
    echo "### ERRO fio $nome: $(head -3 "$err" | tr '\n' ' ')"; return 0
  fi
  out=$(sed -n '/^{/,$p' <<<"$out")
  local v
  v() { jq -r ".jobs[0].$sentido$1 // \"null\"" <<<"$out"; }
  emit "$r" "${nome}_MiBps"      "$(v '.bw_bytes' | awk '$1 != "null"{printf "%.3f", $1/1048576}')" MiB/s
  emit "$r" "${nome}_iops"       "$(v '.iops')" IOPS
  emit "$r" "${nome}_lat_ms"     "$(v '.lat_ns.mean' | awk '$1 != "null"{printf "%.4f", $1/1e6}')" ms
  local p
  for p in 50 95 99; do
    emit "$r" "${nome}_p${p}_ms" "$(v ".clat_ns.percentile[\"$p.000000\"]" | awk '$1 != "null"{printf "%.4f", $1/1e6}')" ms
  done
  # com --fdatasync, o fio mede a sincronização à parte (não está incluída em lat_ns)
  if [[ $nome == sync_* ]]; then
    emit "$r" "${nome}_fdatasync_ms" "$(jq -r '.jobs[0].sync.lat_ns.mean // "null"' <<<"$out" | awk '$1 != "null"{printf "%.4f", $1/1e6}')" ms
    for p in 50 95 99; do
      emit "$r" "${nome}_fdatasync_p${p}_ms" "$(jq -r ".jobs[0].sync.lat_ns.percentile[\"$p.000000\"] // \"null\"" <<<"$out" | awk '$1 != "null"{printf "%.4f", $1/1e6}')" ms
    done
  fi
}

correr_fio() {
  # ficheiro escrito por inteiro antes de medir, com dados não nulos (nada de blocos esparsos)
  fio --name=preparacao --filename="$F" --size="$TAMANHO" --rw=write --bs=1M --ioengine=libaio --iodepth=16 \
      --direct=1 --refill_buffers --end_fsync=1 >/dev/null || erro "preparação do ficheiro falhou"
  local r modo direct qd rw s tempo=(--time_based --runtime="$DURATION" --ramp_time="$RAMPA")
  for r in $(seq "$REPS"); do
    echo "### rep $r $(date +%T)"
    # 1) acesso direto (O_DIRECT) e 2) acesso com a page cache (buffered), em ensaios separados
    for modo in direct buffered; do
      direct=1; [[ $modo == buffered ]] && direct=0
      for qd in $PROFUNDIDADES; do
        # em modo buffered o libaio não faz filas: só profundidade 1, com o motor síncrono
        local motor=libaio; [[ $modo == buffered ]] && { [[ $qd == 1 ]] || continue; motor=psync; }
        for rw in read write randread randwrite; do
          local bs=1M; [[ $rw == rand* ]] && bs=4k
          s="read"; [[ $rw == *write ]] && s="write"
          ensaio "$r" "${modo}_${rw}_qd$qd" "$s" --rw="$rw" --bs="$bs" --iodepth="$qd" --ioengine="$motor" \
            --direct="$direct" --invalidate=1 "${tempo[@]}"
        done
      done
    done
    # 3) persistência: cada escrita só conta depois de chegar ao armazenamento (fdatasync)
    ensaio "$r" sync_write_1M write --rw=write --bs=1M --ioengine=psync --direct=0 --fdatasync=1 "${tempo[@]}"
    ensaio "$r" sync_randwrite_4k write --rw=randwrite --bs=4k --ioengine=psync --direct=0 --fdatasync=1 "${tempo[@]}"
  done
}

# IOzone em modo throughput (-t 1), que identifica cada resultado pelo nome: acesso buffered e direto (-I),
# com o flush incluído no tempo (-e) e o close (-c).
correr_iozone() {
  local r modo extra out
  for r in $(seq "$REPS"); do
    for modo in buffered direct; do
      extra=(); [[ $modo == direct ]] && extra=(-I)
      echo "### iozone $modo rep $r $(date +%T): -t 1 -s $TAMANHO -r $IOZONE_REG -e -c ${extra[*]:-}"
      if ! out=$(iozone -t 1 -s "$TAMANHO" -r "$IOZONE_REG" -e -c "${extra[@]}" -i 0 -i 1 -i 2 -i 3 -i 5 -i 6 -i 7 \
                   -i 8 -i 9 -i 10 -F "$TRABALHO/iozone.tmp" 2>&1); then
        echo "### ERRO iozone: $(tail -2 <<<"$out" | tr '\n' ' ')"; continue
      fi
      sed 's/^/### /' <<<"$out"
      parse_iozone "$r" "$modo" <<<"$out"
    done
  done
}

# Linhas "Children see throughput for  1 <operação> = <valor> kB/sec" -> linhas RESULT: parse_iozone <rep> <modo>.
parse_iozone() {
  awk -v L="$LABEL" -v R="$1" -v M="$2" '
    /Children see throughput for/ && /kB\/sec/ {
      op = $0; sub(/.*throughput for +[0-9]+ +/, "", op); sub(/ *=.*/, "", op); sub(/[ \t]+$/, "", op); gsub(/[^A-Za-z0-9]+/, "_", op)
      # fread/fwrite usam a stdio: o -I (O_DIRECT) não se aplica, por isso são sempre com cache.
      modo = (M == "direct" && op ~ /^f(writers|readers)/) ? "buffered_stdio" : M
      v = $0; sub(/.*= */, "", v); sub(/ *kB\/sec.*/, "", v)
      printf "RESULT,%s,%s,storage,iozone_%s_%s_kBps,%s,kB/s\n", L, R, modo, tolower(op), v
    }'
}

[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0    # permite aos testes importar as funções
SAIDA=${RESULTADOS:-$RAIZ/results}/storage/$(date +%Y%m%d-%H%M%S)-$LABEL; mkdir -p "$SAIDA"
{
  info
  [[ $FERRAMENTA == iozone ]] || correr_fio
  [[ $FERRAMENTA == fio ]] || correr_iozone
  echo "### done $(date -Is)"
} | tee "$SAIDA/$LABEL.log"
python3 "$RAIZ/scripts/summarize.py" "$SAIDA"/*.log > "$SAIDA/summary.csv"
echo "Resultados em $SAIDA"
