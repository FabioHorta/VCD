#!/usr/bin/env bash
# Regista a carga de fundo (apps que não são o benchmark) enquanto um teste corre.
# Uso: scripts/bgload.sh <pasta_resultados> [pid_a_seguir]   (termina quando o pid termina)
# Escreve <pasta>/bgload.csv:  t, CPU% por grupo (100 = 1 núcleo), MEM% das apps, GPU SM% de outros processos
export LC_ALL=C
OUT=$1; WATCH=${2:-$PPID};
F="$OUT/bgload.csv"

# Soma a CPU e a memória dos processos por grupo (VS Code, Discord, Opera, outros, benchmark).
# Como: `top` em modo batch com 2 amostras; só a 2.ª conta, porque a 1.ª é a média desde o arranque.
cpu_por_grupo() {
  top -b -n 2 -d 2 -w 512 | awk '
    /^top -/ {n++}
    n == 2 && $1 ~ /^[0-9]+$/ {
      c = tolower($12)
      if (c ~ /sysbench|fio|stress-ng|iperf3|clpeak|geekbench|bench\.sh|gpu\.sh/) g = "bench"
      else if (c ~ /^code|electron.*code/) g = "vscode"
      else if (c ~ /discord/) g = "discord"
      else if (c ~ /opera/) g = "opera"
      else g = "outros"
      cpu[g] += $9; if (g != "bench" && g != "outros") mem += $10
    }
    END { printf "%.1f,%.1f,%.1f,%.1f,%.1f,%.1f", cpu["vscode"], cpu["discord"], cpu["opera"], cpu["outros"], cpu["bench"], mem }'
}

# Utilização da GPU NVIDIA por processos que não são o clpeak (0 se não houver GPU).
# Como: `nvidia-smi pmon` lista a ocupação por processo e o awk soma a coluna SM.
gpu_outros() {
  command -v nvidia-smi >/dev/null || { echo 0; return; }
  nvidia-smi pmon -c 1 -s u 2>/dev/null |
    awk '$1 ~ /^[0-9]+$/ && $NF !~ /clpeak/ && $4 ~ /^[0-9]+$/ {s += $4} END {print s + 0}'
}

echo "t,vscode_cpu,discord_cpu,opera_cpu,outros_cpu,benchmark_cpu,apps_mem_pct,gpu_sm_outros" > "$F"
# frequência média e temperatura máxima ao longo do teste, para se poder ver turbo e throttling
echo "t,freq_media_MHz,temp_max_C" > "$OUT/cpufreq.csv"
while kill -0 "$WATCH" 2>/dev/null; do
  linha=$(cpu_por_grupo)
  echo "$(date +%s),$linha,$(gpu_outros)" >> "$F"
  echo "$(date +%s),$(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null |
    awk '{s += $1; n++} END {if (n) printf "%.0f", s / n / 1000}'),$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null |
    awk '$1 > m {m = $1} END {if (NR) printf "%.0f", m / 1000}')" >> "$OUT/cpufreq.csv"
  sleep 10
done
