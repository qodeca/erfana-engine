#!/usr/bin/env bash
# The "race20" test: runs the two-tab touch probe many times in a row on a build with DCHECKs.
# Page B leaves device mode 0.3 s after its tap, then the app exits. It stops with an error at the first run that
#   - ends with an exit code other than 0,
#   - logs a line that matches '(DCHECK|Check) failed',
#   - has a wrong tap: touch is expected in a page in phone or tablet mode, mouse everywhere else.
#
# Usage: race20.sh <Electron binary> [runs, default 20] [output folder, default .local/race20]
# Linux needs xvfb-run. The binary must come from a Testing build: a release build skips DCHECKs, so it proves nothing.
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../../.." && pwd)
die() { echo "race20: ERROR: $*" >&2; exit 1; }

[ $# -ge 1 ] || die "usage: race20.sh <Electron binary> [runs] [output folder]"
BIN=$1; RUNS=${2:-20}; OUT=${3:-$ROOT/.local/race20}
[ -x "$BIN" ] || die "no such program: $BIN"
case $RUNS in ''|*[!0-9]*) die "runs must be a number above 0: $RUNS" ;; esac
[ "$RUNS" -ge 1 ] || die "runs must be a number above 0: $RUNS"
command -v node >/dev/null || die "node is not installed"

# args.gn sits in the build's out folder; on macOS that is some levels above the binary.
DIR=$(cd "$(dirname "$BIN")" && pwd); ARGS=
BIN=$DIR/$(basename "$BIN")   # a bare name would run another program from PATH
while [ "$DIR" != / ]; do
  [ -f "$DIR/args.gn" ] && { ARGS=$DIR/args.gn; break; }
  DIR=$(dirname "$DIR")
done
[ -n "$ARGS" ] || die "no args.gn above $BIN, so nothing shows that DCHECKs are on"
grep -qE '^[[:space:]]*(import\("//electron/build/args/testing\.gn"\)|dcheck_always_on *= *true)' "$ARGS" ||
  die "$ARGS is not a build with DCHECKs"
grep -qE '^[[:space:]]*dcheck_always_on *= *false' "$ARGS" && die "$ARGS turns DCHECKs off"

# Reads every step from the result file itself, so a change in the probe's own verdict cannot hide a wrong tap.
check_taps() {
  node - "$1" <<'JS'
const r = JSON.parse(require('node:fs').readFileSync(process.argv[2], 'utf8'));
const bad = [];
const want = (row, where, target, how, type) => {
  const name = `${where}: ${target} ${how}`;
  if (!row) return bad.push(`${name}: step missing`);
  if (row.target !== target || row.how !== how) return bad.push(`${name}: found ${row.target} ${row.how}`);
  if (row.pointerType !== type) bad.push(`${name}: ${row.pointerType}, expected ${type}`);
  const touches = type === 'touch' ? 1 : 0;
  if (row.touchstart !== touches || row.touchend !== touches || row.touchcancel !== 0) {
    bad.push(`${name}: touchstart ${row.touchstart}, touchend ${row.touchend}, touchcancel ${row.touchcancel}`);
  }
  // A CDP mouse click into an emulated page becomes a touch without a click event (README.md, 9.2).
  if (!(type === 'touch' && how === 'cdp') && row.click !== 1) bad.push(`${name}: click ${row.click}, expected 1`);
};
const list = (rows, where, steps) => {
  steps.forEach((s, i) => want((rows || [])[i], where, ...s));
  if ((rows || []).length !== steps.length) bad.push(`${where}: ${(rows || []).length} steps, expected ${steps.length}`);
};
list(r.baseline, 'before device mode', [['host', 'send', 'mouse'], ['A', 'send', 'mouse']]);
for (const preset of ['phone', 'phoneLandscape', 'tablet', 'tabletLandscape']) {
  list(r.presets && r.presets[preset], preset, [
    ['host', 'send', 'mouse'], ['host', 'cdp', 'mouse'],
    ['A', 'send', 'touch'], ['A', 'send', 'touch'], ['A', 'cdp', 'touch'], ['B', 'send', 'mouse']]);
}
const two = r.twoTabs || [];
if (!two[3] || two[3].destroyed !== true) bad.push('two tabs: page A was not destroyed');
list(two.filter((row) => !('destroyed' in row)), 'two tabs', [
  ['B', 'send', 'touch'], ['A', 'send', 'touch'], ['host', 'send', 'mouse'],
  ['host', 'send', 'mouse'], ['B', 'send', 'mouse']]);
if (!Array.isArray(r.events) || r.events.length) bad.push(`process-gone events: ${JSON.stringify(r.events)}`);
for (const line of bad) console.log(`  wrong: ${line}`);
process.exit(bad.length ? 1 : 0);
JS
}

mkdir -p "$OUT" || die "cannot make $OUT"
STAMP=$(date +%Y%m%d-%H%M%S); OUT=$(cd "$OUT" && pwd)/$STAMP
mkdir "$OUT" || die "cannot make $OUT"
echo "race20: $RUNS runs of $BIN, logs in $OUT"

i=1
while [ "$i" -le "$RUNS" ]; do
  LOG=$OUT/run-$i.log
  set -- "$HERE" --out="$OUT" --tag="run-$i" --off-delay=300
  if [ "$(uname)" = Linux ]; then
    xvfb-run -a -s "-screen 0 1920x1080x24" env -u WAYLAND_DISPLAY \
      "$BIN" --no-sandbox --ozone-platform=x11 --user-data-dir="$OUT/data-$i" "$@" >"$LOG" 2>&1
  else
    "$BIN" --user-data-dir="$OUT/data-$i" "$@" >"$LOG" 2>&1
  fi
  RC=$?
  LINES=$(grep -acE '(DCHECK|Check) failed' "$LOG")
  TAPS=ok; WRONG=
  if [ ! -f "$OUT/result-run-$i.json" ]; then TAPS="no result file"
  elif ! WRONG=$(check_taps "$OUT/result-run-$i.json" 2>&1); then TAPS=wrong; fi
  echo "run $i: exit code $RC, failed-check lines $LINES, taps $TAPS"
  if [ "$RC" != 0 ] || [ "$LINES" != 0 ] || [ "$TAPS" != ok ]; then
    [ -z "$WRONG" ] || echo "$WRONG"
    grep -aE '(DCHECK|Check) failed' "$LOG" | head -5
    die "run $i of $RUNS failed, see $LOG"
  fi
  i=$((i + 1))
done
echo "race20: PASS, $RUNS of $RUNS runs"
