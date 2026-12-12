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
#   IOZONE_TESTES ("0 1 2 3 5 6 7 8 9 10")  testes do IOzone (-i)
#   DISCO       partição a vigiar em /proc/diskstats (por omissão a do diretório; num container, indicar)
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
IOZONE_TESTES=${IOZONE_TESTES:-0 1 2 3 5 6 7 8 9 10}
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

# espaço: o ficheiro mais 2 GiB de margem (o do fio é apagado antes de o IOzone criar o dele)
LIVRE=$(( $(df -Pk "$ALVO" | awk 'NR==2{print $4}') * 1024 ))
PRECISO=$(( BYTES + 2 * 1024 * 1024 * 1024 ))
(( LIVRE > PRECISO )) || erro "pouco espaço em $ALVO: $((LIVRE / 1048576)) MiB livres, são precisos $((PRECISO / 1048576))"
[[ $FERRAMENTA == iozone ]] || command -v fio >/dev/null || erro "falta o fio (sudo apt install fio)"
[[ $FERRAMENTA == fio ]] || command -v iozone >/dev/null || erro "falta o iozone (sudo apt install iozone3)"
command -v jq >/dev/null || erro "falta o jq (sudo apt install jq)"
[[ $(df -PT "$ALVO" | awk 'NR==2{print $2}') != tmpfs ]] || erro "$ALVO é tmpfs (memória): não mede armazenamento"

TRABALHO=$(mktemp -d "$ALVO/vcd-storage.XXXXXXXX")
trap 'rm -rf -- "$TRABALHO"' EXIT      # apaga apenas o diretório criado acima
trap 'exit 130' INT TERM
F=$TRABALHO/dados
DISCO=${DISCO:-$(basename "$(df -P "$ALVO" | awk 'NR==2{print $1}')")}

# Setores de 512 bytes lidos e escritos pela partição desde o arranque ("lidos escritos"); vazio se não existir.
setores() { awk -v d="$DISCO" '$3 == d {print $6, $10}' /proc/diskstats 2>/dev/null; }
# MiB lidos/escritos fisicamente entre duas leituras de setores: fisico <antes> <depois> <1=lidos|2=escritos>.
fisico() { awk -v a="$1" -v b="$2" -v i="$3" 'BEGIN{if (split(a,x) && split(b,y)) printf "%.1f", (y[i]-x[i])/2048}'; }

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
  [[ -n $(setores) ]] && echo "### disco_vigiado=$DISCO" ||
    echo "### AVISO: '$DISCO' não está em /proc/diskstats: a atividade física do disco não é registada"
  return 0
}

# Um ensaio fio: ensaio <rep> <nome> <read|write> [args...]. Regista débito, IOPS e latências (média, p50,
# p95, p99 do tempo total por operação, `lat_ns`; percentis do tempo de conclusão, `clat_ns`).
ensaio() {
  local r=$1 nome=$2 sentido=$3 out err antes depois t0 seg; shift 3
  err=$TRABALHO/fio.err
  antes=$(setores); t0=$(date +%s.%N)
  if ! out=$(fio --name="$nome" --filename="$F" --size="$TAMANHO" --output-format=json "$@" 2>"$err"); then
    echo "### ERRO fio $nome: $(head -3 "$err" | tr '\n' ' ')"; return 0
  fi
  # o que ficou por escrever chega ao disco antes da leitura dos contadores
  sync -f "$F"; depois=$(setores); seg=$(awk -v a="$t0" -v b="$(date +%s.%N)" 'BEGIN{print b-a}')
  # débito físico no dispositivo durante o ensaio (inclui a rampa): perto de 0 numa leitura = veio da cache
  local i=1; [[ $sentido == write ]] && i=2
  emit "$r" "${nome}_disco_MiBps" "$(fisico "$antes" "$depois" $i | awk -v s="$seg" 'NF && s > 0 {printf "%.1f", $1/s}')" MiB/s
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
  local r modo extra out i antes depois testes=()
  for i in $IOZONE_TESTES; do testes+=(-i "$i"); done
  rm -f -- "$F"   # o ficheiro do fio já não é preciso; liberta o espaço
  for r in $(seq "$REPS"); do
    for modo in buffered direct; do
      extra=(); [[ $modo == direct ]] && extra=(-I)
      echo "### iozone $modo rep $r $(date +%T): -t 1 -s $TAMANHO -r $IOZONE_REG -e -c ${extra[*]:-} ${testes[*]}"
      sync -f "$TRABALHO"; antes=$(setores)
      if ! out=$(iozone -t 1 -s "$TAMANHO" -r "$IOZONE_REG" -e -c "${extra[@]}" "${testes[@]}" \
                   -F "$TRABALHO/iozone.tmp" 2>&1); then
        echo "### ERRO iozone: $(tail -2 <<<"$out" | tr '\n' ' ')"; continue
      fi
      sed 's/^/### /' <<<"$out"
      parse_iozone "$r" "$modo" <<<"$out"
      sync -f "$TRABALHO"; depois=$(setores)
      emit "$r" "iozone_${modo}_total_disco_lido_MiB" "$(fisico "$antes" "$depois" 1)" MiB
      emit "$r" "iozone_${modo}_total_disco_escrito_MiB" "$(fisico "$antes" "$depois" 2)" MiB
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
# na imagem dos benchmarks não há python3: o log fica e o resumo faz-se no host
command -v python3 >/dev/null && python3 "$RAIZ/scripts/summarize.py" "$SAIDA"/*.log > "$SAIDA/summary.csv"
echo "Resultados em $SAIDA"
