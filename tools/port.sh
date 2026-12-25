#!/bin/bash
# Apply Erfana's Electron patch series on top of the commit checked out in a
# checkout. Deterministic: the same steps build the erfana/* branches and run
# the canary (port-check.sh).
#   port.sh <checkout-dir>
# Prints "STEP|<name>|<status>|<detail>" lines; exit 1 on the first failure.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
wt="$1"
PR_MAIN=18db47f22a          # refactor: host <webview> guests through Surface Embed ...
PR_GNFMT=d2ebbd30a5         # chore: gn format
# 63a2ffc756 (docs) is skipped on purpose: docs change too often to carry.
# rerere off and a fixed conflict style: the result must not depend on what a
# machine's git has recorded or is configured to do.
g() { git -C "$wt" -c user.name=Qodeca -c user.email=noreply@qodeca.com -c commit.gpgsign=false \
  -c rerere.enabled=false -c rerere.autoUpdate=false -c merge.conflictStyle=merge -c core.autocrlf=false "$@"; }
die() { echo "STEP|$1|FAILED|$2"; exit 1; }
base="$(g rev-parse HEAD)"
mkdir -p "$here/.local/scratch"
# The PR commits are pinned in series/electron/pr54314.bundle (it needs the PR's
# base commit, which every full electron/electron clone has). Fall back to the
# PR ref on GitHub if the bundle cannot be read.
# Always unpack the bundle, even when the commits are already known: a partial
# (blob:none) clone can know them from an upstream branch without their blobs,
# and GitHub then refused to serve them on demand ("upload-pack: not our ref"),
# so the cherry-pick stopped half-way - port-check failed on a machine's first
# run and passed on a later one. "git fetch <bundle>" would skip the objects
# when the tip commit is already known; "bundle unbundle" always stores them.
if g bundle unbundle "$here/series/electron/pr54314.bundle" >/dev/null 2>&1; then
  g update-ref refs/erfana/pr54314 "$PR_GNFMT"
else
  g fetch -q https://github.com/electron/electron.git "+refs/pull/54314/head:refs/erfana/pr54314" 2>/dev/null
fi
g cat-file -e "$PR_GNFMT^{commit}" 2>/dev/null || die fetch-pr "PR #54314 commits $PR_MAIN/$PR_GNFMT not found (bundle and GitHub PR ref both failed)"

