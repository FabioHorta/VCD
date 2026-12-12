#!/usr/bin/env bash
# Rede "para fora": iperf3 entre DUAS máquinas físicas na mesma rede (como Louro [4], D1<->D2).
# O tráfego atravessa a placa de rede e o router, ao contrário do teste local (loopback/bridge).
#
# 1) No OUTRO PC (servidor):
#      scripts/net_lan.sh servidor            iperf3 nativo   (sudo apt install iperf3)
#      scripts/net_lan.sh servidor docker     iperf3 em container, portas publicadas (-p)
#    Firewall: abrir a porta 5201 TCP e UDP (Linux: sudo ufw allow 5201). Windows: ver README.
# 2) No PC DE TESTE (cliente):
#      scripts/net_lan.sh cliente <IP-do-servidor> [etiqueta]
#    A etiqueta só identifica o tipo de servidor nos resultados (nativo, docker, wsl...).
#
#    REPS (5)  DURATION (20 s)  UDP_BW (100M)  CONFIGS ("nativo bridge hostnet")
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/comum.sh
PORT=${IPERF_PORT:-5201}

# Servidor: mostra os IPs desta máquina e fica à escuta.
# Como: `exec` troca este script pelo iperf3 -s (nativo ou em container), por isso Ctrl-C para-o.
servidor() {
  echo "Endereços desta máquina (usar no cliente):"
  ip -4 -br addr 2>/dev/null | awk '$1 !~ /^(lo|docker|veth|br-)/ {sub(/\/.*/, "", $3); if ($3) print "  " $3}'
  if [[ ${1:-nativo} == docker ]]; then
    exigir_imagem "$BENCH_IMAGE"
    exec docker run --rm --label vcd -p "$PORT:$PORT/tcp" -p "$PORT:$PORT/udp" \
      -e SERVER_MODE=1 -e IPERF_PORT="$PORT" "$BENCH_IMAGE"
  fi
  exigir_programa iperf3
  exec iperf3 -s -p "$PORT"
}

# Estado da rede antes de medir. Como: sinal e débito negociado do Wi-Fi com `iw`, latência com `ping`.
estado_rede() {
  echo "servidor=$SRV_TYPE udp_bw=$UDP_BW"; local d
  for d in /sys/class/net/*/wireless; do
    [[ -d $d ]] && iw dev "$(basename "$(dirname "$d")")" link 2>/dev/null | grep -vE 'Connected|SSID'
  done || true
  ping -c 10 -q "$SRV" | tail -2 || true
}

# Uma repetição numa configuração: medir <nativo|bridge|hostnet> <label> <rep>.
# Como: o mesmo bench.sh (TESTS=net) no host, atrás da bridge com NAT, ou com --network host;
# é montado no container para os dois lados usarem a mesma versão.
medir() {
  local -a v=(LABEL="$2" TESTS=net REPS=1 REP_INICIAL="$3" DURATION="$DURATION" UDP_BW="$UDP_BW" IPERF_SERVER="$SRV" IPERF_PORT="$PORT")
  local -a d=(container --rm -v "$PWD/bench/bench.sh:/usr/local/bin/bench.sh:ro")
  local x; for x in "${v[@]}"; do d+=(-e "$x"); done
  case $1 in
    nativo)  env "${v[@]}" bash bench/bench.sh ;;
    bridge)  "${d[@]}" "$BENCH_IMAGE" ;;
    hostnet) "${d[@]}" --network host "$BENCH_IMAGE" ;;
    *) echo "config desconhecida: $1"; return 1 ;;
  esac
}

# Cliente: corre as configurações alternadas, REPS vezes, para a variação do canal afetar todas por igual.
cliente() {
  SRV=${1:?uso: scripts/net_lan.sh cliente <IP-do-servidor> [etiqueta]}
  SRV_TYPE=${2:-nativo}
  export REPS=${REPS:-5} DURATION=${DURATION:-20}; UDP_BW=${UDP_BW:-100M}
  exigir_imagem "$BENCH_IMAGE"; exigir_programa iperf3
  iperf3 -c "$SRV" -p "$PORT" -t 1 >/dev/null || { echo "servidor $SRV:$PORT não responde (firewall?)"; exit 1; }
  local r c label
  nova_execucao lan "-srv$SRV_TYPE"
  estado_rede | anonimizar | tee -a "$OUT/environment.txt"
  for r in $(seq 1 "$REPS"); do
    for c in ${CONFIGS:-nativo bridge hostnet}; do
      label="lan-$c-srv$SRV_TYPE"
      echo ">>> $label rep $r"
      medir "$c" "$label" "$r" 2>&1 | tee -a "$OUT/$c.log"
      sleep 5
    done
  done
  resumir
  column -s, -t "$OUT/summary.csv"
}

case ${1:-} in
  servidor) servidor "${2:-}" ;;
  cliente)  cliente "${2:-}" "${3:-}" ;;
  *) sed -n '2,15p' "$0"; exit 1 ;;
esac
