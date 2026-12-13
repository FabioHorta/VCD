#!/usr/bin/env bash
# Testes com o laboratório de VMs já ligado (scripts/vm_lab.sh up):
#   aninhado  CPU, memória e leitura de disco (parâmetros do projeto 1, 60 s), Copy/Scale/Add/Triad e IOzone:
#             VM nativa, Docker dentro da VM e Docker no anfitrião (2 CPUs, 4 GB), com a ordem alternada.
#             A escrita do fio do projeto 1 fica de fora (time_based: dezenas de GiB por repetição).
#   migracao  serviço num Docker Swarm de 2 nós: tempo até voltar a correr no outro nó após `drain`.
# Uso: scripts/vm_tests.sh [aninhado] [migracao]
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
source scripts/comum.sh
eval "$(sed -n '/^parse_iozone()/,/^}/p' scripts/storage_suite.sh)"
ETAPAS=("$@"); [[ ${#ETAPAS[@]} -gt 0 ]] || ETAPAS=(aninhado migracao)
REPS=${REPS:-5} REPS_IOZONE=${REPS_IOZONE:-3} DURACAO=${DURACAO:-60}
OUT=$(realpath -m "${DESTINO:-results/validacao/vm}/$(date +%Y%m%d-%H%M%S)"); mkdir -p "$OUT"
vm() { scripts/vm_lab.sh ssh "$@"; }
erro() { echo "ERRO: $*" >&2; exit 1; }
BIN=$(mktemp -d "$PWD/results/.vmbin.XXXXXX")
trap 'rm -rf -- "$BIN"; docker unpause vcd-vm2 >/dev/null 2>&1 || true' EXIT
trap 'exit 130' INT TERM HUP
gcc -O2 -fno-tree-vectorize -fopenmp -static scripts/ramkernels.c -o "$BIN/ramkernels" 2>/dev/null
IOZ=$PWD/tools/iozone/usr/bin/iozone

preparar() { # <n>: copia o bench.sh, o programa de memória e a imagem para a VM
  vm "$1" 'mkdir -p ~/vcd'
  vm "$1" 'cat > ~/vcd/bench.sh' < bench/bench.sh
  vm "$1" 'cat > ~/vcd/ramkernels && chmod +x ~/vcd/ramkernels' < "$BIN/ramkernels"
  vm "$1" 'docker image inspect vcd-bench:1.0 >/dev/null 2>&1' || docker save vcd-bench:1.0 | vm "$1" 'docker load -q'
}

P1="TESTS=p1 REPS=1 P1_DURATION=$DURACAO P1_DISK_DURATION=$DURACAO P1_PAUSE=5"
TESTES_P1="cpu_1_thread cpu_2_threads memoria disco_leitura"
p1() { # <ambiente> <rep>
  case $1 in
    vm-nativo) vm 1 "cd ~/vcd && env $P1 P1_TESTS='$TESTES_P1' REP_INICIAL=$2 LABEL=vm-nativo bash bench.sh" ;;
    vm-docker) vm 1 "docker run --rm --cpus=2 --memory=4g $(printf -- '-e %s ' $P1) -e P1_TESTS='$TESTES_P1' -e REP_INICIAL=$2 -e LABEL=vm-docker vcd-bench:1.0" ;;
    host-docker) # shellcheck disable=SC2046
      docker run --rm --cpus=2 --memory=4g $(printf -- '-e %s ' $P1) -e P1_TESTS="$TESTES_P1" -e REP_INICIAL="$2" -e LABEL=host-docker vcd-bench:1.0 ;;
  esac
}
mem() { # <ambiente> <rep>
  case $1 in
    vm-nativo) vm 1 "OMP_NUM_THREADS=2 ~/vcd/ramkernels $1 1" ;;
    vm-docker) vm 1 "docker run --rm --cpus=2 --memory=4g -e OMP_NUM_THREADS=2 -v ~/vcd/ramkernels:/r:ro --entrypoint /r vcd-bench:1.0 $1 1" ;;
    host-docker) docker run --rm --network none --cpus=2 --memory=4g -e OMP_NUM_THREADS=2 -v "$BIN/ramkernels":/r:ro --entrypoint /r vcd-bench:1.0 "$1" 1 ;;
  esac 2>/dev/null | awk -F, -v r="$2" 'BEGIN{OFS=","} /^RESULT/{$3=r} {print}'
}
ioz() { # <vm-nativo|vm-docker> <rep>   (o do anfitrião está em scripts/iozone_ops.sh, mesmos parâmetros)
  local modo extra args out
  for modo in direct buffered; do
    extra=; [[ $modo == direct ]] && extra=-I
    args="-t 2 -s 256m -r 1m -e -c $extra -i 0 -i 1 -i 2 -i 3 -i 5 -i 8 -F /data/a /data/b"
    if [[ $1 == vm-nativo ]]; then out=$(vm 1 "sudo mkdir -p /data && sudo iozone $args")
    else out=$(vm 1 "docker run --rm --cpus=2 --memory=4g -v /usr/bin/iozone:/usr/local/bin/iozone:ro --entrypoint sh vcd-bench:1.0 -c 'mkdir -p /data && iozone $args'"); fi
    ! grep -qE 'Error in file|Children see throughput.*=[[:space:]]+0\.00 ' <<<"$out" || erro "IOzone com erro em $1"
    printf '=== r%s %s %s\n%s\n' "$2" "$1" "$modo" "$out" >> "$OUT/iozone-saida.log"
    LABEL=$1 parse_iozone "$2" "$modo" <<<"$out" >> "$OUT/$1.log"
  done
}

