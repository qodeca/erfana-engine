#!/bin/bash
# Shared steps for build-macos.sh and build-linux.sh. Not run directly.
# See build/BUILD.md for what each step does and why.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"     # this repository
BUILD_TOOLS_REPO=https://github.com/electron/build-tools.git
BUILD_TOOLS_COMMIT=ed66b88160bda3f2297af1fbb610e505ee144e76     # proven on macOS 2026-12-17
ELECTRON_GIT=https://github.com/electron/electron.git
GH_REPO=qodeca/erfana-engine
STEPS=(preflight tools checkout init sync build package test publish)
MIN_FREE_GB=200

usage() {
  cat <<EOF
Usage: $(basename "$0") --ref <electron ref> --rev <n> [options]
  --ref <ref>        Electron tag, branch or commit to build on (e.g. v46.0.0-beta.5)
  --rev <n>          Erfana revision; the release tag is v<electron-version>-erfana.<n>
  --root <dir>       Build root (default \$ERFANA_BUILD_ROOT or <this repo>/.local/build)
  --version <x.y.z>  Electron version text (default: nearest upstream v* tag of --ref)
  --from <step>      Start at this step; steps: ${STEPS[*]}
  --only <step>      Run one step only
  --skip-tests       Skip the test step (the report says so)
  --no-upload        Stop after package/test; do not sign or upload
Env:
  ERFANA_MINISIGN_KEY            path to THIS machine's minisign SECRET key
                                 (default <repo>/.local/keys/erfana-electron-<platform>.key)
  ERFANA_MINISIGN_PASSWORD_FILE  optional file holding the key password (fed on stdin)
  ALLOW_TEST_FAILURES=1          publish even if the spec subset fails (report lists it)
EOF
}

REF=""; REV=""; FROM=""; ONLY=""; SKIP_TESTS=0; NO_UPLOAD=0; VERSION=""
ROOT="${ERFANA_BUILD_ROOT:-$REPO/.local/build}"   # .local/ is git-ignored
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --ref) REF="$2"; shift 2;;
      --rev) REV="$2"; shift 2;;
      --root) ROOT="$2"; shift 2;;
      --version) VERSION="$2"; shift 2;;
      --from) FROM="$2"; shift 2;;
      --only) ONLY="$2"; shift 2;;
      --skip-tests) SKIP_TESTS=1; shift;;
      --no-upload) NO_UPLOAD=1; shift;;
      -h|--help) usage; exit 0;;
      *) echo "Unknown argument: $1"; usage; exit 2;;
    esac
  done
  [ -n "$REF" ] && [ -n "$REV" ] || { usage; exit 2; }
  case "$REV" in *[!0-9]*) echo "--rev must be a number"; exit 2;; esac
  mkdir -p "$ROOT" || exit 1
  ROOT="$(cd "$ROOT" && pwd)"
  GCLIENT_ROOT="$ROOT/electron"          # holds .gclient and src/
  SRC="$GCLIENT_ROOT/src"
  EDIR="$SRC/electron"
  BT="$ROOT/build-tools"
  OUT_NAME=Release
  OUT="$SRC/out/$OUT_NAME"
  STATE="$ROOT/state"; mkdir -p "$STATE"
  # Each build machine signs with its own key; the secret key never leaves the machine. The default file name
  # keeps the repo's old name (erfana-electron-…): the keys already on the build machines are named so.
  MINISIGN_KEY="${ERFANA_MINISIGN_KEY:-$REPO/.local/keys/erfana-electron-$KEYPLAT.key}"
  MINISIGN_PUB="$REPO/build/keys/$KEYPLAT.pub"
  SUMS="SHASUMS256-$KEYPLAT.txt"
}

