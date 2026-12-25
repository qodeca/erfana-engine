#!/bin/bash
# Shared steps for build-macos.sh and build-linux.sh. Not run directly.
# See build/BUILD.md for what each step does and why.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"     # this repository
BUILD_TOOLS_REPO=https://github.com/electron/build-tools.git
BUILD_TOOLS_COMMIT=ed66b88160bda3f2297af1fbb610e505ee144e76     # proven on macOS 2026-12-17
ELECTRON_GIT=https://github.com/electron/electron.git
GH_REPO=qodeca/erfana-engine
# Source fork that receives the source tag v<electron-version>-erfana.<n> at publish (PLAN E8). Empty until the owner
# names the fork: the tag is then made and checked locally but not pushed.
SOURCE_GIT="${ERFANA_SOURCE_GIT:-}"
STEPS=(preflight tools checkout init sync build package test publish)
MIN_FREE_GB=200

usage() {
  cat <<EOF
Usage: $(basename "$0") --ref <electron ref> --rev <n> [options]
       $(basename "$0") --drop <old build root>
  --ref <ref>        Electron tag, branch or commit to build on (e.g. v46.0.0-beta.5)
  --rev <n>          Erfana revision; the release tag is v<electron-version>-erfana.<n>
  --root <dir>       Build root (default \$ERFANA_BUILD_ROOT or <this repo>/.local/build)
  --version <x.y.z>  Electron version text; required unless --ref is exactly an upstream v* tag
  --from <step>      Start at this step; steps: ${STEPS[*]}
  --only <step>      Run one step only
  --skip-tests       Skip the test step (the report says so)
  --no-upload        Stop after package/test; do not sign or upload
  --clean-out        Delete the build output (out/Release) before the build step; the run must include build
  --remote-cache     Build with Electron's remote build cache (siso); stops if its token is missing or invalid
  --drop <dir>       Delete an old, stale build root (not the current one) and exit
Env:
  ERFANA_MINISIGN_KEY            path to THIS machine's minisign SECRET key
                                 (default <repo>/.local/keys/erfana-electron-<platform>.key)
  ERFANA_MINISIGN_PASSWORD_FILE  optional file holding the key password (fed on stdin)
  ERFANA_SOURCE_GIT              source fork URL that receives the source tag at publish (PLAN E8); unset = tag kept locally
  ERFANA_CRASH_FILES_DIR         folder that keeps the crash files of each build (default <repo>/.local/crash-files)
  ALLOW_TEST_FAILURES=1          publish even if the spec subset fails (report lists it)
  ERFANA_ALLOW_DIRTY_SOURCE=1    only for build/tests: skip the clean-and-pushed check of this repo
EOF
}

REF=""; REV=""; FROM=""; ONLY=""; SKIP_TESTS=0; NO_UPLOAD=0; VERSION=""; CLEAN_OUT=0; REMOTE_CACHE=0; DROP=""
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
      --clean-out) CLEAN_OUT=1; shift;;
      --remote-cache) REMOTE_CACHE=1; shift;;
      --drop) DROP="$2"; shift 2;;
      -h|--help) usage; exit 0;;
      *) echo "Unknown argument: $1"; usage; exit 2;;
    esac
  done
  [ -n "$DROP" ] || { [ -n "$REF" ] && [ -n "$REV" ]; } || { usage; exit 2; }
  [ -n "$DROP" ] || case "$REV" in *[!0-9]*) echo "--rev must be a number"; exit 2;; esac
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
  # Crash files (symbols) of each build, one folder per tag, outside the build root (BUILD.md § 8).
  CRASH_ROOT="${ERFANA_CRASH_FILES_DIR:-$REPO/.local/crash-files}"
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

