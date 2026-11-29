#!/bin/bash
# Logs PCSX2 per-thread CPU use, GPU use and temperatures to a CSV while you play,
# for finding out why a game runs slow (see issue #23). Linux console only; needs
# procps `top` and, for the GPU columns, `nvidia-smi`. Run on the box:
#   scripts/statlog.sh [out.csv]        # default ~/stats-YYYY-MM-DD.csv, Ctrl+C to stop
#   setsid nohup scripts/statlog.sh >/dev/null 2>&1 < /dev/null &   # keep it running after logout
# One row about every 2.5 s. Columns:
#   ee_cpu   EE thread ("CPU Thread"): near 100 % means the CPU is the limit
#   vu_cpu   MTVU thread
#   gs_cpu   GS thread
#   gpu_util GPU use in %; near 100 % means the GPU is the limit
set -u

out=${1:-$HOME/stats-$(date +%F).csv}
[ -s "$out" ] || echo "time,game,ee_cpu,vu_cpu,gs_cpu,total_cpu,gpu_util,gpu_temp,gpu_mhz,cpu_temp" > "$out"
echo "Logging to $out (Ctrl+C to stop)" >&2

while true; do
  # The bracket keeps pgrep from matching this script's own command line.
  pid=$(pgrep -f '[p]csx2.*\.AppImage' | head -1)
  if [ -n "$pid" ]; then
    game=$(tr '\0' '\n' < "/proc/$pid/cmdline" | tail -1 | sed 's#.*/##; s/ (.*//; s/,//g')
    # Second top sample = CPU use over the last second (the first is since process start).
    read -r ee vu gs tot < <(top -H -b -n2 -d1 -p "$pid" | awk '
      /^top -/ { n++ }
      n == 2 && $1 ~ /^[0-9]+$/ {
        c = $9; t += c
        if ($12 == "CPU") ee = c; if ($12 == "MTVU") vu = c; if ($12 == "GS") gs = c
      }
      END { print ee + 0, vu + 0, gs + 0, t + 0 }')
  else
    game=none; ee=0; vu=0; gs=0; tot=0; sleep 1
  fi
  if command -v nvidia-smi >/dev/null; then
    gpu=$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,clocks.gr --format=csv,noheader,nounits | head -1 | tr -d ' ')
  else
    gpu=,,
  fi
  cpu_temp=$(( $(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1 || echo 0) / 1000 ))
  echo "$(date +%T),$game,$ee,$vu,$gs,$tot,$gpu,$cpu_temp" >> "$out"
  sleep 1
done
