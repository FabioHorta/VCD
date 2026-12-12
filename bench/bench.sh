#!/usr/bin/env bash
# Benchmark suite (CPU, memória, ficheiros, rede) — corre igual no host,
# num container local ou num container na cloud.
#
# Cada resultado é emitido numa linha CSV no stdout com o prefixo RESULT,
# para poder ser recolhido tanto de ficheiros como de logs da cloud:
#   RESULT,<label>,<rep>,<test>,<metric>,<value>,<unit>
#
# Variáveis de ambiente:
#   LABEL         nome da configuração (ex.: host, docker-default, aci-1cpu)
#   REPS          repetições de cada teste            (default 5)
#   DURATION      segundos por teste CPU/fio/iperf     (default 20)
#   THREADS       threads do teste multi-thread        (default nproc)
#   TESTS         lista: cpu,p1,mem,ram,fileio,net,inet,stress (default: todos)
#   REP_INICIAL   número da primeira repetição         (default 1)
#   P1_*          parâmetros do teste p1, ver bench_p1
#   FIO_DIR       diretório para os ficheiros do fio   (default: diretório atual)
#   FIO_SIZE      tamanho do ficheiro fio              (default 1G)
#   IPERF_SERVER  host do servidor iperf3 (vazio = salta teste de rede)
#   IPERF_PORT    porta                                (default 5201)
#   UDP_BW        débito do teste UDP do iperf3        (default 1G)
#   SERVER_MODE   1 = arranca só como servidor iperf3 e fica à espera
set -uo pipefail
export LC_ALL=C   # ponto decimal no awk/printf, independente do locale (pt_PT usa vírgula)

LABEL=${LABEL:-host}
REPS=${REPS:-5}
REP_INICIAL=${REP_INICIAL:-1}
DURATION=${DURATION:-20}
THREADS=${THREADS:-$(nproc)}
TESTS=${TESTS:-cpu,p1,mem,ram,fileio,net,inet,stress}
FIO_DIR=${FIO_DIR:-$PWD}
FIO_SIZE=${FIO_SIZE:-1G}
IPERF_SERVER=${IPERF_SERVER:-}
IPERF_PORT=${IPERF_PORT:-5201}

if [[ "${SERVER_MODE:-0}" == "1" ]]; then
  echo "iperf3 server a escutar na porta $IPERF_PORT"
  exec iperf3 -s -p "$IPERF_PORT"
fi

# Escreve uma medição: emit <rep> <teste> <métrica> <valor> <unidade>. Como: `echo` de uma linha CSV no stdout;
# um teste falhado deixa o valor vazio ou "null", que o summarize.py não conta (nunca 0).
emit() { echo "RESULT,$LABEL,$1,$2,$3,$4,$5"; }
# O teste foi pedido em TESTS? Como: procura ",nome," na lista separada por vírgulas.
has()  { [[ ",$TESTS," == *",$1,"* ]]; }
# Números de threads a testar: 1 e THREADS, sem repetir quando THREADS=1 (senão cada repetição
# corria duas vezes a mesma configuração e inflava o n).
lista_threads() { echo 1; [[ "$THREADS" == 1 ]] || echo "$THREADS"; }

for v in REPS DURATION THREADS REP_INICIAL; do
  [[ ${!v} =~ ^[1-9][0-9]*$ ]] || { echo "ERRO: $v tem de ser um inteiro positivo (é '${!v}')" >&2; exit 2; }
done

