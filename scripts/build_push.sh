#!/usr/bin/env bash
# Constrói as imagens vcd-bench (CPU, memória, disco, rede, stress) e vcd-gpu (OpenCL).
#
#   scripts/build_push.sh                              só neste PC (nada é publicado)
#   DOCKERHUB_USER=<user> scripts/build_push.sh        também publica a vcd-bench no Docker Hub
#                                                      (requer `docker login`; só é preciso para a cloud)
# Variáveis: HUB_TAG, etiqueta no Docker Hub (por omissão a de scripts/comum.sh)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh

docker build --label "vcd.bench=$(versao_bench)" -t "$BENCH_IMAGE" -f docker/Dockerfile .
docker build --label "vcd.bench=$(versao_bench)" -t "$GPU_IMAGE" -f docker/Dockerfile.gpu .
if [[ -n "${DOCKERHUB_USER:-}" ]]; then
  docker tag "$BENCH_IMAGE" "$HUB_IMAGE"
  docker push "$HUB_IMAGE"
  echo "Publicada: $HUB_IMAGE"
fi
docker image ls --filter reference='vcd-*'
