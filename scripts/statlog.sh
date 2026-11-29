#!/bin/bash
# Logs PCSX2 per-thread CPU use, GPU use and temperatures to a CSV while you play,
# for finding out why a game runs slow (see issue #23). Linux console only; needs
# procps `top` and, for the GPU columns, `nvidia-smi`. Run on the box:
#   scripts/statlog.sh [out.csv]        # default ~/stats-YYYY-MM-DD.csv, Ctrl+C to stop
#   setsid nohup scripts/statlog.sh >/dev/null 2>&1 < /dev/null &   # keep it running after logout
#   scripts/statlog.sh --daily ~/BuzzParty/stats   # always-on: one file per day,
#       rows only while a game runs, files older than STATLOG_KEEP_DAYS (14) deleted.
#       Made for scripts/statlog.service.
# One row about every 2.5 s. Columns:
#   ee_cpu   EE thread ("CPU Thread"): near 100 % means the CPU is the limit
#   vu_cpu   MTVU thread
#   gs_cpu   GS thread
#   gpu_util GPU use in %; near 100 % means the GPU is the limit
set -u

header="time,game,ee_cpu,vu_cpu,gs_cpu,total_cpu,gpu_util,gpu_temp,gpu_mhz,cpu_temp"
daily_dir=
if [ "${1:-}" = "--daily" ]; then
  daily_dir=${2:?usage: statlog.sh --daily DIR}
  mkdir -p "$daily_dir"
  echo "Logging games to $daily_dir/stats-YYYY-MM-DD.csv" >&2
else
  out=${1:-$HOME/stats-$(date +%F).csv}
  [ -s "$out" ] || echo "$header" > "$out"
  echo "Logging to $out (Ctrl+C to stop)" >&2
fi
last_day=

while true; do
  # Only a process whose program is a PCSX2 AppImage, not a shell or ssh that
  # merely mentions one in its command line.
  pid=$(pgrep -f '^[^ ]*pcsx2[^ ]*\.AppImage( |$)' | head -1)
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
    game=none; ee=0; vu=0; gs=0; tot=0
    # Daily mode only logs games: wait quietly for the next one.
    if [ -n "$daily_dir" ]; then sleep 5; continue; fi
    sleep 1
  fi
  if [ -n "$daily_dir" ]; then
    day=$(date +%F)
    out=$daily_dir/stats-$day.csv
    [ -s "$out" ] || echo "$header" > "$out"
    if [ "$day" != "$last_day" ]; then
      find "$daily_dir" -name 'stats-*.csv' -mtime +"${STATLOG_KEEP_DAYS:-14}" -delete
      last_day=$day
    fi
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