# Ficheiros temporários do fio: nomes exclusivos desta execução, apagados mesmo se for interrompida.
FIO_TMP=()
limpar_tmp() { [[ ${#FIO_TMP[@]} -eq 0 ]] || rm -f -- "${FIO_TMP[@]}"; }
trap limpar_tmp EXIT
trap 'exit 130' INT TERM
# Cria um ficheiro novo em FIO_DIR e devolve o caminho em $TMP_FIO (nunca reutiliza um ficheiro existente).
novo_tmp() {
  TMP_FIO=$(mktemp "$FIO_DIR/vcd-fio.XXXXXXXX") || { echo "ERRO: não é possível escrever em $FIO_DIR" >&2; exit 1; }
  FIO_TMP+=("$TMP_FIO")
}

# Diretório do cgroup v2 deste processo (/sys/fs/cgroup se não se conseguir determinar).
cgroup_proprio() {
  local p; p=$(awk -F: '$1 == 0 {print $3}' /proc/self/cgroup 2>/dev/null)
  [[ -n $p && -d /sys/fs/cgroup$p ]] && echo "/sys/fs/cgroup${p%/}" || echo /sys/fs/cgroup
}

# Com afinidade a poucos CPUs (até 8), regista o núcleo físico e a frequência máxima de cada um: num CPU
# híbrido é o que distingue um P-core de um E-core.
cpus_usados() {
  local lista c d n=0 s="" parte
  lista=$(awk '/^Cpus_allowed_list/{print $2}' /proc/self/status)
  for parte in ${lista//,/ }; do
    for c in $(seq "${parte%-*}" "${parte#*-}"); do
      d=/sys/devices/system/cpu/cpu$c; n=$((n + 1)); (( n <= 8 )) || return 0
      s+="cpu$c:nucleo=$(cat "$d/topology/core_id" 2>/dev/null):max_kHz=$(cat "$d/cpufreq/cpuinfo_max_freq" 2>/dev/null) "
    done
  done
  echo "### cpus_usados=$s"
}

# Cabeçalho do log: CPU, memória, limites e versões, para cada resultado se poder interpretar sozinho.
# Como: lê /proc (cpuinfo, meminfo) e os limites do próprio cgroup em /sys/fs/cgroup.
info() {
  echo "### LABEL=$LABEL date=$(date -Is) kernel=$(uname -r)"
  echo "### cpu=$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs) nproc=$(nproc)"
  echo "### mem_total_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo)"
  # limites cgroup v2 do PRÓPRIO cgroup (num container é a raiz; no nativo é o scope ou a sessão)
  local cg; cg=$(cgroup_proprio)
  [[ -f $cg/cpu.max ]]    && echo "### cgroup_cpu.max=$(cat "$cg/cpu.max")"
  [[ -f $cg/memory.max ]] && echo "### cgroup_memory.max=$(cat "$cg/memory.max")"
  [[ -f $cg/cpuset.cpus.effective ]] && echo "### cgroup_cpuset=$(cat "$cg/cpuset.cpus.effective")"
  # cgroup v1 (ex.: Azure Container Instances)
  [[ -f /sys/fs/cgroup/cpu/cpu.cfs_quota_us ]] &&
    echo "### cgroup_v1_cpu.cfs=$(cat /sys/fs/cgroup/cpu/cpu.cfs_quota_us) $(cat /sys/fs/cgroup/cpu/cpu.cfs_period_us)"
  # afinidade efetiva e topologia visível
  echo "### cpus_allowed=$(awk '/^Cpus_allowed_list/{print $2}' /proc/self/status)"
  echo "### threads_por_core=$(cat /sys/devices/system/cpu/cpu0/topology/thread_siblings_list 2>/dev/null || echo desconhecido)"
  cpus_usados
  echo "### fs=$(df -PT "$FIO_DIR" | awk 'NR==2{print $2" "$1}')"
  echo "### sysbench=$(sysbench --version) fio=$(fio --version) iperf3=$(iperf3 --version | head -1)"
}

# Contadores de throttling do próprio cgroup, no fim: mostra se a quota travou o teste.
info_fim() {
  local f
  for f in "$(cgroup_proprio)/cpu.stat" /sys/fs/cgroup/cpu/cpu.stat; do
    [[ -f $f ]] && { echo "### cpu.stat $(grep -E '^(nr_|throttled)' "$f" | tr '\n' ' ')"; return; }
  done
}

# CPU: eventos/s com 1 thread e com todas. Como: sysbench calcula números primos até 20000.
bench_cpu() {
  local r=$1 eps
  for t in $(lista_threads); do
    eps=$(sysbench cpu --cpu-max-prime=20000 --threads="$t" --time="$DURATION" run |
          awk -F: '/events per second/{gsub(/ /,"",$2); print $2}')
    emit "$r" cpu "events_per_sec_t$t" "$eps" ev/s
  done
}

# Memória: débito de leitura e escrita (blocos de 1 MiB) e acesso aleatório (4 KiB).
# Como: sysbench percorre um buffer em RAM; o `sed` tira o valor em MiB/s do texto.
bench_mem() {
  local r=$1 out
  for op in read write; do
    for t in $(lista_threads); do
      out=$(sysbench memory --memory-block-size=1M --memory-total-size=100G \
              --memory-oper=$op --threads="$t" --time="$DURATION" run)
      emit "$r" mem "${op}_MiBps_t$t" \
        "$(sed -nE 's/.*\(([0-9.]+) MiB\/sec\).*/\1/p' <<<"$out")" MiB/s
    done
  done
  # latência de acesso aleatório (blocos pequenos)
  out=$(sysbench memory --memory-block-size=4K --memory-total-size=100G \
          --memory-access-mode=rnd --memory-oper=read --threads=1 --time="$DURATION" run)
  emit "$r" mem rnd4k_read_MiBps_t1 \
    "$(sed -nE 's/.*\(([0-9.]+) MiB\/sec\).*/\1/p' <<<"$out")" MiB/s
}

# Corre o fio com saída JSON; se falhar, mostra o erro no log (em vez de o esconder) e devolve 1.
fio_json() {
  local out err rc
  err=$(mktemp)
  out=$(fio "$@" --output-format=json 2>"$err"); rc=$?
  if [[ $rc != 0 ]]; then
    echo "### ERRO fio ($rc): $(head -3 "$err" | tr '\n' ' ')" >&2; rm -f "$err"; return 1
  fi
  rm -f "$err"
  # o fio pode escrever avisos antes do JSON
  sed -n '/^{/,$p' <<<"$out"
}

# Uma medição de disco: fio_one <rep> <nome> <padrão> <bloco> <profundidade>.
# Como: fio com libaio e O_DIRECT (sem a page cache do kernel); o jq lê débito, IOPS e latência do JSON.
fio_one() {
  local r=$1 name=$2 rw=$3 bs=$4 qd=$5 f=$6 j
  j=$(fio_json --name="$name" --filename="$f" --size="$FIO_SIZE" \
          --rw="$rw" --bs="$bs" --iodepth="$qd" --ioengine=libaio --direct=1 \
          --runtime="$DURATION" --time_based --group_reporting) || return 0
  local dir; [[ $rw == *read* ]] && dir="read" || dir="write"
  emit "$r" fileio "${name}_MiBps" "$(jq -r ".jobs[0].$dir.bw_bytes/1048576" <<<"$j")" MiB/s
  emit "$r" fileio "${name}_iops"  "$(jq -r ".jobs[0].$dir.iops" <<<"$j")" IOPS
  emit "$r" fileio "${name}_lat_us" "$(jq -r ".jobs[0].$dir.clat_ns.mean/1000" <<<"$j")" us
}

# Disco: sequencial em blocos de 1 MiB e aleatório em blocos de 4 KiB, leitura e escrita.
bench_fileio() {
  local r=$1 f
  novo_tmp; f=$TMP_FIO
  fio_one "$r" seqread   read      1M 16 "$f"
  fio_one "$r" seqwrite  write     1M 16 "$f"
  fio_one "$r" randread  randread  4k 32 "$f"
  fio_one "$r" randwrite randwrite 4k 32 "$f"
  rm -f -- "$f"
}

# iperf3 com até 3 tentativas, porque numa rede real (Wi-Fi) um teste pode falhar de forma intermitente.
# Como: `iperf3 -J` devolve JSON; se trouxer .error regista-o no log e repete, só a tentativa válida conta.
iperf_json() {
  local j t
  for t in 1 2 3; do
    j=$(iperf3 -c "$IPERF_SERVER" -p "$IPERF_PORT" -t "$DURATION" -J "$@" 2>/dev/null)
    [[ -n "$j" ]] && ! jq -e '.error' <<<"$j" >/dev/null 2>&1 && { echo "$j"; return; }
    echo "### iperf3 $* tentativa $t falhou: $(jq -r '.error // "sem resposta"' <<<"$j" 2>/dev/null)" >&2
    sleep 3
  done
  echo '{}'
}

# Rede: TCP nos dois sentidos, retransmissões, RTT, jitter e perda UDP contra IPERF_SERVER.
# Como: espera que o servidor responda e corre iperf3 normal, com -R (sentido inverso) e com -u (UDP).
bench_net() {
  local r=$1 j
  [[ -z "$IPERF_SERVER" ]] && { echo "### net: IPERF_SERVER vazio, a saltar"; return; }
  for _ in $(seq 1 30); do iperf3 -c "$IPERF_SERVER" -p "$IPERF_PORT" -t 1 >/dev/null 2>&1 && break; sleep 2; done
  j=$(iperf_json)
  emit "$r" net tcp_Mbps    "$(jq -r '.end.sum_received.bits_per_second/1e6' <<<"$j")" Mbit/s
  emit "$r" net tcp_retrans "$(jq -r '.end.sum_sent.retransmits' <<<"$j")" count
  # RTT médio do lado emissor (ICMP pode estar bloqueado na cloud; usa-se o RTT TCP)
  emit "$r" net tcp_rtt_us "$(jq -r '[.end.streams[]?.sender.mean_rtt // empty] | if length > 0 then add / length else null end' <<<"$j")" us
  j=$(iperf_json -R)
  emit "$r" net tcp_rev_Mbps "$(jq -r '.end.sum_received.bits_per_second/1e6' <<<"$j")" Mbit/s
  # UDP: jitter e perda (por omissão a 1 Gbit/s; UDP_BW para redes reais, ex. 100M em Wi-Fi)
  j=$(iperf_json -u -b "${UDP_BW:-1G}")
  emit "$r" net udp_jitter_ms "$(jq -r '.end.sum.jitter_ms' <<<"$j")" ms
  emit "$r" net udp_loss_pct  "$(jq -r '.end.sum.lost_percent' <<<"$j")" %
}

# --- testes do projeto 1 (VMs Proxmox/VMware): comandos, durações e ordem iguais aos do script
# usado nesse projeto (benchmarks_vcd.py, que não está neste repositório)
#   CPU   sysbench cpu --cpu-max-prime=20000 --threads=1|2                      (P1_DURATION, 600 s)
#   mem   sysbench memory --memory-block-size=1K --memory-total-size=100T --memory-oper=write --threads=2
#   disco fio 128M, bs=1M, ioengine=sync, direct=1, iodepth=1, read e write      (P1_DISK_DURATION, 60 s)
P1_DURATION=${P1_DURATION:-$DURATION}
P1_DISK_DURATION=${P1_DISK_DURATION:-$DURATION}
P1_PAUSE=${P1_PAUSE:-0}          # segundos entre execuções (5 no projeto 1)
P1_TESTS=${P1_TESTS:-cpu_1_thread cpu_2_threads memoria disco_leitura disco_escrita}

# Uma medição do projeto 1: p1_one <teste> <rep>. Como: sysbench (CPU, memória) e fio (disco) com os
# argumentos acima; o awk, o sed e o jq extraem o valor.
p1_one() {
  local t=$1 r=$2 j rw f=${P1_FILE:-}
  case $t in
    cpu_1_thread|cpu_2_threads)
      local n=1; [[ $t == cpu_2_threads ]] && n=2
      emit "$r" projeto1 "cpu_t${n}_evps" "$(sysbench cpu --cpu-max-prime=20000 --threads=$n --time="$P1_DURATION" \
        --events=0 run | awk -F: '/events per second/{print $2+0}')" ev/s ;;
    memoria)
      emit "$r" projeto1 mem_MiBps "$(sysbench memory --memory-block-size=1K --memory-total-size=100T \
        --memory-oper=write --threads=2 --time="$P1_DURATION" --events=0 run |
        sed -nE 's/.*\(([0-9.]+) MiB\/sec\).*/\1/p')" MiB/s ;;
    disco_leitura|disco_escrita)
      rw="read"; [[ $t == disco_escrita ]] && rw="write"
      j=$(fio_json --name=medicao --filename="$f" --size=128M --rw=$rw --bs=1M --ioengine=sync --direct=1 \
            --numjobs=1 --iodepth=1 --time_based --runtime="$P1_DISK_DURATION") || return 0
      emit "$r" projeto1 "disk_${rw}_MiBps" "$(jq -r ".jobs[0].$rw.bw_bytes/1048576" <<<"$j")" MiB/s
      emit "$r" projeto1 "disk_${rw}_lat_ms" "$(jq -r ".jobs[0].$rw.lat_ns.mean/1e6" <<<"$j")" ms ;;
  esac
}

# Testes do projeto 1, teste a teste, com REPS repetições seguidas de cada um e pausa entre execuções.
# Como: uma passagem de escrita do fio cria primeiro o ficheiro de 128 MiB usado nos testes de disco.
bench_p1() {
  local t r
  novo_tmp; P1_FILE=$TMP_FIO
  fio --name=preparacao --filename="$P1_FILE" --size=128M --rw=write --bs=1M \
      --ioengine=sync --direct=1 >/dev/null || echo "### ERRO: preparação do ficheiro fio falhou" >&2
  for t in $P1_TESTS; do
    for r in $(seq "$REP_INICIAL" $((REP_INICIAL + REPS - 1))); do
      echo "### $t rep $r $(date +%T)"
      p1_one "$t" "$r"
      sleep "$P1_PAUSE"
    done
  done
  rm -f -- "$P1_FILE"
}

# RAM: débito STREAM com 1 e N instâncias e verificação de erros de memória.
# Como: `stress-ng --stream` (arrays maiores que a cache L3); o awk soma as taxas das instâncias.
bench_ram() {
  local r=$1 out
  command -v stress-ng >/dev/null || { echo "### ram: stress-ng não instalado, a saltar"; return; }
  for t in $(lista_threads); do
    out=$(stress-ng --stream "$t" --timeout "${DURATION}s" 2>&1)
    emit "$r" ram "stream_read_MBps_t$t"  "$(awk '/memory rate:/{for(i=1;i<=NF;i++) if($i=="read/sec,") {s+=$(i-2); n++}} END{if (n) print s}' <<<"$out")" MB/s
    emit "$r" ram "stream_write_MBps_t$t" "$(awk '/memory rate:/{for(i=1;i<=NF;i++) if($i=="write/sec,") {s+=$(i-2); n++}} END{if (n) print s}' <<<"$out")" MB/s
  done
  # escreve padrões em 512 MiB (no stress-ng >= 0.20, --vm-bytes é o total dos workers) e confirma que se lêem iguais (0 = RAM sem erros)
  out=$(stress-ng --vm 4 --vm-bytes 512M --verify --timeout "${DURATION}s" 2>&1)
  emit "$r" ram verify_failed "$(awk '/failed:/{print $NF+0; exit}' <<<"$out")" count
}

# Mediana dos números recebidos no stdin. Como: `sort -n` e o awk escolhe o do meio.
median() { sort -n | awk '{v[NR]=$1} END{if (NR) print v[int((NR+1)/2)]}'; }

# Internet: download, upload, latência e DNS contra um servidor público de teste de velocidade.
# Como: os tempos e débitos vêm do próprio curl (-w speed_download, time_connect, time_namelookup).
bench_inet() {
  local r=$1 url=https://speed.cloudflare.com v amostras
  command -v curl >/dev/null || { echo "### inet: curl não instalado, a saltar"; return; }
  v=$(curl -sf -o /dev/null --max-time 120 -w '%{speed_download}' "$url/__down?bytes=50000000") &&
    emit "$r" inet download_Mbps "$(awk -v b="$v" 'BEGIN{print b*8/1e6}')" Mbit/s
  v=$(head -c 25000000 /dev/zero | curl -sf -o /dev/null --max-time 120 -w '%{speed_upload}' --data-binary @- "$url/__up") &&
    emit "$r" inet upload_Mbps "$(awk -v b="$v" 'BEGIN{print b*8/1e6}')" Mbit/s
  # mediana de 7 ligações TCP (sem o tempo de resolução DNS, medido à parte)
  amostras=$(for _ in 1 2 3 4 5 6 7; do
    v=$(curl -sf -o /dev/null --max-time 10 -w '%{time_connect} %{time_namelookup}' "$url/__down?bytes=0") && echo "$v"
  done)
  emit "$r" inet tcp_latency_ms "$(awk 'NF{print ($1-$2)*1000}' <<<"$amostras" | median)" ms
  emit "$r" inet dns_ms "$(awk 'NF{print $2*1000}' <<<"$amostras" | median)" ms
}

# Stress: satura um recurso de cada vez (CPU, memória, disco, trocas de contexto, sockets, fork).
# Como: stress-ng escreve as métricas em YAML e o awk converte os bogo-ops/s em linhas RESULT.
bench_stress() {
  local r=$1 y
  command -v stress-ng >/dev/null || { echo "### stress: stress-ng não instalado, a saltar"; return; }
  y=$(mktemp)
  local -a S=(
    "cpu|--cpu $THREADS --cpu-method matrixprod"
    "vm|--vm 2 --vm-bytes 512M"
    "hdd|--hdd 2 --hdd-bytes 512M --temp-path $FIO_DIR"
    "switch|--switch $THREADS"
    "sock|--sock 2"
    "fork|--fork $THREADS"
  )
  for e in "${S[@]}"; do
    local name=${e%%|*} args=${e#*|}
    echo "### stress $name ($args)"
    # shellcheck disable=SC2086
    stress-ng $args --timeout "${DURATION}s" --metrics-brief --yaml "$y" >/dev/null 2>&1
    awk -v r="$r" -v L="$LABEL" '
      /stressor:/ {s=$NF}
      /bogo-ops-per-second-real-time:/ {printf "RESULT,%s,%s,stress,%s_bogops,%s,bogo-ops/s\n", L, r, s, $NF}
    ' "$y"
  done
  rm -f "$y"
}

info
has p1 && bench_p1     # tem ordem própria, fora do ciclo das repetições
for r in $(seq "$REP_INICIAL" $((REP_INICIAL + REPS - 1))); do
  echo "### rep $r $(date +%T)"
  has cpu    && bench_cpu "$r"
  has mem    && bench_mem "$r"
  has ram    && bench_ram "$r"
  has fileio && bench_fileio "$r"
  has net    && bench_net "$r"
  has inet   && bench_inet "$r"
  has stress && bench_stress "$r"
done
info_fim
echo "### done $(date -Is)"