# ---- logging ---------------------------------------------------------------
LOGDIR=""
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOGDIR/main.log"; }
die() { log "FAILED: $*"; log "Logs: $LOGDIR"; exit 1; }
run_logged() { # run_logged <logname> <cmd...> – full output to a file, tail on failure
  local name="$1"; shift
  log "RUN ($name): $*"
  "$@" >>"$LOGDIR/$name.log" 2>&1
  local rc=$?
  if [ $rc -ne 0 ]; then tail -40 "$LOGDIR/$name.log" | tee -a "$LOGDIR/main.log"; fi
  return $rc
}

# ---- guards ----------------------------------------------------------------
has_node_modules_ancestor() { # true if <dir> or any parent holds node_modules/
  local d; d="$(cd "$1" && pwd)"
  while :; do
    [ -e "$d/node_modules" ] && { echo "$d/node_modules"; return 0; }
    [ "$d" = "/" ] && return 1
    d="$(dirname "$d")"
  done
}

e() { node "$BT/src/e" "$@"; }

# ---- build-only git config -------------------------------------------------
# build-tools (pinned) requires branch.autosetuprebase=always in the *global* git
# config. Rather than change the user's real global config, every step runs with
# GIT_CONFIG_GLOBAL pointing at <root>/gitconfig-build: it includes the user's own
# global config (so identity and credential helpers still work) and adds the
# settings the build needs. The user's ~/.gitconfig is never written.
write_build_gitconfig() {
  local f="$ROOT/gitconfig-build" src
  : > "$f" || die "cannot write $f"
  # Sources git would read as "global" for this user, in git's own order.
  for src in "${ERFANA_USER_GIT_CONFIG_GLOBAL:-}" "${XDG_CONFIG_HOME:-$HOME/.config}/git/config" "$HOME/.gitconfig"; do
    [ -n "$src" ] && [ -f "$src" ] && [ "$src" != "$f" ] && git config --file "$f" --add include.path "$src"
  done
  git config --file "$f" core.autocrlf false
  git config --file "$f" core.filemode false
  git config --file "$f" core.longpaths true
  git config --file "$f" branch.autosetuprebase always
}
use_build_gitconfig() { # called by main before any step, so --from/--only runs get it too
  # Remember a GIT_CONFIG_GLOBAL the user set themselves, so it is included, not replaced.
  if [ -n "${GIT_CONFIG_GLOBAL:-}" ] && [ "$GIT_CONFIG_GLOBAL" != "$ROOT/gitconfig-build" ]; then
    export ERFANA_USER_GIT_CONFIG_GLOBAL="$GIT_CONFIG_GLOBAL"
  fi
  [ -f "$ROOT/gitconfig-build" ] || write_build_gitconfig
  export GIT_CONFIG_GLOBAL="$ROOT/gitconfig-build"
}

# ---- steps -----------------------------------------------------------------
step_preflight() {
  for dir in "$ROOT" "$PWD"; do
    local hit; hit="$(has_node_modules_ancestor "$dir")" && \
      die "$dir sits under a folder with $hit – Chromium's TypeScript steps would pick it up. Use a root outside any JavaScript project."
  done
  for t in git python3 node curl; do command -v "$t" >/dev/null || die "missing tool: $t"; done
  local nv; nv="$(node -p 'process.versions.node')"
  node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=18)?0:1)' || die "Node $nv is too old; need 22.18 or newer"
  local free; free="$(df -Pk "$ROOT" | awk 'NR==2{print int($4/1024/1024)}')"
  [ "$free" -ge "$MIN_FREE_GB" ] || [ -d "$SRC/out" ] || die "only ${free} GB free under $ROOT; need ${MIN_FREE_GB} GB for a first build"
  if [ "$NO_UPLOAD" = 0 ]; then
    command -v gh >/dev/null || die "missing tool: gh"
    command -v minisign >/dev/null || die "missing tool: minisign"
    gh auth status >/dev/null 2>&1 || die "gh is not logged in (run: gh auth login)"
    [ -f "$MINISIGN_KEY" ] || die "no minisign secret key at $MINISIGN_KEY (set ERFANA_MINISIGN_KEY; see BUILD.md § 4 Signing keys)"
    [ -f "$MINISIGN_PUB" ] || die "missing public key build/keys/$KEYPLAT.pub (BUILD.md § 4 Signing keys)"
  fi
  [ -z "$(git -C "$REPO" status --porcelain -- series tools build/lib)" ] || die "this repository has local changes under series/, tools/ or build/lib – commit or discard them first"
  write_build_gitconfig
  [ "$(git config --global branch.autosetuprebase)" = always ] || die "build git config $GIT_CONFIG_GLOBAL is not in effect"
  platform_preflight
  log "preflight OK: build-only git config $GIT_CONFIG_GLOBAL"
  log "preflight OK: node $nv, ${free} GB free, root $ROOT"
}

