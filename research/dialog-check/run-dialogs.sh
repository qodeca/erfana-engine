#!/bin/bash
# Runs all cases on Linux, on a virtual X11 screen of its own.
#   research/dialog-check/run-dialogs.sh <electron program> <name>
# Writes .local/dialog-check/<name>.json and <name>.log. An older result with this name is replaced.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# = 2 ] && [ -x "$1" ] && [[ "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "usage: run-dialogs.sh <electron program> <name>" >&2; exit 2; }
APP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"   # a bare name would run another program from PATH
OUT="$HERE/../../.local/dialog-check"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
JSON="$OUT/$2.json"; LOG="$OUT/$2.log"; rm -f "$JSON" "$LOG"
PROFILE="$(mktemp -d "$OUT/profile.XXXXXX")"; trap 'rm -rf "$PROFILE"' EXIT
env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 xvfb-run -a -s "-screen 0 1400x1024x24 -noreset" \
  timeout 200 "$APP" "$HERE" --out="$JSON" --user-data-dir="$PROFILE" --no-sandbox --ozone-platform=x11 > "$LOG" 2>&1
RC=$?
grep -E '^(NOT VALID|UNCAUGHT|UNHANDLED|[0-9]+ cases)' "$LOG"
echo "$2: exit $RC, $LOG"
exit $RC
