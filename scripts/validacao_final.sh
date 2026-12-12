#!/usr/bin/env bash
# Campanha de validação: CPU/memória em condições iguais, armazenamento e Geekbench, em results/validacao/<data>/.
# Não toca nas medições anteriores. Correr num terminal, com o portátil ligado à corrente e sem outras aplicações.
#
# Uso: scripts/validacao_final.sh [energia] [cpu] [disco16] [disco64] [geekbench]      (sem argumentos: tudo)
# Variáveis: VOLTAS (5) e P1_DURATION (120) da parte de CPU; VOLTAS_DISCO (3); VOLTAS_IOZONE64 (2);
#            MAX_ESCRITA_GIB (3600): pára antes da etapa seguinte se o disco já tiver escrito mais do que isto;
#            TEMP_MAX (70): espera (até 5 min) que o CPU arrefeça antes de cada etapa.
#            TAM_A (16G), TAM_B (64G), DUR_DISCO (20 s), DESTINO (results/validacao): para um ensaio curto.
# O Geekbench gratuito publica cada resultado em browser.geekbench.com.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source scripts/comum.sh

VOLTAS=${VOLTAS:-5}; VOLTAS_DISCO=${VOLTAS_DISCO:-3}; VOLTAS_IOZONE64=${VOLTAS_IOZONE64:-2}
MAX_ESCRITA_GIB=${MAX_ESCRITA_GIB:-3600}; TEMP_MAX=${TEMP_MAX:-70}
ETAPAS=("$@"); [[ ${#ETAPAS[@]} -eq 0 ]] && ETAPAS=(energia cpu disco16 disco64 geekbench)
TAM_A=${TAM_A:-16G}; TAM_B=${TAM_B:-64G}; DUR_DISCO=${DUR_DISCO:-20}
IOZONE_DIR=$PWD/tools/iozone/usr/bin

erro() { echo "ERRO: $*" >&2; exit 1; }
[[ $(corrente) != 0 ]] || erro "o portátil não está ligado à corrente"
[[ $(perfil_energia) == performance ]] || erro "perfil de energia '$(perfil_energia)': powerprofilesctl set performance"
exigir_imagem "$BENCH_IMAGE"; verificar_disco
[[ $(docker image inspect "$BENCH_IMAGE" --format '{{index .Config.Labels "vcd.bench"}}') == $(versao_bench) ]] ||
  erro "imagem desatualizada: scripts/build_push.sh"
[[ -z $(docker ps -q) ]] || erro "há containers a correr: pará-los antes de medir"
command -v iozone >/dev/null || PATH=$PATH:$IOZONE_DIR
command -v iozone >/dev/null || erro "falta o iozone (sudo apt install iozone3)"
export PATH

OUT=$(realpath -m "${DESTINO:-results/validacao}")/$(date +%Y%m%d-%H%M%S); mkdir -p "$OUT"
# o disco que se mede é o das pastas de teste (results/ e o Docker), não o de DESTINO
DISCO=$(basename "$(df -P "$PWD/results" | awk 'NR==2{print $1}')")
escrito_gib() { awk -v d="$DISCO" '$3 == d {printf "%.0f", $10 / 2097152}' /proc/diskstats; }
temp_cpu() { local z; for z in /sys/class/thermal/thermal_zone*; do
  [[ $(cat "$z/type") == x86_pkg_temp ]] && { echo $(( $(cat "$z/temp") / 1000 )); return; }; done; echo 0; }
INICIO_GIB=$(escrito_gib)
[[ -n $INICIO_GIB ]] || erro "'$DISCO' não está em /proc/diskstats: sem isso não há limite de escrita nem registo do SSD"

# Atividade do disco e temperatura, de 2 em 2 segundos, enquanto a campanha corre.
( echo "t,setores_lidos,setores_escritos,ms_ocupado,temp_cpu_C"
  while sleep 2; do
    echo "$(date +%s),$(awk -v d="$DISCO" '$3 == d {print $6 "," $10 "," $13}' /proc/diskstats),$(temp_cpu)"
  done ) > "$OUT/disco.csv" &
MONITOR=$!
trap 'kill $MONITOR 2>/dev/null || true' EXIT
trap 'exit 130' INT TERM HUP

# Antes de cada etapa: limite de escrita no SSD e arrefecimento. Regista a temperatura de partida.
etapa() {
  local gasto=$(( $(escrito_gib) - INICIO_GIB ))
  (( gasto < MAX_ESCRITA_GIB )) || erro "já foram escritos $gasto GiB (limite $MAX_ESCRITA_GIB)"
  local i; for i in $(seq 60); do (( $(temp_cpu) <= TEMP_MAX )) && break; sleep 5; done
  echo "$(date -Is) temp=$(temp_cpu)C escritos=${gasto}GiB $*" | tee -a "$OUT/etapas.log"
}

# Perfil de energia: o mesmo sysbench em power-saver e em performance (repõe o perfil no fim, mesmo com erro).
fazer_energia() {
  local p t r original
  original=$(perfil_energia)    # reposto no fim, mesmo com erro ou interrupção
  trap "powerprofilesctl set $original; kill $MONITOR 2>/dev/null || true" EXIT
  for r in 1 2 3; do
    for p in power-saver performance; do
      powerprofilesctl set "$p"; sleep 5
      for t in 1 2; do
        etapa "energia $p t$t r$r"
        echo "RESULT,$p,$r,energia,cpu_t${t}_evps,$(sysbench cpu --cpu-max-prime=20000 --threads=$t --time="${DUR_ENERGIA:-30}" run |
          awk -F: '/events per second/{print $2+0}'),ev/s" | tee -a "$OUT/energia.log"
      done
    done
  done
  powerprofilesctl set "$original"
}

# CPU e memória: as quatro configurações, uma repetição por volta, rodando a ordem em cada volta.
fazer_cpu() {
  local ordem=(nativo-limitado docker-2cpu-4g nativo-cpuset docker-cpuset) r k
  for r in $(seq "$VOLTAS"); do
    k=$(( (r - 1) % ${#ordem[@]} ))
    etapa "cpu volta $r: ${ordem[*]:k} ${ordem[*]:0:k}"
    P1_CONFIGS="${ordem[*]:k} ${ordem[*]:0:k}" P1_TESTS="cpu_1_thread cpu_2_threads memoria" REPS=1 \
      P1_DURATION="${P1_DURATION:-120}" RESULTADOS="$OUT/cpu/volta$r" scripts/p1_suite.sh
  done
}

# Um perfil de armazenamento: disco <nativo|docker> <tamanho> <volta> <ferramenta> [testes do IOzone].
disco() {
  local onde=$1 tam=$2 r=$3 ferramenta=$4 testes=${5:-0 1 2 3 5 6 7 8 9 10}
  local label=$onde-$tam pasta=$OUT/disco/$onde-$tam-r$3-$4
  mkdir -p "$pasta"
  etapa "disco $label volta $r $ferramenta"
  local vars=(TAMANHO="$tam" REPS=1 DURATION="$DUR_DISCO" PROFUNDIDADES="1 32" FERRAMENTA="$ferramenta" \
              IOZONE_TESTES="$testes" LABEL="$label" DISCO="$DISCO")
  if [[ $onde == nativo ]]; then
    env "${vars[@]}" RESULTADOS="$pasta" scripts/storage_suite.sh > "$pasta/$label.log"
  else
    # dentro do container, na camada overlayfs (/data); o log sai pelo stdout
    local opcoes=() v; for v in "${vars[@]}"; do opcoes+=(-e "$v"); done
    docker run --rm "${opcoes[@]}" -e RESULTADOS=/tmp/r \
      -v "$PWD/scripts":/vcd/scripts:ro -v "$IOZONE_DIR/iozone":/usr/local/bin/iozone:ro \
      --entrypoint bash "$BENCH_IMAGE" /vcd/scripts/storage_suite.sh /data > "$pasta/$label.log"
  fi
  grep -c '^RESULT' "$pasta/$label.log"
}

fazer_disco16() {
  local r
  for r in $(seq "$VOLTAS_DISCO"); do
    if (( r % 2 )); then disco nativo "$TAM_A" "$r" ambas; disco docker "$TAM_A" "$r" ambas
    else disco docker "$TAM_A" "$r" ambas; disco nativo "$TAM_A" "$r" ambas; fi
  done
}

# 64 GiB (mais do dobro da RAM): só nativo; no IOzone só escrita, leitura e acesso aleatório.
fazer_disco64() {
  local r
  for r in $(seq "$VOLTAS_DISCO"); do disco nativo "$TAM_B" "$r" fio; done
  for r in $(seq "$VOLTAS_IOZONE64"); do disco nativo "$TAM_B" "$r" iozone "0 1 2"; done
}

fazer_geekbench() {
  etapa geekbench
  RESULTADOS="$OUT" REPS=3 scripts/geekbench.sh
}

ambiente 2>&1 | anonimizar > "$OUT/environment.txt"
for e in "${ETAPAS[@]}"; do "fazer_$e"; done
etapa "fim"
echo "Resultados em $OUT"