step_tools() {
  if [ ! -d "$BT/.git" ]; then run_logged tools git clone -q "$BUILD_TOOLS_REPO" "$BT" || die "clone build-tools"; fi
  git -C "$BT" fetch -q origin >>"$LOGDIR/tools.log" 2>&1
  git -C "$BT" checkout -q -f "$BUILD_TOOLS_COMMIT" || die "checkout build-tools $BUILD_TOOLS_COMMIT"
  ( cd "$BT" && run_logged tools npx --yes yarn@1.22.22 install --frozen-lockfile ) || die "build-tools install"
  e auto-update disable >>"$LOGDIR/tools.log" 2>&1 || true
  log "build-tools at $BUILD_TOOLS_COMMIT"
}

step_init() {
  mkdir -p "$GCLIENT_ROOT" "$ROOT/git-cache"
  ( cd "$ROOT" && GIT_CACHE_PATH="$ROOT/git-cache" run_logged init node "$BT/src/e" init erfana-release \
      --root="$GCLIENT_ROOT" -i release -o "$OUT_NAME" --remote-build none --use-https --force ) || die "e init"
  write_gn_args
}

# Adds our args to the build-tools config: the version text and platform extras.
write_gn_args() {
  local ver; ver="$(electron_version)" || die "cannot work out the Electron version (pass --version)"
  local cfg="$BT/configs/evm.erfana-release.json"
  [ -f "$cfg" ] || die "missing $cfg (run the init step)"
  CFG="$cfg" VER="$ver" EXTRA="$(platform_gn_args)" GITCACHE="$ROOT/git-cache" node -e '
    const fs=require("fs"); const c=JSON.parse(fs.readFileSync(process.env.CFG,"utf8"));
    const args=[`import("//electron/build/args/release.gn")`, `override_electron_version = "${process.env.VER}"`];
    for (const l of process.env.EXTRA.split("\n")) if (l.trim()) args.push(l.trim());
    c.gen.args=args; c.env=c.env||{}; c.env.GIT_CACHE_PATH=process.env.GITCACHE;
    fs.writeFileSync(process.env.CFG, JSON.stringify(c,null,2)+"\n");' || die "write gn args"
  log "gn args: release.gn + override_electron_version=$ver $(platform_gn_args | tr '\n' ' ')"
}

electron_version() {
  if [ -n "$VERSION" ]; then echo "$VERSION"; return 0; fi
  [ -f "$STATE/version" ] && { cat "$STATE/version"; return 0; }
  return 1
}