unmerged() { g diff --name-only --diff-filter=U; }
pick() { # pick <commit> <step-name> <extra message>
  local c="$1" step="$2" note="$3" resolved=""
  local out; out="$(g cherry-pick --no-commit "$c" 2>&1)"
  # A conflict is expected; anything else (for example a blob a partial clone
  # could not fetch) leaves a half-applied tree and must stop the run here.
  local bad; bad="$(echo "$out" | grep -E '^(fatal|error): ' | grep -v '^error: could not apply ' | head -2 | tr '\n' ';')"
  [ -z "$bad" ] || die "$step" "cherry-pick of $c failed: $bad"
  # The patch list is line-merged by git and that merge is not trustworthy
  # (it silently re-added entries whose files the target had deleted). Always
  # keep the target's list; our entries are appended by later steps.
  if ! g diff --quiet HEAD -- patches/chromium/.patches 2>/dev/null || unmerged | grep -qx 'patches/chromium/.patches'; then
    g checkout HEAD -- patches/chromium/.patches; resolved="$resolved .patches(kept target list)"
  fi
  # Upstream Chromium already has this fix on every version we target.
  if [ -e "$wt/patches/chromium/tolerate_a_stale_content_id_in_surfaceembedhost_attachconnector.patch" ]; then
    g rm -qf patches/chromium/tolerate_a_stale_content_id_in_surfaceembedhost_attachconnector.patch
    resolved="$resolved tolerate-patch(dropped, upstream)"
  fi
  for f in $(unmerged); do
    case "$f" in
      shell/browser/api/electron_api_web_contents.cc)
        python3 "$here/tools/resolve_wc.py" "$wt/$f" >/dev/null || die "$step" "resolver failed for $f"
        g add "$f"; resolved="$resolved web_contents.cc(known conflicts)";;
      shell/browser/api/electron_api_web_contents_impl.cc)
        # electron/electron#56291 (46-x-y: #56378) rewrote DetachFromOuterFrame, the PR deletes
        # it; resolve_56291.py also drops the rest of #56291's outer-frame code.
        grep -q RemoveFromOuterFrame "$wt/$f" || die "$step" "unexpected conflict in $f (not the known #56291 one)";;
      *) die "$step" "unexpected conflict in $f (resolve by hand, then teach tools/port.sh)";;
    esac
  done
  if [ "$step" = pr54314-refactor ]; then
    r56291="$(python3 "$here/tools/resolve_56291.py" "$wt" 2>&1)" || die "$step" "resolve_56291 failed: $r56291"
    if [ "$r56291" != absent ]; then
      g add shell/browser/api/electron_api_web_contents_impl.cc shell/browser/api/electron_api_web_contents.cc shell/browser/api/electron_api_web_contents.h spec/webview.spec.ts
      resolved="$resolved #56291(outer-frame code dropped)"
    fi
  fi
  g diff --cached --quiet && { echo "STEP|$step|SKIPPED|nothing to apply (already upstream?)"; g cherry-pick --abort 2>/dev/null; g reset -q --merge 2>/dev/null; return 0; }
  # The message goes through stdin: no temp file, so no git-dir path that
  # MSYS on Windows would mangle (it made every commit fail there).
  { g log -1 --format=%B "$c"; echo; echo "(cherry picked from commit $(g rev-parse "$c"), electron/electron#54314)"; if [ -n "$note" ]; then echo; echo "$note"; fi; } \
    | g commit -q --no-verify --author="$(g log -1 --format='%an <%ae>' "$c")" --date="$(g log -1 --format=%aD "$c")" -F - || die "$step" "commit failed"
  g cherry-pick --quit 2>/dev/null
  echo "STEP|$step|OK|${resolved:- clean}"
}

pick "$PR_MAIN" "pr54314-refactor" "Erfana port notes:
- patches/chromium/.patches keeps the target branch's list. The PR's
  tolerate_a_stale_content_id_in_surfaceembedhost_attachconnector.patch is
  dropped: Chromium 160+ already returns early in AttachConnector.
- electron_api_web_contents.cc: kept the target's newer code (for example
  DidReceiveFindReply and the SetMethod<&...> binding style) and applied the
  PR's change on top (SurfaceEmbedChildWebContentsAttached; _getSurfaceEmbedToken
  replaces attachToIframe/detachFromOuterFrame).
- Where the target carries electron/electron#56291 (detach guest WebContents
  on dispose): its RemoveFromOuterFrame helper, the Dispose() call to it, the
  DetachFromOuterFrame fix and the detachFromOuterFrame spec are dropped. A
  Surface Embed guest has no outer frame and is owned by api::WebContents, so
  Dispose() already deletes it; the window.close() regression spec is kept."
pick "$PR_GNFMT" "pr54314-gn-format" ""

# --- sanity checks a line-based merge cannot give -----------------------------
cd "$wt" || exit 1
grep -rIl '^<<<<<<< \|^>>>>>>> ' BUILD.gn filenames.gni lib shell typings patches/chromium/.patches 2>/dev/null | head -3 | grep -q . && die sanity "conflict markers left in the tree"
while IFS= read -r n || [ -n "$n" ]; do case "$n" in ''|'#'*) continue;; esac; [ -f "patches/chromium/$n" ] || die sanity ".patches lists $n but the file is missing"; done < patches/chromium/.patches
left="$(grep -rnE 'WebViewGuestDelegate|guest_delegate_|web_view_guest_delegate|::AttachToIframe|OuterFrame|attached_guest|GetOuterDelegateFrameTreeNodeId|attachToIframe|detachFromOuterFrame' BUILD.gn filenames.gni lib shell typings 2>/dev/null | head -5)"
[ -z "$left" ] || die sanity "code still refers to what the PR removed: $(echo "$left" | tr '\n' ';')"
for need in 'SurfaceEmbedChildWebContentsAttached@shell/browser/api/electron_api_web_contents.cc' '_getSurfaceEmbedToken@shell/browser/api/electron_api_web_contents.cc' '_getSurfaceEmbedToken@typings/internal-electron.d.ts' 'surface_embed::SurfaceEmbedHost::Create@shell/browser/electron_browser_client.cc' 'surface_embed::MaybeCreatePlugin@shell/renderer/renderer_client_base.cc' '//components/surface_embed/browser@BUILD.gn' 'application/x-chromium-surface-embed@lib/renderer/web-view/web-view-impl.ts'; do
  grep -qF -- "${need%%@*}" "${need#*@}" || die sanity "expected ${need%%@*} in ${need#*@}"
