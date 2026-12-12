#!/usr/bin/env bash
# Imprime (um por linha) os argumentos `docker run` para usar uma GPU no container vcd-gpu.
# Sai com código 1 se este PC não tiver essa GPU.
#   Uso: mapfile -t GPU < <(scripts/gpu_args.sh nvidia|intel) && docker run "${GPU[@]}" vcd-gpu:1.0
# Intel:  /dev/dri. NVIDIA: --gpus all com o nvidia-container-toolkit; sem ele, passa os
#         /dev/nvidia* e monta as bibliotecas do driver do host.
set -uo pipefail
DEST=/usr/lib/x86_64-linux-gnu

# Monta um ficheiro do host só de leitura: montar <origem> <destino>.
# Como: `readlink -f` segue o link até à versão real do driver instalado.
montar() { [[ -e $1 ]] && printf '%s\n' -v "$(readlink -f "$1"):$2:ro"; }

# Argumentos para a GPU Intel. Como: 0x8086 é o código de fabricante da Intel no /sys do kernel.
intel() {
  grep -qs 0x8086 /sys/class/drm/renderD*/device/vendor || return 1
  printf '%s\n' --device /dev/dri -e 'GPU_FILTER=Intel|Arc'
}

# Argumentos para a GPU NVIDIA. Como: `docker info` diz se o toolkit está instalado; senão o
# `ldconfig -p` dá a pasta das bibliotecas do driver.
nvidia() {
  local lib f
  [[ -e /dev/nvidia0 && -e /dev/nvidiactl ]] || return 1
  if [[ $(docker info --format '{{json .Runtimes}}' 2>/dev/null) == *nvidia* ]]; then
    printf '%s\n' --gpus all
  else
    lib=$(dirname "$(ldconfig -p | awk '/libnvidia-opencl.so.1 /{print $NF; exit}')")
    [[ -e $lib/libnvidia-opencl.so.1 ]] || return 1
    for f in /dev/nvidia0 /dev/nvidiactl /dev/nvidia-uvm /dev/nvidia-uvm-tools /dev/nvidia-modeset; do
      [[ -e $f ]] && printf '%s\n' --device "$f"
    done
    for f in libnvidia-opencl.so.1 libcuda.so.1 libnvidia-ptxjitcompiler.so.1 libnvidia-nvvm.so.4 libnvidia-ml.so.1; do
      montar "$lib/$f" "$DEST/$f"
    done
    for f in "$lib"/libnvidia-gpucomp.so.*; do montar "$f" "$DEST/$(basename "$f")"; done
    montar "$(command -v nvidia-smi)" /usr/bin/nvidia-smi
  fi
  printf '%s\n' -e 'GPU_FILTER=NVIDIA|GeForce|RTX'
}

case ${1:-} in
  intel|nvidia) "$1" ;;
  *) sed -n '2,4p' "$0"; exit 2 ;;
esac
