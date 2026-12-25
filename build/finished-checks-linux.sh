#!/bin/bash
# The checks on the finished build for Linux (BUILD.md § 5, "Checks on the finished build, before publishing"),
# on the program from the release zip. It publishes nothing and changes nothing in the release folder.
#   build/finished-checks-linux.sh <tag>              for example v46.0.0-beta.7-erfana.1
#   build/finished-checks-linux.sh --same <folder>    directly before the publish step: is the release folder unchanged?
# Env: ERFANA_BUILD_ROOT (set it when the build ran with --root) and ERFANA_CRASH_FILES_DIR, as in build-linux.sh. Results: .local/finished/<tag>-<time>/checks.txt
# Exit code 0 only when every check passed.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$REPO" || exit 1
ROOT="${ERFANA_BUILD_ROOT:-$REPO/.local/build}"
stop() { echo "STOPPED: $*" >&2; exit 2; }
hashes() { (cd "$ROOT/release/$1" && sha256sum -- *); }
clicks_ok() { [[ "$1" =~ :\ 0\ different\ of\ 18$ ]]; }   # the last line of compare.js; "10 different of 18" is not a pass
all_passed() { grep -q '^== end.*: 0 failed$' "$1/checks.txt" 2>/dev/null; }
# build/tests/run.sh reads this file for the functions above and stops here.
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0

if [ "${1:-}" = --same ]; then
  [ $# = 2 ] && [ -s "$2/files.sha256" ] && [ -s "$2/tag" ] || stop "usage: --same <the folder of an earlier run>"
  all_passed "$2" || { echo "NOT ready: the checks in $2 did not all pass"; exit 1; }
  if hashes "$(cat "$2/tag")" | diff - "$2/files.sha256"; then echo same; exit 0; fi
  echo "NOT the same: do all checks again"; exit 1
fi

[ $# = 1 ] && [[ "$1" =~ ^v[0-9A-Za-z.-]+-erfana\.[0-9]+$ ]] || stop "usage: finished-checks-linux.sh <tag>"
TAG="$1"; PACK="${ERFANA_CRASH_FILES_DIR:-$REPO/.local/crash-files}/$TAG-linux-x64"
CHECK="$REPO/.local/finished/$TAG-$(date +%Y%m%d-%H%M%S)"; APP="$CHECK/app/electron"
ls "$ROOT/release/$TAG"/electron-v*-linux-x64.zip >/dev/null 2>&1 || stop "no Electron zip in $ROOT/release/$TAG"
[ -f "$PACK/symbols.zip" ] && [ -x "$PACK/minidump_stackwalk" ] || stop "no crash files in $PACK"
mkdir -p "$CHECK/app" && echo "$TAG" > "$CHECK/tag" && hashes "$TAG" > "$CHECK/files.sha256" \
  && unzip -q "$ROOT/release/$TAG"/electron-v*-linux-x64.zip -d "$CHECK/app" || stop "cannot unpack the release zip"
echo "files from: $ROOT/release/$TAG"
echo "ready: $CHECK"

fails=0
verdict() { # verdict <what> <0 when passed> <detail>
  if [ "$2" = 0 ]; then echo "PASS  $1: $3"; else echo "FAIL  $1: $3"; fails=$((fails + 1)); fi
}
engine() { # the program under the G1 Xvfb wrapper, never on the live desktop
  env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 ELECTRON_OZONE_PLATFORM_HINT=x11 \
    xvfb-run -a -s "-screen 0 1280x1024x24 -noreset" "$APP" "$@" --no-sandbox --ozone-platform=x11
}
PROBE=research/fullscreen-activation

checks() {
  local line rc n id with without
  echo "== clicks (027-AC-005, 006), $(date -u)"
  engine "$PROBE" --out="$CHECK/clicks.json" --user-data-dir="$CHECK/profile-1"
  line="$(node "$PROBE/compare.js" "$PROBE/out/stock-44.9.3-macos-arm64.json" "$CHECK/clicks.json" | tee "$CHECK/compare.txt" | tail -1)"
  cat "$CHECK/compare.txt"
  clicks_ok "$line" && ! grep -q case-timeout "$CHECK/clicks.json"
  verdict "full screen, clicks" $? "$line; lines with case-timeout: $(grep -c case-timeout "$CHECK/clicks.json")"

  echo "== key press and second window (027-AC-005, 026), $(date -u)"
  engine "$PROBE" --rules --out="$CHECK/rules.json" --user-data-dir="$CHECK/profile-2"; rc=$?
  n="$(node -e 'const r = require(process.argv[1]); const c = r.results || r.cases || r; console.log(Object.keys(c).length)' "$CHECK/rules.json")"
  [ "$rc" = 0 ] && [ "$n" = 6 ]; verdict "full screen, --rules" $? "rules: exit $rc, $n cases"

  echo "== crash (027-AC-015), $(date -u) – 'Segmentation fault' is the expected crash"
  engine research/crash-check --dumps="$CHECK/dumps"
  n="$(find "$CHECK/dumps" -name '*.dmp' | wc -l)"
  [ "$n" = 1 ]; verdict "one crash report" $? "$n .dmp files"
  cp "$(find "$CHECK/dumps" -name '*.dmp' | head -1)" "$CHECK/report.dmp"
  id="$("$PACK/minidump_stackwalk" -m "$CHECK/report.dmp" 2>/dev/null | awk -F'|' '$1=="Module" && $2=="electron" {print $5}')"
  unzip -q "$PACK/symbols.zip" "breakpad_symbols/*/${id:-none}/*" -d "$CHECK"
  with="$("$PACK/minidump_stackwalk" "$CHECK/report.dmp" "$CHECK/breakpad_symbols" 2>/dev/null | grep -m1 -E '^ 0  ')"
  without="$("$PACK/minidump_stackwalk" "$CHECK/report.dmp" 2>/dev/null | grep -m1 -E '^ 0  ')"
  [[ "$with" == *electron::ElectronBindings::Crash* ]]; verdict "line 0 with the crash files" $? "$with"
  [ -n "$without" ] && [[ "$without" != *ElectronBindings* ]]; verdict "line 0 without them has no name" $? "$without"

  hashes "$TAG" | diff - "$CHECK/files.sha256"; verdict "release folder unchanged" $? "compared with the files at the start"
  echo "== end, $(date -u): $fails failed"
}
checks > "$CHECK/checks.txt" 2>&1
grep -E '^(PASS|FAIL|== end)' "$CHECK/checks.txt"
echo "full output: $CHECK/checks.txt"
all_passed "$CHECK" || { echo "NOT ready to publish"; exit 1; }
echo "directly before the publish step: build/finished-checks-linux.sh --same $CHECK"