done
echo "STEP|sanity|OK|no markers, patch list consistent, no dangling references"
stale="$(grep -rlE 'attachToIframe|detachFromOuterFrame' spec 2>/dev/null | tr '\n' ' ')"
[ -n "$stale" ] && echo "STEP|stale-specs|INFO|the PR leaves these specs on the removed attachToIframe; fix 9 below rewrites them: $stale"

# --- Erfana fix 3 (Electron side) --------------------------------------------
fix3="$here/series/electron/erfana-fix-3-guest-lifetime-on-embedder-reload.diff"
if g apply --3way --index "$fix3" >/dev/null 2>"$here/.local/scratch/fix3.err"; then
  g commit -q --no-verify -m "fix: destroy <webview> guests when their embedder document is replaced

A guest is now a browser-owned WebContents, not an inner WebContents that
the embedder's frame tree destroys with the document. A reload, navigation
or renderer crash of the embedder would leave the guest running with nothing
to display it. Emit an internal '-frame-document-replaced' event on every
cross-document commit and let guest-view-manager destroy the guests of the
replaced document.

Erfana fix 3 on top of electron/electron#54314." || die fix3 "commit failed"
  echo "STEP|erfana-fix-3-guest-lifetime|OK|applied"
else
  die erfana-fix-3-guest-lifetime "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix3.err" | tr '\n' ';')"
fi

# --- Erfana fix 6 (Electron side) --------------------------------------------
fix6="$here/series/electron/erfana-fix-6-webview-fullscreen-mirror.diff"
if g apply --3way --index "$fix6" >/dev/null 2>"$here/.local/scratch/fix6.err"; then
  g commit -q --no-verify -m "fix: make the <webview> element fullscreen when its guest goes fullscreen

The <webview> element mirrors guest fullscreen by calling requestFullscreen()
on its plugin element. It did so on 'enter-html-full-screen', which the
browser emits after it has already granted the embedder fullscreen. Blink
only applies a grant to a request that is pending when the grant arrives, so
the late request never completed and the element never became fullscreen
(spec: 'should make parent frame element fullscreen too').

Emit an internal '-will-enter-html-full-screen' event on the guest before
the embedder is granted fullscreen and make the mirror request there - the
counterpart of the WillEnterFullscreen() message content sends to the outer
frame of an inner WebContents.

Erfana fix 6 on top of electron/electron#54314." || die fix6 "commit failed"
  echo "STEP|erfana-fix-6-webview-fullscreen|OK|applied"
else
  die erfana-fix-6-webview-fullscreen "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix6.err" | tr '\n' ';')"
fi

# --- Erfana fix 7 (Electron side) --------------------------------------------
fix7="$here/series/electron/erfana-fix-7-fullscreen-resync-after-transition.diff"
if g apply --3way --index "$fix7" >/dev/null 2>"$here/.local/scratch/fix7.err"; then
  g commit -q --no-verify -m "fix: re-send the fullscreen state when a macOS fullscreen transition ends

While the native fullscreen animation runs, IsFullscreenForTabOrPending()
answers true, so an HTML fullscreen exit made during the animation reaches
the renderer as 'still granted'. Blink completes an exit only on a granted ->
not granted change, and nothing re-sent the state after the animation, so the
window document and its <webview> guest stayed fullscreen and their
exitFullscreen() promises never settled (Erfana G-18).

