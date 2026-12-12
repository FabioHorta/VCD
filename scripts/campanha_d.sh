#!/usr/bin/env bash
# Opção D: campanha de validação com escritas limitadas por volume e orçamento vigiado.
#
# Uso: scripts/campanha_d.sh [energia] [cpu] [ram] [disco]      (sem argumentos: tudo, por esta ordem)
#   PLANO=1     só mostra as operações, volumes e durações estimadas; não executa nem escreve nada
#   TESTE=1     ensaio funcional do armazenamento com ficheiros de dezenas de MiB (results/ensaios/)
#   MAX_GIB     orçamento total de escrita no disco (500); MARGEM_GIB reservada dentro dele (25)
#   REPS (5)    repetições; DUR (20 s) e RAMPA (5 s), só nas leituras temporizadas
#   IOZONE64=1  junta as leituras IOzone a 64 GiB (VOLTAS_IOZONE64=3): escreve mais 64 GiB, porque o IOzone
#               só lê ficheiros escritos por ele
# Grava em results/validacao/campanha_d/. Pode ser relançada: salta o que já está feito, reutiliza os
# ficheiros grandes e conserva o contador de escritas. Não corre o Geekbench (etapa separada:
# scripts/validacao_final.sh geekbench, que publica os resultados online).
set -euo pipefail
export LC_ALL=C
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source scripts/comum.sh
eval "$(sed -n '/^parse_iozone()/,/^}/p' scripts/storage_suite.sh)"

PLANO=${PLANO:-0}; TESTE=${TESTE:-0}
REPS=${REPS:-5}; VOLTAS_IOZONE64=${VOLTAS_IOZONE64:-3}; IOZONE64=${IOZONE64:-0}
DUR=${DUR:-20}; RAMPA=${RAMPA:-5}
F16=16384; F64=65536; FCMP=2048                       # tamanhos dos ficheiros, em MiB
DESTINO=${DESTINO:-results/validacao/campanha_d}
if [[ $TESTE == 1 ]]; then
  F16=256; F64=384; FCMP=64; REPS=1; VOLTAS_IOZONE64=1; IOZONE64=1; DUR=2; RAMPA=0
  DESTINO=${DESTINO_TESTE:-results/ensaios/campanha_d}
