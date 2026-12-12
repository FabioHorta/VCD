#!/usr/bin/env bash
# Corre a suite de benchmarks no host (nativo) e em várias configurações Docker.
# Uso:  scripts/local_suite.sh [config ...]      (sem argumentos corre todas)
#   configs: host docker-default docker-volume docker-bind docker-hostnet docker-limited
#            startup stress-scale stress-noisy
# Variáveis: REPS (5), DURATION (20 s), LIMIT_CPUS (2) e LIMIT_MEM (4g), SCALE_MAX (16), HOST_PORT (5210)
#            + as de bench/bench.sh. RAPIDO=1: ensaio curto.
#   CARGA=<tipo>    corre TODAS as configs sob uma carga de scripts/carga.sh (ex.: CARGA=cpu50)
#   LABEL_SUFFIX    sufixo das configurações nos resultados (com CARGA: @<tipo>)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
exigir_imagem "$BENCH_IMAGE"; verificar_disco

export REPS=${REPS:-5} DURATION=${DURATION:-20}
export TESTS=${TESTS:-cpu,mem,ram,fileio,net,inet,stress}   # o p1 tem suite própria (p1_suite.sh)
HOST_PORT=${HOST_PORT:-5210}     # iperf3 do host: evita a 5201, que o serviço iperf3 do Ubuntu pode ocupar
CARGA=${CARGA:-}; LABEL_SUFFIX=${LABEL_SUFFIX:-${CARGA:+@$CARGA}}
CONFIGS=("$@"); [[ ${#CONFIGS[@]} -eq 0 ]] && \
  CONFIGS=(host docker-default docker-volume docker-bind docker-hostnet docker-limited startup stress-scale stress-noisy)

# Corre o bench.sh num container ligado ao servidor iperf3: correr <label> [args extra do docker run].
# Como: `docker run --rm` com as variáveis REPS/DURATION/... herdadas do ambiente (-e NOME).
correr() {
  local label=$1; shift
  container --rm --network "$REDE" "${BENCH_ENV[@]}" -e LABEL="$label$LABEL_SUFFIX" -e IPERF_SERVER="$IPERF" "$@" "$BENCH_IMAGE"
}

# --- uma função por configuração (o nome é cfg_<config> com _ em vez de -) ---

# Nativo, a referência de todas as comparações. Como: o mesmo bench.sh corre diretamente no host.
cfg_host() { LABEL=host$LABEL_SUFFIX IPERF_SERVER=127.0.0.1 IPERF_PORT=$HOST_PORT FIO_DIR="$PWD/results" bash bench/bench.sh | anonimizar; }

# Docker sem opções. Como: o fio escreve na camada gravável (overlayfs) e a rede passa pela bridge.
cfg_docker_default() { correr docker-default; }

# Volume gerido pelo Docker. Como: `-v /data` cria um volume novo, que escreve no disco do host sem
# passar pelo overlayfs e que o --rm apaga no fim.
cfg_docker_volume() { correr docker-volume -v /data; }

# Diretório do host montado no container. Como: `-v <pasta>:/data` (bind mount do kernel);
# os ficheiros do fio são apagados pelo próprio bench.sh.
cfg_docker_bind() {
  mkdir "$OUT/bind"
  correr docker-bind -v "$PWD/$OUT/bind":/data
  rmdir "$OUT/bind"
}

# Rede do host, sem NAT nem par veth. Como: `--network host` partilha o namespace de rede do host.
cfg_docker_hostnet() {
  container --rm --network host "${BENCH_ENV[@]}" -e LABEL="docker-hostnet$LABEL_SUFFIX" -e TESTS=net \
    -e IPERF_SERVER=127.0.0.1 -e IPERF_PORT="$HOST_PORT" "$BENCH_IMAGE"
}

# Mesmos recursos que as VMs do projeto 1. Como: o cgroup v2 aplica cpu.max e memory.max.
cfg_docker_limited() {
  correr docker-limited --cpus="$LIMIT_CPUS" --memory="$LIMIT_MEM" -e THREADS="$LIMIT_CPUS" -v /data
}

# Tempo de um `docker run` completo, 20 vezes (comparar com o boot de uma VM).
# Como: cronometra com `date +%s%N` a criação, execução de `true` e remoção do container.
cfg_startup() {
  docker pull -q alpine:3.20 >/dev/null
  local r img t0 t1
  for r in $(seq 1 20); do
    for img in alpine:3.20 "$BENCH_IMAGE"; do
      t0=$(date +%s%N); container --rm --entrypoint true "$img"; t1=$(date +%s%N)
      echo "RESULT,startup$LABEL_SUFFIX,$r,startup,${img%%:*}_run_ms,$(( (t1 - t0) / 1000000 )),ms"
    done
  done
}

# 1 a 16 containers em simultâneo a disputar o CPU.
# Como: lança K sysbench em segundo plano, espera por todos (`wait`) e soma os débitos com awk.
cfg_stress_scale() {
  local k i tmp
  for k in 1 2 4 8 "${SCALE_MAX:-16}"; do
    tmp=$(mktemp -d)
    for i in $(seq 1 "$k"); do
      container --rm --entrypoint sysbench "$BENCH_IMAGE" \
        cpu --cpu-max-prime=20000 --threads=1 --time="$DURATION" run > "$tmp/$i" &
    done
    wait
    awk -F: -v k="$k" -v suf="$LABEL_SUFFIX" '/events per second/{gsub(/ /,"",$2); s+=$2; n++}
      END{if (n != k) {printf "### ERRO: scale-%02d: só %d de %d containers deram resultado\n", k, n, k; exit}
          printf "RESULT,scale-%02d%s,1,scale,aggregate_events_per_sec,%.2f,ev/s\n", k, suf, s
          printf "RESULT,scale-%02d%s,1,scale,per_container_events_per_sec,%.2f,ev/s\n", k, suf, s/n}' "$tmp"/*
    rm -rf "$tmp"
  done
}

# Container limitado com um vizinho ruidoso ao lado.
# Como: a carga `vizinho` (stress-ng de CPU, memória e disco, sem limites) corre durante toda a medição.
cfg_stress_noisy() {
  scripts/carga.sh vizinho
  correr docker-limited-noisy --cpus="$LIMIT_CPUS" --memory="$LIMIT_MEM" \
    -e TESTS=cpu,mem,fileio,net -e THREADS="$LIMIT_CPUS"
  scripts/carga.sh parar vizinho      # sem parar a CARGA de fundo, se houver
}

# --- execução ---
for c in "${CONFIGS[@]}"; do   # validar os nomes antes de gastar tempo a medir
  declare -F "cfg_${c//-/_}" >/dev/null || { echo "config desconhecida: $c"; exit 1; }
done
nova_execucao local
IPERF=$(servidor_iperf)                                                # servidor para a bridge
if [[ " ${CONFIGS[*]} " =~ " host "|" docker-hostnet " ]]; then        # servidor para o host
  exigir_programa iperf3
  iperf3 -s -p "$HOST_PORT" >/dev/null 2>&1 &
fi
[[ -z $CARGA ]] || { scripts/carga.sh "$CARGA"; sleep 5; }

for c in "${CONFIGS[@]}"; do
  echo ">>> $c"
  "cfg_${c//-/_}" | tee "$OUT/$c.log"
done
resumir
