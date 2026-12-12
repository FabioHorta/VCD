#!/usr/bin/env bash
# Constrói as imagens vcd-bench (CPU, memória, disco, rede, stress) e vcd-gpu (OpenCL).
#
#   scripts/build_push.sh                              só neste PC (nada é publicado)
#   DOCKERHUB_USER=<user> scripts/build_push.sh        também publica a vcd-bench no Docker Hub
#                                                      (requer `docker login`; só é preciso para a cloud)
# Variáveis: HUB_TAG (1.1) etiqueta no Docker Hub
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
HUB_TAG=${HUB_TAG:-1.1}

docker build --label "vcd.bench=$(versao_bench)" -t "$BENCH_IMAGE" -f docker/Dockerfile .
docker build --label "vcd.bench=$(versao_bench)" -t "$GPU_IMAGE" -f docker/Dockerfile.gpu .
if [[ -n "${DOCKERHUB_USER:-}" ]]; then
  docker tag "$BENCH_IMAGE" "$DOCKERHUB_USER/vcd-bench:$HUB_TAG"
  docker push "$DOCKERHUB_USER/vcd-bench:$HUB_TAG"
  echo "Publicada: docker.io/$DOCKERHUB_USER/vcd-bench:$HUB_TAG"
fi
docker image ls --filter reference='vcd-*'
