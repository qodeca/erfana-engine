#!/bin/bash
# port-check.sh – can Erfana's Electron patch series still be applied to <ref>?
#
#   tools/port-check.sh [<electron ref>]  default: origin/main  (env ELECTRON_CLONE=<clone>, default .local/electron)
#   ./port-check.sh origin/46-x-y
#   ./port-check.sh v46.0.0                 any tag, branch or commit
#   NO_FETCH=1 ./port-check.sh <ref>        skip "git fetch" (offline re-run)
#
# What it does (nothing is built, nothing is pushed, your branches are untouched):
#   1. fetches electron/electron and checks <ref> out in a throw-away clone (.local/scratch/);
#   2. replays the Electron-side series (PR #54314 commits + Erfana fixes) with
#      tools/port.sh and runs its sanity checks;
#   3. reads the Chromium version <ref> pins in DEPS, downloads only the Chromium
#      files our patches touch (Gitiles), and trial-applies every Chromium patch
#      with git am, after Electron's own patches for the same files;
#   4. checks the Chromium API names the Electron-side code compiles against.
# Exit code 0 = the series still ports; 1 = something needs a person (see FAILED).
# This is the seed of the weekly "always newest" canary: run it for origin/main
# and for the release branch we ship from.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"   # repo root (series/, tools/)
# A clone of electron/electron; a partial clone is enough (made on first run).
export ELECTRON_CLONE="${ELECTRON_CLONE:-$here/.local/electron}"
repo="$ELECTRON_CLONE"
mkdir -p "$here/.local/scratch"
[ -d "$repo/.git" ] || git clone -q --filter=blob:none --no-checkout https://github.com/electron/electron.git "$repo" || { echo "FAILED: could not clone electron/electron"; exit 1; }
ref="${1:-origin/main}"
[ "${NO_FETCH:-0}" = 1 ] || git -C "$repo" fetch -q --tags origin || echo "WARN: fetch failed, using what is already cloned"
commit="$(git -C "$repo" rev-parse --verify -q "$ref^{commit}")" || { echo "FAILED: unknown ref $ref"; exit 1; }
short="$(echo "$commit" | cut -c1-10)"
tree="$here/.local/scratch/clone-$short"
log="$here/.local/scratch/port-check-$short.log"
rm -rf "$tree"
echo "== port-check: $ref ($short, $(git -C "$repo" log -1 --format=%cs "$commit"))" | tee "$log"
# A clone, never a git worktree (CLAUDE.md). --shared borrows the objects of $repo; $repo is itself a
# partial clone, so the new clone gets the same GitHub remote to fetch a missing blob from.
make_clone() {
  git clone -q --shared --no-checkout "$repo" "$tree" &&
  git -C "$tree" remote set-url origin https://github.com/electron/electron.git &&
  git -C "$tree" config core.repositoryformatversion 1 &&
  git -C "$tree" config extensions.partialClone origin &&
  git -C "$tree" config remote.origin.promisor true &&
  git -C "$tree" config remote.origin.partialclonefilter blob:none &&
  git -C "$tree" checkout -q --detach "$commit"
}
make_clone 2>>"$log" || { echo "FAILED: could not check out $ref" | tee -a "$log"; exit 1; }
rc=0
echo "-- Electron side" | tee -a "$log"
"$here/tools/port.sh" "$tree" 2>&1 | tee -a "$log"; [ "${PIPESTATUS[0]}" = 0 ] || rc=1
echo "-- Chromium side" | tee -a "$log"
"$here/tools/chromium-check.sh" "$commit" 2>&1 | tee -a "$log"; [ "${PIPESTATUS[0]}" = 0 ] || rc=1
[ "${KEEP_CLONE:-0}" = 1 ] || rm -rf "$tree"
if [ $rc = 0 ]; then echo "== PASS: the series ports to $ref (not a build – see series/PORT-REPORT.md for what only a build proves)" | tee -a "$log"
else echo "== FAIL: $ref needs attention – see the FAILED/MISSING lines above (log: $log)" | tee -a "$log"; fi
exit $rc
