#!/usr/bin/env bash
# Comparação direta com o projeto 1 (VMs Proxmox/VMware com 2 vCPU e 4 GB): mesmos testes,
# parâmetros e ordem (bench.sh com TESTS=p1).
# Uso: scripts/p1_suite.sh                                    container com os recursos das VMs
#      P1_CONFIGS="docker-2cpu-4g nativo" scripts/p1_suite.sh     + nativo (~2h45 cada)
# Comparação controlada (opcional; não substitui as configurações acima): mesmos limites e/ou núcleos
# no nativo e no container, na mesma execução:
#      P1_CONFIGS="nativo-limitado docker-2cpu-4g nativo-cpuset docker-cpuset" scripts/p1_suite.sh
#   nativo-limitado  quota de 2 CPUs e 4 GB (cgroup v2, via systemd-run), como docker-2cpu-4g
#   nativo-cpuset    afinidade a CPUSET com taskset (sem quota)
#   docker-cpuset    container em --cpuset-cpus=CPUSET com 4 GB
#   CPUSET (1,3): dois CPUs do mesmo tipo em núcleos físicos diferentes (ver `lscpu -e=CPU,CORE,MAXMHZ`)
# Variáveis: REPS (5), P1_DURATION (600 s, CPU e memória), P1_DISK_DURATION (60 s), P1_PAUSE (5 s),
#            P1_TESTS (todos). RAPIDO=1: ensaio curto.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
exigir_imagem "$BENCH_IMAGE"; verificar_disco

parametros_p1
CPUSET=${CPUSET:-1,3}

# Corre os testes numa configuração. Como: o mesmo bench.sh no host ou num container;
# docker-2cpu-4g recebe os limites das VMs através do cgroup (--cpus, --memory).
correr() {
  case $1 in
    nativo)         LABEL=p1-agora-nativo FIO_DIR="$PWD/results" bash bench/bench.sh ;;
    docker)         container --rm "${BENCH_ENV[@]}" -e LABEL=p1-docker "$BENCH_IMAGE" ;;
    nativo-limitado) LABEL=p1-nativo-limitado FIO_DIR="$PWD/results" \
                      systemd-run --user --scope -q -p CPUQuota=$((LIMIT_CPUS * 100))% -p MemoryMax="${LIMIT_MEM^^}" \
                        -p MemorySwapMax=0 bash bench/bench.sh ;;
    nativo-cpuset)  LABEL=p1-nativo-cpuset FIO_DIR="$PWD/results" taskset -c "$CPUSET" bash bench/bench.sh ;;
    docker-cpuset)  container --rm --cpuset-cpus="$CPUSET" --memory=4g "${BENCH_ENV[@]}" -e LABEL=p1-docker-cpuset "$BENCH_IMAGE" ;;
    docker-2cpu-4g) container --rm --cpus=2 --memory=4g "${BENCH_ENV[@]}" -e LABEL=p1-docker-2cpu-4g "$BENCH_IMAGE" ;;
    *) echo "config desconhecida: $1"; return 1 ;;
  esac
}

nova_execucao projeto1
for c in ${P1_CONFIGS:-docker-2cpu-4g}; do
  echo ">>> $c"
  correr "$c" | anonimizar | tee "$OUT/$c.log"
done
resumir
