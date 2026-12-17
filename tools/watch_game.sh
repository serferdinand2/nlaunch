#!/bin/bash
# Started in the background by play.sh while Nosgoth runs:
#  1. Every 3 s records the game's CPU, its two busiest threads, its memory (same number as
#     Activity Monitor's "Memory" column), GPU load, frame rate (from the +fps output of
#     Wine or tools/vkshim in logs/game.log) and the current map to logs/perf.csv;
#     averages and peaks go to logs/perf-summary.txt when the game closes, and are added to
#     logs/perf-history.txt to compare sessions.
#     CPU is in % of one core (100 = one core fully busy; the Mac has 10).
#     With PROFILE=1: once you have been in the menu or on a map for 45 s (the game stutters then), takes a 5 s CPU profile of the game
#     (logs/sample-<wine|dxvk>-<n>-<map>.txt, at most 3 per session) to show where its CPU time goes.
#  2. When the game and nlaunch have exited, shuts down Windows Steam and Wine,
#     so nothing stays running. Start with KEEP_STEAM=1 to leave Steam running.
cd "$(dirname "$0")/.."
source ./env.sh
OUT=logs/perf.csv
SUM=logs/perf-summary.txt
running() { ps -Ao pid=,command= | grep -i -E "$1" | grep -v grep | awk '{print $1}' | head -1; }

NT=""; rm -f logs/nettop.log
if [ "${SHARE_LOGS:-0}" = 1 ]; then   # bytes sent to and received from game servers, every second
  nettop -n -x -L 0 -s 1 -J time,state,bytes_in,bytes_out 2>/dev/null > >(grep --line-buffered -E '[:.](10455|7777)[^0-9]' > logs/nettop.log) &
  NT=$!
fi
G=""
for i in $(seq 1 90); do               # wait up to ~3 minutes for the game window process
  G=$(running 'win32.nosgoth\.exe')
  [ -n "$G" ] && break
  [ -z "$(running 'nlaunch\.exe')" ] && [ "$i" -gt 5 ] && break
  sleep 2
done

if [ -n "$G" ]; then
  LAUNCH="$WINEPREFIX/drive_c/users/$USER/Documents/My Games/Nosgoth/BCMPGame/Logs/Launch.log"
  SAMPLED=" "; NS=0
  [ "${DXVK:-0}" != 0 ] && MODE=dxvk || MODE=wine
  rm -f logs/sample-"$MODE"-*.txt
  echo "seconds,cpu_pct,busiest_thread_pct,second_thread_pct,memory_mb,gpu_pct,fps,map" > "$OUT"
  T0=$(date +%s)
  while kill -0 "$G" 2>/dev/null; do
    CPU=$(ps -o %cpu= -p "$G" 2>/dev/null | tr -d ' ')
    read -r T1 T2 < <(ps -M -o %cpu= -p "$G" 2>/dev/null | awk 'NR>1 {print $NF}' | sort -rn | head -2 | tr '\n' ' ')
    MEM=$(footprint -p "$G" 2>/dev/null | awk '/phys_footprint:/ {v=$2; if ($3=="GB") v*=1024; if ($3=="KB") v/=1024; printf "%.0f", v}')
    GPU=$(ioreg -r -d 1 -w 0 -c IOAccelerator 2>/dev/null | grep -o -E '"Device Utilization %"=[0-9]+' | head -1 | cut -d= -f2)
    FPS=$(tail -c 100000 logs/game.log 2>/dev/null | grep -a -o -E 'approx [0-9.]+fps' | tail -1 | grep -o -E '[0-9.]+')
    read -r MT MAP < <(tr -d '\r' < "$LAUNCH" 2>/dev/null | grep -E 'Log: LoadMap: ' | tail -1 | sed -nE 's/^\[([0-9]+)[.0-9]*\] Log: LoadMap: ([A-Za-z0-9_.:\/-]+).*/\1 \2/p')
    [[ "$MT" =~ ^[0-9]+$ ]] || { MT=0; MAP=""; }   # the map name comes from the game server: accept nothing else
    NOW=$(( $(date +%s) - T0 ))
    [ -n "$CPU" ] && echo "$NOW,$CPU,${T1:-0},${T2:-0},${MEM:-0},${GPU:-0},${FPS:-0},${MAP:-?}" >> "$OUT"
    if [ "${PROFILE:-0}" = 1 ] && [ "$NS" -lt 3 ]; then
      if [ -n "$MAP" ] && [ "$NOW" -ge $(( 10#$MT + 45 )) ] && [[ "$SAMPLED" != *" $MAP@$MT "* ]]; then
        NS=$((NS + 1)); SAMPLED="$SAMPLED$MAP@$MT "
        sample "$G" 5 -file "logs/sample-$MODE-$NS-${MAP//[^A-Za-z0-9_-]/_}.txt" >/dev/null 2>&1
      fi
    fi
    sleep 3
  done
  # skip the first 30 s (loading) for averages
  awk -F, 'NR>1 && $1>=30 {n++; for (i=2;i<=7;i++) {s[i]+=$i; if ($i>m[i]) m[i]=$i}
      if ($7>0 && tolower($8) !~ /frontend/ && $8 != "?") {k[$8]++; f[$8]+=$7; if (!(($8) in lo) || $7<lo[$8]) lo[$8]=$7}}
    END { if (!n) {print "game ran under 30 s, no summary"; exit}
      split("x,CPU (% of one core),busiest thread (%),2nd busiest thread (%),memory (MB),GPU load (%),FPS (whole session)", h, ",")
      printf "Nosgoth session: %d samples, %d min\n", n, n*3/60
      for (i=2;i<=7;i++) printf "  %-24s average %6.0f   peak %6.0f\n", h[i], s[i]/n, m[i]
      for (mp in k) printf "  FPS on %-17s average %6.1f   lowest %5.1f   (%d samples)\n", mp, f[mp]/k[mp], lo[mp], k[mp] }' "$OUT" > "$SUM"
  { date '+== %Y-%m-%d %H:%M'; [ "${DXVK:-0}" != 0 ] && echo "Graphics: DXVK ($DXVK)" || echo "Graphics: Wine (OpenGL)"; cat "$SUM"; echo; } >> logs/perf-history.txt
fi

while [ -n "$(running 'nlaunch\.exe')" ]; do sleep 2; done
if [ -n "$NT" ]; then
  kill "$NT" 2>/dev/null; sleep 1
  python3 -I tools/share_log.py 2>&1
fi
if [ "${KEEP_STEAM:-0}" != 1 ]; then
  timeout 30 wine 'C:\Program Files (x86)\Steam\steam.exe' -shutdown >/dev/null 2>&1
  for i in $(seq 1 20); do [ -z "$(running 'Steam.steam\.exe')" ] && break; sleep 2; done
  wineserver -k 2>/dev/null
  echo "$(date '+%H:%M:%S') game closed; Steam and Wine shut down"
fi
