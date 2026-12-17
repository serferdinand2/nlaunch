#!/bin/bash
# build.sh [destination]: builds Nosgoth.app (default /Applications/Nosgoth.app) from Nosgoth.applescript,
# with the icon from your own copy of Nosgoth.exe
set -e
cd "$(dirname "$0")"
APP="${1:-/Applications/Nosgoth.app}"
EXE="../../prefix/drive_c/Program Files (x86)/Steam/steamapps/common/Nosgoth/Binaries/Win32/Nosgoth.exe"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
python3 -I - "$EXE" "$T/icon.png" <<'PY'
# the 256x256 icon is stored in the program file as a PNG of its own
import struct, sys
d = open(sys.argv[1], "rb").read()
best, i = b"", d.find(b"\x89PNG\r\n\x1a\n")
while i >= 0:
    e = d.find(b"IEND\xaeB`\x82", i) + 8
    if struct.unpack_from(">II", d, i + 16) == (256, 256) and e - i > len(best):
        best = d[i:e]
    i = d.find(b"\x89PNG\r\n\x1a\n", i + 8)
open(sys.argv[2], "wb").write(best)
PY
mkdir "$T/Nosgoth.iconset"
for s in 16 32 128 256; do
  sips -z $s $s "$T/icon.png" --out "$T/Nosgoth.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$T/icon.png" --out "$T/Nosgoth.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$T/Nosgoth.iconset" -o "$T/Nosgoth.icns"
osacompile -o "$T/Nosgoth.app" Nosgoth.applescript
R="$T/Nosgoth.app/Contents"; PB=/usr/libexec/PlistBuddy
rm -f "$R/Resources/applet.icns" "$R/Resources/Assets.car"
cp "$T/Nosgoth.icns" "$R/Resources/Nosgoth.icns"
$PB -c "Delete :CFBundleIconName" "$R/Info.plist" 2>/dev/null || true
set_key() { $PB -c "Set :$1 $2" "$R/Info.plist" 2>/dev/null || $PB -c "Add :$1 string $2" "$R/Info.plist"; }
set_key CFBundleIconFile Nosgoth
set_key CFBundleIdentifier local.nosgoth.launcher
set_key CFBundleName Nosgoth
set_key CFBundleShortVersionString 1.0
# macOS asks on behalf of this app when the game uses these; without the text it would stop the game
set_key NSMicrophoneUsageDescription "Nosgoth uses the microphone for voice chat."
set_key NSDocumentsFolderUsageDescription "Nosgoth keeps its settings in the Documents folder."
codesign --force -s - "$T/Nosgoth.app"
if [ -e "$APP" ]; then
  [ "$($PB -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null)" = local.nosgoth.launcher ] || { echo "$APP exists and isn't ours"; exit 1; }
  rm -rf "$APP"
fi
ditto "$T/Nosgoth.app" "$APP"
echo "Built $APP"
