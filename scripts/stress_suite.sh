#!/usr/bin/env bash
# Suite de testes de stress a containers Docker.
# Uso:  scripts/stress_suite.sh [cenário ...]      (sem argumentos: todos)
#
#       scripts/stress_suite.sh lista              (nome e descrição de cada um)
# Cada cenário é uma função s_<nome>, com a explicação ao lado.
#
# Variáveis: REPS (3), D (15 s por medição), SUSTAIN (180), DENSITY ("10 50 100"), BLKDEV (auto),
#            P_CPU/E_CPU/LPE_CPU (1/12/20), SHARES_CPUS (2-5), LIMIT_CPUS e LIMIT_MEM (vítima do isolamento),
#            LOAD_LEVELS: cargas do underload (tipos de scripts/carga.sh; idle = sem carga). RAPIDO=1: ensaio curto.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

# nome|descrição (o painel mostra um botão por linha)
CENARIOS=(
  "underload|Benchmarks sob carga de CPU, memória, disco e GPU"
  "cpuramp|Rampa de CPU: 1 worker até todos os CPUs"
  "cpuset|Núcleos P / E / LP-E"
  "cpulimit|Limite --cpus de 0.5 a 8"
  "shares|--cpu-shares 1024 vs 512"
  "oom|Limite de memória / OOM"
  "pids|--pids-limit (fork storm)"
  "iothrottle|Limite de I/O"
  "netpar|Rede: 1 a 16 streams"
  "isolation|Isolamento (vizinho ruidoso)"
  "density|Densidade: muitos containers parados"
  "thermal|Carga sustentada (térmico)"
)
[[ ${1:-} == lista ]] && { printf '%s\n' "${CENARIOS[@]}"; exit 0; }
SCEN=("$@"); [[ ${#SCEN[@]} -eq 0 ]] && SCEN=("${CENARIOS[@]%%|*}")
for s in "${SCEN[@]}"; do   # validar os nomes antes de gastar tempo a medir
  [[ " ${CENARIOS[*]%%|*} " == *" $s "* ]] || { echo "cenário desconhecido: $s (ver: $0 lista)"; exit 1; }
done

source scripts/comum.sh
exigir_imagem "$BENCH_IMAGE"; verificar_disco
export REPS=${REPS:-3} D=${D:-15} SUSTAIN=${SUSTAIN:-180}
NCPU=$(nproc)
P_CPU=${P_CPU:-1}; E_CPU=${E_CPU:-12}; LPE_CPU=${LPE_CPU:-20}
BLKDEV=${BLKDEV:-$(disco_base)}
BOGO='/bogo-ops-per-second-real-time:/{s+=$NF} END{if (NR) print s+0}'   # awk: soma os bogo-ops/s do YAML do stress-ng

# Escreve uma medição: emit <label> <rep> <teste> <métrica> <valor> <unidade>.
# Como: uma linha CSV com o prefixo RESULT, que o summarize.py e o painel sabem ler.
emit() { echo "RESULT,$1,$2,$3,$4,$5,$6"; }
say()  { echo "### $*"; }   # linha informativa no log

# Corre stress-ng num container: sng "<args do docker run>" <args do stress-ng...>
# Como: no fim lê os contadores do próprio cgroup v2 (cpu.stat, memory.events, pids.events) e
# devolve "BOGO <ops/s> THR <períodos estrangulados> OOM <kills> PIDMAX <recusas>".
sng() {
  local dargs=$1; shift
  # shellcheck disable=SC2086
  container --rm -e BOGO="$BOGO" $dargs --entrypoint sh "$BENCH_IMAGE" -c "
    stress-ng $* --timeout ${D}s --metrics-brief --yaml /tmp/y >/dev/null 2>&1
    b=\$(awk \"\$BOGO\" /tmp/y)
    t=\$(awk '/^nr_throttled/{print \$2}' /sys/fs/cgroup/cpu.stat 2>/dev/null)
    o=\$(awk '/^oom_kill /{print \$2}' /sys/fs/cgroup/memory.events 2>/dev/null)
    p=\$(awk '/^max /{print \$2}' /sys/fs/cgroup/pids.events 2>/dev/null)
    echo BOGO \$b THR \${t:-0} OOM \${o:-0} PIDMAX \${p:-0}"
}
# Extrai um campo da resposta do sng (ex.: field OOM). Como: awk procura o nome e imprime o valor seguinte.
field() { awk -v k="$1" '{for(i=1;i<NF;i++) if($i==k) print $(i+1)}'; }

# ---------------------------------------------------------------- cenários
# Benchmarks completos com o sistema sob carga (idle é a referência).
# Como: carga.sh põe o PC sob stress enquanto um container sem limites corre o bench.sh.
s_underload() {
  local lvl
  for lvl in ${LOAD_LEVELS:-idle cpu50 cpu100 mem io gpu all}; do
    say "carga de fundo: $lvl"
    if [[ $lvl != idle ]]; then
      scripts/carga.sh "$lvl" || { say "carga $lvl não disponível neste PC, a saltar"; continue; }
      sleep 8   # deixar a carga estabilizar
    fi
    container --rm --network "$REDE" -v /data -e LABEL="carga-$lvl" -e REPS -e DURATION="$D" \
      -e TESTS=cpu,mem,fileio,net -e IPERF_SERVER="$IPERF" "$BENCH_IMAGE"
    scripts/carga.sh parar
  done
}

# Escalabilidade: 1 até N workers de CPU, em container e (extremos) no nativo.
# Como: `stress-ng --cpu K` e soma dos bogo-ops/s; mostra o efeito dos núcleos P/E e do hyper-threading.
s_cpuramp() {
  for k in $(printf "%s\n" 1 2 4 6 8 12 16 "$NCPU" | awk -v n="$NCPU" '$1 <= n' | sort -nu); do
    for r in $(seq "$REPS"); do
      b=$(sng "" --cpu "$k" --cpu-method matrixprod | field BOGO)
      lab=$(printf 'workers-%02d' "$k")
      emit "$lab" "$r" cpuramp total_bogops "$b" bogo-ops/s
      emit "$lab" "$r" cpuramp per_worker_bogops "$(awk -v b="$b" -v k="$k" 'BEGIN{print b/k}')" bogo-ops/s
    done
  done
  command -v stress-ng >/dev/null || return   # a parte nativa precisa do stress-ng no host
  for k in 1 "$NCPU"; do
    for r in $(seq "$REPS"); do
      y=$(mktemp)
      stress-ng --cpu "$k" --cpu-method matrixprod --timeout "${D}s" --metrics-brief --yaml "$y" >/dev/null 2>&1
      emit "$(printf 'nativo-%02d' "$k")" "$r" cpuramp total_bogops \
        "$(awk "$BOGO" "$y")" bogo-ops/s
      rm -f "$y"
    done
  done
}

# Compara um núcleo P, um E e um LP-E. Como: --cpuset-cpus fixa o container num só CPU (cpuset.cpus).
# CPUs que não existam neste PC são saltados (ver a topologia com `lscpu -e=CPU,CORE,MAXMHZ`).
s_cpuset() {
  for pair in "P:$P_CPU" "E:$E_CPU" "LPE:$LPE_CPU"; do
    (( ${pair#*:} < NCPU )) || { say "CPU ${pair#*:} não existe, a saltar ${pair%%:*}"; continue; }
    for r in $(seq "$REPS"); do
      b=$(sng "--cpuset-cpus=${pair#*:}" --cpu 1 --cpu-method matrixprod | field BOGO)
      emit "core-${pair%%:*}" "$r" cpuset bogops_1worker "$b" bogo-ops/s
    done
  done
}

# O limite --cpus é cumprido? Como: carga em todos os CPUs com quota 0.5 a 8 (cpu.max) e leitura de
# nr_throttled, o número de períodos em que o kernel parou o container por esgotar a quota.
s_cpulimit() {
  for c in 0.5 1 2 4 8; do
    for r in $(seq "$REPS"); do
      o=$(sng "--cpus=$c" --cpu "$NCPU" --cpu-method matrixprod)
      emit "cpus-$c" "$r" cpulimit total_bogops "$(field BOGO <<<"$o")" bogo-ops/s
      emit "cpus-$c" "$r" cpulimit bogops_per_cpu "$(awk -v b="$(field BOGO <<<"$o")" -v c="$c" 'BEGIN{print b/c}')" bogo-ops/s
      emit "cpus-$c" "$r" cpulimit nr_throttled "$(field THR <<<"$o")" periods
    done
  done
}

# Tempo de CPU (µs) que um container já recebeu. Como: usage_usec do cpu.stat do seu cgroup.
usage() { docker exec "$1" awk '/^usage_usec/{print $2}' /sys/fs/cgroup/cpu.stat; }

# Divisão do CPU em contenção com --cpu-shares 1024 vs. 512 (esperado 2:1, cpu.weight).
# Como: os dois nos MESMOS núcleos com o dobro dos workers; compara o tempo de CPU numa janela comum.
s_shares() {
  local a=vcd-shares-1024-$VCD_RUN b=vcd-shares-512-$VCD_RUN
  local cpus=${SHARES_CPUS:-2-5}; (( NCPU < 6 )) && cpus=0-$((NCPU > 4 ? 3 : NCPU - 1))
  for r in $(seq "$REPS"); do
    for w in 1024 512; do
      container -d --name "vcd-shares-$w-$VCD_RUN" --cpu-shares=$w --cpuset-cpus="$cpus" \
        --entrypoint stress-ng "$BENCH_IMAGE" --cpu 8 --cpu-method matrixprod --timeout 0 >/dev/null
    done
    sleep 3
    a0=$(usage "$a"); b0=$(usage "$b")
    sleep "$D"
    a1=$(usage "$a"); b1=$(usage "$b")
    docker rm -f "$a" "$b" >/dev/null
    awk -v r="$r" -v a=$((a1 - a0)) -v b=$((b1 - b0)) -v d="$D" 'BEGIN{
      printf "RESULT,shares-1024,%s,shares,cpu_cores_used,%.3f,cores\n", r, a/1e6/d
      printf "RESULT,shares-512,%s,shares,cpu_cores_used,%.3f,cores\n", r, b/1e6/d
      printf "RESULT,shares-ratio,%s,shares,ratio_1024_over_512,%.3f,x\n", r, (b>0)?a/b:0 }'
  done
}

# O que acontece ao passar o limite de memória. Como: aloca 256/448/640 MiB com --memory=512m e
# sem swap, e conta as mortes do OOM killer em memory.events.
s_oom() {
  for mb in 256 448 640; do
    for r in $(seq "$REPS"); do
      o=$(sng "--memory=512m --memory-swap=512m" --vm 1 --vm-bytes "${mb}M" --vm-keep)
      emit "alloc-${mb}M" "$r" oom oom_kills "$(field OOM <<<"$o")" count
      emit "alloc-${mb}M" "$r" oom bogops "$(field BOGO <<<"$o")" bogo-ops/s
    done
  done
}

# Contenção de um fork storm. Como: `stress-ng --fork` com e sem --pids-limit=64 (pids.max);
# pids.events conta as criações de processos recusadas.
s_pids() {
  for lim in none 64; do
    da=""; [[ $lim != none ]] && da="--pids-limit=$lim"
    for r in $(seq "$REPS"); do
      o=$(sng "$da" --fork 32 --fork-max 16)
      emit "pids-$lim" "$r" pids fork_bogops "$(field BOGO <<<"$o")" bogo-ops/s
      emit "pids-$lim" "$r" pids limit_hits "$(field PIDMAX <<<"$o")" count
    done
  done
}

# Os limites de disco são cumpridos? Como: fio sequencial com --device-read/write-bps,
# que o Docker escreve em io.max para o disco indicado em BLKDEV.
s_iothrottle() {
  say "iothrottle em $BLKDEV"
  docker volume create --label "vcd=$VCD_RUN" "vcd-io-$VCD_RUN" >/dev/null
  for lim in none 200mb 50mb; do
    da="-v vcd-io-$VCD_RUN:/data"
    [[ $lim != none ]] && da+=" --device-read-bps=$BLKDEV:$lim --device-write-bps=$BLKDEV:$lim"
    for rw in read write; do
      for r in $(seq "$REPS"); do
        # shellcheck disable=SC2086
        v=$(container --rm $da --entrypoint sh "$BENCH_IMAGE" -c "
          fio --name=t --directory=/data --size=1G --rw=$rw --bs=1M --iodepth=16 --ioengine=libaio \
              --direct=1 --runtime=$D --time_based --output-format=json 2>/dev/null |
          jq -r '.jobs[0].$rw.bw_bytes/1048576'")
        emit "io-$lim" "$r" iothrottle "seq${rw}_MiBps" "$v" MiB/s
      done
    done
  done
}

# Débito entre containers com vários fluxos TCP. Como: `iperf3 -P 1|4|8|16` através da bridge vcdnet.
s_netpar() {
  for p in 1 4 8 16; do
    for r in $(seq "$REPS"); do
      v=$(container --rm --network "$REDE" --entrypoint sh "$BENCH_IMAGE" -c \
        "iperf3 -c $IPERF -t $D -P $p -J | jq -r '.end.sum_received.bits_per_second/1e6'")
      emit "$(printf 'streams-%02d' "$p")" "$r" netpar tcp_Mbps "$v" Mbit/s
    done
  done
}

# Uma medição na vítima, limitada a 2 CPUs e 4 GB: victim <cpu|mem|io|net>.
# Como: sysbench, fio ou iperf3 num container, devolvendo só o número (awk/sed/jq).
victim() {
  local base=(container --rm --cpus="$LIMIT_CPUS" --memory="$LIMIT_MEM" --network "$REDE" --entrypoint sh "$BENCH_IMAGE" -c)
  case $1 in
    cpu) "${base[@]}" "sysbench cpu --threads=$LIMIT_CPUS --time=$D run | awk -F: '/events per second/{print \$2+0}'" ;;
    mem) "${base[@]}" "sysbench memory --memory-block-size=1M --memory-total-size=100G --threads=$LIMIT_CPUS --time=$D run | sed -nE 's/.*\\(([0-9.]+) MiB\\/sec\\).*/\\1/p'" ;;
    io)  "${base[@]}" "fio --name=t --directory=/data --size=512M --rw=randread --bs=4k --iodepth=32 --ioengine=libaio --direct=1 --runtime=$D --time_based --output-format=json 2>/dev/null | jq -r '.jobs[0].read.iops'" ;;
    net) "${base[@]}" "iperf3 -c $IPERF -t $D -J | jq -r '.end.sum_received.bits_per_second/1e6'" ;;
  esac
}

# Matriz vítima x vizinho: quanto perde um container quando outro satura o CPU, a memória, o disco ou a rede.
# Como: a vítima mede-se sozinha (none) e depois com um container stress-ng ao lado.
s_isolation() {
  local par nb carga v r
  declare -A UNIT=([cpu]=ev/s [mem]=MiB/s [io]=IOPS [net]=Mbit/s)
  for par in none: cpu:cpu100 vm:mem hdd:io sock:sock; do      # nome nos resultados : tipo de carga.sh
    nb=${par%%:*}; carga=${par#*:}
    [[ -z $carga ]] || { scripts/carga.sh "$carga"; sleep 3; }
    for v in cpu mem io net; do
      for r in $(seq "$REPS"); do
        emit "vizinho-$nb" "$r" isolation "victim_$v" "$(victim "$v")" "${UNIT[$v]}"
      done
    done
    scripts/carga.sh parar
  done
}

# Custo de ter muitos containers parados. Como: arranca N alpine com `sleep`, cronometra e divide
# a descida de MemAvailable (/proc/meminfo) por N.
s_density() {
  docker pull -q alpine:3.20 >/dev/null
  for n in ${DENSITY:-10 50 100}; do
    before=$(awk '/MemAvailable/{print $2}' /proc/meminfo)
    t0=$(date +%s%N)
    for _ in $(seq "$n"); do
      container -d --label vcd-densidade alpine:3.20 sleep 3600 >/dev/null
    done
    t1=$(date +%s%N); sleep 5
    after=$(awk '/MemAvailable/{print $2}' /proc/meminfo)
    lab=$(printf 'containers-%03d' "$n")
    emit "$lab" 1 density total_start_s "$(awk -v a="$t0" -v b="$t1" 'BEGIN{print (b-a)/1e9}')" s
    emit "$lab" 1 density start_ms_per_container "$(awk -v a="$t0" -v b="$t1" -v n="$n" 'BEGIN{print (b-a)/1e6/n}')" ms
    emit "$lab" 1 density mem_MiB_per_container "$(awk -v a="$before" -v b="$after" -v n="$n" 'BEGIN{print (a-b)/1024/n}')" MiB
    docker ps -aq --filter "label=vcd=$VCD_RUN" --filter label=vcd-densidade | xargs -r docker rm -f >/dev/null
  done
}

# Carga total sustentada, para ver o throttling térmico.
# Como: janelas seguidas de 10 s de stress-ng, com a frequência média lida de /proc/cpuinfo.
s_thermal() {
  local w=$((SUSTAIN / 10))
  container --rm -e BOGO="$BOGO" --entrypoint sh "$BENCH_IMAGE" -c "
    for i in \$(seq $w); do
      stress-ng --cpu 0 --cpu-method matrixprod --timeout 10s --metrics-brief --yaml /tmp/y >/dev/null 2>&1 &
      sleep 5   # a frequência lê-se a meio da janela, com a carga ligada (depois de parar não vale)
      mhz=\$(awk '/cpu MHz/{s+=\$4;n++} END{printf \"%.0f\", s/n}' /proc/cpuinfo)
      wait
      b=\$(awk \"\$BOGO\" /tmp/y)
      printf 'RESULT,t+%03ds,1,thermal,bogops,%s,bogo-ops/s\n' \$((i*10)) \$b
      printf 'RESULT,t+%03ds,1,thermal,avg_MHz,%s,MHz\n' \$((i*10)) \$mhz
    done"
}

# ---------------------------------------------------------------- execução
nova_execucao stress
echo "disco dos limites de I/O: $BLKDEV" >> "$OUT/environment.txt"
IPERF=$(servidor_iperf)      # para underload, netpar e isolation
for s in "${SCEN[@]}"; do
  echo ">>> $s"
  { say "cenário $s $(date +%T)"; "s_$s"; say "done $s"; } 2>&1 | tee "$OUT/$s.log"
done
resumir
