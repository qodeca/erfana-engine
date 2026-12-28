# Port report – Erfana's own Electron on Electron 46 and Electron main

> This is a dated log. The current series is in `series/chromium/order.txt` and `tools/port.sh`; the newest update is at the end.

**Date:** 2026-12-17 · **Status:** ported and trial-applied. **Nothing was compiled.** Nothing was pushed or posted.

## 1. Summary in plain words

**What this was.** Erfana wants its own build of Electron (the app shell) that hosts the built-in browser through "Surface Embed" (a newer Chromium way to show one page inside another). That needs one unmerged Electron change (pull request #54314) plus four fixes of our own. The owner's rule is that we must always be able to move to the newest Electron and Chromium. This work checks that rule on paper: can all of it be moved onto Electron 46 (the chosen base) and onto Electron's newest development line ("main")?

**Result.** Yes, for both. Every piece lands on Electron 46 (Chromium 160) and on Electron main (Chromium 162). Two local branches hold the result, and a script repeats the whole check for any Electron version in about a minute.

| Question | Answer |
|---|---|
| Does the series port to Electron 46? | Yes – branch `erfana/46-x-y`, 6 commits on `v46.0.0-beta.5` |
| Does it port to Electron main? | Yes – branch `erfana/main`, 6 commits on main of 2026-12-17 |
| Were there conflicts? | 2 real ones in one file, plus 1 silent wrong merge that git did not report (§ 4). All resolved the same way on both targets, by script |
| Do our Chromium patches still apply? | Yes, all three, on Chromium 160 and 162. One hunk had to be rewritten (§ 3) |
| Is it proven to work? | **No.** It is proven to *apply*. Only a build and a test run prove it works (§ 5) |
| Can we repeat the check for the next Electron? | Yes – `./port-check.sh <ref>` (§ 6) |

**Three things worth knowing.**

- One of the PR's own Chromium patches is no longer needed: Chromium fixed the same thing itself, so the patch is dropped on both targets. Our carried Chromium patches go from 4 to 3.
- Git merged the list of Chromium patches wrongly without saying so – it re-added five entries whose files Electron 46 had already deleted. A build would have stopped at the first step. The port script now never trusts that merge (§ 4).
- The PR leaves two Electron test files calling a function it removed. This does not stop a build, but those tests would fail. Not fixed here – it is the PR's gap, listed in § 5.

**Decisions applied from the coordinator.** The PR's documentation commit is left out (docs change too often to carry). Electron's version text is untouched – no version file is changed; our revision lives in a tag (`v46.0.0-beta.5-erfana.1`, local only). See the note on the tag in § 5.

## 2. What is where

Everything is under `/Users/marcinobel/Projects/erfana/.local/electron-port/`.

| Path | What it is |
|---|---|
| `electron/` | Partial clone of `electron/electron` (file contents download on demand). Push is disabled (`DISABLED_no_push`) |
| `electron` branch `erfana/46-x-y` | The series on `v46.0.0-beta.5` (= tip of `46-x-y`, `bab941f47`). Tag `v46.0.0-beta.5-erfana.1` |
| `electron` branch `erfana/main` | The series on `origin/main` `680d2661d` (2026-12-17) |
| `electron` tag `erfana-port/pr54314-head` | The PR head `d2ebbd30a`, pinned locally so the port does not depend on the PR staying open |
| `series/chromium/` | The 3 Chromium patches we carry, one copy for both targets, and `order.txt` |
| `series/orig-155/` | The patches as first written (against Chromium 155), for reference, incl. the dropped one |
| `series/electron/` | Our Electron-side fix 3 as a diff; `pr54314-backup/` = the PR commits as patch files |
| `tools/port.sh` | Replays the Electron-side series on a work tree (built both branches) |
| `tools/chromium-check.sh` | Trial-applies the Chromium patches against the pinned Chromium version |
| `tools/fetch-chromium.sh` | Downloads single Chromium files at an exact version (Gitiles), cached in `.local/chromium-files/<version>/` |
| `tools/resolve_wc.py` | The scripted resolution of the two known conflicts |
| `port-check.sh` | The canary: all of the above for any Electron ref |

Commits (same six on both branches; ids are `46` / `main`):

| # | Commit | Author | 46 | main |
|---|---|---|---|---|
| 1 | refactor: host `<webview>` guests through Surface Embed (PR commit 1) | PR author kept | `cdae561e7` | `09c8ac8f6` |
| 2 | chore: gn format (PR commit 3) | PR author kept | `d9ddbd534` | `edf37f632` |
| 3 | fix: destroy `<webview>` guests when their embedder document is replaced (our fix 3) | Qodeca | `46c5605ab` | `c36593b47` |
| 4 | fix: size a Surface Embed child to the untransformed embed box (our fix 1) | Qodeca | `6c14a28a5` | `6108a8e38` |
| 5 | fix: return focus to the parent when the Surface Embed element blurs (our fix 2) | Qodeca | `77cc4b308` | `d0258f3ea` |
| 6 | feat: add Overlay.setPersistentOutline for the Select outline (our fix 4) | Qodeca | `a88bc456d` | `cb34f63c9` |

Our commits and the `From:` line of our three Chromium patch files use `Qodeca <noreply@qodeca.com>`; the personal address in the source patches was replaced. PR commit 2 (docs) is skipped by decision.

## 3. Result per patch, per target

"Chromium side" was checked with `git am --3way` (the tool a real Electron build uses) in a scratch tree holding the exact files from the Chromium version each target pins in `DEPS`: **160.0.8195.20** for Electron 46 and **162.0.8220.0** for main. No existing Electron patch touches the same Chromium files on either target, so nothing applies "underneath" ours.

| Piece | Electron 46 (Chromium 160) | Electron main (Chromium 162) |
|---|---|---|
| PR commit 1 – Electron code (18 files) | Ported, 2 conflicts + 1 silent bad merge resolved (§ 4) | Same, identical resolution |
| PR commit 2 – docs | Skipped by decision | Skipped by decision |
| PR commit 3 – gn format | Applies clean | Applies clean |
| PR's Chromium patch `tolerate_a_stale_content_id_…` | **Dropped** – already in Chromium (see below) | **Dropped** – already in Chromium |
| Fix 3 – guest lifetime (Electron code + test) | Applies clean | Applies clean |
| Fix 1 – `surface_embed_size_the_child_to_the_untransformed_embed_box.patch` (4 files) | Applies clean – every hunk matches, 1 at shifted line numbers | Applies clean – same |
| Fix 2 – `surface_embed_return_focus_to_the_parent_when_the_embed_element_blurs.patch` (4 files) | Applies clean – 4 hunks at shifted line numbers | Applies clean – same; lands in the right function, checked by eye |
| Fix 4 – `feat_overlay_persistent_outline.patch` (4 changed + 5 new files) | **Refreshed** – failed in 1 of 9 files, hunk rewritten, now applies | **Refreshed** – same rewritten patch applies |

"Shifted line numbers" means the surrounding lines are exactly as the patch expects, only further up or down the file. That is normal and safe.

**Dropped patch – why.** The PR carried a small Chromium patch so that attaching a guest that was just destroyed does not crash. Its own text says "until the next Chromium roll picks it up". Chromium 160 and 162 both already return early in `SurfaceEmbedHost::AttachConnector` (`if (!handle) return;`), and the old patch no longer applies because the lines it changed are gone. `tools/chromium-check.sh` verifies the early return is present and fails if it ever disappears.

**Fix 2 is still needed.** The `TODO(crbug.com/508638062)` it replaces is still in Chromium 162 – upstream has not fixed the focus problem.

**Fix 4 – the rewritten hunk (coordinator's request).** The patch adds one test file name into a sorted list in `third_party/blink/renderer/core/inspector/build.gni`. Chromium added a neighbouring entry (`inspector_page_agent_test.cc`) after our patch was written, so the three lines of context the patch expected were no longer adjacent, and the patch failed on both 160 and 162. Following Electron's "minimizing patch shear" guidance, both hunks in that file now carry one line of context on each side, and the test entry moved one slot down so both its neighbours are the same on 160 and 162 (the list stays alphabetical):

```
@@ -102,2 +102,4 @@ blink_core_sources_inspector = [
   "inspector_page_agent.h",
+  "inspector_persistent_outline.cc",
+  "inspector_persistent_outline.h",
   "inspector_performance_agent.cc",
@@ -168,2 +170,3 @@ blink_core_tests_inspector = [
   "inspector_page_agent_test.cc",
+  "inspector_persistent_outline_test.cc",
   "inspector_preload_agent_unittest.cc",
```

One patch file serves both targets. Two cautions: (a) the refreshed patch no longer applies to Chromium 155/156 – expected, we do not target them; (b) Electron's own patch-export command writes three lines of context again, so if someone re-exports this patch from a Chromium checkout, re-shrink these two hunks (or accept more frequent refreshes).

## 4. Conflict resolutions

All in PR commit 1; the same on both targets; scripted in `tools/port.sh` and `tools/resolve_wc.py`.

| Where | What happened | Resolution and why |
|---|---|---|
| `shell/browser/api/electron_api_web_contents.cc`, observer block | Electron added a new method (`DidReceiveFindReply`) at the exact spot where the PR adds `SurfaceEmbedChildWebContentsAttached` | **Keep both.** They are unrelated methods; each side had dropped the closing brace of the other, so one brace is re-added between them |
| Same file, `FillObjectTemplate` (the list that exposes methods to JavaScript, ~170 lines) | Electron rewrote every line of the list to a new style (`SetMethod<&X>("name")`); the PR changed two lines in the old style | **Keep Electron's new list**, then apply the PR's intent by hand: remove `attachToIframe` and `detachFromOuterFrame`, add `_getSurfaceEmbedToken` in the new style. Taking the PR's side would have thrown away every method added since September |
| `patches/chromium/.patches` (the list of Chromium patches) | **No conflict reported – git merged it wrongly.** It re-added five entries (`gin_*`, `cherry-pick-0728ae248ac5`) that existed when the PR was written but whose patch files Electron 46 has since deleted | **Always keep the target's list** and append only our own entries in later commits. Found by comparing the ported commit with the original; `port.sh` now also checks that every listed patch file exists |
| `patches/chromium/tolerate_…patch` | Added by the PR, obsolete (§ 3) | Removed inside the same commit, noted in the commit message |
| `docs/breaking-changes.md` | Conflicted on the first attempt | No longer relevant – docs commit skipped by decision |

After the picks `port.sh` also checks: no conflict markers left; no code in `lib/`, `shell/`, `typings/`, `BUILD.gn`, `filenames.gni` still refers to anything the PR removed; the PR's key additions are present.

## 5. What only a build (and a test run) can prove

Checked statically, so **likely fine but unproven**:

- **Chromium API names** the Electron-side code uses exist in both versions with the same shape: `GuestContentsHandle::CreateForWebContents` / `FromWebContents` / `id()`, `SurfaceEmbedHost::Create`, `surface_embed::MaybeCreatePlugin`, `features::kSurfaceEmbed`, `WebContentsObserver::SurfaceEmbedChildWebContentsAttached`, `WebContents::GetSurfaceEmbedConnector`, the four gn targets, the plugin MIME type and the `data-content-id` attribute the `<webview>` script sets. Chromium renamed the handle to `SurfaceEmbedHandle` in 160, but it is an alias of the old type, so the PR's code still fits.

Not checkable without a build:

1. **That it compiles and links** on each platform – C++ (including our 775-line outline patch, which has never been compiled on any version), the TypeScript in `lib/`, and the gn dependency rules.
2. **That it behaves** – the `<webview>` test suite, our new "guest lifetime" tests, the outline unit and protocol tests, and the measurements behind fixes 1, 2 and 4, on Chromium 160/162 rather than 155 where they were written.
3. **Behaviour changes in Chromium between 155 and 162 that no patch shows.** Known ones to watch: the embed interface gained pinch-zoom and detach calls (`allow_pinch_zoom`, `DetachConnector`); Surface Embed is now on by default (the PR's line that switches it on is harmless but redundant); on 162 `SurfaceEmbedHost::Create` gained two optional arguments – a filter for which guests a page may attach, and `validate_renderer_messages`, which rejects bad messages from a page instead of crashing the app. The port does not use them. Whether Erfana should turn them on is a security question for a later step, not part of this port.
4. **Whether other existing Electron patches for the old `<webview>` are now dead weight** (the PR does not remove any).

Known gaps, not fixed here:

- **Two test files still call the removed `attachToIframe`**: `spec/api-web-contents-view.spec.ts` and `spec/cpp-heap.spec.ts`. The PR itself leaves them that way. Erfana fix 9 (`series/electron/erfana-fix-9-webview-attach-specs.diff`) rewrites the three tests to attach the guest through a `<webview>` element, and `tools/port.sh` stops when a spec still calls `attachToIframe` after it.
- **Version text and the tag.** Electron takes its version from the nearest git tag unless told otherwise. With the tag `v46.0.0-beta.5-erfana.1` on the branch, a build would call itself `46.0.0-beta.5-erfana.1`. To keep upstream's exact text, set `override_electron_version = "46.0.0-beta.5"` in the build's `args.gn` (Electron's own switch for this). No file in the repo was changed for versioning.
- **Electron 46 is still in beta** (`v46.0.0-beta.5`, 2026-12-16; no stable tag yet). When `v46.0.0` ships, run `./port-check.sh v46.0.0` and rebuild the branch from that tag; the tag pattern then becomes `v46.0.x-erfana.N`.

## 6. The canary – `port-check.sh`

```
cd /Users/marcinobel/Projects/erfana/.local/electron-port
./port-check.sh                     # newest Electron main (fetches first)
./port-check.sh origin/46-x-y       # the release line we ship from
./port-check.sh v46.0.0             # any tag, branch or commit
NO_FETCH=1 ./port-check.sh <ref>    # offline re-run
```

It checks the ref out in a throw-away clone, replays the series, reads the Chromium version from `DEPS`, downloads only the ~27 Chromium files involved, trial-applies each Chromium patch, checks the API names, and exits 0 (ports) or 1 (needs a person). It builds nothing, pushes nothing and does not touch the `erfana/*` branches. Log: `scratch/port-check-<commit>.log`.

Runs on 2026-12-17:

| Ref | Chromium | Result |
|---|---|---|
| `origin/46-x-y` (`bab941f47`) | 160.0.8195.20 | PASS |
| `origin/main` (`680d2661d`) | 162.0.8220.0 | PASS |
| `origin/45-x-y` (`392fb8948`) – negative test | 156.0.8078.157 | FAIL as expected: an unknown conflict in `lib/renderer/web-view/web-view-impl.ts`, and the outline patch's new hunk does not fit 156. Shows the script reports failures instead of hiding them |

To make it the weekly canary: run it for `origin/main` and the shipping release branch on a schedule and alert on a non-zero exit. When it fails, a person resolves the new conflict or refreshes the hunk, and teaches `tools/port.sh` / `series/chromium/` the fix so the next run is automatic again.

**To rebuild a branch** (for example on a newer tag): `git -C electron checkout -B erfana/46-x-y <tag>` then `tools/port.sh "$PWD/electron"`.

## 7. Limits of this work

- No Chromium checkout and no build were used; `/Users/marcinobel/Projects/erfana-electron-build` was not touched.
- Chromium files were fetched read-only from `chromium.googlesource.com` at the exact version tags; the PR was read from the local clone (`refs/pull/54314/head`). Fetched text was treated as data only.
- The PR is still open and marked "conflicting" upstream (last updated 2026-09-24). If its author rebases it, our pinned copy stays valid, but the newer version may already contain some of what § 4 resolves – worth a look before the first real build.

## 8. Addendum, 2026-12-17 – fix 5 added (touch emulation scope)

A fourth carried Chromium patch joined the series after this report was written: `surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` (phone / tablet mode no longer turns the embedder's own mouse clicks into touches). Details, root cause and test: `/Users/marcinobel/Projects/erfana/.local/downloads/electron-surface-embed-pr54314/fixes/5-touch-emulation-scope/README.md`.

| Item | Value |
|---|---|
| Series | `series/chromium/order.txt` now lists 4 patches; 4 more files in `tools/chromium-patch-files.txt` |
| Commit 7 on `erfana/46-x-y` | `e246409df9` – fix: keep touch emulation inside the embedded Surface Embed WebContents (Qodeca) |
| Commit 7 on `erfana/main` | `b173d66347` – same |
| `./port-check.sh origin/46-x-y` | PASS – Chromium 160.0.8195.20, applies exact |
| `./port-check.sh origin/main` (now `4423431f3b`) | PASS – Chromium 162.0.8220.0, all hunks match, 5 at shifted line numbers |

The numbers in §§ 1–3 above ("6 commits", "3 Chromium patches") describe the state before this addendum. The tag `v46.0.0-beta.5-erfana.1` was not moved. As with the rest: applied on paper, **not compiled**.

## Update 2026-12-17 evening – fixes 4 and 5 built on Chromium 155

Fixes 4 and 5 were compiled and tested on the local Chromium 155 build (details: `fixes/4-select-outline-layer/README.md` § 12–13, `fixes/5-touch-emulation-scope/README.md` § 9). What changed in this series as a result:

| Patch | Change | Why |
|---|---|---|
| `feat_overlay_persistent_outline.patch` | Test file only: three `GC_PLUGIN_IGNORE` marks + include | Blink's GC checker refused raw pointers to paint property nodes in a test struct. Product code compiled unchanged |
| `surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` | New `TouchEmulatorImpl::CancelTouchForView()`, used by `RenderWidgetHostImpl::SetFocus(false)` and `LostCapture()` (new file in the patch: `render_widget_host_impl.cc`, hunks with 1 line of context so they apply on 160 and 162); gesture recogniser re-created when one of several scoped WebContents leaves; test helper subclass for the protected `set_agent_host_can_close()` | Two behaviour defects found on the build (host focus loss cancelled the page's touch → `input_handler.cc:2690` DCHECK; a page leaving device mode kept pending gestures → scrollbar DCHECK) and one test compile error |

`tools/chromium-patch-files.txt` gained `content/browser/renderer_host/render_widget_host_impl.cc`. Branch tips (local, not pushed, author and committer Qodeca): `erfana/46-x-y` `b2910ee27b`, `erfana/main` `9d9b4d9c1a`; the two commits before were re-made, the four earlier ones are unchanged. The tag `v46.0.0-beta.5-erfana.1` still points at `a88bc456d3` (not moved).

Port checks after the change:

| Ref | Result |
|---|---|
| `origin/46-x-y` (`3234b44733`, Chromium 160.0.8195.20) | **PASS** – all 4 Chromium patches apply (fix 4: 7 hunks at shifted lines, fix 5: 2) |
| `origin/main` (`5859457913`, Chromium 162.0.8220.0) | **FAIL, Electron side only** – new upstream commit #56291 ("detach guest WebContents on dispose", merged 2026-12-17) conflicts with PR #54314's refactor in `shell/browser/api/electron_api_web_contents_impl.cc`. Needs a person (and then a rule in `tools/port.sh`). All 4 Chromium patches still apply (fix 4: 10 hunks shifted, fix 5: 7) |
| `680d2661dc` (the main commit `erfana/main` sits on) | PASS |

## Update 2026-12-17 night – upstream #56291 reconciled; port-check green on both targets

**What broke.** Electron main gained [#56291](https://github.com/electron/electron/pull/56291) ("detach guest WebContents on dispose", merge `5859457913`). It fixes a crash in the *old* `<webview>` model: a guest that calls `window.close()` was only released, not destroyed, because its embedder's frame tree owned it. The fix adds `WebContents::RemoveFromOuterFrame()`, calls it at the end of `Dispose()` for externally-owned guests, fixes the inverted check in `DetachFromOuterFrame()`, and adds two specs. PR #54314 deletes `DetachFromOuterFrame()`, so `electron_api_web_contents_impl.cc` conflicted, and the rest of #56291 merged cleanly but would have left a call to a function the port no longer compiles against.

**Resolution – both intents hold.** Under Surface Embed the guest is a top-level WebContents owned by `api::WebContents`; it never has an outer frame and is never `externally_owned_`. `Dispose()` → `DisposeNative()` → `inspectable_web_contents_.reset()` already deletes it, and there is no `BrowserPluginGuest` delegate left to go stale. So #56291's goal (a closed guest is really gone) is met by ownership, and its outer-frame code has nothing to act on.

| Where | Resolution |
|---|---|
| `electron_api_web_contents_impl.cc` (the conflict) | Take the PR side: `RemoveFromOuterFrame` and `DetachFromOuterFrame` deleted, frame-tree includes gone |
| `electron_api_web_contents.cc`, `Dispose()` | Drop #56291's `attached_guest` capture and the `RemoveFromOuterFrame` call (merged cleanly, would not link) |
| `electron_api_web_contents.h` | Drop the `RemoveFromOuterFrame` declaration |
| `spec/webview.spec.ts` | Keep #56291's `removes the guest frame when the guest calls window.close` (still states the intent and should pass: guest destroyed, embedder has no guest frame). Drop its `detachFromOuterFrame` test – that API is gone |

Scripted in `tools/resolve_56291.py`, called from `tools/port.sh` inside the PR pick (no-op on targets without #56291, such as 46 today; fails loudly if the code stops looking as expected). The sanity check now also fails on any leftover `RemoveFromOuterFrame`. The resolution is recorded in commit 1's message on `erfana/main`.

**Fix 3 is not redundant.** #56291 handles a guest that closes *itself*. Fix 3 handles the embedder's *document* being replaced (reload, navigation, renderer crash) while the guest is still running – a case #56291 does not touch and that only exists because the PR moved guest ownership to the browser. Kept on both branches.

**Fix 3 test corrected.** Its spec used chai syntax (`.to.be.true()`, `.to.not.equal()`); `spec/webview.spec.ts` on both 46 and main uses vitest (`.toBe()`), so the two tests would have thrown. Changed to `.toBe(true)`, `.not.toBe(guest.id)`, `.toBe(false)` in `series/electron/erfana-fix-3-guest-lifetime-on-embedder-reload.diff`.

**Branches rebuilt** (local, not pushed, author and committer Qodeca; old tips kept as `erfana-port/backup/main-9d9b4d9c1a` and `erfana-port/backup/46-x-y-b2910ee27b`):

| Branch | Base | New tip | Change vs old tip |
|---|---|---|---|
| `erfana/main` | `origin/main` `6a4fc0ade2` | `c1f7b19cb1` | Rebased onto newer main; commit 1 carries the #56291 resolution; commit 3 the spec fix; commits 2, 4–7 identical |
| `erfana/46-x-y` | `bab941f47f` (unchanged, = `v46.0.0-beta.5`) | `6eb8cf778f` | Only `spec/webview.spec.ts` (4 lines) and commit 1's message |

The tag `v46.0.0-beta.5-erfana.1` was not moved.

**Port checks:**

| Ref | Chromium | Result |
|---|---|---|
| `origin/main` (`6a4fc0ade2`) | 162.0.8220.0 | **PASS** – #56291 resolved by script; all 4 Chromium patches apply (fix 4: 10 hunks shifted, fix 5: 7) |
| `origin/46-x-y` (`3234b44733`) | 160.0.8195.20 | **PASS** – #56291 absent; all 4 Chromium patches apply |

Still applied on paper only – **not compiled**. If #56291 is backported to 46-x-y, the same resolver handles it.

## Update 2026-12-17 late night – fix 3 typings (first release builds failed the lib typecheck)

**What broke.** All three release builds stopped at `//electron:electron_lib_typecheck`: `lib/browser/guest-view-manager.ts:272:5 - error TS2769: No overload matches this call.` Fix 3 listens for the internal `-frame-document-replaced` event, but the port had lost the typings line the spike carried, so `'-frame-document-replaced' as any` was checked against the last `on()` overload (`-before-unload-fired`, 2 arguments). Nothing in `port-check.sh` type-checks `lib/`, so the canary could not see it.

**Fix.** Fix 3 now declares the event in `typings/internal-electron.d.ts` (`on(event: '-frame-document-replaced', listener: (event: Electron.Event, frameTreeNodeId: number, isMainFrame: boolean) => void): this;`) and drops the `as any`. Changed in `series/electron/erfana-fix-3-guest-lifetime-on-embedder-reload.diff` and in commit 3 on both branches. No other series commit adds an `as any` or an untyped internal event (the PR's `did-attach` cast is upstream code that type-checks).

**Proof.** `node build/bundle/typecheck.mjs --project tsconfig.electron.json` (what the ninja target runs), with typescript 7.0.2, @types/node 26.6.5, `electron.d.ts` from `electron@46.0.0-beta.5` and Node v26.15.0 `lib/` as `../third_party/electron_node`: old `erfana/46-x-y` fails with exactly the TS2769 above; new `erfana/46-x-y` and new `erfana/main` exit 0. `port-check.sh origin/46-x-y` (`f540ec4137`) and `origin/main` (`2f684b58dc`) pass; `tools/port.sh` on `v46.0.0-beta.5` gives tree `b3e9e47e8e`, identical to the new branch.

**Hot fix for builds in progress.** `series/electron/hotfix-46-fix3-typings.delta.patch` takes a patched 46 tree from the old fix 3 (tree `6cfe1716bc`) to the new one (tree `b3e9e47e8e`); it touches only the two files above.

| Branch | New tip | Old tip (kept as) |
|---|---|---|
| `erfana/46-x-y` | `dbc85ab09c` | `erfana-port/backup/46-x-y-6eb8cf778f` |
| `erfana/main` | `88650d0fc1` | `erfana-port/backup/main-c1f7b19cb1` |

The tag `v46.0.0-beta.5-erfana.1` still points at the old tip and was not moved.

## Update 2026-12-18 – fix 6: the `<webview>` element goes fullscreen with its guest

**What broke.** On the macOS release build of `v46.0.0-beta.5` + series `2e6a74a`, `spec/webview.spec.ts:664` (`requestFullscreen from webview › should make parent frame element fullscreen too (macOS)`) failed: `isIframeFullscreen()` was false after the guest's `requestFullscreen()` resolved. Upstream at the same base passes.

**Root cause (measured, not timing).** A probe polled the embedder for 4 s after the guest went fullscreen: the plugin element *never* became fullscreen and the embedder document never fired `fullscreenchange`. PR #54314 mirrors guest fullscreen in JavaScript: the `<webview>` element calls `requestFullscreen()` on its plugin element when it receives `enter-html-full-screen`. The browser emits that event *after* it has already granted the embedder fullscreen (`UpdateHtmlApiFullscreen` → `embedder->SetHtmlApiFullscreen` → visual properties). Blink applies a grant only to a request that is pending when the grant arrives (`FullscreenController::DidEnterFullscreen` returns early otherwise), and the browser sends nothing more for the late request because the embedder is already fullscreen on its side (`OnEnterFullscreenModeForTab` returns early, the grant count does not move). The mirror request stayed pending forever. Upstream does not have the problem because content sends `WillEnterFullscreen()` to the outer frame *before* the grant.

**Fix 6** (`series/electron/erfana-fix-6-webview-fullscreen-mirror.diff`, Electron files only, 3 files, +18 −4):

| File | Change |
|---|---|
| `shell/browser/api/electron_api_web_contents.cc` | `UpdateHtmlApiFullscreen`: a guest emits the internal `-will-enter-html-full-screen` before the embedder is granted fullscreen |
| `lib/browser/web-view-events.ts` | forward that internal event to the `<webview>` element (same route as `-focus-change`) |
| `lib/renderer/web-view/web-view-impl.ts` | make the mirror `requestFullscreen()` on `-will-enter-html-full-screen` instead of `enter-html-full-screen` |

Public events and their order are unchanged. `tools/port.sh` applies fix 6 right after fix 3 (`STEP|erfana-fix-6-webview-fullscreen`).

**Proof – built and run** (macOS arm64 release build, `out/Release`, in-place delta + incremental build, screen held awake):

| Run | Before | After |
|---|---|---|
| `spec/webview.spec.ts` (whole file) | 1 failed, 125 passed | 0 failed, 126 passed |
| `requestFullscreen from webview` group, 6 repeats | – | 5/5 passed every time |
| `spec/api-browser-window.spec.ts`, fullscreen tests | 1 failed, 32 passed | 1 failed, 32 passed (same test) |
| Probe: element fullscreen after the guest's promise | never (4 s) | first check (about 55 ms) |

The one `api-browser-window` failure is `windowStatePersistence › multi-monitor tests › should restore fullscreen state on correct display`; it fails the same way without fix 6 and does not involve `<webview>`. `spec/api-web-contents.spec.ts` has no fullscreen tests.

**Port checks and typecheck.** `port-check.sh origin/46-x-y` (`f540ec4137`) and `origin/main` (`a433d84d42`) pass. `node build/bundle/typecheck.mjs --project tsconfig.electron.json` exits 0 on both rebuilt branches (the in-tree `electron_lib_typecheck` ninja step passed too).

**Hot fix for builds in progress.** `series/electron/hotfix-46-webview-fullscreen.delta.patch` takes a patched 46 tree from `b3e9e47e8ef424383d977357ccff33da0f5d6b14` to `d78af046de9c171558a0d9cdf2202bdc044b06fa` (`git apply` in `src/electron`, then an incremental build; it touches only the three files above).

| Branch | Base | New tip | Tree | Old tip (kept as) |
|---|---|---|---|---|
| `erfana/46-x-y` | `bab941f47f` | `a7248f7215` | `d78af046de` | `erfana-port/backup/46-x-y-dbc85ab09c` |
| `erfana/main` | `6a4fc0ade2` | `01848fa6b0` | `6f701680a9` | `erfana-port/backup/main-88650d0fc1` |

Not verified: Linux and Windows runs of the fullscreen specs (the non-macOS variant of the test waits for the embedder's `fullscreenchange`, which the same fix produces – inferred, not run).

## Update 2026-12-19 – first-run port-check failure on fresh partial clones

**Symptom.** On 46-x-y `9001cc02c6` (which carries #56291's backport #56378) `port-check.sh` failed on each machine's first run with `resolve_56291: outer-frame code still in shell/browser/api/electron_api_web_contents_impl.cc` and passed on a later run with no change.

**Cause.** The `./electron` clone is partial (`--filter=blob:none`). It already knows the PR #54314 commits from an upstream branch, so `port.sh` skipped the bundle and the PR's blobs had to be fetched on demand. GitHub refused that batch (`upload-pack: not our ref`), the cherry-pick stopped half-way, and `port.sh` hid its output, so the resolver met an un-merged `impl.cc`. The blobs that did arrive stayed in the clone, so a second run passed. Reproduced on three fresh clones (first run FAIL, second PASS, same tree). Not caused by rerere (not enabled) or by the 46-x-y code shape: the conflict is the same block as on main.

**Fix.** `port.sh` always unpacks the bundle (`git bundle unbundle`; `git fetch <bundle>` skips objects whose tip is already known), stops on any cherry-pick error other than a conflict, runs git with rerere off and a fixed conflict style, passes commit messages on stdin (the git-dir path broke `commit -F` under MSYS on Windows), and its sanity grep also rejects `OuterFrame`, `attached_guest` and `GetOuterDelegateFrameTreeNodeId`. The resolvers read and write UTF-8 with no newline translation, and `resolve_56291.py` fails if #56291 is present without a conflict block. Two more fresh clones passed on the first run; resulting trees: 46-x-y `ecc4ddd701` (same as the earlier passing runs), main `c2fa0af34a` → `64aa58c58f`, `v46.0.0-beta.6` → `c183e90c11` (same as before the fix).

## Update 2026-12-22 – later additions to the series

The first two were added on 2026-12-21, after the updates above.

| Addition | What it fixes | First release with it |
|---|---|---|
| Chromium patch `erfana_keep_compositor_dsf_in_remote_frame_screen_infos.patch` (commit `1b19011`) | Under device emulation a cross-site frame was laid out too small: 300x150 became 100x50 at a device scale factor of 3. Chromium change `2b6e3f35350` sends the emulated factor to the frame, but the frame's size stays in the parent's original pixels. The patch sends the original factor | `v46.0.0-beta.6-erfana.1` |
| Electron fix 7, `erfana-fix-7-fullscreen-resync-after-transition.diff` (commit `43d1d25`) | On macOS, an HTML fullscreen exit made during the fullscreen animation was lost, so the page and its `<webview>` guest stayed fullscreen. The fix sends the state again when the animation ends | `v46.0.0-beta.6-erfana.2` (a release for macOS only) |

**All our fixes, by number.** The two PR commits come first, then the Electron fixes, then the Chromium patches in `order.txt` order.

| Fix | File | What it does |
|---|---|---|
| 1 | `chromium/surface_embed_size_the_child_to_the_untransformed_embed_box.patch` | Gives the embedded page the right size when the host page is scaled |
| 2 | `chromium/surface_embed_return_focus_to_the_parent_when_the_embed_element_blurs.patch` | Gives keyboard focus back to the host page |
| 3 | `electron/erfana-fix-3-guest-lifetime-on-embedder-reload.diff` | Destroys the guests when the host page reloads |
| 4 | `chromium/feat_overlay_persistent_outline.patch` | Adds the Select outline (`Overlay.setPersistentOutline`). It asks Chromium to keep the paint position of each outlined element (through `LinkHighlight`, as for the tap highlight), so the outline of an ordinary element scrolls and is cut off with it. **Scroll tests (macOS arm64, Testing build, 2026-12-23):** without that part all 3 fail with no crash, two of them on the drawn position (the outline stays at `18,298 104x54`; expected for example `18,48 104x54` after a scroll); with it all 16 outline tests pass |
| 5 | `chromium/surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` | Keeps touch emulation inside the embedded page |
| 6 | `electron/erfana-fix-6-webview-fullscreen-mirror.diff` | Makes the `<webview>` element fullscreen with its guest |
| 7 | `electron/erfana-fix-7-fullscreen-resync-after-transition.diff` | See above |
| 9 | `electron/erfana-fix-9-webview-attach-specs.diff` | Tests only: rewrites the specs that called the removed `attachToIframe` |
| 10 | `electron/erfana-fix-10-network-hints-browser-context.diff` | Stops a stock Electron helper from keeping a pointer to a deleted browser context when the app exits. This was the cause of the "race20" failure; the touch fix (5) was not. Electron `main` has its own fix (electron/electron#55573); there `tools/port.sh` skips fix 10, and the series is 18 commits |
| 11 | `electron/erfana-fix-11-fullscreen-after-click.diff` | Lets a page go full screen after a click when its view has no keyboard focus, as on Electron 44; without a click it stays refused, as long as the app's permission check refuses `automatic-fullscreen` (engine issue #1). It does so by turning off Chromium's `SuppressFullscreenFromUnfocusedView` for every page, so a page may also switch to full screen up to about 5 s after a click when the user moved to another part of the app, as on Electron 44. An app cannot turn the feature on again. The owner accepted this on 2026-12-23. Holds its own spec. **Proved on macOS arm64 (2026-12-23, Testing build):** without the fix the click test of the spec fails with "not granted", with it both tests pass; all 18 probe cases match stock Electron 44.9.3 (run together with fix 12). On Linux x64 (release build, 2026-12-23) the click test fails without the fix, and both tests pass with it, 5 of 5 runs. On Windows, its tests passed in the build of `v46.0.0-beta.7-erfana.1` (2026-12-24, release build) |
| 12 | `electron/erfana-fix-12-webview-fullscreen-focus-check.diff` | Corrects a debug check (`DCHECK`) in `WebContents::OnEnterFullscreenModeForTab`. When a focused `<webview>` guest goes full screen, the host page requests it too, but the focus is in the guest, so the check stopped the app. It is not in release builds, so users never saw it. The check now skips the comparison only when a guest of the requesting page has the focus, or when the main frame asks while a guest is in full screen (changed on 2026-12-25, see the end). **Proof (macOS arm64, Testing build):** the `requestFullscreen from webview` tests in `spec/webview.spec.ts` stop with `DCHECK failed` before the fix; after it all 5 pass, and a guest can go full screen, leave and go full screen again. A release build cannot show this failure |
| 13 | `electron/erfana-fix-13-late-guest-fullscreen-mirror.diff` | Corrects fix 6. The host page's own full screen request, which copies the guest's, could reach the browser after Escape; the window then went back to full screen (engine issue #26). The browser now refuses that late request, also when the app answers the permission request late. Holds two specs. **Proof (Linux x64, release build, 2026-12-23):** both specs fail on v46.0.0-beta.7-erfana.0 (no fixes 10 to 13); with the fix they passed in 30 of 30 runs, and the older Escape spec in 30 of 30 (3 of 30 failed with fixes 10, 11 and 12 only). The `requestFullscreen from webview` tests also pass on a Testing build. **Limit:** when the host page's copy request never reaches this check (for example, the page hung for more than about 5 s, so Chromium refused the request first), the page's next own request outside full screen is refused once; a second click works. A new document in the host page resets this. **macOS arm64 (Testing build, 2026-12-23):** both specs fail without the fix (`expected 1 to be +0`) and pass with it in 5 of 5 runs; the older Escape spec passed in 30 of 30. For macOS, the first spec now waits for `enter-full-screen` before the host page leaves its own full screen: without that wait it timed out, because an exit during the macOS animation leaves the window in full screen. Stock Electron 44.9.3 and 46.0.0-beta.7 do the same (2 of 2 runs each), so this fix does not cause it and does not repair it. On Windows, its tests passed in the build of `v46.0.0-beta.7-erfana.1` (2026-12-24, release build) |
| 14 | `electron/erfana-fix-14-fullscreen-active-window.diff` | Limits fix 11. A page may not go full screen when its window is not the active one, also just after a click in that page, unless the app allows `automatic-fullscreen`; an app with no permission check handler allows it (qodeca/erfana, spec 027, 027-FR-021). Moving to another part of the same window stays allowed. The engine checks this when the page asks, and again when the app answers the permission request. Holds four specs: a second window becomes active before the page asks, or before the app answers; and for each a guard with the same steps in one window. **Limit:** while the app refuses `automatic-fullscreen`, a window that can never be active (`focusable: false`, hidden, offscreen) cannot go full screen from a page, nor can a page in an inactive window that got the right from another window (`postMessage` delegation). An app that asks the user in its own window must give the focus back before it answers. When fix 14 refuses after such a late answer, the page's request never settles and the page cannot go full screen again until it loads again; stock Electron 44.9.3 and 46.0.0-beta.7 do the same when the app itself answers no late (measured 2026-12-23). **Proof (macOS arm64, Testing build, 2026-12-23):** without the fix only the two specs with a second window fail (`expected 'entered' to be 'rejected: not granted'`, and `expected true to be false` for the late answer); with it all 6 specs of the file pass in 5 of 5 runs, and all probe cases of `research/fullscreen-activation/` still match Electron 44.9.3. **Linux x64 (2026-12-23):** the same two specs fail without the fix (release build with fixes 10 to 13); with it all 6 pass in 5 of 5 runs, on a release build and on a Testing build. On Windows, its tests passed in the build of `v46.0.0-beta.7-erfana.1` (2026-12-24, release build) |
| 15 | `electron/erfana-fix-15-close-dialogs-of-destroyed-guest.diff` | Closes an open `alert()` or `confirm()` when its page is destroyed (engine issue #16). Since PR #54314 a guest is destroyed without the internal event `-cancel-dialogs`, so the dialog stayed on screen after its `<webview>` was removed or the host page reloaded. Holds two specs. **Proof (Linux x64, release build, 2026-12-25):** both specs fail without the fix and pass in 5 of 5 runs with it. In a small app with real dialogs, `v46.0.0-beta.7-erfana.1` left the dialog open in 6 of 6 cases (`alert` and `confirm`; `<webview>` removed, guest destroyed, host reloaded), and the build with the fix in 0 of 6. The G1 set had only the two known Fedora failures. **Wider than guests:** the fix acts on every page that is destroyed, so a dialog also closes when a plain `BrowserWindow` is destroyed or a `WebContentsView` is closed; official Electron 46.0.0-beta.7 leaves it open there, and also after `guest.destroy()`. Official Electron also leaves it open after a normal close of a plain window (`win.close()`; measured on Linux x64, 2026-12-25). The fix closes it there too, measured with real boxes on Linux; on macOS the box closes with its window also without the fix (see "Fix 15" at the end). **Limits:** an app that calls `removeAllListeners('destroyed')` on a page turns the fix off for that page. A dialog stayed open when its page went from a `data:` address to `about:blank`, on official Electron too. No spec covers `guest.destroy()`; the small app does. Tested with real boxes on the published `v46.0.0-beta.8-erfana.1` on Linux (2026-12-26), macOS (2026-12-27) and Windows (2026-12-28); see "Fix 15" at the end |
| No number | `electron/erfana-tests-surface-embed-fixes.diff` | Tests only: specs for Chromium fixes 1, 2, 4 and 5 |
| No number | `electron/erfana-test-theme-color-window-on-top.diff` | Tests only: keeps the window of Electron's theme colour test on top, because the test times out on Windows when another window covers its window. A small app with the same steps hangs on official Electron 46.0.0-beta.8 too (engine issue #54). **Proof (Windows x64, release build, 2026-12-25):** in a copy of the test, 1 run of each under a full-size normal window, the old form fails with `Test timed out in 30000ms` and the changed form passes; the changed test itself passed 3 of 3 runs without a cover |
| No number | `chromium/erfana_keep_compositor_dsf_in_remote_frame_screen_infos.patch` | See above |

`tools/port.sh` applies fix 7 right after fix 6 (`STEP|erfana-fix-7-fullscreen-resync`). Fix 9, fix 10, our own specs, fix 11, fix 12, fix 13, fix 14, fix 15 and the change of the theme colour test (`STEP|erfana-test-theme-color`) come after it. The series is now 19 commits. `chromium/testing/` holds a patch for Testing builds only; it is not part of the series ([BUILD.md § 5](../build/BUILD.md#5-test-gates)).

**First release with fixes 10 to 14:** `v46.0.0-beta.7-erfana.1` (2026-12-24, all three platforms, series of `9b48437`). The patched Electron tree is `34908262d81fcff1b62b69dff2f22b486b34ff5d` on all three. It does not have fix 15.

**`v46.0.0-beta.8-erfana.1`** (series of `aeae7cc`, 19 commits) has fix 15 too. The patched Electron tree is `a5ebf89153d8a9004245d6adb17a269f759b2310` in the published `BUILD-INFO` files of all three systems (Linux published on 2026-12-26, macOS on 2026-12-27, Windows on 2026-12-28). It is the normal release since 2026-12-28 ([issue #69](https://github.com/qodeca/erfana-engine/issues/69)).

**Tests of each fix (Linux x64, 2026-12-25, `v46.0.0-beta.8`).** One row for each file in `chromium/order.txt` and each `electron/erfana-fix-*.diff`. All tests ran on one Testing build (Chromium 160.0.8195.45, DCHECKs on) of the whole series, 19 commits, of `main` at `c46f3a5`; the patched Electron tree is `a5ebf89153d8a9004245d6adb17a269f759b2310`. 5 runs of each test: all 60 tests passed in all runs, with no retry. The two web tests passed 5 of 5 runs each (`All 10 tests ran as expected`), and `race20.sh` passed 20 of 20. "Failures" counts tests with a failed run. The group of row 12 holds the tests of rows 6 and 13 and three older full screen tests of Electron, so the numbers of the rows overlap. The group of row 3 also holds the 2 tests of row 15, which are not counted in row 3. A result with its own date in a row is from that date. Runs "without the fix" are from 2026-12-23 when the row gives no date for them. Before, on 2026-12-23, the 55 tests of that time passed on the series of `f704baf` (`v46.0.0-beta.7`), with most specs on a release build.

| Fix | Tests | Number of tests | Failures |
|---|---|---|---|
| 1 | `spec/erfana-surface-embed-fixes.spec.ts`: "lays out a scaled `<webview>` guest at the untransformed element size" | 1 | 0 |
| 2 | Same file: "returns focus to the embedder when script moves focus off the `<webview>`" | 1 | 0 |
| 3 | `spec/webview.spec.ts`, group "guest lifetime" | 2 | 0 |
| 4 | `InspectorPersistentOutlineTest.*` (13) and `InspectorPersistentOutlineScrollTest.*` (3) in `blink_unittests`; `spec/erfana-surface-embed-fixes.spec.ts`: "tracks persistent outlines through Overlay.setPersistentOutline without touching the page". The scroll tests as changed in `6ca58fa` ran again on Linux on 2026-12-23, 5 times each way: without the paint position part all 3 fail with no crash, two of them on the drawn position (`18,298 104x54`); with it all 16 gtests pass. The patch also adds the web test `web_tests/inspector-protocol/overlay/overlay-persistent-outline.js`; it passes 5 of 5 runs on Linux x64 and on macOS arm64 (Testing builds, 2026-12-23), after a correction of its hand-written expected page size (`492` and 10 elements; the page source gives 418 and 9) | 18 | 0 |
| 5 | `SurfaceEmbedConnectorImplBrowserTest.TouchEmulationFromMouseStaysInChild` in `content_browsertests`; `spec/erfana-surface-embed-fixes.spec.ts`: "keeps touch emulation of a `<webview>` guest out of the embedder"; Chromium's own `TouchEmulatorTest.*` (17) in `content_unittests` as a guard | 19 | 0 |
| 6 | `spec/webview.spec.ts`: "should make parent frame element fullscreen too" (Electron's own test) | 1 | 0 |
| 7 | No engine test, by decision (spec 027 of `qodeca/erfana`, 027-FR-011). The calls of the fix are inside `#if BUILDFLAG(IS_MAC)`, so it changes nothing on Linux or Windows. Erfana's own browser test covers it on macOS: `e2e/browser-webview-behaviour.e2e.ts` in `qodeca/erfana`, "G-18: page full screen fills the window; … Esc and the page's own exit leave". That test was not run for this table | 0 | – |
| 9 | The fix is only tests: "ignores native updates after an externally owned webContents is destroyed" in `spec/api-web-contents-view.spec.ts`; "releases an attached guest and its embedder after their window is destroyed" and "disposes frame wrappers when an attached guest wrapper is destroyed" in `spec/cpp-heap.spec.ts` | 3 | 0 |
| 10 | `surface-embed-pr54314/fixes/5-touch-emulation-scope/probe/race20.sh`, 20 runs on a Testing build. It is a script, not one of the 60 tests. On 2026-12-25 it ended with `race20: PASS, 20 of 20 runs`. Without the fix it stops in run 1 with `Check failed: !errors.` The cause is in the README of that folder, § 9.6 | 1 script | 0 |
| 11 | `spec/erfana-fullscreen-activation.spec.ts`. The click test fails without the fix with "rejected: not granted" (release build, and Testing build without fixes 10 and 11); the test without a click is a guard. Since fix 14 the click test also needs the active window | 2 | 0 |
| 12 | The group "requestFullscreen from webview" in `spec/webview.spec.ts`, on a Testing build: the fix corrects a `DCHECK`, which a release build does not have. 5 of 5 group runs passed on Linux; on macOS the group stops without the fix. The 2 tests that came with the change of 2026-12-25 (see "Fix 12 made narrower" below) are in these runs. Two more tests of the group are skipped on Linux: one is for macOS only, one for macOS and Windows | 8 | 0 |
| 13 | `spec/webview.spec.ts`, group "when the mirror request is late". On 2026-12-23, 30 of 30 runs passed with the specs of `f5c17a0`. One of the two specs changed with fix 14 (`c763b68`); that final version passed 5 of 5 runs on a release build and 5 of 5 on a Testing build on 2026-12-23 | 2 | 0 |
| 14 | `spec/erfana-fullscreen-activation.spec.ts`: "refuses full screen after a click when the user went to another window" and "stays out of full screen when the app allows it after the user went to another window" fail without the fix; the same steps in one window are two guards. The probe `research/fullscreen-activation --rules` also gives 6 of 6 expected results on Linux, 1 run each on a release and a Testing build (2026-12-23) | 4 | 0 |
| 15 | `spec/webview.spec.ts`, group "with an open JavaScript dialog" | 2 | 0 |
| No number: `electron/erfana-test-theme-color-window-on-top.diff` | The patch changes only this test: "is triggered with correct theme color" in `spec/api-web-contents.spec.ts` | 1 | 0 |
| No number: `erfana_keep_compositor_dsf_in_remote_frame_screen_infos.patch` | The patch extends Chromium's web test `http/tests/inspector-protocol/emulation/emulation-oopifs.js`. It passes 5 of 5 runs on Linux x64 and on macOS arm64 (Testing builds, 2026-12-23). On macOS, without the patch, it fails 5 of 5 with `OOPIF laid out at its box size: false`. Before, the test waited for ever: it looked for the address of the inner page, which is still empty when the frame attaches; it now looks for the type `iframe` | 1 | 0 |

**Port check.** `tools/port-check.sh v46.0.0-beta.7` (Chromium 160.0.8195.45, 2026-12-23): PASS. All five Chromium patches apply.

**Port check of 2026-12-25.** `origin/main` (`54b8578b4d`, Chromium 162.0.8224.0) failed for two reasons, and passes after these changes. Nothing was built.

- Fix 10 did not apply, because Electron has its own fix there (electron/electron#55573). `tools/port.sh` now skips fix 10 when it finds that fix. Fixes 11 to 15 apply without changes.
- `feat_overlay_persistent_outline.patch` did not apply: Chromium added `inspector_network_agent_test.cc` to the test list in `inspector/build.gni`, next to our two lines. Both hunks in that file now have 1 line of context on each side ([UPDATE.md § 2](../build/UPDATE.md#2-if-it-fails-refresh-the-series)), so the new line no longer matters. The result of the patch is the same as before.

`v46.0.0-beta.7` and `origin/46-x-y` (`124b4cc442`) still pass. With the change of the theme colour test (the 19th commit) all of these were checked again on the same day: PASS, 18 commits on `origin/main` and 19 on the others.

**All fixes together** (macOS arm64, Testing build, 2026-12-23): 16 of 16 outline tests pass and all 18 full screen cases match Electron 44.9.3. With fix 10, the stop at exit (`Check failed: !errors.`) no longer happens in the full screen runs.

**Fix 12 made narrower (2026-12-25, [issue #27](https://github.com/qodeca/erfana-engine/issues/27)).** The debug check compares the frame that is in full screen with the frame that has the focus. Before, it was skipped when the focus was in any other `WebContents`. Now it is skipped only in two cases: a `<webview>` guest of the requesting page has the focus, or the main frame asks while a guest is in full screen. In the second case the page only mirrors its guest, so its own focus can be anywhere. The code is inside `#if DCHECK_IS_ON()`, so a release build does not contain it. Fix 14 changes the lines next to it, so its diff was made again; its added and removed lines are the same.

Measured on macOS arm64, Testing build of `v46.0.0-beta.8` with the whole series:

| Case | Old check | New check |
|---|---|---|
| New test "goes fullscreen while the focus is in an iframe of the embedder" | Stops: `DCHECK failed: focus_is_in_guest \|\| native_lifecycle_->fullscreen_frame_ == focused_frame` | 5 of 5 runs pass |
| New test "goes fullscreen again after the guest left fullscreen". Without fix 12 it stops (`v46.0.0-beta.7`, Testing build: `DCHECK failed: native_lifecycle_->fullscreen_frame_ == source->GetFocusedFrame()`) | Passes | 5 of 5 runs pass |
| Whole group "requestFullscreen from webview" (9 tests on macOS) | – | 5 of 5 runs pass, no retry |
| A page with no guest: the main frame is in full screen, and an iframe of another site with the focus asks for it (a local script) | – | Stops, as it should |

A release build of `v46.0.0-beta.8` with this series (macOS arm64, 2026-12-25) gives `0 different of 18` against Electron 44.9.3 and `rules: exit 0` in `research/fullscreen-activation`, and G1 passes with 983 tests and no `[retried]` line.

**Port check on beta.8.** `tools/port-check.sh v46.0.0-beta.8` (`124b4cc442`, Chromium 160.0.8195.45, 2026-12-25): PASS, 19 commits, with fix 12 as above.

**Fix 15** (closes the dialogs of a destroyed page) has its first release in `v46.0.0-beta.8-erfana.1`. The test with real boxes gives the expected result in all 32 cases on Linux (the published files, [result](../research/dialog-check/README.md)) and on macOS (the published files, [result](../research/dialog-check/README-macos.md)). On Windows (the published files, 2026-12-28) a copy of the test with one more clean-up step gave it too; the unchanged test miscounted 1 case in each of 2 runs, because it leaves the page of a `WebContentsView` alive ([issue #16](https://github.com/qodeca/erfana-engine/issues/16)).
