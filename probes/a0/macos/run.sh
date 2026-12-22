#!/bin/bash
# macOS: run.sh <Electron.app> <BUILD-INFO json> <out dir> [probe args...]
# Runs on the logged-in screen under caffeinate. Real key/click input needs the Accessibility permission for the
# calling process; without it those rows are reported as not measured (the probe never asks for it).
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd); APP=$1; BI=$2; OUT=$3; shift 3
mkdir -p "$OUT"
caffeinate -dimsu "$APP/Contents/MacOS/Electron" "$HERE" --out="$OUT" --screen=real --build-info="$BI" "$@" >"$OUT/electron.log" 2>&1
echo "exit=$?" >> "$OUT/electron.log"
tail -3 "$OUT/electron.log"
