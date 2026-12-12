#!/usr/bin/env bash
# Benchmark e stress de GPU via OpenCL (clpeak) — Intel Arc e NVIDIA com a mesma ferramenta.
# Corre no host (sudo apt install clpeak clinfo intel-opencl-icd) ou na imagem vcd-gpu.
#
# Linhas emitidas:  RESULT,<label>,<rep>,gpu,<intel|nvidia>_<métrica>,<valor>,<unidade>
#                   RESULT,<label>-<tag>,<janela>,gputhermal,...   (stress sustentado)
#                   RESULT,<label>-<tag>-burn-<janela>,1,gpuburn,...   (carga máxima contínua)
# Variáveis: LABEL, REPS (3), GPU_TESTS ("peak,stress", + burn), SUSTAIN (120 s), GPU_FILTER (intel ou nvidia; todas)
set -uo pipefail
export LC_ALL=C   # ponto decimal no awk/printf, independente do locale (pt_PT usa vírgula)
LABEL=${LABEL:-host}
REPS=${REPS:-3}
GPU_TESTS=${GPU_TESTS:-peak,stress}
SUSTAIN=${SUSTAIN:-120}
GPU_FILTER=${GPU_FILTER:-}

[[ -w /etc/ld.so.cache ]] && ldconfig 2>/dev/null   # libs NVIDIA montadas do host
command -v clpeak >/dev/null || { echo "### gpu: clpeak não instalado"; exit 0; }

# Lista as GPUs como "plataforma dispositivo nome". Como: awk sobre a saída de `clinfo -l` (OpenCL).
devices() {
  clinfo -l 2>/dev/null | awk '
    /Platform #/ {p=$0; sub(/.*Platform #/,"",p); p=p+0}
    /Device #/   {d=$0; sub(/.*Device #/,"",d); n=d; d=d+0; sub(/^[0-9]+: */,"",n); print p, d, n}'
}

# Fabricante (nvidia, intel ou gpu) a partir do nome. Como: expressão regular do próprio bash.
tag_of() { [[ "$1" =~ NVIDIA|GeForce|RTX ]] && echo nvidia || { [[ "$1" =~ Intel|Arc ]] && echo intel || echo gpu; }; }

# Converte o texto do clpeak em linhas RESULT: parse_clpeak <label> <rep> <tag>.
# Como: o awk guarda a secção atual e fica com o máximo entre as larguras vetoriais testadas.
parse_clpeak() {
  awk -v L="$1" -v R="$2" -v T="$3" '
    function out(m, v, u) { printf "RESULT,%s,%s,gpu,%s_%s,%s,%s\n", L, R, T, m, v, u }
    /Global memory bandwidth/      {sec="mem_GBps"; u="GB/s"; next}
    /Single-precision compute/     {sec="sp_GFLOPS"; u="GFLOPS"; next}
    /Half-precision compute/       {sec="hp_GFLOPS"; u="GFLOPS"; next}
    /Double-precision compute/     {sec="dp_GFLOPS"; u="GFLOPS"; next}
    /Integer compute Fast 24bit/   {sec="int24_GIOPS"; u="GIOPS"; next}
    /Integer compute/              {sec="int_GIOPS"; u="GIOPS"; next}
    /Transfer bandwidth/           {sec="xfer"; next}
    /Kernel launch latency/        {split($0, a, ":"); out("launch_latency_us", a[2]+0, "us"); sec=""; next}
    /[Nn]o .* support|Skipped/     {sec=""; next}
    sec != "" && /:/ {
      split($0, a, ":"); k=a[1]; gsub(/^[ \t]+|[ \t]+$/, "", k); v=a[2]+0
      if (sec == "xfer") {
        if (k == "enqueueWriteBuffer") out("h2d_GBps", v, "GB/s")
        else if (k == "enqueueReadBuffer") out("d2h_GBps", v, "GB/s")
      } else if (!(sec in mx) || v > mx[sec]) { mx[sec]=v; un[sec]=u }
    }
    END { for (s in mx) out(s, mx[s], un[s]) }'
}

