#!/usr/bin/env bash
# TESTAR TUDO, de uma vez, num só PC. Um teste de cada vez, para não interferirem.
#   p1         container 2 vCPU/4 GB e nativo, iguais às VMs do projeto 1   ~5h30
#   local      CPU, memória, disco, rede, internet: nativo + 6 configs      ~3h
#   geekbench  Geekbench 6 nativo vs. container                             ~1h
#   stress     12 cenários de stress e limites                              ~3h
#   gpu        Intel e NVIDIA, nativo vs. container vs. sob stress          ~45 min
#
#   RAPIDO=1 scripts/run_all.sh         ensaio com poucas repetições, só para ver tudo a funcionar
#   SKIP="p1 gpu" scripts/run_all.sh    saltar partes
#   CLOUD=1 scripts/run_all.sh          + Azure em paralelo (gasta crédito; requer `az login`)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
source scripts/comum.sh

# Espera por condições estáveis: ligado à corrente e bateria >= MIN_BATTERY (80%).
# Como: volta a ler os valores de 5 em 5 min; a carregar de quase 0% o portátil aquece e limita a CPU.
esperar_energia() {
  [[ -z "$(bateria)" ]] && return
  while [[ "$(corrente)" == 0 || "$(bateria)" -lt ${MIN_BATTERY:-80} ]]; do
    echo "== à espera: corrente=$(corrente) bateria=$(bateria)% (mínimo ${MIN_BATTERY:-80}%) $(date +%T)"; sleep 300
  done
}

# Corre uma parte, se não estiver em SKIP: parte <nome> <comando...>. Uma falha não impede as seguintes.
# Como: procura o nome na lista SKIP e guarda as partes que terminaram com erro em FALHAS.
FALHAS=
parte() {
  local nome=$1; shift
  [[ " ${SKIP:-} " == *" $nome "* ]] && { echo "== $nome: saltado"; return; }
  echo "== $nome ($(date +%T))"
  "$@" || FALHAS+=" $nome"
}

esperar_energia
powerprofilesctl set performance 2>/dev/null || echo "== AVISO: não foi possível fixar o modo performance"
echo "== build das imagens"; DOCKERHUB_USER='' scripts/build_push.sh || exit 1   # sem publicar

CLOUD_PID=
if [[ ${CLOUD:-0} == 1 ]]; then
  mkdir -p results/consola
  echo "== cloud em paralelo (registo em results/consola/cloud.txt)"
  { cloud/azure_aci.sh && cloud/azure_p1.sh; } > results/consola/cloud.txt 2>&1 & CLOUD_PID=$!
fi

parte p1        env P1_CONFIGS="docker-2cpu-4g nativo" scripts/p1_suite.sh
parte local     scripts/local_suite.sh
parte geekbench scripts/geekbench.sh
parte stress    scripts/stress_suite.sh
parte gpu       scripts/gpu_suite.sh

if [[ -n $CLOUD_PID ]]; then echo "== à espera da cloud..."; wait "$CLOUD_PID" || FALHAS+=" cloud"; fi
echo "== concluído: resultados em results/  (figuras: .venv/bin/python scripts/report_figs.py)"
[[ -z $FALHAS ]] || { echo "== partes com erro:$FALHAS"; exit 1; }
