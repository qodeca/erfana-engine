#!/bin/bash
# Test gate G3 on Linux: the Surface Embed probe on a finished build, in an Ubuntu 24.04 container with its own X11
# screen (BUILD.md § 5). Needs Docker and the internet: the first run builds the image, and check 13 opens example.com.
#   build/g3-linux.sh <folder of the unpacked Electron zip> [new results folder, default .local/g3/<time>]
#   build/g3-linux.sh --judge <results folder>       only reads the results of an earlier run
# PASS means that every check finished, none reported ERROR, and check 7 destroyed every guest. It compares no other values:
# read the result files for that.
# Exit code: 0 PASS, 1 FAIL, 2 not run.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO/surface-embed-pr54314"; IMAGE=erfana-g3:x64
# One fresh container and one fresh program per line: name, checks, extra argument. Checks 7c (a heavy site) and 12
# (input method) are not part of the gate.
GROUPS_G3='a|1,2,3,6,5,9,10,13|
b|1,2,4,5b|
k3|8,8b|
t5c|5c|
os|3os,8os,8f|
axs|11,S|
rl|7b|
dbg|7|--cycles=56'
stop() { echo "NOT RUN: $*" >&2; exit 2; }
# What comes out of the container is untrusted: a link in it could make this script write to another file of this machine.
# A folder that find cannot read is refused too (it could hide a link), and so are programs with a set-user-ID bit.
only_plain_files() {
  local odd
  [ -d "$1" ] && odd="$(find "$1" \( ! -type f ! -type d \) -o -type f \( -perm -4000 -o -perm -2000 \))" && [ -z "$odd" ]
}

judge() { # reads raw/<group>/results-<group>.json, prints one line per check, writes g3-summary.txt
  only_plain_files "$1/raw" || stop "$1/raw is missing, or holds something that is not a plain file, or cannot be read"
  rm -f "$1/g3-summary.txt"
  G3_GROUPS="$GROUPS_G3" node - "$1" <<'JS' | tee "$1/g3-summary.txt"
const fs = require('node:fs'), path = require('node:path');
const dir = process.argv[2]; let bad = 0;
const clean = (text) => String(text).replace(/[^\x20-\x7e]/g, ' ').slice(0, 300);
const line = (ok, name, text) => { if (!ok) bad++; console.log(`${ok ? 'ok   ' : 'FAIL '} ${name}: ${clean(text)}`); };
const versions = new Set();
for (const group of process.env.G3_GROUPS.split('\n')) {
  const [tag, list, extra] = group.split('|'); let r;
  try { r = JSON.parse(fs.readFileSync(path.join(dir, 'raw', tag, `results-${tag}.json`), 'utf8')); } catch (e) { line(false, tag, `no results (${e.code || e.message})`); continue; }
  versions.add(clean(`${r.versions.electron} ${r.versions.chrome}`));
  if (!r.finished || r.fatal || r.watchdog) line(false, tag, `the program did not finish (${r.fatal || r.watchdog || 'stopped early'})`);
  if (!r.initialWebview || !r.initialWebview.attached) line(false, tag, 'the first <webview> did not attach');
  for (const id of list.split(',')) {
    const c = r.checks[id];
    if (!c) line(false, `${tag} ${id}`, 'did not run');
    else if ('ERROR' in c) line(false, `${tag} ${id}`, `ERROR ${String(c.ERROR).split('\n')[0]}`);
    else if (!(`${id}-ms` in r.checks)) line(false, `${tag} ${id}`, 'did not finish');
    else if (id === '7' && `--cycles=${c.done}` !== extra) line(false, `${tag} ${id}`, `${c.done} cycles, wanted ${extra}`);
    else if (id === '7' && c.allGuestsDestroyed !== true) line(false, `${tag} ${id}`, `not every guest was destroyed: ${(c.notDestroyed || []).length}`);
    else line(true, `${tag} ${id}`, `${r.checks[`${id}-ms`]} ms${id === '7' ? `, ${c.done} cycles` : ''}` +
      (id === '11' && !c.query2_afterForceEnable?.elements ? ', but the accessibility tool saw no elements, so this check proves nothing' : ''));
  }
}
if (versions.size !== 1) line(false, 'versions', `${[...versions].join(' and ') || 'none'}`);
console.log(`G3 ${bad ? 'FAIL' : 'PASS'}: ${bad} problems, engine ${[...versions].join(' / ')}`);
process.exitCode = bad ? 1 : 0;
JS
}

