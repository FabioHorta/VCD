#!/usr/bin/env bash
# GPU: nativo vs. container, Intel e NVIDIA, em repouso e com o PC sob stress.
# Uso: scripts/gpu_suite.sh        Variáveis: REPS (3), SUSTAIN (120 s), GPU_TESTS (peak,stress,burn)
#
# Pré-requisitos:
#   nativo:  sudo apt install clpeak clinfo intel-opencl-icd   (sem isto, o nativo é saltado)
#   NVIDIA:  nvidia-smi a funcionar (ver docs/referencia.md)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
source scripts/comum.sh
exigir_imagem "$GPU_IMAGE"; exigir_imagem "$BENCH_IMAGE"
export REPS=${REPS:-3} SUSTAIN=${SUSTAIN:-120} GPU_TESTS=${GPU_TESTS:-peak,stress,burn}

PLACAS=()      # GPUs deste PC que se podem dar a um container
for p in intel nvidia; do scripts/gpu_args.sh $p >/dev/null && PLACAS+=("$p"); done
[[ ${#PLACAS[@]} -gt 0 ]] || { echo "Nenhuma GPU Intel/NVIDIA encontrada: nada a medir."; exit 0; }

nova_execucao gpu
{ echo "GPUs em containers: ${PLACAS[*]}"; clinfo -l; nvidia-smi; } >> "$OUT/environment.txt" 2>&1

# Corre o gpu.sh num container: gpu <intel|nvidia> <log> <label> [testes].
# Como: gpu_args.sh dá os argumentos `docker run` para essa placa.
gpu() {
  local -a placa; mapfile -t placa < <(scripts/gpu_args.sh "$1")
  container --rm "${placa[@]}" -e REPS -e SUSTAIN -e GPU_TESTS="${4:-$GPU_TESTS}" -e LABEL="$3" "$GPU_IMAGE" | tee "$OUT/$2.log"
}

if command -v clpeak >/dev/null; then
  echo ">>> GPU nativo"
  LABEL=host bash bench/gpu.sh | tee "$OUT/host.log"
else
  echo ">>> GPU nativo: saltado (sudo apt install clpeak clinfo intel-opencl-icd)"
fi

for p in "${PLACAS[@]}"; do
  echo ">>> GPU em container: $p"
  gpu "$p" "docker-$p" docker-gpu
done

if [[ ${#PLACAS[@]} -gt 1 ]]; then
  echo ">>> todas as GPUs em burn ao mesmo tempo"
  PIDS=()
  for p in "${PLACAS[@]}"; do gpu "$p" "duas-gpus-$p" duas-gpus burn & PIDS+=($!); done
  wait "${PIDS[@]}"   # só estes: um `wait` sem argumentos esperava também pelo bgload.sh
fi

# a GPU depende do CPU para lançar kernels e copiar dados
echo ">>> GPU em container com CPU, memória e disco sob stress"
scripts/carga.sh cpu-mem-io; sleep 5
for p in "${PLACAS[@]}"; do gpu "$p" "docker-$p-stress" docker-gpu@stress peak; done
resumir
