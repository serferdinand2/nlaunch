#!/bin/bash
# Let Steam restore its own steamwebhelper.exe (removes the wrapper), then stop.
cd "$(dirname "$0")"
source ./env.sh
D="$WINEPREFIX/drive_c/Program Files (x86)/Steam/bin/cef/cef.win64"
wineserver -k 2>/dev/null; sleep 1
rm -f "$D/steamwebhelper.exe" "$D/steamwebhelper_real.exe"
mkdir -p logs
wine "C:\\Program Files (x86)\\Steam\\steam.exe" -silent > logs/steam-repair.log 2>&1 &
for i in $(seq 1 300); do
  [ "$(stat -f %z "$D/steamwebhelper.exe" 2>/dev/null || echo 0)" -gt 3000000 ] && break
  sleep 1
done
sleep 3; wineserver -k; sleep 1
ls -la "$D/steamwebhelper.exe"