if [ "${1:-}" = --judge ]; then
  [ $# = 2 ] && [ -d "$2" ] || stop "usage: g3-linux.sh --judge <results folder>"
  judge "$2"; exit $?
fi
[ $# -ge 1 ] && [ $# -le 2 ] && [ -x "$1/electron" ] || stop "usage: g3-linux.sh <folder of the unpacked Electron zip> [new results folder]"
command -v docker >/dev/null && docker info >/dev/null 2>&1 || stop "Docker is not installed or does not run"
command -v node >/dev/null || stop "node is not installed"
APP="$(cd "$1" && pwd)"; OUT="${2:-$REPO/.local/g3/$(date +%Y%m%d-%H%M%S)}"
[ ! -e "$OUT" ] || stop "$OUT exists already; name a new folder, so that no old result is read"
mkdir -p "$OUT/raw" && OUT="$(cd "$OUT" && pwd)" || stop "cannot make the results folder"

echo "image $IMAGE (the first time takes some minutes)"
docker build --platform linux/amd64 -t "$IMAGE" - < "$SRC/probe-linux-ctl/Dockerfile.amd64" > "$OUT/docker-build.log" 2>&1 || stop "docker build failed, see $OUT/docker-build.log"
NAME="erfana-g3-$$"; trap 'docker rm -f "$NAME" >/dev/null 2>&1' EXIT
while IFS='|' read -r tag checks extra <&3; do
  echo "group $tag: checks $checks"
  docker rm -f "$NAME" >/dev/null 2>&1
  net=none; [ "$tag" = a ] && net=bridge      # only check 13 opens a page on the internet
  docker run -d --name "$NAME" --network "$net" --cap-drop ALL --security-opt no-new-privileges \
    --platform linux/amd64 --init --ulimit core=0 --shm-size=2g --user 1000:1000 -e HOME=/tmp/home \
    -v "$APP:/build:ro" "$IMAGE" tail -f /dev/null >/dev/null || stop "the container did not start"
  docker exec "$NAME" mkdir -p /tmp/ctl /tmp/probe /tmp/out \
    && tar -C "$SRC/probe-linux-ctl" -cf - session.sh run-probe.sh | docker exec -i "$NAME" tar -C /tmp/ctl -xf - \
    && tar -C "$SRC/probe-app-linux" -cf - . | docker exec -i "$NAME" tar -C /tmp/probe -xf - || stop "cannot copy the probe into the container"
  docker exec -d "$NAME" bash -c 'bash /tmp/ctl/session.sh x11 > /tmp/session.log 2>&1'
  ready=0; for _ in $(seq 1 60); do docker exec "$NAME" grep -q session-ready /tmp/session.log 2>/dev/null && { ready=1; break; }; sleep 0.5; done
  [ "$ready" = 1 ] || stop "no X11 session in the container"
  timeout 600 docker exec "$NAME" bash /tmp/ctl/run-probe.sh "$tag" "$checks" --emulate-fix3=0 ${extra:+"$extra"}; echo "  exit $?"
  docker cp "$NAME:/tmp/out" "$OUT/raw/$tag" >/dev/null || echo "  no results to copy"
  only_plain_files "$OUT/raw" || stop "the container returned something that is not a plain file, see $OUT/raw/$tag"
done 3<<< "$GROUPS_G3"
echo "results: $OUT"
judge "$OUT"
