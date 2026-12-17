#!/bin/bash
# Run by Nosgoth.app: starts play.sh without a terminal and waits until the game is up.
# Writes the current step to logs/app-status.txt and "ok" or an error message to logs/app-result.txt.
# For testing the app without the game: NOSGOTH_PLAY (script to run), NOSGOTH_PROC (process to wait for).
cd "$(dirname "$0")/../.." || exit 1
export PATH="/Library/Frameworks/Python.framework/Versions/3.12/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export LANG="${LANG:-en_US.UTF-8}" USER="${USER:-$(id -un)}"
PLAY="${NOSGOTH_PLAY:-./play.sh}"
PROC="${NOSGOTH_PROC:-win32.nosgoth\\.exe}"
mkdir -p logs
status() { echo "$1" > logs/app-status.txt; }
finish() { echo "$1" > logs/app-result.txt; exit; }
up() { pgrep -if "$PROC" >/dev/null; }
rm -f logs/app-result.txt
status "Getting ready…"

up && finish "Nosgoth is already running."
for i in $(seq 1 90); do          # you just quit: wait until Steam and Wine have shut down
  pgrep -f 'tools/watch_game\.sh' >/dev/null || break
  status "Waiting for the last session to close…"; sleep 1
done

P=""
stop() {                          # Stop button: don't leave Steam running in the background
  kill "$P" 2>/dev/null; source ./env.sh
  wineserver -k 2>/dev/null
  finish "stopped"
}
trap stop TERM
"$PLAY" > logs/app.log 2>&1 < /dev/null &
P=$!
while kill -0 "$P" 2>/dev/null; do
  case "$(tail -1 logs/app.log)" in
    "Starting Steam"*) status "Starting Steam…" ;;
    Fetching*|"  "*)   status "Checking the mod for updates…" ;;
    *)                 status "Starting the game…" ;;
  esac
  sleep 1
done
wait "$P" || finish "Nosgoth didn't start. $(grep -v '^  ok' logs/app.log | tail -2 | tr '\n' ' ')"

status "Starting the game…"
for i in $(seq 1 60); do up && finish ok; sleep 1; done
finish "The game didn't open. Steam may need you to sign in: run ~/Games/Nosgoth/steam.sh in Terminal, sign in, and try again."
