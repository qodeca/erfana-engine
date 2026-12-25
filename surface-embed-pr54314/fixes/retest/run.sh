#!/bin/bash
# G3 on macOS: the Surface Embed probe (../../probe-app-fixed) against a built Electron.app.
#
#   APP=<path>/Electron.app surface-embed-pr54314/fixes/retest/run.sh [--with-network] [step ...]     (default: all steps)
#
# Each step is a fresh probe process. The results go to a new folder in .local/g3/ (or OUT=<new folder>), with
# g3-summary.txt: one line per check - ok, ERROR or SKIPPED - and the verdict.
# PASS: every step finished (no watchdog, no fatal error) and no check reported ERROR or SKIPPED - the same rule as
# build/g3-windows.ps1. It does not compare values: read the result files for that.
# The step dbg2 loads a heavy real site, so it runs only with --with-network or when you name it; else it is not in the
# summary. Check 13 in step a always loads https://example.com/.
# Needs an unlocked desktop that nobody uses meanwhile, and the right to record the screen.
# Exit: 0 PASS, 1 FAIL, 2 bad arguments or no usable desktop.
# The folders logs/ and out/ next to this script hold the run of 2026-12-17; this script does not write there.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
PROBE="$REPO/surface-embed-pr54314/probe-app-fixed"
ALL="a b t5c rl dbg k3 k4"
steps=""; network=0
for a in "$@"; do case "$a" in
  --with-network) network=1 ;;
  a|b|t5c|rl|dbg|k3|k4) steps="$steps $a" ;;
  dbg2) steps="$steps dbg2"; network=1 ;;
  *) echo "unknown argument: $a (steps: $ALL dbg2)" >&2; exit 2 ;;
esac; done
if [ -z "$steps" ]; then steps="$ALL"; [ "$network" = 0 ] || steps="$steps dbg2"; fi
[ -n "${APP:-}" ] || { echo "set APP to the Electron.app to test" >&2; exit 2; }
APP="$(cd "$APP" 2>/dev/null && pwd)" && BIN="$APP/Contents/MacOS/Electron" && [ -x "$BIN" ] || { echo "no Electron.app at APP" >&2; exit 2; }
if ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q true; then echo "the screen is locked - unlock it first" >&2; exit 2; fi
OUT="${OUT:-$REPO/.local/g3/$(date +%Y%m%d-%H%M%S)}"
[ ! -e "$OUT" ] || { echo "$OUT exists - use a new folder, so that no old result counts" >&2; exit 2; }
mkdir -p "$OUT/logs" "$OUT/tmp" || exit 2
OUT="$(cd "$OUT" && pwd)"
QUIET=(-ApplePersistenceIgnoreState YES)
failed=0; lines=()

judge() { # judge <tag> <exit code> - reads the result file of a step
  local text; text="$(node -e '
    const fs = require("fs"); const [file, tag, exit] = process.argv.slice(1);
    let bad = exit !== "0"; const out = []; let r;
    try { r = JSON.parse(fs.readFileSync(file, "utf8")); } catch { console.log(`${tag}: FAIL - no results file (exit ${exit})`); process.exit(1); }
    let note = `exit ${exit}`;
    if (r.fatal) { note += `, fatal: ${String(r.fatal).split("\n")[0]}`; bad = true; }
    if (r.watchdog) { note += `, watchdog: ${r.watchdog}`; bad = true; }
    if (!r.finished) { note += ", not finished"; bad = true; }
    const checks = Object.entries(r.checks || {}).filter(([name]) => !/-(ms|progress)$/.test(name));
    if (!checks.length) { note += ", no checks"; bad = true; }
    for (const [name, v] of checks) {
      const state = v && v.ERROR != null ? "ERROR" : v && v.SKIPPED != null ? "SKIPPED" : "ok";
      if (state !== "ok") bad = true;
      out.push(`  check ${name}: ${state}${state === "ok" ? "" : " - " + String(v[state]).split("\n")[0]}`);
    }
    console.log([`${tag} (${note})`, ...out].join("\n")); process.exit(bad ? 1 : 0);
  ' "$OUT/results-$1.json" "$1" "$2")" || failed=1
  echo "$text"; lines+=("$text")
}
run() { # run <tag> <probe arguments...>
  local tag="$1" rc=0; shift; echo "== $tag: $*"
  "$BIN" "$PROBE" --out="$OUT" --tag="$tag" --tmp="$OUT/tmp" --emulate-fix3=0 "$@" "${QUIET[@]}" > "$OUT/logs/$tag.log" 2>&1 || rc=$?
  judge "$tag" "$rc"
}
front() { # as run, but started as the front app: real keys need that. "open" hides the exit code; the result file counts.
  local tag="$1" rc=0; shift; echo "== $tag (front app): $*"
  open -n -W -a "$APP" --stdout "$OUT/logs/$tag.log" --stderr "$OUT/logs/$tag.log" \
    --args "$PROBE" --out="$OUT" --tag="$tag" --tmp="$OUT/tmp" --emulate-fix3=0 "$@" "${QUIET[@]}" || rc=$?
  judge "$tag" "$rc"
}
for s in $steps; do case $s in
  a)    run p-a --checks=1,2,3,6,5,9,10,13 ;;
  b)    run p-b --checks=1,2,4,5b ;;
  t5c)  run p-t5c --checks=5c ;;
  rl)   run p-rl --checks=7b --watchdog=120000 ;;
  dbg)  run p-dbg --checks=7 --cycles=56 ;;
  dbg2) run p-dbg2 --checks=7c --cycles=50 --heavy-site=https://www.bbc.com/ --allow-host=www.bbc.com ;;
  k3)   front p-k3 --checks=8 ;;
  k4)   front p-k4 --checks=8b ;;
esac; done
verdict=PASS; [ "$failed" = 0 ] || verdict=FAIL
summary="$(echo "G3 Surface Embed probe (macOS): $verdict - $APP"; printf '%s\n' "${lines[@]}")"
summary="${summary//"$REPO"/<clone>}"   # the summary goes into a public report, so it names no folder of this machine
printf '%s\n' "${summary//"$HOME"/<home>}" > "$OUT/g3-summary.txt"
echo "G3: $verdict - $OUT/g3-summary.txt"
[ "$failed" = 0 ]
