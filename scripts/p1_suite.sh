#!/usr/bin/env bash
# Comparação direta com o projeto 1 (VMs Proxmox/VMware com 2 vCPU e 4 GB): mesmos testes,
# parâmetros e ordem (bench.sh com TESTS=p1).
# Uso: scripts/p1_suite.sh                                    container com os recursos das VMs
#      P1_CONFIGS="docker-2cpu-4g nativo" scripts/p1_suite.sh     + nativo (~2h45 cada)
# Variáveis: REPS (5), P1_DURATION (600 s, CPU e memória), P1_DISK_DURATION (60 s), P1_PAUSE (5 s),
#            P1_TESTS (todos). RAPIDO=1: ensaio curto.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
exigir_imagem "$BENCH_IMAGE"; verificar_disco

export TESTS=p1 REPS=${REPS:-5} P1_DURATION=${P1_DURATION:-600} P1_DISK_DURATION=${P1_DISK_DURATION:-60} P1_PAUSE=${P1_PAUSE:-5}
ENVARGS=(-e TESTS -e REPS -e P1_DURATION -e P1_DISK_DURATION -e P1_PAUSE -e P1_TESTS)

# Corre os testes numa configuração. Como: o mesmo bench.sh no host ou num container;
# docker-2cpu-4g recebe os limites das VMs através do cgroup (--cpus, --memory).
correr() {
  case $1 in
    nativo)         LABEL=p1-agora-nativo FIO_DIR="$PWD/results" bash bench/bench.sh ;;
    docker)         container --rm "${ENVARGS[@]}" -e LABEL=p1-docker "$BENCH_IMAGE" ;;
    docker-2cpu-4g) container --rm --cpus=2 --memory=4g "${ENVARGS[@]}" -e LABEL=p1-docker-2cpu-4g "$BENCH_IMAGE" ;;
    *) echo "config desconhecida: $1"; return 1 ;;
  esac
}

nova_execucao projeto1
for c in ${P1_CONFIGS:-docker-2cpu-4g}; do
  echo ">>> $c"
  correr "$c" | anonimizar | tee "$OUT/$c.log"
done
resumir