# Estado da GPU neste instante, em linhas RESULT: telemetria <tag> <label> <teste>.
# Como: nvidia-smi na NVIDIA; na Intel só há a frequência, lida do /sys do driver i915/xe.
telemetria() {
  local f
  if [[ $1 == nvidia ]]; then
    nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,clocks.sm,power.draw,memory.used \
      --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ' | awk -F, -v P="RESULT,$2,1,$3" '{
        split("util_pct temp_C clock_MHz power_W vram_MiB", m, " "); split("% C MHz W MiB", u, " ")
        for (i = 1; i <= NF; i++) print P "," m[i] "," $i "," u[i] }'
  else
    f=$(ls /sys/class/drm/card*/gt_cur_freq_mhz /sys/class/drm/card*/device/tile0/gt0/freq0/cur_freq 2>/dev/null | head -1)
    [[ -n $f ]] && echo "RESULT,$2,1,$3,clock_MHz,$(cat "$f"),MHz"
  fi
}

# Carga máxima contínua durante SUSTAIN segundos: burn <plataforma> <dispositivo> <tag>.
# Como: 3 ciclos de clpeak em paralelo para não haver pausas (`timeout` acaba-os todos ao mesmo
# tempo), com telemetria a cada 5 s.
burn() {
  local t0 t
  echo "### gpu burn $3: ${SUSTAIN}s"
  t0=$(date +%s)
  for _ in 1 2 3; do
    while t=$(( SUSTAIN + t0 - $(date +%s) )); (( t > 0 )); do
      timeout "$t" clpeak -p "$1" -d "$2" --compute-sp >/dev/null 2>&1
    done &
  done
  while t=$(( $(date +%s) - t0 )); (( t < SUSTAIN )); do
    sleep 5
    telemetria "$3" "$(printf '%s-%s-burn-t+%04ds' "$LABEL" "$3" $(( $(date +%s) - t0 )))" gpuburn
  done
  wait
}

# Valores de pico (GFLOPS, memória, transferências, latência), REPS vezes: peak <plataforma> <dispositivo> <tag>.
# Como: clpeak com todos os testes; double só na NVIDIA (na Arc integrada é emulado e demora >10 min).
peak() {
  local r; local -a dp=(); [[ $3 == nvidia ]] && dp=(--compute-dp)
  for r in $(seq "$REPS"); do
    echo "### gpu peak $3 rep $r $(date +%T)"
    clpeak -p "$1" -d "$2" --global-bandwidth --compute-sp --compute-hp "${dp[@]}" \
           --compute-integer --transfer-bandwidth --kernel-latency 2>&1 | parse_clpeak "$LABEL" "$r" "$3"
  done
}

# Desempenho ao longo de SUSTAIN segundos: sustained <plataforma> <dispositivo> <tag>.
# Como: repete o teste single-precision do clpeak e junta a cada medição a telemetria desse instante.
sustained() {
  local t0 g lab
  echo "### gpu stress $3 ${SUSTAIN}s"
  t0=$(date +%s)
  while (( $(date +%s) - t0 < SUSTAIN )); do
    g=$(clpeak -p "$1" -d "$2" --compute-sp 2>/dev/null | parse_clpeak x x x | awk -F, '/sp_GFLOPS/{print $6}')
    lab=$(printf '%s-%s-t+%03ds' "$LABEL" "$3" $(( $(date +%s) - t0 )))
    echo "RESULT,$lab,1,gputhermal,sp_GFLOPS,${g:-nan},GFLOPS"
    telemetria "$3" "$lab" gputhermal
  done
}

mapfile -t DEVS < <(devices | while read -r d; do [[ -z $GPU_FILTER || $(tag_of "$d") == "$GPU_FILTER" ]] && echo "$d"; done)
[[ ${#DEVS[@]} -eq 0 ]] && { echo "### gpu: nenhuma GPU OpenCL visível (clinfo -l)"; exit 0; }
for d in "${DEVS[@]}"; do echo "### gpu: plataforma ${d%% *} dispositivo $(cut -d' ' -f2 <<<"$d"): ${d#* * } [$(tag_of "$d")]"; done

for d in "${DEVS[@]}"; do
  read -r p dv name <<<"$d"; tag=$(tag_of "$name")
  [[ ",$GPU_TESTS," == *",peak,"* ]]   && peak "$p" "$dv" "$tag"
  [[ ",$GPU_TESTS," == *",burn,"* ]]   && burn "$p" "$dv" "$tag"
  [[ ",$GPU_TESTS," == *",stress,"* ]] && sustained "$p" "$dv" "$tag"
done
echo "### done gpu $(date -Is)"
