#!/usr/bin/env bash
# Base de todas as suites: imagens, ensaio rápido, pasta de resultados, limpeza e funções partilhadas.
# Não se executa: cada script faz `source scripts/comum.sh` depois de se colocar na raiz do projeto.
export LC_ALL=C   # ponto decimal no awk/printf, independente do locale (pt_PT usa vírgula)

export BENCH_IMAGE=${BENCH_IMAGE:-vcd-bench:1.0} GPU_IMAGE=${GPU_IMAGE:-vcd-gpu:1.0}
# a mesma imagem no Docker Hub, de onde o Azure a puxa (DOCKERHUB_USER=<user> para usar a própria)
HUB_IMAGE=docker.io/${DOCKERHUB_USER:-fabiohorta10}/vcd-bench:${HUB_TAG:-1.1}
export VCD_RUN=${VCD_RUN:-$$}   # identifica os containers desta execução (os scripts chamados herdam-no)
export LIMIT_CPUS=${LIMIT_CPUS:-2} LIMIT_MEM=${LIMIT_MEM:-4g}   # container limitado = VM do projeto 1
REDE=vcdnet                     # rede bridge onde os containers se encontram pelo nome

# parâmetros do bench.sh que passam do ambiente para os containers (`-e NOME` ignora os não definidos)
BENCH_ENV=(-e REPS -e DURATION -e TESTS -e FIO_SIZE -e P1_DURATION -e P1_DISK_DURATION -e P1_PAUSE -e P1_TESTS)

# RAPIDO=1: ensaio para ver tudo a funcionar, numa pasta que as figuras do relatório não leem
if [[ ${RAPIDO:-0} == 1 ]]; then
  export REPS=${REPS:-1} DURATION=${DURATION:-5} D=${D:-5} SUSTAIN=${SUSTAIN:-30} DENSITY=${DENSITY:-10}
  export P1_DURATION=${P1_DURATION:-10} P1_DISK_DURATION=${P1_DISK_DURATION:-5} P1_PAUSE=${P1_PAUSE:-1}
  export MIN_BATTERY=${MIN_BATTERY:-0} RESULTADOS=${RESULTADOS:-results/ensaios}
fi
RESULTADOS=${RESULTADOS:-results}

# Parâmetros dos testes feitos às VMs no projeto 1 (5 repetições, 600 s de CPU e memória, 60 s de disco,
# pausa de 5 s). Como: exporta-os, sem alterar os que já vierem do ambiente ou do RAPIDO.
parametros_p1() {
  export TESTS=p1 REPS=${REPS:-5} P1_DURATION=${P1_DURATION:-600} P1_DISK_DURATION=${P1_DISK_DURATION:-60} P1_PAUSE=${P1_PAUSE:-5}
}

# ------------------------------------------------------------------ requisitos
# Resumo do conteúdo das imagens, gravado nelas ao construir. Como: sha256sum dos scripts e Dockerfiles.
versao_bench() { cat bench/*.sh docker/Dockerfile* | sha256sum | cut -c1-12; }

# Termina o script se não houver acesso ao Docker ou faltar a imagem, e avisa se ela estiver desatualizada:
# exigir_imagem <imagem>. Como: `docker image inspect` lê a etiqueta vcd.bench posta pelo build_push.sh.
exigir_imagem() {
  docker info >/dev/null 2>&1 ||
    { echo "ERRO: sem acesso ao Docker. Corra: sudo usermod -aG docker \$USER && newgrp docker"; exit 1; }
  docker image inspect "$1" >/dev/null 2>&1 ||
    { echo "ERRO: falta a imagem $1. Corra primeiro: scripts/build_push.sh"; exit 1; }
  [[ $(docker image inspect "$1" --format '{{index .Config.Labels "vcd.bench"}}') == "$(versao_bench)" ]] ||
    echo "AVISO: a imagem $1 não corresponde aos ficheiros atuais de bench/ e docker/. Para a reconstruir: scripts/build_push.sh"
}

# Termina se faltar um programa no host: exigir_programa <programa>. Como: `command -v` procura-o no PATH.
exigir_programa() { command -v "$1" >/dev/null || { echo "ERRO: falta o $1 no host (sudo apt install $1)"; exit 1; }; }

# Disco físico onde o Docker guarda os dados (ex.: /dev/sda para /dev/sda3).
# Como: segue o /sys do kernel, das camadas LVM/cifradas (slaves) até ao disco que contém a partição.
disco_base() {
  local d s
  d=$(df --output=source /var/lib/docker 2>/dev/null | tail -1); [[ $d == /dev/* ]] || d=$(df --output=source / | tail -1)
  d=$(basename "$(readlink -f "$d")")
  while s=$(ls "/sys/class/block/$d/slaves" 2>/dev/null | head -1) && [[ -n $s ]]; do d=$s; done
  [[ -e /sys/class/block/$d/partition ]] && d=$(basename "$(dirname "$(readlink -f "/sys/class/block/$d")")")
  echo "/dev/$d"
}

# Termina o script se esse disco for externo e estiver ligado em USB 2.0, que limita tudo a ~40 MiB/s
# (IGNORAR_USB=1 para medir na mesma). Como: sobe a árvore do /sys até ao ficheiro `speed` da ligação USB.
verificar_disco() {
  local p v=interno
  p=$(readlink -f "/sys/block/$(basename "$(disco_base)")/device" 2>/dev/null || true)
  while [[ $p == /sys/* ]]; do
    [[ -f $p/speed ]] && { v=$(cat "$p/speed"); break; }
    p=$(dirname "$p")
  done
  echo "== disco do Docker: $(disco_base), ligação: $v$([[ $v == interno ]] || echo ' Mb/s')"
  [[ $v == interno || ${IGNORAR_USB:-0} == 1 ]] || (( ${v%.*} >= 5000 )) ||
    { echo "ERRO: o disco está em USB 2.0; voltar a ligá-lo numa porta USB 3 e repetir"; exit 1; }
}

# Perfil de energia, corrente e bateria. Como: powerprofilesctl e ficheiros do kernel em
# /sys/class/power_supply (vazios num PC fixo).
perfil_energia() { powerprofilesctl get 2>/dev/null || echo desconhecido; }
corrente() { cat /sys/class/power_supply/A*/online 2>/dev/null | head -1; }
bateria()  { cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -1; }