step_checkout() {
  if [ ! -d "$EDIR/.git" ]; then
    mkdir -p "$SRC"; run_logged checkout git clone "$ELECTRON_GIT" "$EDIR" || die "clone electron"
  fi
  run_logged checkout git -C "$EDIR" fetch --tags origin || die "fetch electron"
  local base; base="$(git -C "$EDIR" rev-parse --verify -q "$REF^{commit}" || git -C "$EDIR" rev-parse --verify -q "origin/$REF^{commit}")" \
    || die "unknown Electron ref $REF"
  git -C "$EDIR" cherry-pick --abort >/dev/null 2>&1
  git -C "$EDIR" checkout -q -f -B erfana-build "$base" || die "checkout $base"
  git -C "$EDIR" clean -q -fd -e node_modules
  if [ -z "$VERSION" ]; then
    VERSION="$(git -C "$EDIR" describe --tags --abbrev=0 --match 'v[0-9]*' --exclude '*-erfana.*' "$base" | sed 's/^v//')"
  fi
  echo "$VERSION" > "$STATE/version"
  run_logged port "$REPO/tools/port.sh" "$EDIR" || die "the patch series does not apply to $REF – see $LOGDIR/port.log and UPDATE.md"
  grep 'STEP|' "$LOGDIR/port.log" | tail -12 | tee -a "$LOGDIR/main.log" >/dev/null
  git -C "$EDIR" rev-parse HEAD > "$STATE/electron-head"; echo "$base" > "$STATE/electron-base"
  log "checkout OK: $REF ($base) + series -> $(cat "$STATE/electron-head"), version $VERSION"
}

step_sync() {
  # Shallow sync; -D --reset makes a re-run start from clean dependency trees,
  # so Electron's patches (and ours) are applied from zero every time.
  ( cd "$ROOT" && run_logged sync node "$BT/src/e" sync -- --no-history -D --reset ) || die "e sync (gclient sync / patch apply)"
  log "sync OK"
}

step_build() {
  rm -rf "$OUT/Electron Framework.framework" "$OUT"/Electron*.app
  platform_prebuild
  local t0=$SECONDS
  ( cd "$ROOT" && NINJA_SUMMARIZE_BUILD=1 run_logged build node "$BT/src/e" build \
      --target electron:release_build electron:electron_chromedriver_zip \
      ${ERFANA_BUILD_JOBS:+-j "$ERFANA_BUILD_JOBS"} ) || die "e build"
  log "build OK in $(( (SECONDS - t0) / 60 )) min"
  # mksnapshot_args, as Electron's CI adds them to mksnapshot.zip
  ( cd "$SRC" && ELECTRON_DEPOT_TOOLS_DISABLE_LOG=1 node "$BT/src/e" d gn desc "out/$OUT_NAME" v8:run_mksnapshot_default args ) > "$OUT/mksnapshot_args" 2>>"$LOGDIR/build.log" || die "gn desc mksnapshot args"
  python3 - "$OUT/mksnapshot_args" <<'PY' || die "mksnapshot_args fixup"
import re, sys
p = sys.argv[1]; lines = open(p).read().splitlines()
while lines and not lines[0].startswith('./'): lines.pop(0)
drop = ('builtins-pgo', 'pgo_profiles', '--turbo-profiling-input', '--reorder-builtins',
        '--warn-about-builtin-profile-data', '--abort-on-bad-builtin-profile-data')
lines = [re.sub(r'^\./clang_[a-z0-9_]*_snapshot/mksnapshot', './mksnapshot', l) for l in lines if not any(d in l for d in drop)]
open(p, 'w').write('\n'.join(lines) + '\n')
PY
  ( cd "$OUT" && zip -q mksnapshot.zip mksnapshot_args gen/v8/embedded.S ) || die "add mksnapshot_args to mksnapshot.zip"
  ( cd "$SRC" && run_logged build python3 electron/script/zip_manifests/check-zip-manifest.py "out/$OUT_NAME/dist.zip" "electron/script/zip_manifests/dist_zip.$ZIP_OS.$ARCH.manifest" ) || die "dist.zip does not match Electron's manifest"
  ( cd "$SRC" && run_logged build python3 electron/script/zip_manifests/check-zip-manifest.py "out/$OUT_NAME/chromedriver.zip" "electron/script/zip_manifests/chromedriver_zip.$ZIP_OS.$ARCH.manifest" ) || die "chromedriver.zip does not match Electron's manifest"
  log "zip manifests OK"
}

