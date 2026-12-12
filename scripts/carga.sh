#!/usr/bin/env bash
# Cargas de fundo: põe o PC sob stress enquanto se mede outra coisa. É o catálogo único, usado pelas
# suites e pelos botões do painel.
#   scripts/carga.sh <tipo> [segundos]     arranca em segundo plano (sem segundos: até parar)
#   scripts/carga.sh parar [tipo]          pára as cargas desta execução (todas ou só as do tipo)
#   tipos: cpu50 cpu100 mem io sock net gpu gpu-nvidia gpu-intel all vizinho cpu-mem-io
# Variáveis: MEM_TOTAL (4G, menos em PCs com pouca RAM): memória TOTAL das cargas mem, all e cpu-mem-io
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh

# Memória TOTAL da carga (repartida pelos workers): no stress-ng >= 0.20 `--vm-bytes` é o total, não o
# valor por worker. As medições publicadas usaram 4 GiB no total (1/8 da RAM em PCs com menos memória).
# MEM_PER_WORKER é o nome antigo desta variável, aceite por compatibilidade.
MEM_TOTAL=${MEM_TOTAL:-${MEM_PER_WORKER:-$(awk '/^MemTotal/{m = int($2 / 8192); print (m > 3800 ? 4096 : m) "M"}' /proc/meminfo)}}

# tipo -> argumentos do stress-ng (0 = todos os CPUs)
declare -A STRESS=(
  [cpu50]="--cpu 0 --cpu-load 50 --cpu-method matrixprod"
  [cpu100]="--cpu 0 --cpu-method matrixprod"
  [mem]="--vm 4 --vm-bytes $MEM_TOTAL"
  [io]="--hdd 8 --hdd-bytes 2G --iomix 4"
  [sock]="--sock 8"
  [all]="--cpu 0 --cpu-method matrixprod --vm 4 --vm-bytes $MEM_TOTAL --hdd 4 --hdd-bytes 2G --iomix 2 --sock 4"
  [cpu-mem-io]="--cpu 0 --cpu-method matrixprod --vm 4 --vm-bytes $MEM_TOTAL --hdd 4 --hdd-bytes 2G"
  [vizinho]="--cpu 0 --vm 2 --vm-bytes 1G --hdd 2 --hdd-bytes 1G"
)

# Arranca um container de carga: fundo <tipo> <args do docker run...>.
# Como: a etiqueta vcd-carga diz ao painel que carga é; --rm apaga-o quando o tempo acaba.
fundo() { local t=$1; shift; container -d --rm --label "vcd-carga=${t%-servidor}" --name "vcd-carga-$t-$VCD_RUN" "$@" >/dev/null; }

# Rede: 16 fluxos TCP entre dois containers. Como: iperf3 em ciclo; `timeout 0` não tem limite.
carga_net() {
  docker network create "$REDE" >/dev/null 2>&1 || true
  fundo net-servidor --network "$REDE" --entrypoint timeout "$BENCH_IMAGE" "$1" iperf3 -s
  fundo net --network "$REDE" --entrypoint timeout "$BENCH_IMAGE" "$1" \
    sh -c "while :; do iperf3 -c vcd-carga-net-servidor-$VCD_RUN -t 10 -P 16 >/dev/null 2>&1 || sleep 1; done"
}

# GPU a 100%: carga_gpu <nvidia|intel> <segundos>; falha se a GPU não existir.
# Como: gpu.sh em modo burn (24 h quando não há limite de tempo).
carga_gpu() {
  local -a placa; mapfile -t placa < <(scripts/gpu_args.sh "$1")
  [[ ${#placa[@]} -gt 0 ]] || { echo "GPU $1 não disponível" >&2; return 1; }
  fundo "gpu-$1" "${placa[@]}" -e LABEL=carga -e GPU_TESTS=burn -e SUSTAIN=$(( $2 > 0 ? $2 : 86400 )) "$GPU_IMAGE"
}

tipo=${1:-}; seg=${2:-0}
case $tipo in
  parar) docker ps -aq --filter "label=vcd=$VCD_RUN" --filter "label=vcd-carga${2:+=$2}" | xargs -r docker rm -f >/dev/null ;;
  net) carga_net "$seg" ;;
  gpu-nvidia|gpu-intel) carga_gpu "${tipo#gpu-}" "$seg" ;;
  gpu) if scripts/gpu_args.sh nvidia >/dev/null; then carga_gpu nvidia "$seg"; else carga_gpu intel "$seg"; fi ;;   # a dedicada, se existir
  *)
    [[ -n $tipo && -n ${STRESS[$tipo]:-} ]] || { sed -n '4,6p' "$0" >&2; exit 2; }
    # shellcheck disable=SC2086
    fundo "$tipo" --entrypoint stress-ng "$BENCH_IMAGE" ${STRESS[$tipo]} --timeout "$seg"
    [[ $tipo != all ]] || "$0" gpu "$seg" || echo "sem GPU: 'all' só com CPU, memória, disco e rede" ;;
esac