# ------------------------------------------------------------------ containers
# `docker run` com a etiqueta desta execução, para a limpeza e o painel reconhecerem o container.
container() { docker run --label "vcd=$VCD_RUN" "$@"; }

# Arranca um servidor iperf3 na rede $REDE e escreve o nome dele.
# Como: a mesma imagem com SERVER_MODE=1; os clientes encontram-no pelo nome (DNS interno do Docker).
servidor_iperf() {
  docker network create "$REDE" >/dev/null 2>&1 || true   # já existe nas execuções seguintes
  container -d --rm --name "vcd-iperf-$VCD_RUN" --network "$REDE" -e SERVER_MODE=1 "$BENCH_IMAGE" >/dev/null
  echo "vcd-iperf-$VCD_RUN"
}

# Remove tudo o que esta execução deixou, e só isso (nova_execucao liga-a ao fim do script).
# Como: filtra containers e volumes pela etiqueta e termina os processos em segundo plano (`jobs -p`).
limpar() {
  docker ps -aq --filter "label=vcd=$VCD_RUN" | xargs -r docker rm -f >/dev/null
  docker volume ls -q --filter "label=vcd=$VCD_RUN" | xargs -r docker volume rm >/dev/null
  jobs -p | xargs -r kill 2>/dev/null || true             # podem já ter terminado sozinhos
}

# ------------------------------------------------------------------ resultados
# Começa uma execução: nova_execucao <suite> [sufixo]. Cria a pasta $OUT, regista o ambiente e a carga
# das outras aplicações (bgload.sh, até este processo terminar) e garante a limpeza com `trap EXIT`.
nova_execucao() {
  OUT=$RESULTADOS/$1/$(date +%Y%m%d-%H%M%S)${2:-}; mkdir -p "$OUT"
  trap limpar EXIT
  ambiente 2>&1 | anonimizar > "$OUT/environment.txt"
  scripts/bgload.sh "$OUT" $$ &
  [[ $(perfil_energia) == performance ]] ||
    echo "AVISO: perfil de energia '$(perfil_energia)' em vez de 'performance' (a CPU pode render metade)"
}

# Condições em que se mede: energia, parâmetros, versões e hardware. Como: comandos do sistema e do Docker.
ambiente() {
  date -Is; uname -r
  echo "perfil=$(perfil_energia) corrente=$(corrente) bateria=$(bateria)%"
  echo "governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null)" \
    "epp=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null)" \
    "no_turbo=$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null)"
  grep -H . /sys/class/thermal/thermal_zone*/temp 2>/dev/null || true
  env | grep -E '^(CPUSET|P1_CONFIGS|MEM_TOTAL|REPS|DURATION|D|SUSTAIN|TESTS|GPU_TESTS|CARGA|LOAD_LEVELS|DENSITY|SCALE_MAX|SHARES_CPUS|THREADS|FIO_SIZE|UDP_BW|LIMIT_.*|P1_.*)=' | sort || true
  docker image inspect "$BENCH_IMAGE" --format 'imagem {{.Id}} ({{.Size}} bytes)'
  docker version; docker info; lscpu; lscpu -e=CPU,CORE,MAXMHZ; free -h; df -hT .
}

# Tira dados pessoais do que vai ser gravado em results/ (filtro stdin -> stdout).
# Como: `sed` substitui pasta pessoal, hostname, IDs, rede Wi-Fi, endereços e chaves do Geekbench.
anonimizar() {
  sed -u -E \
    -e "s#$PWD#<repo>#g; s#$HOME#~#g; s#$(uname -n)#portatil#g" \
    -e '/^ Username: /d; s/^( ID: )[0-9a-f-]{36}$/\1<removido>/' \
    -e 's#(claim\?key=)[0-9]+#\1<removida>#; s#(/subscriptions/)[0-9a-fA-F-]{36}#\1<removida>#g' \
    -e 's/\b([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b/<mac>/g; s/(SSID: ).*/\1<rede>/; s/fe80::[0-9a-fA-F:]+/<ipv6>/g'
}

# Agrega os logs de uma execução em $OUT/summary.csv (média, desvio-padrão, CV).
# Como: summarize.py lê as linhas RESULT,... de todos os .log da pasta.
resumir() {
  python3 scripts/summarize.py "$OUT"/*.log > "$OUT/summary.csv"
  echo "Resultados em $OUT (summary.csv)"
}