When the window finishes entering or leaving fullscreen, re-send the visual
properties of the window's WebContents and of its <webview> guests.

Erfana fix 7 on top of electron/electron#54314." || die fix7 "commit failed"
  echo "STEP|erfana-fix-7-fullscreen-resync|OK|applied"
else
  die erfana-fix-7-fullscreen-resync "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix7.err" | tr '\n' ';')"
fi

# --- Erfana fix 9 (Electron specs) --------------------------------------------
fix9="$here/series/electron/erfana-fix-9-webview-attach-specs.diff"
if g apply --3way --index "$fix9" >/dev/null 2>"$here/.local/scratch/fix9.err"; then
  g commit -q --no-verify -m "test: attach <webview> guests through the element, not attachToIframe

electron/electron#54314 removes webContents.attachToIframe(); three specs
still called it, so they failed and the spec type-check broke. A guest now
attaches only through a <webview> element in a window's document, and such a
guest cannot also sit in a WebContentsView.

- api-web-contents-view: the externally owned contents is a plain
  webContents the test creates and destroys.
- cpp-heap: both attached-guest tests get their guest from a <webview> in a
  hidden BrowserWindow and destroy the window. The first of them now checks
  release after that, not release by garbage collection alone.

Erfana fix 9 on top of electron/electron#54314." || die fix9 "commit failed"
  echo "STEP|erfana-fix-9-webview-attach-specs|OK|applied"
else
  die erfana-fix-9-webview-attach-specs "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix9.err" | tr '\n' ';')"
fi
stale="$(grep -rlE 'attachToIframe|detachFromOuterFrame' spec 2>/dev/null | tr '\n' ' ')"
[ -z "$stale" ] || die stale-specs "tests still call the removed attachToIframe after fix 9: $stale"

# --- Erfana fix 10 (Electron side) -------------------------------------------
# electron/electron#55573 (on main, not in 46-x-y) removes the raw pointer itself: the handler looks the browser
# context up from the frame on each call. Skip fix 10 only when that code is there and the member is gone.
fix10="$here/series/electron/erfana-fix-10-network-hints-browser-context.diff"
hints=shell/browser/network_hints_handler_impl
if grep -qF 'frame_host->GetBrowserContext()' "$hints.cc" && [ -f "$hints.h" ] && ! grep -qF 'browser_context_' "$hints.cc" "$hints.h"; then
  echo "STEP|erfana-fix-10-network-hints|SKIPPED|upstream has its own fix (electron/electron#55573)"
elif g apply --3way --index "$fix10" >/dev/null 2>"$here/.local/scratch/fix10.err"; then
  g commit -q --no-verify -m "fix: do not keep a raw browser context pointer in the network hints handler

NetworkHintsHandlerImpl lives as long as its mojo pipe. When the app exits
before the UI thread handles the pipe's disconnect, the handler outlives the
browser context and its raw_ptr dangles. A build with DCHECKs then stops at
exit with 'Check failed: !errors.' (partition_alloc_support.cc). Keep a
WeakPtr instead. The 'preconnect' event works as before.

The bug is in stock Electron, not in electron/electron#54314.

Erfana fix 10." || die fix10 "commit failed"
  echo "STEP|erfana-fix-10-network-hints|OK|applied"
else
  die erfana-fix-10-network-hints "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix10.err" | tr '\n' ';')"
fi

# --- Erfana fix tests (Electron specs for Chromium fixes 1, 2, 4, 5) ----------
fixtests="$here/series/electron/erfana-tests-surface-embed-fixes.diff"
if g apply --3way --index "$fixtests" >/dev/null 2>"$here/.local/scratch/fixtests.err"; then
  g commit -q --no-verify -m "test: add Electron specs for Erfana's Chromium Surface Embed fixes

spec/erfana-surface-embed-fixes.spec.ts checks, through <webview>, each
Chromium patch Erfana carries on top of electron/electron#54314:

