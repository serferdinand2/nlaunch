#!/bin/bash
# Applies the Rosetta fix to wow64cpu.dll in wine-stable/ (and in prefix/, if it exists already).
# Only for the exact file in Gcenx's Wine Stable 11.0_1; anything else is left alone.
set -e
cd "$(dirname "$0")"
ORIGINAL=cbbf4d054d5488e19d82ea24e7c280c3408ee43b00fce708d1b559acada9d21e
PATCHED=47564551b952cc656309e21fa37a5380a8939c2911c8b02964e12f47ac009c06
WINE="../../wine-stable/Wine Stable.app/Contents/Resources/wine/lib/wine/x86_64-windows/wow64cpu.dll"
sum() { shasum -a 256 "$1" | cut -d' ' -f1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
for DLL in "$WINE" ../../prefix/drive_c/windows/system32/wow64cpu.dll; do
  [ -f "$DLL" ] || continue
  case "$(sum "$DLL")" in
    "$PATCHED") echo "already patched: ${DLL#../../}"; continue ;;
    "$ORIGINAL") ;;
    *) echo "not the wow64cpu.dll this patch was made for, left alone: ${DLL#../../}" >&2; exit 1 ;;
  esac
  python3 patch_guard.py "$DLL" "$T/1.dll" >/dev/null
  python3 patch_guard2.py "$T/1.dll" "$T/2.dll" >/dev/null
  [ "$(sum "$T/2.dll")" = "$PATCHED" ] || { echo "unexpected result, nothing changed" >&2; exit 1; }
  [ -f "$DLL.original" ] || cp "$DLL" "$DLL.original"
  cp "$T/2.dll" "$DLL.new" && mv -f "$DLL.new" "$DLL"
  echo "patched: ${DLL#../../}"
done