fi
MAX_MIB=${MAX_MIB:-$(( ${MAX_GIB:-500} * 1024 ))}
MARGEM_MIB=${MARGEM_MIB:-$(( ${MARGEM_GIB:-25} * 1024 ))}
FICHEIROS=$PWD/results/.campanha_d_ficheiros          # só os ficheiros criados por este script
CONTENTOR=vcd-campanha-d
ETAPAS=("$@"); [[ ${#ETAPAS[@]} -gt 0 ]] || ETAPAS=(energia cpu ram disco)
[[ $TESTE == 1 && $# -eq 0 ]] && ETAPAS=(disco)

erro() { echo "ERRO: $*" >&2; exit 1; }

# ------------------------------------------------------------------ orçamento de escrita
DISCO=${DISCO:-$(basename "$(df -P "$PWD/results" | awk 'NR==2{print $1}')")}
setores() { awk -v d="$DISCO" '$3 == d {print $6, $10}' /proc/diskstats; }
delta_mib() { awk -v a="$1" -v b="$2" -v i="$3" 'BEGIN{split(a,x); split(b,y); printf "%d", (y[i]-x[i])/2048}'; }
ESTADO=$DESTINO/estado
BASE_MIB=0; INICIO=""
gasto_mib() { echo $(( BASE_MIB + $(delta_mib "$INICIO" "$(setores)" 2) )); }
guardar_gasto() { gasto_mib > "$ESTADO/escrito_MiB.tmp" && mv "$ESTADO/escrito_MiB.tmp" "$ESTADO/escrito_MiB"; }
# Há orçamento para mais <planeado_MiB>? Conta 10 % de excesso sobre o planeado e reserva a margem.
cabe() { (( $(gasto_mib) + $1 + $1 / 10 <= MAX_MIB - MARGEM_MIB )); }

PID_OP=""; OP_CONTENTOR=0
matar_op() {
  [[ -n $PID_OP ]] || return 0
  kill -TERM -- "-$PID_OP" 2>/dev/null || true; sleep 1; kill -KILL -- "-$PID_OP" 2>/dev/null || true
  # matar o cliente `docker exec` não pára o processo dentro do container: pára-se o container
  [[ $OP_CONTENTOR == 1 ]] && docker kill "$CONTENTOR" >/dev/null 2>&1 || true
  PID_OP=""
}

# Corre um comando vigiando o disco a cada segundo. vigiar <planeado_MiB> <saída> <comando...>
# Pára o comando se o orçamento (menos a margem) se esgotar ou, com planeado >= 0, se escrever mais do que
# 1,25 x o planeado + 2 GiB (folga para a atividade do sistema).
vigiar() {
  local plan=$1 saida=$2 antes feito; shift 2
  antes=$(setores)
  setsid "$@" >"$saida" 2>"$saida.err" & PID_OP=$!
  while kill -0 "$PID_OP" 2>/dev/null; do
    sleep 1
    guardar_gasto
    feito=$(delta_mib "$antes" "$(setores)" 2)
    if (( $(gasto_mib) >= MAX_MIB - MARGEM_MIB )); then
      matar_op; erro "orçamento de escrita atingido ($(gasto_mib) MiB de $MAX_MIB, margem $MARGEM_MIB): operação interrompida"
    fi
    if (( plan >= 0 && feito > plan + plan / 4 + 2048 )); then
      matar_op; erro "a operação escreveu $feito MiB quando estavam previstos $plan: interrompida"
    fi
  done
  local rc=0; wait "$PID_OP" || rc=$?; PID_OP=""
  return $rc
}

# ------------------------------------------------------------------ operações de disco
T_W=0; T_R=0; T_S=0    # totais do plano: escrita e leitura (MiB), duração (s)

# op <id> <escrita_MiB> <leitura_MiB> <segundos> -> devolve 1 se já estiver feita ou em modo de plano
preparar_op() {
  local id=$1 w=$2 r=$3 s=$4
  T_W=$(( T_W + w )); T_R=$(( T_R + r )); T_S=$(( T_S + s ))
  [[ $PLANO == 1 ]] && { echo "$id,$w,$r,$s" >> "$PLANO_CSV"; return 1; }
  grep -qxF "$id" "$ESTADO/feito" 2>/dev/null && return 1
  cabe "$w" || erro "antes de $id: já escritos $(gasto_mib) MiB; mais $w MiB (+10 %) passaria o limite $MAX_MIB - $MARGEM_MIB"
  return 0
}
em() { [[ $1 == docker ]] && echo "docker exec $CONTENTOR" || true; }           # prefixo do comando
caminho() { [[ $1 == docker ]] && echo "/data/f$2" || echo "$FICHEIROS/f$2"; }
tamanho_de() { $(em "$1") stat -c %s "$(caminho "$1" "$2")" 2>/dev/null || echo 0; }

# emitir <label> <rep> <nome> <valor> <unidade>
emitir() { echo "RESULT,$1,$2,storage,$3,$4,$5" >> "$DESTINO/disco/$1.log"; }
fisico_emit() { # <label> <rep> <nome> <antes> <depois> <segundos>
  emitir "$1" "$2" "$3_disco_escrito_MiB" "$(delta_mib "$4" "$5" 2)" MiB
  emitir "$1" "$2" "$3_disco_lido_MiB" "$(delta_mib "$4" "$5" 1)" MiB
  emitir "$1" "$2" "$3_seg" "$6" s
}

# fio_op <amb> <label> <tam_MiB> <rep> <nome> <read|write> <escrita_MiB> <leitura_MiB> <seg> [args do fio...]
fio_op() {
  local amb=$1 label=$2 tam=$3 r=$4 nome=$5 sentido=$6 w=$7 rd=$8 s=$9; shift 9
  local id="$label r$r $nome"
  preparar_op "$id" "$w" "$rd" "$s" || return 0
  local f; f=$(caminho "$amb" "$tam")
  [[ $nome == preparacao || $(tamanho_de "$amb" "$tam") == $(( tam * 1048576 )) ]] || erro "$id: ficheiro $f em falta ou com tamanho errado"
  local ro=(); [[ $sentido == read ]] && ro=(--readonly)
  local antes depois t0 seg
  sync; antes=$(setores); t0=$(date +%s.%N)
  OP_CONTENTOR=0; [[ $amb == docker ]] && OP_CONTENTOR=1
  # shellcheck disable=SC2046
  vigiar "$w" "$DESTINO/json/${id// /_}.json" $(em "$amb") fio --name="$nome" --filename="$f" \
      --size="${tam}M" --output-format=json "${ro[@]}" "$@" ||
    erro "$id falhou: $(head -3 "$DESTINO/json/${id// /_}.json.err")"
  sync; depois=$(setores); seg=$(awk -v a="$t0" -v b="$(date +%s.%N)" 'BEGIN{printf "%.2f", b-a}')
  local j; j=$(sed -n '/^{/,$p' "$DESTINO/json/${id// /_}.json")
  rm -f "$DESTINO/json/${id// /_}.json.err"
  emitir "$label" "$r" "${nome}_MiBps" "$(jq -r ".jobs[0].$sentido.bw_bytes/1048576" <<<"$j")" MiB/s
  emitir "$label" "$r" "${nome}_iops" "$(jq -r ".jobs[0].$sentido.iops" <<<"$j")" IOPS
  emitir "$label" "$r" "${nome}_lat_ms" "$(jq -r ".jobs[0].$sentido.lat_ns.mean/1e6" <<<"$j")" ms
  emitir "$label" "$r" "${nome}_p99_ms" "$(jq -r "(.jobs[0].$sentido.clat_ns.percentile[\"99.000000\"] // 0)/1e6" <<<"$j")" ms
  if [[ $nome == sync_* ]]; then
    emitir "$label" "$r" "${nome}_fdatasync_p99_ms" "$(jq -r '(.jobs[0].sync.lat_ns.percentile["99.000000"] // 0)/1e6' <<<"$j")" ms
  fi
  fisico_emit "$label" "$r" "$nome" "$antes" "$depois" "$seg"
  guardar_gasto; echo "$id" >> "$ESTADO/feito"
  echo "$(date +%T) $id: escritos $(delta_mib "$antes" "$depois" 2) MiB; total $(gasto_mib) MiB"
}

# iozone_op <label> <tam_MiB> <rep> <direct|buffered> <nome> <escrita_MiB> <leitura_MiB> <seg> <testes...>
iozone_op() {
  local label=$1 tam=$2 r=$3 modo=$4 nome=$5 w=$6 rd=$7 s=$8; shift 8
  local id="$label r$r $nome" testes=() i f
  for i in "$@"; do testes+=(-i "$i"); done
  preparar_op "$id" "$w" "$rd" "$s" || return 0
  local extra=(); [[ $modo == direct ]] && extra=(-I)
  # sem o teste 0, o IOzone lê o ficheiro já preparado (só leitura); com o teste 0, usa um ficheiro próprio
  if [[ $1 == 0 ]]; then f=$FICHEIROS/iozone.tmp
  else
    f=$FICHEIROS/iozone-$tam
    [[ $(stat -c %s "$f" 2>/dev/null) == $(( tam * 1048576 )) ]] || erro "$id: ficheiro $f em falta"
  fi
  local out=$DESTINO/json/${id// /_}.txt antes depois t0 seg
  sync
  # só leitura: retira o ficheiro da page cache, para a 1.ª passagem ser fria e a releitura quente
  [[ $1 == 0 ]] || dd if="$f" iflag=nocache count=0 status=none
  antes=$(setores); t0=$(date +%s.%N)
  OP_CONTENTOR=0
  # -w: não apaga o ficheiro no fim
  vigiar "$w" "$out" iozone -t 1 -s "${tam}m" -r 1m -e -c -w "${extra[@]}" "${testes[@]}" -F "$f" ||
    erro "$id falhou: $(tail -3 "$out")"
  ! grep -qE 'Error in file|Children see throughput.*=[[:space:]]+0\.00 ' "$out" ||
    erro "$id: o IOzone não conseguiu ler ou escrever (ver $out)"
  sync; depois=$(setores); seg=$(awk -v a="$t0" -v b="$(date +%s.%N)" 'BEGIN{printf "%.2f", b-a}')
  rm -f "$out.err" "$FICHEIROS/iozone.tmp"
  LABEL=$label parse_iozone "$r" "$modo" < "$out" >> "$DESTINO/disco/$label.log"
  fisico_emit "$label" "$r" "$nome" "$antes" "$depois" "$seg"
  guardar_gasto; echo "$id" >> "$ESTADO/feito"
  echo "$(date +%T) $id: escritos $(delta_mib "$antes" "$depois" 2) MiB; total $(gasto_mib) MiB"
}

# Ficheiro grande escrito uma única vez (é também a medição de escrita sustentada, com registo por segundo).
criar_ficheiro() { # <amb> <label> <tam_MiB>
  local amb=$1 label=$2 tam=$3 extra=()
  [[ $PLANO == 1 ]] || {
    [[ $(tamanho_de "$amb" "$tam") != $(( tam * 1048576 )) ]] || return 0
    local livre; livre=$(df -Pk "$FICHEIROS" | awk 'NR==2{printf "%d", $4/1024}')
    (( livre > tam + 10240 )) || erro "pouco espaço: $livre MiB livres para um ficheiro de $tam MiB (+10 GiB de reserva)"
    # o ficheiro não existe (ou está incompleto): a marca de "feito" deixa de valer
    [[ ! -f $ESTADO/feito ]] || sed -i "\\|^$label r0 preparacao\$|d" "$ESTADO/feito"
  }
  [[ $amb == nativo ]] && extra=(--write_bw_log="$DESTINO/disco/$label-preparacao" --log_avg_msec=1000)
  fio_op "$amb" "$label" "$tam" 0 preparacao write "$tam" 0 $(( tam / 700 + 3 )) \
    --rw=write --bs=1M --ioengine=libaio --iodepth=16 --direct=1 --refill_buffers --end_fsync=1 "${extra[@]}"
}

# O IOzone verifica o conteúdo do que lê: precisa de um ficheiro escrito por ele (uma só passagem, -+n).
criar_iozone() { # <label> <tam_MiB>
  local label=$1 tam=$2 f=$FICHEIROS/iozone-$2 id="$1 r0 preparacao_iozone" antes
  if [[ $PLANO != 1 ]]; then
    [[ $(stat -c %s "$f" 2>/dev/null) != $(( tam * 1048576 )) ]] || return 0
    local livre; livre=$(df -Pk "$FICHEIROS" | awk 'NR==2{printf "%d", $4/1024}')
    (( livre > tam + 10240 )) || erro "pouco espaço: $livre MiB livres para um ficheiro de $tam MiB (+10 GiB de reserva)"
    [[ ! -f $ESTADO/feito ]] || sed -i "\\|^$id\$|d" "$ESTADO/feito"
  fi
  preparar_op "$id" "$tam" 0 $(( tam / 700 + 3 )) || return 0
  sync; antes=$(setores); OP_CONTENTOR=0
  vigiar "$tam" "$DESTINO/json/${id// /_}.txt" iozone -t 1 -s "${tam}m" -r 1m -e -c -w -+n -I -i 0 -F "$f" ||
    erro "$id falhou: $(tail -3 "$DESTINO/json/${id// /_}.txt")"
  sync; rm -f "$DESTINO/json/${id// /_}.txt.err"
  guardar_gasto; echo "$id" >> "$ESTADO/feito"
  echo "$(date +%T) $id: escritos $(delta_mib "$antes" "$(setores)" 2) MiB; total $(gasto_mib) MiB"
}

# Volta completa de fio sobre um ficheiro: leituras temporizadas, leitura fria/quente e, se pedido, escritas.
# volta_fio <amb> <label> <tam_MiB> <rep> <com_escritas 0|1>
volta_fio() {
  local amb=$1 label=$2 tam=$3 r=$4 escritas=$5 modo direct motor qd rw bs seg=$(( DUR + RAMPA ))
  for qd in 1 32; do
    for rw in read randread; do
      bs=1M; local mibs=900; [[ $rw == randread ]] && { bs=4k; mibs=$(( qd == 1 ? 28 : 228 )); }
      fio_op "$amb" "$label" "$tam" "$r" "direct_${rw}_qd$qd" read 0 $(( mibs * seg )) "$seg" \
        --rw="$rw" --bs="$bs" --iodepth="$qd" --ioengine=libaio --direct=1 --time_based --runtime="$DUR" --ramp_time="$RAMPA"
    done
  done
  # cache: uma passagem completa com a cache do ficheiro invalidada e outra imediatamente a seguir
  fio_op "$amb" "$label" "$tam" "$r" buffered_read_frio read 0 "$tam" $(( tam / 900 + 2 )) \
    --rw=read --bs=1M --ioengine=psync --direct=0 --invalidate=1
  fio_op "$amb" "$label" "$tam" "$r" buffered_read_segunda read 0 $(( tam > 24576 ? tam : 0 )) \
    $(( tam > 24576 ? tam / 900 + 2 : tam / 5000 + 2 )) --rw=read --bs=1M --ioengine=psync --direct=0 --invalidate=0
  fio_op "$amb" "$label" "$tam" "$r" buffered_randread read 0 $(( 28 * seg )) "$seg" \
    --rw=randread --bs=4k --ioengine=psync --direct=0 --invalidate=1 --time_based --runtime="$DUR" --ramp_time="$RAMPA"
  (( escritas )) || return 0
  # escritas: volume fixo (--io_size), sem time_based nem rampa
  local seq=$(( tam / 8 )) r1=$(( tam / 64 )) r32=$(( tam / 16 )) s1=$(( tam / 16 )) s4=$(( tam / 256 ))
  for modo in direct buffered; do
    direct=1; motor=libaio; local extra=()
    [[ $modo == buffered ]] && { direct=0; motor=psync; extra=(--end_fsync=1); }
    for qd in 1 32; do
      [[ $modo == buffered && $qd == 32 ]] && continue
      fio_op "$amb" "$label" "$tam" "$r" "${modo}_write_qd$qd" write "$seq" 0 $(( seq / 700 + 2 )) \
        --rw=write --bs=1M --iodepth="$qd" --ioengine="$motor" --direct="$direct" --io_size="${seq}M" "${extra[@]}"
      local w=$r1 v=49; [[ $qd == 32 ]] && { w=$r32; v=250; }; [[ $modo == buffered ]] && v=600
      fio_op "$amb" "$label" "$tam" "$r" "${modo}_randwrite_qd$qd" write "$w" 0 $(( w / v + 2 )) \
        --rw=randwrite --bs=4k --iodepth="$qd" --ioengine="$motor" --direct="$direct" --io_size="${w}M" "${extra[@]}"
    done
  done
  fio_op "$amb" "$label" "$tam" "$r" sync_write_1M write "$s1" 0 $(( s1 / 600 + 2 )) \
    --rw=write --bs=1M --ioengine=psync --direct=0 --fdatasync=1 --io_size="${s1}M"
  fio_op "$amb" "$label" "$tam" "$r" sync_randwrite_4k write "$s4" 0 $(( s4 / 10 + 2 )) \
    --rw=randwrite --bs=4k --ioengine=psync --direct=0 --fdatasync=1 --io_size="${s4}M"
}

# fio contra IOzone, mesmo tamanho, registo de 1 MiB, fila 1, motor síncrono, com o flush incluído.
volta_comparacao() {
  local r=$1 modo direct t=$FCMP
  for modo in buffered direct; do
    direct=0; [[ $modo == direct ]] && direct=1
    # o IOzone lê logo após escrever (cache quente): o fio faz o mesmo (--invalidate=0)
    local m=(--bs=1M --ioengine=psync --direct="$direct" --invalidate=0)
    fio_op nativo "nativo-cmp" "$t" "$r" "cmp_${modo}_write" write "$t" 0 $(( t / 700 + 2 )) --rw=write "${m[@]}" --end_fsync=1
    fio_op nativo "nativo-cmp" "$t" "$r" "cmp_${modo}_read" read 0 "$t" $(( t / 900 + 2 )) --rw=read "${m[@]}"
    fio_op nativo "nativo-cmp" "$t" "$r" "cmp_${modo}_randread" read 0 "$t" $(( t / 900 + 2 )) --rw=randread "${m[@]}"
    fio_op nativo "nativo-cmp" "$t" "$r" "cmp_${modo}_randwrite" write "$t" 0 $(( t / 700 + 2 )) --rw=randwrite "${m[@]}" --end_fsync=1
    # IOzone: escrita e reescrita, leitura e releitura, aleatórias (escreve 3 x o tamanho)
    iozone_op "nativo-cmp" "$t" "$r" "$modo" "iozone_${modo}_012" $(( 3 * t )) $(( 3 * t )) $(( 6 * t / 800 + 3 )) 0 1 2
  done
}

# ------------------------------------------------------------------ etapas
arrefecer() {
  [[ $PLANO == 1 || $TESTE == 1 ]] && return 0
  local i z; for z in /sys/class/thermal/thermal_zone*; do [[ $(cat "$z/type") == x86_pkg_temp ]] && break; done
  for i in $(seq 60); do (( $(cat "$z/temp") <= ${TEMP_MAX:-70} * 1000 )) && return 0; sleep 5; done
}

contentor() {
  [[ $PLANO == 1 ]] && return 0
  docker inspect "$CONTENTOR" >/dev/null 2>&1 ||
    docker run -d --name "$CONTENTOR" --network none --entrypoint sleep "$BENCH_IMAGE" infinity >/dev/null
  docker start "$CONTENTOR" >/dev/null
  docker exec "$CONTENTOR" mkdir -p /data
}

fazer_disco() {
  # cada fase concluída fica marcada: ao relançar, os seus ficheiros não voltam a ser escritos
  grep -qxF fase-16 "${ESTADO:-}/feito" 2>/dev/null || fase_16
  grep -qxF fase-64 "${ESTADO:-}/feito" 2>/dev/null || fase_64
}

fase_16() {
  local r amb ordem
  contentor
  criar_ficheiro nativo nativo-16G "$F16"
  criar_ficheiro docker docker-16G "$F16"
  criar_iozone nativo-16G "$F16"
  for r in $(seq "$REPS"); do
    ordem=(nativo docker); (( r % 2 )) || ordem=(docker nativo)
    for amb in "${ordem[@]}"; do arrefecer; volta_fio "$amb" "$amb-16G" "$F16" "$r" 1; done
    for amb in direct buffered; do     # IOzone só a ler o seu ficheiro de 16 GiB
      iozone_op nativo-16G "$F16" "$r" "$amb" "iozone_${amb}_leitura" 0 $(( 2 * F16 )) $(( 2 * F16 / 900 + 3 )) 1
    done
  done
  criar_ficheiro nativo nativo-cmp "$FCMP"
  for r in $(seq "$REPS"); do arrefecer; volta_comparacao "$r"; done
  # os ficheiros de 16 GiB e o do Docker já não são precisos: libertam-se antes do de 64 GiB
  [[ $PLANO == 1 ]] && return 0
  rm -f -- "$(caminho nativo "$F16")" "$(caminho nativo "$FCMP")" "$FICHEIROS/iozone-$F16"; docker rm -f "$CONTENTOR" >/dev/null
  echo fase-16 >> "$ESTADO/feito"
}

fase_64() {
  local r amb
  criar_ficheiro nativo nativo-64G "$F64"
  for r in $(seq "$REPS"); do arrefecer; volta_fio nativo nativo-64G "$F64" "$r" 0; done
  [[ $PLANO == 1 ]] || rm -f -- "$(caminho nativo "$F64")"   # antes do ficheiro do IOzone: não cabem os dois à vontade
  [[ $IOZONE64 == 1 ]] || { [[ $PLANO == 1 ]] || echo fase-64 >> "$ESTADO/feito"; return 0; }
  criar_iozone nativo-64G "$F64"
  for r in $(seq "$VOLTAS_IOZONE64"); do
    arrefecer
    for amb in direct buffered; do
      iozone_op nativo-64G "$F64" "$r" "$amb" "iozone_${amb}_leitura" 0 $(( 2 * F64 )) $(( 2 * F64 / 900 + 3 )) 1
    done
  done
  [[ $PLANO == 1 ]] && return 0
  rm -f -- "$FICHEIROS/iozone-$F64"
  echo fase-64 >> "$ESTADO/feito"
}

fazer_energia() {
  preparar_op "energia" 100 0 420 || return 0
  vigiar -1 "$DESTINO/energia.saida" env DESTINO="$DESTINO/energia" scripts/validacao_final.sh energia
  echo energia >> "$ESTADO/feito"
}

fazer_cpu() {
  # 4 configurações x 3 testes x 5 voltas; a única escrita é o ficheiro de 128 MiB que o bench.sh prepara
  local seg=$(( REPS * 4 * 3 * (${P1_DURATION:-60} + 8) ))
  preparar_op "cpu" $(( REPS * 4 * 128 )) 0 "$seg" || return 0
  echo "$(date +%T) cpu: cerca de $(( seg / 60 )) min (registo em $DESTINO/cpu.saida)"
  vigiar -1 "$DESTINO/cpu.saida" env DESTINO="$DESTINO/cpu" VOLTAS="$REPS" P1_DURATION="${P1_DURATION:-60}" \
    scripts/validacao_final.sh cpu || erro "cpu falhou: $(tail -3 "$DESTINO/cpu.saida.err")"
  echo cpu >> "$ESTADO/feito"
}

# STREAM (arrays maiores que a L3): a única medida de débito da RAM; o teste de memória do projeto 1
# usa um bloco que cabe na cache. Mesmas quatro configurações, ordem rodada.
stream_em() { # <config> <threads>
  local cmd=(stress-ng --stream "$2" --timeout "${DUR_RAM:-20}s")
  case $1 in
    nativo-limitado) systemd-run --user --scope -q -p CPUQuota=200% -p MemoryMax=4G -p MemorySwapMax=0 "${cmd[@]}" 2>&1 ;;
    nativo-cpuset)   taskset -c "${CPUSET:-1,3}" "${cmd[@]}" 2>&1 ;;
    docker-2cpu-4g)  docker run --rm --network none --cpus=2 --memory=4g --entrypoint stress-ng "$BENCH_IMAGE" "${cmd[@]:1}" 2>&1 ;;
    docker-cpuset)   docker run --rm --network none --cpuset-cpus="${CPUSET:-1,3}" --memory=4g --entrypoint stress-ng "$BENCH_IMAGE" "${cmd[@]:1}" 2>&1 ;;
  esac
}
fazer_ram() {
  local ordem=(nativo-limitado docker-2cpu-4g nativo-cpuset docker-cpuset) r k c t out s v
  for r in $(seq "$REPS"); do
    k=$(( (r - 1) % 4 ))
    for c in "${ordem[@]:k}" "${ordem[@]:0:k}"; do
      for t in 1 2; do
        preparar_op "ram r$r $c t$t" 0 0 $(( ${DUR_RAM:-20} + 4 )) || continue
        arrefecer
        out=$(stream_em "$c" "$t") || erro "stream em $c falhou: $(tail -3 <<<"$out")"
        for s in read write; do
          v=$(awk -v s="$s/sec," '/memory rate:/{for(i=1;i<=NF;i++) if($i==s) {x+=$(i-2); n++}} END{if (n) print x}' <<<"$out")
          [[ -n $v ]] || erro "stream em $c não mediu o débito (DUR_RAM demasiado curto?): $(tail -3 <<<"$out")"
          echo "RESULT,$c,$r,ram,stream_${s}_MBps_t$t,$v,MB/s" | tee -a "$DESTINO/ram.log"
        done
        echo "ram r$r $c t$t" >> "$ESTADO/feito"
      done
    done
  done
}

# ------------------------------------------------------------------ arranque
[[ ${BASH_SOURCE[0]} == "$0" ]] || return 0    # permite aos testes importar as funções
if [[ $PLANO == 1 ]]; then
  ESTADO=/nonexistent
  PLANO_CSV=$(mktemp); trap 'rm -f "$PLANO_CSV"' EXIT
  for e in "${ETAPAS[@]}"; do "fazer_$e"; done
  # uma linha por teste (todas as repetições juntas)
  awk -F, 'BEGIN{printf "%-44s %4s %10s %10s %8s\n", "teste", "n", "escrita_GiB", "leitura_GiB", "min"}
    { k=$1; sub(/ r[0-9]+ /, " ", k); if (!(k in n)) ordem[++m]=k; n[k]++; w[k]+=$2; r[k]+=$3; s[k]+=$4 }
    END{for (i=1;i<=m;i++) {k=ordem[i]; printf "%-44s %4d %10.2f %10.1f %8.1f\n", k, n[k], w[k]/1024, r[k]/1024, s[k]/60}}' "$PLANO_CSV"
  awk -v w="$T_W" -v r="$T_R" -v s="$T_S" 'BEGIN{printf "TOTAL planeado: escrita %.0f GiB, leitura %.0f GiB, %.1f h (sem arrefecimentos)\n", w/1024, r/1024, s/3600}'
  exit 0
fi

[[ $TESTE == 1 || $(corrente) != 0 ]] || erro "o portátil não está ligado à corrente"
[[ $TESTE == 1 || $(perfil_energia) == performance ]] || erro "perfil de energia '$(perfil_energia)': powerprofilesctl set performance"
exigir_imagem "$BENCH_IMAGE"; verificar_disco
[[ -z $(docker ps -q | grep -v "^$(docker ps -aqf "name=^$CONTENTOR\$")\$" || true) ]] || erro "há containers a correr: pará-los antes de medir"
command -v iozone >/dev/null || export PATH=$PATH:$PWD/tools/iozone/usr/bin
for p in fio jq iozone stress-ng sysbench; do exigir_programa "$p"; done
[[ $DISCO && -n $(setores) ]] || erro "'$DISCO' não está em /proc/diskstats: sem isso não há orçamento"
# a pasta dos ficheiros grandes tem de ser nossa: nunca se escreve por cima de ficheiros alheios
if [[ ! -e $FICHEIROS ]]; then mkdir -p "$FICHEIROS"; echo "criada por scripts/campanha_d.sh" > "$FICHEIROS/.marca"; fi
[[ -f $FICHEIROS/.marca ]] || erro "$FICHEIROS existe e não foi criada por este script"
mkdir -p "$DESTINO"/{disco,json,estado}; DESTINO=$(realpath "$DESTINO"); ESTADO=$DESTINO/estado
exec 9>"$ESTADO/trinco"; flock -n 9 || erro "já há uma campanha a correr"
BASE_MIB=$(cat "$ESTADO/escrito_MiB" 2>/dev/null || echo 0); INICIO=$(setores)
trap 'matar_op; guardar_gasto' EXIT
trap 'exit 130' INT TERM
ambiente 2>&1 | anonimizar > "$DESTINO/environment.txt"
echo "Orçamento: $(( MAX_MIB / 1024 )) GiB (margem $(( MARGEM_MIB / 1024 ))); já contados: $(( BASE_MIB / 1024 )) GiB"
for e in "${ETAPAS[@]}"; do "fazer_$e"; done
# os caminhos pessoais não ficam nos registos
sed -i "s|$PWD|.|g; s|/home/$USER|~|g" "$DESTINO"/json/* 2>/dev/null || true
echo "Feito. Escritos no disco durante a campanha: $(( $(gasto_mib) / 1024 )) GiB. Resultados em $DESTINO"