- fix 1: a scaled <webview> guest is laid out at the untransformed size;
- fix 2: script moving focus off the <webview> returns focus to the
  embedder;
- fix 4: Overlay.setPersistentOutline tracks, replaces by id and clears
  outlines without touching the page;
- fix 5: touch emulation of a guest does not convert the embedder's
  mouse input.

Erfana test commit on top of electron/electron#54314." || die fixtests "commit failed"
  echo "STEP|erfana-tests-surface-embed-fixes|OK|applied"
else
  die erfana-tests-surface-embed-fixes "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fixtests.err" | tr '\n' ';')"
fi

# --- Erfana fix 11 (Electron side) -------------------------------------------
fix11="$here/series/electron/erfana-fix-11-fullscreen-after-click.diff"
if g apply --3way --index "$fix11" >/dev/null 2>"$here/.local/scratch/fix11.err"; then
  g commit -q --no-verify -m "fix: let a page go full screen after a click when its view has no focus

Chromium 160 refuses element.requestFullscreen() with 'not granted' when the
requesting view does not hold the keyboard focus, even right after a user
click (blink feature SuppressFullscreenFromUnfocusedView). Electron 44 had no
such rule. An app that hosts pages in a WebContentsView could only get the
site's full-screen button back by allowing 'automatic-fullscreen', which also
lets a page go full screen with no click.

Turn the feature off, so the click alone decides again. A page without a
click is still refused when the app's permission check refuses
'automatic-fullscreen'.

Erfana fix 11, erfana-engine issue #1." || die fix11 "commit failed"
  echo "STEP|erfana-fix-11-fullscreen-after-click|OK|applied"
else
  die erfana-fix-11-fullscreen-after-click "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix11.err" | tr '\n' ';')"
fi

# --- Erfana fix 12 (Electron side) -------------------------------------------
fix12="$here/series/electron/erfana-fix-12-webview-fullscreen-focus-check.diff"
if g apply --3way --index "$fix12" >/dev/null 2>"$here/.local/scratch/fix12.err"; then
  g commit -q --no-verify -m "fix: allow the focus to be in the guest when a <webview> goes full screen

When a focused <webview> guest goes full screen, its embedder requests full
screen too, to mirror it. OnEnterFullscreenModeForTab() then checks that the
requesting frame is the focused one. The focus is in the guest, which since
electron/electron#54314 is a WebContents of its own, so the check failed and
stopped every build that has DCHECKs on. Release builds do not contain it.

Skip the comparison only when a guest of the requesting page has the focus, or
when the main frame asks while a guest is in full screen. The page then mirrors
that guest, so its own focus can be anywhere, for example in an iframe.

Erfana fix 12 on top of electron/electron#54314." || die fix12 "commit failed"
  echo "STEP|erfana-fix-12-webview-fullscreen-focus-check|OK|applied"
else
  die erfana-fix-12-webview-fullscreen-focus-check "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix12.err" | tr '\n' ';')"
fi

# --- Erfana fix 13 (Electron side) -------------------------------------------
fix13="$here/series/electron/erfana-fix-13-late-guest-fullscreen-mirror.diff"
if g apply --3way --index "$fix13" >/dev/null 2>"$here/.local/scratch/fix13.err"; then
  g commit -q --no-verify -m "fix: refuse a late mirror request after a <webview> guest left full screen

When a <webview> guest goes full screen, its embedder requests full screen
too, to mirror it. That request comes from the embedder's renderer. When the
guest left full screen (Escape) before it arrived, the browser took it for a
new request and put the window back into full screen.

Remember that a mirror request is due, and refuse it when the embedder is no
longer in full screen. An app that answers the permission request only after
the guest left gets the same result.

Erfana fix 13 on top of fix 6, erfana-engine issue #26." || die fix13 "commit failed"
  echo "STEP|erfana-fix-13-late-guest-fullscreen-mirror|OK|applied"
else
  die erfana-fix-13-late-guest-fullscreen-mirror "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix13.err" | tr '\n' ';')"
fi

