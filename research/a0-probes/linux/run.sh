#!/bin/bash
# Host side (Linux with Docker): run.sh <unpacked Electron dir> <BUILD-INFO json> <out dir> [probe args...]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd); EL=$(realpath "$1"); BI=$(realpath "$2"); OUT=$(realpath -m "$3"); shift 3
mkdir -p "$OUT"
docker build -q -t a0-probe:linux-x64 "$HERE" >/dev/null
docker run --rm --init --shm-size=2g --user "$(id -u):$(id -g)" \
  -v "$EL":/electron:ro -v "$HERE/..":/app:ro -v "$OUT":/out -v "$BI":/build-info.json:ro \
  a0-probe:linux-x64 bash /app/linux/run-xvfb.sh "$@"
tail -3 "$OUT/electron.log"