aninhado() {
  local r e k envs=(vm-nativo vm-docker host-docker)
  preparar 1
  docker pause vcd-vm2 >/dev/null      # a segunda VM não participa: fica parada
  for r in $(seq "$REPS"); do
    k=$(( (r - 1) % 3 ))
    for e in "${envs[@]:k}" "${envs[@]:0:k}"; do
      echo "$(date +%T) r$r $e: projeto 1 e memória (load $(cut -d' ' -f1 /proc/loadavg))"
      p1 "$e" "$r" | anonimizar >> "$OUT/$e.log"
      mem "$e" "$r" >> "$OUT/$e.log"
      [[ $e == host-docker ]] || (( r > REPS_IOZONE )) || { echo "$(date +%T) r$r $e: IOzone"; ioz "$e" "$r"; }
    done
  done
  docker unpause vcd-vm2 >/dev/null
}

migracao() {
  preparar 1; preparar 2
  vm 1 'docker swarm init --advertise-addr 10.10.0.1 --data-path-addr 10.10.0.1 >/dev/null 2>&1 || true'
  if [[ $(vm 2 'docker info -f "{{.Swarm.LocalNodeState}}"') != active ]]; then
    vm 2 "docker swarm join --advertise-addr 10.10.0.2 --data-path-addr 10.10.0.2 --token $(vm 1 'docker swarm join-token -q worker') 10.10.0.1:2377"
  fi
  vm 1 'docker service rm mig >/dev/null 2>&1; docker node update --availability drain no2 >/dev/null
        docker service create --quiet --detach=false --name mig --no-resolve-image -e SERVER_MODE=1 -p 5201:5201 vcd-bench:1.0 >/dev/null
        docker node update --availability active no2 >/dev/null'
  # medido no nó gestor: tempo até a nova tarefa estar "Running" no outro nó e interrupção vista na porta publicada
  cat <<'M' | vm 1 'cat > ~/vcd/migrar.sh'
set -u
for i in $(seq 1 10); do
  origem=$(docker service ps mig --filter desired-state=running --format '{{.Node}}' | head -1)
  destino=no1; [ "$origem" = no1 ] && destino=no2
  docker node update --availability active $destino >/dev/null; sleep 5
  : > /tmp/porta
  ( while :; do if timeout 0.5 bash -c '</dev/tcp/10.10.0.1/5201' 2>/dev/null; then s=1; else s=0; fi
      echo "$(date +%s.%N) $s" >> /tmp/porta; sleep 0.05; done ) & sonda=$!
  sleep 2; t0=$(date +%s.%N)
  docker node update --availability drain $origem >/dev/null
  until [ "$(docker service ps mig --filter desired-state=running --format '{{.Node}} {{.CurrentState}}' | awk -v d=$destino '$1==d && $2=="Running"' | wc -l)" = 1 ]; do sleep 0.1; done
  t1=$(date +%s.%N); sleep 8; kill $sonda; wait $sonda 2>/dev/null
  fora=$(awk -v t0="$t0" '$1>=t0 { if ($2==0) { if (!ini) ini=ant; fim=$1; aberto=1 } else if (aberto) { d=$1-ini; if (d>max) max=d; ini=0; aberto=0 } ant=$1 } $1<t0{ant=$1} END{printf "%.2f", max+0}' /tmp/porta)
  awk -v i=$i -v o=$origem -v d=$destino -v a=$t0 -v b=$t1 -v f=$fora 'BEGIN{printf "RESULT,swarm-%s-%s,%d,migracao,tempo_s,%.2f,s\n", o, d, i, b-a; printf "RESULT,swarm-%s-%s,%d,migracao,indisponivel_s,%s,s\n", o, d, i, f}'
  docker node update --availability active $origem >/dev/null
done
M
  vm 1 'bash ~/vcd/migrar.sh' | tee "$OUT/migracao.log"
  vm 1 'docker service rm mig >/dev/null'
}

{ ambiente 2>&1 | anonimizar; echo "### VM"; vm 1 'uname -r; nproc; free -h; docker --version'; } > "$OUT/environment.txt"
for e in "${ETAPAS[@]}"; do "$e"; done
echo "Feito: resultados em $OUT"
