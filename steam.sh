#!/bin/bash
# Start Windows Steam for Nosgoth (Wine + the steamwebhelper wrapper from tools/swhwrap).
# Usage: ./steam.sh            -> Steam window
#        ./steam.sh -silent    -> Steam in the background (after first sign-in)
cd "$(dirname "$0")"
source ./env.sh
STEAM="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
WRAP="tools/swhwrap/steamwebhelper-wrapper.exe"
for d in "$STEAM"/bin/cef/cef.win64; do
  [ -d "$d" ] || continue
  size() { stat -f %z "$1" 2>/dev/null || echo 0; }
  # Valve's helper is ~7.5 MB, ours ~1.2 MB. A big steamwebhelper.exe means Steam put its original back.
  if [ "$(size "$d/steamwebhelper.exe")" -gt 3000000 ]; then
    mv -f "$d/steamwebhelper.exe" "$d/steamwebhelper_real.exe"
    echo "Valve helper moved to steamwebhelper_real.exe"
  fi
  if [ "$(size "$d/steamwebhelper_real.exe")" -le 3000000 ]; then
    echo "steamwebhelper_real.exe is missing or not Valve's: run ./repair-steam.sh first" >&2
    exit 1
  fi
  cmp -s "$WRAP" "$d/steamwebhelper.exe" || cp "$WRAP" "$d/steamwebhelper.exe"
done
export WINEDLLOVERRIDES="bcrypt=b;ncrypt=b;gameoverlayrenderer,gameoverlayrenderer64=d"
mkdir -p logs
exec wine "C:\\Program Files (x86)\\Steam\\steam.exe" -noverifyfiles -no-cef-sandbox -cef-disable-gpu -cef-disable-gpu-compositing "$@" > logs/steam.log 2>&1