tag_name() { echo "v$(electron_version)-erfana.$REV"; }
stage_dir() { echo "$ROOT/release/$(tag_name)"; }

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }
fsize() { wc -c < "$1" | tr -d ' '; }

step_package() {
  local ver; ver="$(electron_version)"; local st; st="$(stage_dir)"
  rm -rf "$st"; mkdir -p "$st"
  cp "$OUT/dist.zip"         "$st/electron-v$ver-$PLAT-$ARCH.zip"   || die "missing dist.zip"
  cp "$OUT/chromedriver.zip" "$st/chromedriver-v$ver-$PLAT-$ARCH.zip" || die "missing chromedriver.zip"
  cp "$OUT/mksnapshot.zip"   "$st/mksnapshot-v$ver-$PLAT-$ARCH.zip" || die "missing mksnapshot.zip"
  cp "$OUT/gen/node_headers.tar.gz" "$st/node-v$ver-headers.tar.gz"  || die "missing node_headers.tar.gz"
  local chromium; chromium="$(awk "/'chromium_version':/{getline; gsub(/[ ',]/,\"\"); print; exit}" "$EDIR/DEPS")"
  echo "$chromium" > "$STATE/chromium-version"
  cat > "$st/BUILD-INFO-$PLAT-$ARCH.json" <<EOF
{
  "tag": "$(tag_name)",
  "electron_version": "$ver",
  "electron_ref": "$REF",
  "electron_base_commit": "$(cat "$STATE/electron-base")",
  "electron_patched_commit": "$(cat "$STATE/electron-head")",
  "chromium_version": "$chromium",
  "series_repo_commit": "$(git -C "$REPO" rev-parse HEAD)",
  "build_tools_commit": "$BUILD_TOOLS_COMMIT",
  "platform": "$PLAT-$ARCH",
  "gn_args": $(node -p 'JSON.stringify(require(process.argv[1]).gen.args)' "$BT/configs/evm.erfana-release.json"),
  "toolchain": $(platform_toolchain_json),
  "built_at": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
}
EOF
  log "package OK: $st"; ls -l "$st" | tee -a "$LOGDIR/main.log" >/dev/null
}

# G1 summary of one vitest run log (Electron's spec runner). Sets G1_FAILED and G1_PASSED from the last
# "Tests  N failed | M passed (T)" summary line (a missing count is 0; both "?" when there is no summary
# line), and G1_NAMES to the failed test names, one per line, from the " FAIL " / "FAIL |project|" lines,
# or from the "×" lines when there are none. Self-test: bash build/tests/run.sh
g1_summary() {
  local clean line
  clean="$(sed $'s/\x1b\\[[0-9;]*[A-Za-z]//g' "$1")"
  line="$(printf '%s\n' "$clean" | grep -E '^[[:space:]]*Tests[[:space:]]+[0-9]' | tail -1)"
  if [ -z "$line" ]; then G1_FAILED="?"; G1_PASSED="?"
  else
    G1_FAILED="$(printf '%s' "$line" | grep -oE '[0-9]+ failed' | grep -oE '[0-9]+')"; G1_FAILED="${G1_FAILED:-0}"
    G1_PASSED="$(printf '%s' "$line" | grep -oE '[0-9]+ passed' | grep -oE '[0-9]+')"; G1_PASSED="${G1_PASSED:-0}"
  fi
  local dur='[[:space:]]+[0-9]+(\.[0-9]+)?m?s$'
  G1_NAMES="$(printf '%s\n' "$clean" | grep -E '^[[:space:]]*FAIL[[:space:]]' \
    | sed -E "s/^[[:space:]]*FAIL[[:space:]]+(\|[^|]*\|[[:space:]]+)?//; s/$dur//; s/ \(retry x[0-9]+\)//" | awk 'NF && !seen[$0]++')"
  if [ -z "$G1_NAMES" ]; then
    G1_NAMES="$(printf '%s\n' "$clean" | grep -E '^[[:space:]]*×[[:space:]]' \
      | sed -E "s/^[[:space:]]*×[[:space:]]+//; s/$dur//; s/ \(retry x[0-9]+\)//" | awk 'NF && !seen[$0]++')"
  fi
}

TESTS_RAN=0   # set by step_test; write_report shows state/tests.txt only when the gates ran in this run
step_test() {
  TESTS_RAN=1
  local res="$STATE/tests.txt"; : > "$res"
  if [ "$SKIP_TESTS" = 1 ]; then echo "G1 spec subset: SKIPPED (--skip-tests)" >> "$res"; log "tests skipped"; fi
  # G7 – same engine as upstream (runs as Node, so no display is needed)
  local got; got="$(ELECTRON_RUN_AS_NODE=1 "$OUT/$ELECTRON_BIN" -p 'process.versions.electron+" "+process.versions.chrome+" "+process.versions.node' 2>>"$LOGDIR/test.log")"
  local want_e want_c; want_e="$(electron_version)"; want_c="$(cat "$STATE/chromium-version")"
  if [ "${got%% *}" = "$want_e" ] && [ "$(echo "$got" | cut -d' ' -f2)" = "$want_c" ]; then
    echo "G7 versions: PASS ($got)" >> "$res"
  else echo "G7 versions: FAIL (got '$got', want electron $want_e chrome $want_c)" >> "$res"; cat "$res" | tee -a "$LOGDIR/main.log"; die "version check"; fi
  echo "G0 patches apply + zip manifests: PASS" >> "$res"
  if [ "$SKIP_TESTS" = 0 ]; then
    ( cd "$EDIR" && run_logged test node script/yarn.js install --immutable ) || die "yarn install in electron/"
    local files="spec/webview.spec.ts spec/api-web-contents.spec.ts spec/api-debugger.spec.ts spec/chromium.spec.ts spec/api-session.spec.ts"
    # CI=1 so Electron's own CI skip rules apply (e.g. hasCapturableScreen()); BUILD.md § Test gates
    local start=0 rc=0
    [ -f "$LOGDIR/test.log" ] && start="$(wc -l < "$LOGDIR/test.log")"
    ( cd "$EDIR" && CI=1 ELECTRON_OUT_DIR="$OUT_NAME" run_logged test ${TEST_WRAPPER[@]+"${TEST_WRAPPER[@]}"} node script/yarn.js test --runners=main --files $files ) || rc=$?
    tail -n +"$((start + 1))" "$LOGDIR/test.log" > "$STATE/g1-run.log"
    g1_summary "$STATE/g1-run.log"
    if [ "$rc" -eq 0 ] && [ "$G1_FAILED" = 0 ]; then
      echo "G1 spec subset: PASS ($G1_PASSED passed; $files)" >> "$res"
    else
      echo "G1 spec subset: FAIL – $G1_FAILED failed, $G1_PASSED passed, exit $rc – see $LOGDIR/test.log" >> "$res"
      [ -n "$G1_NAMES" ] && printf '%s\n' "$G1_NAMES" | sed 's/^/  - /' >> "$res"
      [ "${ALLOW_TEST_FAILURES:-0}" = 1 ] || { cat "$res" | tee -a "$LOGDIR/main.log"; die "spec subset failed (known failures: BUILD.md § Test gates)"; }
    fi
  fi
  echo "G3 Surface Embed probe: MANUAL (BUILD.md § Test gates)" >> "$res"
  cat "$res" | tee -a "$LOGDIR/main.log" >/dev/null
}

step_publish() {
  [ "$NO_UPLOAD" = 1 ] && { log "publish skipped (--no-upload)"; return 0; }
  local tag; tag="$(tag_name)"; local st; st="$(stage_dir)"; local ver; ver="$(electron_version)"
  local head; head="$(git -C "$REPO" rev-parse HEAD)"
  git -C "$REPO" fetch -q origin
  git -C "$REPO" branch -r --contains "$head" | grep -q . || die "series commit $head is not on GitHub; the release tag must point at a pushed commit"
  if ! gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1; then
    gh release create "$tag" -R "$GH_REPO" --prerelease --target "$head" --title "erfana-engine $ver-erfana.$REV (modified build, based on Electron $ver)" \
      --notes "Electron $ver with Erfana's patch series (series/ at $head). Built by build/ scripts; one platform per machine. Each platform has its own SHASUMS256-<platform>.txt and .minisig, signed by that machine's key; verify with build/keys/<platform>.pub." \
      >>"$LOGDIR/publish.log" 2>&1 || gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1 || die "gh release create $tag"
  fi
  local existing; existing="$(gh release view "$tag" -R "$GH_REPO" --json assets -q '.assets[].name')"
  local tmp="$ROOT/state/publish-$tag"; rm -rf "$tmp"; mkdir -p "$tmp"
  local mine=(); local f; local keep_headers=""
  for f in "$st"/*; do
    local n; n="$(basename "$f")"
    if [ "$n" = "node-v$ver-headers.tar.gz" ] && echo "$existing" | grep -qxF "$n"; then
      log "headers already on the release – not replaced"
      # If an earlier run of THIS platform uploaded them, keep listing them in our checksum file.
      if echo "$existing" | grep -qxF "$SUMS"; then
        gh release download "$tag" -R "$GH_REPO" -p "$SUMS" -D "$tmp/prev" >/dev/null 2>&1 \
          && keep_headers="$(grep -F " *$n" "$tmp/prev/$SUMS" || true)"
      fi
      continue
    fi
    mine+=("$f")
  done
  # This platform's own checksum file, signed with this machine's key. Other platforms' files are never touched.
  { [ -n "$keep_headers" ] && echo "$keep_headers"
    for f in "${mine[@]}"; do echo "$(sha256 "$f") *$(basename "$f")"; done; } | sort -k2 > "$tmp/$SUMS"
  if [ -n "${ERFANA_MINISIGN_PASSWORD_FILE:-}" ]; then
    minisign -S -s "$MINISIGN_KEY" -m "$tmp/$SUMS" -x "$tmp/$SUMS.minisig" -t "erfana-engine $tag $KEYPLAT" < "$ERFANA_MINISIGN_PASSWORD_FILE" >/dev/null 2>>"$LOGDIR/publish.log"
  else
    minisign -S -s "$MINISIGN_KEY" -m "$tmp/$SUMS" -x "$tmp/$SUMS.minisig" -t "erfana-engine $tag $KEYPLAT" < /dev/null >/dev/null 2>>"$LOGDIR/publish.log"
  fi || die "minisign signing failed (key needs a password? set ERFANA_MINISIGN_PASSWORD_FILE)"
  minisign -V -p "$MINISIGN_PUB" -m "$tmp/$SUMS" -x "$tmp/$SUMS.minisig" >>"$LOGDIR/publish.log" 2>&1 \
    || die "the signature does not verify against build/keys/$KEYPLAT.pub – the secret key at $MINISIGN_KEY does not belong to that public key"
  run_logged publish gh release upload "$tag" -R "$GH_REPO" --clobber "${mine[@]}" || die "upload"
  run_logged publish gh release upload "$tag" -R "$GH_REPO" --clobber "$tmp/$SUMS" "$tmp/$SUMS.minisig" || die "upload $SUMS"
  verify_upload "$tag" "$tmp" "${mine[@]}"
}

verify_upload() { # sizes from the API, sha256 of a fresh download, signature
  local tag="$1" tmp="$2"; shift 2
  local f n; local sums="$STATE/published-$tag.txt"; : > "$sums"
  rm -rf "$tmp/dl" "$tmp/check"; mkdir -p "$tmp/dl" "$tmp/check"
  for f in "$@"; do
    n="$(basename "$f")"
    local api; api="$(gh release view "$tag" -R "$GH_REPO" --json assets -q ".assets[] | select(.name==\"$n\") | .size")"
    gh release download "$tag" -R "$GH_REPO" -p "$n" -D "$tmp/dl" >/dev/null 2>&1 || die "re-download $n"
    local a b; a="$(sha256 "$f")"; b="$(sha256 "$tmp/dl/$n")"
    [ "$a" = "$b" ] && [ "$api" = "$(fsize "$f")" ] || die "upload check failed for $n (sha $a vs $b, size $(fsize "$f") vs $api)"
    echo "$a  $(fsize "$f")  $n" >> "$sums"; rm -f "$tmp/dl/$n"
  done
  gh release download "$tag" -R "$GH_REPO" -p "$SUMS" -p "$SUMS.minisig" -D "$tmp/check" >/dev/null 2>&1 || die "re-download $SUMS"
  cmp -s "$tmp/$SUMS" "$tmp/check/$SUMS" || die "$SUMS on the release differs from the one just uploaded"
  minisign -V -p "$MINISIGN_PUB" -m "$tmp/check/$SUMS" -x "$tmp/check/$SUMS.minisig" >>"$LOGDIR/publish.log" 2>&1 || die "signature of $SUMS does not verify against build/keys/$KEYPLAT.pub"
  echo "signature: $SUMS verified with build/keys/$KEYPLAT.pub" >> "$sums"
  log "publish OK: https://github.com/$GH_REPO/releases/tag/$tag"; cat "$sums" | tee -a "$LOGDIR/main.log" >/dev/null
}

write_report() { # a draft for the agent's REPORT block
  local tag=unknown; electron_version >/dev/null && tag="$(tag_name)"
  local r="$LOGDIR/REPORT-draft.md"
  {
    echo "PLATFORM: $PLAT-$ARCH"; echo "TAG: $tag"; echo "ELECTRON_REF: $REF"
    echo "ELECTRON_VERSION: $(electron_version 2>/dev/null)"; echo "CHROMIUM: $(cat "$STATE/chromium-version" 2>/dev/null)"
    echo "ELECTRON_BASE: $(cat "$STATE/electron-base" 2>/dev/null)"; echo "ELECTRON_PATCHED: $(cat "$STATE/electron-head" 2>/dev/null)"
    echo "SERIES_COMMIT: $(git -C "$REPO" rev-parse HEAD)"; echo; echo "TIMINGS:"; cat "$LOGDIR/timings.txt" 2>/dev/null
    # state/tests.txt survives between runs; a run without the test step must not report an older run's gates.
    echo; echo "TESTS:"
    if [ "$TESTS_RAN" = 1 ]; then cat "$STATE/tests.txt" 2>/dev/null; else echo "gates not run (the test step did not run in this run)"; fi
    echo; echo "FILES (sha256  bytes  name):"; cat "$STATE/published-$tag.txt" 2>/dev/null || echo "(not published)"
  } > "$r"
}

main() {
  parse_args "$@"
  LOGDIR="$ROOT/logs/$(date '+%Y%m%d-%H%M%S')-${REF//\//_}-erfana.$REV"
  mkdir -p "$LOGDIR"; ln -sfn "$LOGDIR" "$ROOT/logs/latest"
  log "erfana-engine build: $PLAT-$ARCH ref=$REF rev=$REV root=$ROOT logs=$LOGDIR"
  trap write_report EXIT
  use_build_gitconfig
  local started=0 s
  for s in "${STEPS[@]}"; do
    if [ -n "$ONLY" ]; then [ "$s" = "$ONLY" ] || continue
    elif [ -n "$FROM" ] && [ $started = 0 ]; then [ "$s" = "$FROM" ] || continue; fi
    started=1
    local t0=$SECONDS; log "== step $s"
    "step_$s"
    echo "$s: $(( (SECONDS - t0) / 60 )) min" >> "$LOGDIR/timings.txt"
  done
  log "DONE. Report draft: $LOGDIR/REPORT-draft.md"
}