# --- Erfana fix 14 (Electron side) -------------------------------------------
fix14="$here/series/electron/erfana-fix-14-fullscreen-active-window.diff"
if g apply --3way --index "$fix14" >/dev/null 2>"$here/.local/scratch/fix14.err"; then
  g commit -q --no-verify -m "fix: refuse full screen after a click when another window is active

Fix 11 turns off the Chromium check that needs the keyboard focus in the page's
view. A click stays valid for about 5 seconds, so a page could then go full
screen after the user went to another window.

Refuse the request when the page's window is not the active one, when the page
asks and again when the app answers the permission request, unless the
app allows automatic full screen.

Erfana fix 14 on top of fixes 11 and 13." || die fix14 "commit failed"
  echo "STEP|erfana-fix-14-fullscreen-active-window|OK|applied"
else
  die erfana-fix-14-fullscreen-active-window "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix14.err" | tr '\n' ';')"
fi

# --- Erfana fix 15 (Electron side) -------------------------------------------
fix15="$here/series/electron/erfana-fix-15-close-dialogs-of-destroyed-guest.diff"
if g apply --3way --index "$fix15" >/dev/null 2>"$here/.local/scratch/fix15.err"; then
  g commit -q --no-verify -m "fix: close the JavaScript dialogs of a destroyed <webview> guest

A guest is now a browser-owned WebContents. When its <webview> is removed or
its embedder reloads, it is destroyed without '-cancel-dialogs', so an open
alert() or confirm() stayed on screen without its page.

Close the open dialogs when the WebContents is destroyed.

Erfana fix 15 on top of electron/electron#54314." || die fix15 "commit failed"
  echo "STEP|erfana-fix-15-close-dialogs|OK|applied"
else
  die erfana-fix-15-close-dialogs "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/fix15.err" | tr '\n' ';')"
fi

# --- Erfana test change (Electron spec, engine issue #54) ----------------------
testtheme="$here/series/electron/erfana-test-theme-color-window-on-top.diff"
if g apply --3way --index "$testtheme" >/dev/null 2>"$here/.local/scratch/testtheme.err"; then
  g commit -q --no-verify -m "test: keep the window of the theme colour test on top

Chromium sends the theme colour event only after the page was drawn. Windows
does not draw a page whose window is fully covered, so the test timed out
when another window lay over it. Official Electron does the same.

Erfana test change, erfana-engine issue #54." || die erfana-test-theme-color "commit failed"
  echo "STEP|erfana-test-theme-color|OK|applied"
else
  die erfana-test-theme-color "does not apply: $(grep -m3 -E 'error|conflict' "$here/.local/scratch/testtheme.err" | tr '\n' ';')"
fi

# --- Chromium patches into patches/chromium ----------------------------------
[ -n "$(tail -c1 patches/chromium/.patches)" ] && echo >> patches/chromium/.patches
while IFS='|' read -r name subject || [ -n "$name" ]; do
  case "$name" in ''|'#'*) continue;; esac
  # series/chromium/testing/ holds Testing-build-only patches; a release build must never carry one.
  case "$name" in */*) die "chromium-$name" "order.txt may list only top-level patches; series/chromium/testing/ is for Testing builds only";; esac
  ! grep -q '^Testing builds only' "$here/series/chromium/$name" || die "chromium-$name" "is marked 'Testing builds only'; a release build must never carry it"
  cp "$here/series/chromium/$name" "patches/chromium/$name"
  grep -qxF "$name" patches/chromium/.patches || echo "$name" >> patches/chromium/.patches
  g add "patches/chromium/$name" patches/chromium/.patches
  g commit -q --no-verify -m "$subject

Adds patches/chromium/$name (Erfana-carried Chromium patch)." || die "chromium-$name" "commit failed"
  echo "STEP|chromium-patch $name|OK|added to patches/chromium/.patches"
done < "$here/series/chromium/order.txt"
[ -z "$(g status --porcelain)" ] || die final "work tree not clean after the series"
echo "STEP|series|OK|$(g rev-list --count "$base"..HEAD) commits on top of $(echo "$base" | cut -c1-10)"