# ---- release guards (BUILD.md § 6 Guards; forced-failure tests: bash build/tests/run.sh) ----
# 1. A build comes from a clean checkout of a pushed commit of this repository: no local change (tracked or
#    untracked, ignored files aside) and HEAD on a remote branch or a pushed tag.
guard_source_pushed() { # <repo>
  local repo="$1" dirty head
  [ "${ERFANA_ALLOW_DIRTY_SOURCE:-0}" = 1 ] && { log "WARNING: ERFANA_ALLOW_DIRTY_SOURCE=1 – clean-and-pushed check of $repo skipped"; return 0; }
  dirty="$(git -C "$repo" status --porcelain)" || die "git status failed in $repo"
  [ -z "$dirty" ] || die "this repository has local changes; a build must come from a clean checkout of a pushed commit – commit and push, or discard them: $(printf '%s\n' "$dirty" | head -5 | tr '\n' ' ')"
  git -C "$repo" fetch -q origin || die "cannot fetch origin in $repo"
  head="$(git -C "$repo" rev-parse HEAD)" || die "no HEAD in $repo"
  [ -n "$(git -C "$repo" branch -r --contains "$head")" ] && return 0
  git -C "$repo" ls-remote --tags origin | awk '{print $1}' | grep -qx "$head" && return 0
  die "commit $head of this repository is not on GitHub (no remote branch or tag holds it); push it first – a build must come from a pushed commit"
}
# 1. The Electron base commit must come from upstream: on a remote branch, or exactly the commit of the
#    upstream tag --ref names.
guard_electron_upstream() { # <electron dir> <ref> <base commit>
  local edir="$1" ref="$2" base="$3" t
  t="$(git -C "$edir" ls-remote origin "refs/tags/$ref^{}" "refs/tags/$ref" 2>/dev/null | awk '{print $1}' | tail -1)"
  [ -n "$t" ] && [ "$t" = "$base" ] && return 0
  [ -n "$(git -C "$edir" branch -r --contains "$base" 2>/dev/null)" ] && return 0
  die "Electron commit $base ($ref) is not on an upstream branch or tag; build only from a pushed upstream ref"
}
# 8. The version text: --version, or the exact upstream v* tag at the base commit. A ref past a tag needs --version
#    (9001cc02 was labelled 46.0.0-beta.6 by "nearest tag" though it is 6 commits past v46.0.0-beta.6).
resolve_version() { # <electron dir> <base commit> – sets VERSION or dies (no subshell, so die stops the run)
  local edir="$1" base="$2" exact near
  [ -n "$VERSION" ] && return 0
  exact="$(git -C "$edir" describe --tags --exact-match --match 'v[0-9]*' --exclude '*-erfana.*' "$base" 2>/dev/null)"
  if [ -n "$exact" ]; then VERSION="${exact#v}"; return 0; fi
  near="$(git -C "$edir" describe --tags --match 'v[0-9]*' --exclude '*-erfana.*' "$base" 2>/dev/null)"
  die "--ref $REF ($base) is not exactly an upstream v* tag (git describe: ${near:-none}); pass --version <x.y.z> explicitly"
}
# 2. BUILD-INFO is written only by the package step: its sha256 goes to state, and publish refuses a file that differs.
build_info_hash_file() { echo "$STATE/build-info-$(tag_name)-$PLAT-$ARCH.sha256"; }
record_build_info_hash() { # <BUILD-INFO file> <hash file>
  sha256 "$1" > "$2" || die "cannot write $2"
}
check_build_info_hash() { # <BUILD-INFO file> <hash file>
  [ -f "$1" ] || die "missing $1 – run --from package"
  [ -f "$2" ] || die "no recorded hash for $(basename "$1") ($2) – BUILD-INFO is written only by the package step; run --from package"
  [ "$(sha256 "$1")" = "$(tr -d ' \n' < "$2")" ] || die "$(basename "$1") differs from the file the package step wrote (hand-edited?) – BUILD-INFO is written only by the script; run --from package"
}
# 3. Publish never touches a promoted release (one that is no longer a pre-release): no --clobber there.
guard_prerelease() { # <tag> – ok when the release is missing or a pre-release
  local pre
  pre="$(gh release view "$1" -R "$GH_REPO" --json isPrerelease -q .isPrerelease 2>/dev/null)" || return 0
  [ "$pre" = true ] || die "release $1 is promoted (not a pre-release); publish never uploads to or replaces files on a promoted release"
}
# 4. Licence notices: the Electron zip must hold Chromium's real credits (LICENSES.chromium.html, generated by
#    licenses.py), not a missing, empty or stub file. A full Chromium build lists ~500 products.
LICENCE_MIN_PRODUCTS=100
licence_products() { # <zip> – how many products LICENSES.chromium.html in the zip lists (0 when missing)
  unzip -p "$1" LICENSES.chromium.html 2>/dev/null | grep -o '<div class="product">' | wc -l | tr -d ' '
}
guard_licence_notices() { # <zip>
  local n; n="$(licence_products "$1")"
  [ "${n:-0}" -ge "$LICENCE_MIN_PRODUCTS" ] || die "$(basename "$1"): LICENSES.chromium.html is missing, empty or not Chromium's real credits ($n products, need >= $LICENCE_MIN_PRODUCTS); do not publish a build without its licence notices"
}
# Every zip a release carries (electron, chromedriver, mksnapshot) ships the notices, not only the Electron zip.
guard_every_zip_licensed() { # <stage dir>
  local z; local found=0
  for z in "$1"/*.zip; do [ -f "$z" ] || continue; found=1; guard_licence_notices "$z"; done
  [ "$found" = 1 ] || die "no zip in $1 – run --from package"
}
# 5. --clean-out deletes the build output, so it is allowed only in a run that includes the build step.
guard_clean_out() {
  [ "$CLEAN_OUT" = 1 ] || return 0
  local i b; b=-1; for i in "${!STEPS[@]}"; do [ "${STEPS[$i]}" = build ] && b=$i; done
  if [ -n "$ONLY" ]; then [ "$ONLY" = build ] && return 0
  elif [ -z "$FROM" ]; then return 0
  else for i in "${!STEPS[@]}"; do [ "${STEPS[$i]}" = "$FROM" ] && [ "$i" -le "$b" ] && return 0; done; fi
  die "--clean-out deletes $OUT and is allowed only in a run that includes the build step"
}
# 5. --drop deletes an old build root: a real folder (no link) that looks like a build root, never the current
#    root, this repository, the home folder or anything that contains them.
drop_root() { # <dir>
  local d="$1" real cur p
  [ -e "$d" ] || die "--drop: $d does not exist"
  [ -L "$d" ] && die "--drop: $d is a symbolic link; pass the real folder"
  real="$(cd "$d" && pwd -P)" || die "--drop: cannot open $d"
  [ "$real" = / ] && die "--drop: refusing to delete /"
  cur="$(cd "$ROOT" && pwd -P)"
  for p in "$cur" "$(cd "$REPO" && pwd -P)" "$(cd "$HOME" && pwd -P)"; do
    case "$p/" in "$real"/*) die "--drop: $real is (or holds) the current build root, this repository or the home folder";; esac
  done
  case "$real/" in "$cur"/*) die "--drop: $real is inside the current build root $cur";; esac
  [ -f "$real/electron/.gclient" ] || [ -d "$real/electron/src/out" ] || die "--drop: $real does not look like a build root (no electron/.gclient or electron/src/out)"
  log "dropping stale build root $real"
  rm -rf -- "$real" || die "--drop: could not delete all of $real"
  log "dropped $real"
}
# 6. Keep the machine awake for the whole run (a sleeping machine stops a multi-hour build).
KEEP_AWAKE_OS="${KEEP_AWAKE_OS:-$(uname -s)}"
sleep_lock_held() { # Linux: does the process <pid> hold a sleep lock with our name?
  timeout 5 systemd-inhibit --list --no-pager --no-legend 2>/dev/null \
    | awk -v pid="$1" '/erfana-engine/ { for (i = 1; i <= NF; i++) if ($i == pid) found = 1 } END { exit !found }'
}
keep_awake() {
  local pid waited=0
  case "$KEEP_AWAKE_OS" in
    Darwin)
      command -v caffeinate >/dev/null || die "caffeinate not found – the Mac would sleep during the build"
      caffeinate -dimsu -w $$ & pid=$!
      sleep 1; kill -0 "$pid" 2>/dev/null || die "caffeinate exited at once – the Mac would sleep during the build"
      log "keep-awake: caffeinate (pid $pid) until this run ends";;
    Linux)
      if command -v systemd-inhibit >/dev/null; then
        systemd-inhibit --what=sleep:idle --who=erfana-engine --why="erfana-engine build" --mode=block tail --pid=$$ -f /dev/null & pid=$!
        # The system can refuse late: after 25 s when it waits for an admin password that nobody types (a remote desktop
        # session). So look for the lock itself, not only for the process.
        while [ "$waited" -lt "${KEEP_AWAKE_WAIT:-30}" ] && kill -0 "$pid" 2>/dev/null; do
          sleep 1; waited=$((waited + 1))
          if sleep_lock_held "$pid"; then log "keep-awake: systemd-inhibit holds the sleep lock (pid $pid) until this run ends"; return 0; fi
        done
        log "WARNING: no sleep lock – the system did not give it, so the machine may sleep and stop the build. Switch off automatic suspend until the run ends (BUILD.md § 7)"
      else log "WARNING: systemd-inhibit not found – the machine may sleep during the build"; fi;;
    *) log "WARNING: no keep-awake for $KEEP_AWAKE_OS";;
  esac
}
# 7. --remote-cache: the build-tools config must use siso and the RBE credential helper must report a valid
#    token; otherwise stop instead of quietly building without the cache. Without the flag the build is local.
guard_remote_cache() {
  local cfg="$BT/configs/evm.erfana-release.json" mode want=none
  [ "$REMOTE_CACHE" = 1 ] && want=siso
  mode="$(node -p 'require(process.argv[1]).remoteBuild' "$cfg" 2>/dev/null)" || die "cannot read remoteBuild from $cfg"
  [ "$mode" = "$want" ] || die "build-tools config remoteBuild is '$mode' but this run wants '$want' (--remote-cache $( [ "$REMOTE_CACHE" = 1 ] && echo given || echo not given )); run --from init"
  if [ "$REMOTE_CACHE" = 1 ]; then
    e d rbe status >>"$LOGDIR/build.log" 2>&1 || die "--remote-cache: the build cache token is missing or invalid (e d rbe status failed); run: node $BT/src/e d rbe login"
    log "remote cache: on (siso, token valid)"
  else log "remote cache: off (--remote-cache not given) – local build"; fi
}
# 9. The patched Electron tree hash, recorded next to the commit: the commit differs per machine (commit dates),
#    the tree must not.
require_patched_tree() {
  [ -s "$STATE/electron-head-tree" ] || die "no patched tree hash in $STATE/electron-head-tree – run --from checkout"
}

# 10. Source tag (PLAN E8): the patched Electron commit carries the release tag, and the tag's tree must equal
#     BUILD-INFO's electron_patched_tree. The commit differs per machine (commit dates), the tree must not, so a tag
#     another platform pushed first is checked by its tree, not by its commit.
guard_source_tag_tree() { # <git dir> <ref> <BUILD-INFO json>
  local want got
  want="$(node -p 'require(process.argv[1]).electron_patched_tree || ""' "$3" 2>/dev/null)"
  [ -n "$want" ] || die "$3 has no electron_patched_tree – cannot check the source tag"
  got="$(git -C "$1" rev-parse --verify -q "$2^{tree}")" || die "source tag $2 does not exist in $1"
  [ "$got" = "$want" ] || die "source tag $2 has tree $got but BUILD-INFO says $want – the tag does not hold the source that was built"
}
publish_source_tag() { # <tag> <BUILD-INFO json>
  local tag="$1" bi="$2"
  if ! git -C "$EDIR" rev-parse --verify -q "refs/tags/$tag" >/dev/null; then
    git -C "$EDIR" -c tag.gpgSign=false tag "$tag" "$(cat "$STATE/electron-head")" || die "cannot make the source tag $tag in $EDIR"
  fi
  guard_source_tag_tree "$EDIR" "refs/tags/$tag" "$bi"
  if [ -z "$SOURCE_GIT" ]; then
    log "source tag $tag: made and checked locally, not pushed (no source fork set: ERFANA_SOURCE_GIT, PLAN E8)"; return 0
  fi
  if git -C "$EDIR" ls-remote --exit-code --tags "$SOURCE_GIT" "refs/tags/$tag" >/dev/null 2>&1; then
    git -C "$EDIR" fetch -q "$SOURCE_GIT" "+refs/tags/$tag:refs/erfana/source-tag" || die "cannot fetch the source tag $tag from $SOURCE_GIT"
    guard_source_tag_tree "$EDIR" refs/erfana/source-tag "$bi"
    log "source tag $tag: already on $SOURCE_GIT with the same tree"
  else
    run_logged publish git -C "$EDIR" push "$SOURCE_GIT" "refs/tags/$tag:refs/tags/$tag" || die "cannot push the source tag $tag to $SOURCE_GIT"
    log "source tag $tag: pushed to $SOURCE_GIT"
  fi
}

# 11. The kept symbols must belong to the binary that ships: a reused root keeps symbols of older builds next to
#     the new ones, and a report read with the wrong ones shows no function names.
guard_crash_files() { # <symbols.zip> <module name> <module id>
  local list; list="$(unzip -Z1 "$1" 2>/dev/null)" || die "cannot read $1"
  [ -n "$3" ] || die "cannot read the module id of the built $2"
  grep -qxF "breakpad_symbols/$2/$3/$2.sym" <<<"$list" || die "$1 has no symbols for the built $2 (module id $3) – run --from build"
  [ -n "$(unzip -p "$1" "breakpad_symbols/$2/$3/$2.sym" 2>/dev/null | head -c 1)" ] || die "$1: the symbols for the built $2 (module id $3) are empty – to make them again, delete $(dirname "$1")/gen/electron/electron_*_sym*.stamp, then run --only build and --only package"
}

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
  guard_source_pushed "$REPO"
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
  CFG="$cfg" VER="$ver" EXTRA="$(platform_gn_args)" GITCACHE="$ROOT/git-cache" RC="$REMOTE_CACHE" node -e '
    const fs=require("fs"); const c=JSON.parse(fs.readFileSync(process.env.CFG,"utf8"));
    const args=[`import("//electron/build/args/release.gn")`, `override_electron_version = "${process.env.VER}"`];
    if (process.env.RC==="1") args.push("use_remoteexec = true", "use_siso = true");
    for (const l of process.env.EXTRA.split("\n")) if (l.trim()) args.push(l.trim());
    c.remoteBuild = process.env.RC==="1" ? "siso" : "none";
    c.gen.args=args; c.env=c.env||{}; c.env.GIT_CACHE_PATH=process.env.GITCACHE;
    fs.writeFileSync(process.env.CFG, JSON.stringify(c,null,2)+"\n");' || die "write gn args"
  log "gn args: release.gn + override_electron_version=$ver $(platform_gn_args | tr '\n' ' ')$( [ "$REMOTE_CACHE" = 1 ] && echo '+ remote cache (siso)')"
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
  guard_electron_upstream "$EDIR" "$REF" "$base"
  git -C "$EDIR" cherry-pick --abort >/dev/null 2>&1
  git -C "$EDIR" checkout -q -f -B erfana-build "$base" || die "checkout $base"
  git -C "$EDIR" clean -q -fd -e node_modules
  resolve_version "$EDIR" "$base"
  echo "$VERSION" > "$STATE/version"
  run_logged port "$REPO/tools/port.sh" "$EDIR" || die "the patch series does not apply to $REF – see $LOGDIR/port.log and UPDATE.md"
  grep 'STEP|' "$LOGDIR/port.log" | tail -12 | tee -a "$LOGDIR/main.log" >/dev/null
  git -C "$EDIR" rev-parse HEAD > "$STATE/electron-head"; echo "$base" > "$STATE/electron-base"
  git -C "$EDIR" rev-parse 'HEAD^{tree}' > "$STATE/electron-head-tree"
  log "checkout OK: $REF ($base) + series -> $(cat "$STATE/electron-head") (tree $(cat "$STATE/electron-head-tree")), version $VERSION"
}

step_sync() {
  # Shallow sync; --reset makes a re-run start from clean dependency trees, so
  # Electron's patches (and ours) are applied from zero every time. No -D: on a
  # reused root src/ carries the last build's patch commits, so gclient checks
  # it out again, and -D then deletes every folder git does not track there,
  # src/electron (the solution itself) and third_party/electron_node included,
  # and the patch step fails (seen in the E13 build).
  ( cd "$ROOT" && run_logged sync node "$BT/src/e" sync -- --no-history --reset ) || die "e sync (gclient sync / patch apply)"
  log "sync OK"
}

# Deletes the finished app, so that the build puts it together again. On macOS the stamp must go too: it says that the
# links of the framework (Versions/Current) are made, and with it ninja does not make them again.
delete_old_app() {
  rm -rf "$OUT/Electron Framework.framework" "$OUT"/Electron*.app
  rm -f "$OUT/obj/electron/run_electron_framework_package.stamp"
}

step_build() {
  if [ "$CLEAN_OUT" = 1 ]; then log "--clean-out: deleting $OUT"; rm -rf -- "$OUT" || die "cannot delete $OUT"; fi
  guard_remote_cache
  delete_old_app
  platform_prebuild
  local t0=$SECONDS
  ( cd "$ROOT" && NINJA_SUMMARIZE_BUILD=1 run_logged build node "$BT/src/e" build \
      --target electron:release_build electron:electron_chromedriver_zip third_party/breakpad:minidump_stackwalk \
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
  require_patched_tree
  guard_every_zip_licensed "$st"
  local licences; licences="$(licence_products "$st/electron-v$ver-$PLAT-$ARCH.zip")"
  local chromium; chromium="$(awk "/'chromium_version':/{getline; gsub(/[ ',]/,\"\"); print; exit}" "$EDIR/DEPS")"
  echo "$chromium" > "$STATE/chromium-version"
  cat > "$st/BUILD-INFO-$PLAT-$ARCH.json" <<EOF
{
  "tag": "$(tag_name)",
  "electron_version": "$ver",
  "electron_ref": "$REF",
  "electron_base_commit": "$(cat "$STATE/electron-base")",
  "electron_patched_commit": "$(cat "$STATE/electron-head")",
  "electron_patched_tree": "$(cat "$STATE/electron-head-tree")",
  "chromium_version": "$chromium",
  "licence_products": $licences,
  "series_repo_commit": "$(git -C "$REPO" rev-parse HEAD)",
  "build_tools_commit": "$BUILD_TOOLS_COMMIT",
  "platform": "$PLAT-$ARCH",
  "gn_args": $(node -p 'JSON.stringify(require(process.argv[1]).gen.args)' "$BT/configs/evm.erfana-release.json"),
  "toolchain": $(platform_toolchain_json),
  "built_at": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
}
EOF
  # The hash comes last: publish needs it, so a build whose crash files were not kept cannot be published.
  rm -f -- "$(build_info_hash_file)"
  keep_crash_files "$st/BUILD-INFO-$PLAT-$ARCH.json"
  record_build_info_hash "$st/BUILD-INFO-$PLAT-$ARCH.json" "$(build_info_hash_file)"
  log "package OK: $st"; ls -l "$st" | tee -a "$LOGDIR/main.log" >/dev/null
}

# Keeps the files that turn a crash report of this build into function names, on this machine only: never in the
# release folder, never uploaded. An earlier set of the same tag is renamed, not deleted.
keep_crash_files() { # <BUILD-INFO json>
  local dir="$CRASH_ROOT/$(tag_name)-$KEYPLAT" new="$CRASH_ROOT/.new-$(tag_name)-$KEYPLAT"
  ( cd "$SRC" && run_logged package python3 electron/script/zip-symbols.py -b "$OUT" ) || die "zip-symbols.py failed"
  guard_crash_files "$OUT/symbols.zip" "$CRASH_MODULE" "$(platform_module_id)"
  rm -rf -- "$new"; mkdir -p "$new" || die "cannot make $new"
  cp "$OUT/symbols.zip" "$OUT/minidump_stackwalk" "$1" "$new/" || die "cannot copy the crash files to $new"
  if [ -e "$dir" ]; then mv "$dir" "$dir.old-$(date '+%Y%m%d-%H%M%S')" || die "cannot rename the older $dir"; fi
  mv "$new" "$dir" || die "cannot move the crash files to $dir"
  log "crash files kept: $dir ($CRASH_MODULE $(platform_module_id))"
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

# macOS asks "Allow … to use Bluetooth?" when it has no answer yet for the program that starts the app (such as
# Terminal), and the app stands still until a person answers. In the middle of G1 that stopped a navigator.serial
# test for 129 s (issue #46), so the question comes first, on its own.
ask_bluetooth_question() { # <electron binary> <limit in seconds>
  local pid i rc=0
  "$1" "$REPO/build/lib/bluetooth-question" --user-data-dir="$STATE/bluetooth-question-profile" -ApplePersistenceIgnoreState YES >>"$LOGDIR/test.log" 2>&1 & pid=$!
  for ((i = 0; i < $2; i++)); do
    if ! kill -0 "$pid" 2>/dev/null; then
      wait "$pid" || rc=$?
      [ "$rc" -eq 0 ] || die "the Bluetooth question app failed (exit $rc) – see $LOGDIR/test.log"
      log "Bluetooth question: answered or not needed"; return 0
    fi
    [ "$i" -ne 5 ] || log "ACTION: look at the screen. If macOS asks to use Bluetooth, answer it; the tests wait for up to $2 s"
    sleep 1
  done
  kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  die "nobody answered the macOS question about Bluetooth in $2 s – answer it, then run --from test --no-upload (issue #46)"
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
    local files="spec/webview.spec.ts spec/api-web-contents.spec.ts spec/api-debugger.spec.ts spec/chromium.spec.ts spec/api-session.spec.ts spec/erfana-surface-embed-fixes.spec.ts spec/erfana-fullscreen-activation.spec.ts"
    if declare -F platform_pretest >/dev/null; then platform_pretest; fi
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
  check_build_info_hash "$st/BUILD-INFO-$PLAT-$ARCH.json" "$(build_info_hash_file)"
  guard_every_zip_licensed "$st"
  publish_source_tag "$tag" "$st/BUILD-INFO-$PLAT-$ARCH.json"
  guard_prerelease "$tag"
  if ! gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1; then
    gh release create "$tag" -R "$GH_REPO" --prerelease --target "$head" --title "erfana-engine $ver-erfana.$REV (modified build, based on Electron $ver)" \
      --notes "Electron $ver with Erfana's patch series (series/ at $head). Built by build/ scripts; one platform per machine. Each platform has its own SHASUMS256-<platform>.txt and .minisig, signed by that machine's key; verify with build/keys/<platform>.pub. Known risk: up to about 5 seconds after a user click, a page may switch to full screen, also when the user has already moved to another part of the app. It then stays full screen until somebody closes it. Stock Electron 46 refuses that (Chromium feature SuppressFullscreenFromUnfocusedView). This build turns that check off for every page, and an app cannot turn it on again. Electron 44 behaved the same way.${SOURCE_GIT:+ Source: ${SOURCE_GIT%.git}/tree/$tag}" \
      >>"$LOGDIR/publish.log" 2>&1 || gh release view "$tag" -R "$GH_REPO" >/dev/null 2>&1 || die "gh release create $tag"
  fi
  guard_prerelease "$tag"   # again: the release may have existed already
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
    echo "ELECTRON_BASE: $(cat "$STATE/electron-base" 2>/dev/null)"; echo "ELECTRON_PATCHED: $(cat "$STATE/electron-head" 2>/dev/null) (tree $(cat "$STATE/electron-head-tree" 2>/dev/null))"
    echo "SERIES_COMMIT: $(git -C "$REPO" rev-parse HEAD)"; echo; echo "TIMINGS:"; cat "$LOGDIR/timings.txt" 2>/dev/null
    # state/tests.txt survives between runs; a run without the test step must not report an older run's gates.
    echo; echo "TESTS:"
    if [ "$TESTS_RAN" = 1 ]; then cat "$STATE/tests.txt" 2>/dev/null; else echo "gates not run (the test step did not run in this run)"; fi
    echo; echo "FILES (sha256  bytes  name):"; cat "$STATE/published-$tag.txt" 2>/dev/null || echo "(not published)"
  } > "$r"
}

main() {
  parse_args "$@"
  if [ -n "$DROP" ]; then
    LOGDIR="$ROOT/logs/$(date '+%Y%m%d-%H%M%S')-drop"; mkdir -p "$LOGDIR"
    drop_root "$DROP"; exit 0
  fi
  LOGDIR="$ROOT/logs/$(date '+%Y%m%d-%H%M%S')-${REF//\//_}-erfana.$REV"
  mkdir -p "$LOGDIR"; ln -sfn "$LOGDIR" "$ROOT/logs/latest"
  log "erfana-engine build: $PLAT-$ARCH ref=$REF rev=$REV root=$ROOT logs=$LOGDIR"
  trap write_report EXIT
  guard_clean_out
  keep_awake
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
