#!/bin/bash
# Play Nosgoth (Community Mod) on the Mac:
#   1. Windows Steam in the background (signed in)
#   2. mod update: tools/update_mod.py (does what the mod launcher does)
#   3. tools/nlaunch: Steam auth ticket -> nosgoth.exe -steam -eims=<ticket>
#   4. tools/watch_game.sh: records CPU/memory/GPU (logs/perf-summary.txt), then shuts
#      down Steam and Wine when the game closes (KEEP_STEAM=1 keeps Steam running)
# Graphics: DXVK + KosmicKrisp (DirectX 9 -> Vulkan -> Metal); DXVK_HUD= hides the FPS counter.
# The default build prepares new effects in the background (dxvk/async, from Sikarugir); DXVK=1 uses
# the official build, which freezes the game while it prepares them.
# DXVK=0 ./play.sh uses Wine's own DirectX 9 -> OpenGL converter instead (half the frame rate).
# SHARE_LOGS=1 ./play.sh also records the network calls and, when the game closes, writes a log without
# personal details to share/ (tools/share_log.py), to give to others. The game runs slower.
# Display: borderless at the main screen's size (tools/set_display.py); KEEP_DISPLAY=1 leaves the
# game's own display settings alone.
cd "$(dirname "$0")"
ROOT="$PWD"
source ./env.sh
STEAM="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
GAME="$STEAM/steamapps/common/Nosgoth"
CONN="$STEAM/logs/connection_log.txt"
mkdir -p logs
if ! pgrep -f 'Steam.steam\.exe' >/dev/null; then
  echo "Starting Steam in the background..."
  N0=$(wc -l < "$CONN" 2>/dev/null || echo 0)
  nohup ./steam.sh -silent >/dev/null 2>&1 &
  for i in $(seq 1 150); do
    tail -n +$((N0+1)) "$CONN" 2>/dev/null | grep -q 'Logged On' && break
    sleep 1
  done
  sleep 3
fi
python3 tools/update_mod.py "$GAME" 2>&1 | tee logs/update.log || { echo "Mod update failed; see logs/update.log"; exit 1; }
[ "${PIPESTATUS[0]}" = 0 ] || { echo "Mod update failed; see logs/update.log"; exit 1; }
cmp -s tools/nlaunch/nlaunch.exe "$GAME/nlaunch.exe" || cp tools/nlaunch/nlaunch.exe "$GAME/nlaunch.exe"
INI="$WINEPREFIX/drive_c/users/$USER/Documents/My Games/Nosgoth/BCMPGame/Config/BCMPSystemSettings.ini"
if [ "${KEEP_DISPLAY:-0}" != 1 ] && [ -f "$INI" ]; then
  read -r SW SH < <(osascript -l JavaScript -e 'ObjC.import("AppKit"); const f = $.NSScreen.screens.objectAtIndex(0).frame.size; f.width + " " + f.height')
  python3 tools/set_display.py "$INI" "${SW:-0}" "${SH:-0}" || echo "(display settings left as they were)"
fi
cd "$GAME"
# dinput8=n,b: load the mod's loader (Binaries/Win32/dinput8.dll) instead of Wine's own dinput8
export WINEDLLOVERRIDES="dinput8=n,b;gameoverlayrenderer,gameoverlayrenderer64=d"
D3D9="Binaries/Win32/d3d9.dll"
export DXVK="${DXVK:-async}"
if [ "$DXVK" != 0 ]; then
  SRC="$ROOT/dxvk/d3d9.dll"
  [ "$DXVK" = async ] && SRC="$ROOT/dxvk/async/d3d9.dll"
  cmp -s "$SRC" "$D3D9" || cp "$SRC" "$D3D9"
  export WINEDLLOVERRIDES="d3d9=n;$WINEDLLOVERRIDES"
  # Wine opens libMoltenVK.dylib by name; ours (tools/vkshim) passes everything to KosmicKrisp
  export DYLD_LIBRARY_PATH="$ROOT/kosmickrisp"
  export DXVK_HUD="${DXVK_HUD-fps}" DXVK_LOG_PATH=none   # none: log to logs/game.log only
elif cmp -s "$ROOT/dxvk/d3d9.dll" "$D3D9" || cmp -s "$ROOT/dxvk/async/d3d9.dll" "$D3D9"; then
  rm "$D3D9"
fi
if [ "${SHARE_LOGS:-0}" = 1 ]; then
  export SHARE_LOGS WINEDEBUG="${WINEDEBUG:+$WINEDEBUG,}+timestamp,+winsock"
  echo "Recording a log to share; it will be in ~/Games/Nosgoth/share/ after you quit the game."
fi
# +fps: Wine prints the frame rate to logs/game.log every 1.5 s (watch_game.sh records it)
export WINEDEBUG="${WINEDEBUG:+$WINEDEBUG,}+fps"
# any arguments to play.sh are passed on to the game (e.g. play.sh -nosound)
# (not started with nohup: macOS removes DYLD_LIBRARY_PATH from programs in /usr/bin and their children)
(trap '' HUP; exec wine nlaunch.exe "$@") > "$ROOT/logs/game.log" 2>&1 < /dev/null &
disown
nohup bash "$ROOT/tools/watch_game.sh" > "$ROOT/logs/watch.log" 2>&1 &
disown
echo "Nosgoth starting... (logs: ~/Games/Nosgoth/logs/)"
