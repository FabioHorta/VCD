#!/usr/bin/env bash
# Geekbench 6 (CPU): nativo vs. container vs. container limitado a 2 CPUs e 4 GB (= VM do projeto 1).
# Verificação cruzada com o benchmark de CPU usado por Louro [4] (Geekbench 4).
# A versão gratuita precisa de internet e publica cada resultado no Geekbench Browser (URL em urls.csv).
#
#   scripts/geekbench.sh          (descarrega o Geekbench para tools/ na 1.ª vez)
#   REPS (3)  CONFIGS ("nativo docker docker-limited docker-cpuset")
#   CPUSET (1,3): 2 CPUs de núcleos físicos DIFERENTES (ver `lscpu -e=CPU,CORE`)
#   GB_DIR: pasta de um Geekbench já descarregado
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
exigir_imagem "$BENCH_IMAGE"

GB_VER=6.7.2
GB_DIR=${GB_DIR:-$PWD/tools/Geekbench-$GB_VER-Linux}
export REPS=${REPS:-3}
CPUSET=${CPUSET:-1,3}
CONFIGS=${CONFIGS:-"nativo docker docker-limited docker-cpuset"}

# Descarrega o Geekbench se ainda não existir. Como: `curl` do site oficial direto para o `tar`.
obter_geekbench() {
  [[ -x "$GB_DIR/geekbench6" ]] && return
  echo "a descarregar o Geekbench $GB_VER..."
  mkdir -p tools
  curl -fsSL "https://cdn.geekbench.com/Geekbench-$GB_VER-Linux.tar.gz" | tar xz -C tools
}

# Corre o Geekbench do host dentro de um container: em_container [limites do docker run].
# Como: monta a pasta do Geekbench só de leitura, para ser exatamente o mesmo binário que no nativo.
# No fim escreve o cpu.stat do cgroup do container: nr_throttled e throttled_usec mostram se a quota atuou.
em_container() {
  container --rm "$@" -v "$GB_DIR":/gb:ro --entrypoint sh "$BENCH_IMAGE" -c \
    '/gb/geekbench6 --cpu; rc=$?; echo "### cpu.stat $(tr "\n" " " </sys/fs/cgroup/cpu.stat)"; exit $rc'
}

# Uma execução na configuração pedida.
# Como: --cpus=2 dá uma quota de tempo (cpu.max); --cpuset-cpus fixa as threads em 2 CPUs (cpuset.cpus).
correr() {
  case $1 in
    nativo)         "$GB_DIR/geekbench6" --cpu ;;
    docker)         em_container ;;
    docker-limited) em_container --cpus="$LIMIT_CPUS" --memory="$LIMIT_MEM" ;;
    docker-cpuset)  em_container --cpuset-cpus="$CPUSET" --memory="$LIMIT_MEM" ;;
    *) echo "config desconhecida: $1"; return 1 ;;
  esac
}

obter_geekbench
nova_execucao geekbench

# repetições alternadas entre configurações, rodando a ordem em cada volta, para diluir a deriva térmica/turbo
read -ra ORDEM <<<"$CONFIGS"
for r in $(seq 1 "$REPS"); do
  k=$(( (r - 1) % ${#ORDEM[@]} ))
  for c in "${ORDEM[@]:k}" "${ORDEM[@]:0:k}"; do
    echo "### $c rep $r $(date +%T)" | tee -a "$OUT/$c.log"
    correr "$c" 2>&1 | anonimizar >> "$OUT/$c.log"
    url=$(grep -oE 'https://browser\.geekbench\.com/v6/cpu/[0-9]+' "$OUT/$c.log" | tail -1 || true)
    echo "$c,$r,$url" | tee -a "$OUT/urls.csv"
    sleep 30
  done
done
echo "Resultados em $OUT"
