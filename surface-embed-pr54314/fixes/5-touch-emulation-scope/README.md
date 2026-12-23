# Fix 5 – phone / tablet mode no longer turns Erfana's own clicks into touches

**Date:** 2026-12-17 · **For:** the owner of Erfana · **Decision behind it:** owner decision of 2026-12-17 (fix the defect in Erfana's own Chromium build)
**Target:** Chromium 160.0.8195.20 (Electron 46) and 162.0.8220.0 (Electron main); a variant for the local 155.0.8046.0 build tree is included
**Status:** **compiled and tested** on 2026-12-17 on the local Chromium 155 build (macOS arm64, testing build with DCHECKs). The first version compiled unchanged but **had two defects that the build showed**; both are fixed in all copies of the patch (§ 9). With the corrected patch: host clicks stay mouse and page clicks become touch in all four presets, no hang, no input crash. One open renderer self-check (DCHECK) race remains (§ 9.3). Sections 1–8 are the original write-up; § 9 has the results and the changes.

## 1. Summary in plain words

**What was wrong.** When a browser tab is in Phone or Tablet mode, Erfana asks Chromium to turn mouse clicks into finger touches for that page (so the page behaves as on a phone). On the new `<webview>` (Surface Embed), Chromium did this for the **whole window**, not only for the page: clicks on Erfana's own toolbar also arrived as touches. Automated toolbar clicks then hung, and a Chromium self-check crashed a page process twice.

**Why.** Chromium keeps one "touch emulator" (the part that turns mouse into touch) per window, owned by the outermost page – here Erfana's own window. An embedded page has none of its own and borrows that one. The emulator had no idea *who* asked for it, so once it was on, it converted every mouse event it was offered – and it is offered the mouse events of every part of the window.

**The fix.** The emulator now remembers which embedded page asked, and converts a mouse event only when it is aimed at that page (or at something nested inside it). Everything else passes through as a normal mouse event. Three related faults of the same shared emulator are fixed on the way:

| Fault (all from the same cause) | Before | After |
|---|---|---|
| Clicks on Erfana's own UI while a tab is in Phone / Tablet mode | arrive as touch | stay mouse |
| Tab B leaves Phone mode (or a new tab starts in Full width) while tab A is in Phone mode | A silently loses touch too – one switch for all | each tab is counted; the emulator stops when the last one leaves |
| A tab in Phone mode is closed | the window could stay in touch mode for good | the dead tab is dropped; the emulator stops |
| The round "finger" cursor | would show over Erfana's own UI | shown only while the pointer is over the emulated page |

**Is the crash the same bug?** Yes, by reading the code – it is a consequence, not a second bug (§ 4). Not reproduced, because nothing was built.

**Size.** 3 product files, 121 lines added, 5 removed; plus one browser test, 101 lines. One Chromium patch, no Electron-side change.

**What is not proven.** That it compiles, that the test passes, and that the real app behaves – all need a build (§ 6).

## 2. What is in this folder

| Path | What it is |
|---|---|
| `5-touch-emulation-scope.patch` | The change against Chromium 160. Apply from the Chromium `src` root: `git apply 5-touch-emulation-scope.patch`. Applies to 162 as well |
| `5-touch-emulation-scope.chromium-155.patch` | The same change for the local build tree (Chromium 155). Product code is identical; only the test differs, because the test helpers were renamed between 155 and 160 |
| `src/` | The four changed files at their real paths (Chromium 160 + the fix) |
| `orig/` | Untouched copies of those four files from Chromium 160.0.8195.20 |
| `electron/patches/chromium/surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` | The same change in Electron's patch format (mail header + diff) |
| `electron/patches/chromium/.patches.addition` | The line to append to Electron's `patches/chromium/.patches` |

| File | + / − | What changes |
|---|---|---|
| `content/browser/renderer_host/input/touch_emulator_impl.h` | +26 | Two new calls (`EnableForContents`, `DisableForContents`), the list of pages in scope |
| `content/browser/renderer_host/input/touch_emulator_impl.cc` | +75 / −1 | The scope check in `HandleMouseEvent`, the two calls, the cursor rule |
| `content/browser/devtools/protocol/emulation_handler.cc` | +20 / −4 | An embedded page passes itself as the scope; a top-level page keeps today's behaviour |
| `content/browser/surface_embed/surface_embed_connector_impl_browsertest.cc` | +101 | The test (§ 5) |

## 3. Root cause, with file and line

Line numbers are for the local tree, Chromium 155 (`/Users/marcinobel/Projects/erfana-electron-build/electron-src/src`). The same code is in 160 and 162 (checked in the fetched files).

1. **An embedded page uses the outer window's input router.** `WebContentsImpl::GetInputEventRouter()` – `content/browser/web_contents/web_contents_impl.cc:4846-4847`: `if (surface_embed_connector_) return surface_embed_connector_->GetInputEventRouter();`, and that returns the parent's router (`content/browser/surface_embed/surface_embed_connector_impl.cc:182-184`). The old `<webview>` did the same through `GetOuterWebContents()` (line 4842), so the leak is older than Surface Embed.
2. **The emulator belongs to the router's owner – the outermost page.** `RenderWidgetHostImpl::GetTouchEmulator()` (`content/browser/renderer_host/render_widget_host_impl.cc:3419-3426`) asks the router; the router asks its owner (`components/input/render_widget_host_input_event_router.cc:2086-2088`); the owner creates the one emulator (`web_contents_impl.cc:8335-8345`). So the guest's widget and Erfana's own widget get **the same object**.
3. **DevTools switches that one object on.** `Emulation.setEmitTouchEventsForMouse` → `EmulationHandler::UpdateTouchEventEmulationState()` (`content/browser/devtools/protocol/emulation_handler.cc:1112-1135`) → `touch_emulator->Enable(kEmulatingTouchFromMouse, …)`. The comment there says it out loud: "We only have a single TouchEmulator for all frames".
4. **Every widget offers it its mouse events.** `RenderWidgetHostImpl::ForwardMouseEventWithLatencyInfo()` (`render_widget_host_impl.cc:1689-1693`): `if (touch_emulator && touch_emulator->HandleMouseEvent(mouse_event, GetView())) return;`. `TouchEmulatorImpl::HandleMouseEvent()` (`content/browser/renderer_host/input/touch_emulator_impl.cc:206-259`) checks only "am I on?" – never "is this my page?" – converts the event to a touch and swallows the mouse event.

That explains all three observations: host clicks become `touchstart` / `pointerType: touch`; an automated host click (CDP `Input.dispatchMouseEvent`) waits for a mouse answer that never comes, because the mouse event was swallowed; and the crash (§ 4).

The owner's suspected cause – "the guest's touch emulator is attached to the embedder's input router" – is confirmed, with one precision: there is no guest emulator at all. There is only the embedder's, and the guest switches it on.

`Emulation.setTouchEmulationEnabled` (the other command Erfana sends) is not part of the leak: it is handled inside the page's own process and only changes what the page reports (`maxTouchPoints`, `ontouchstart`).

## 4. The crash at `cc/input/input_handler.cc:2690` – same leak, not a separate bug

The self-check says "do not start a touch sequence twice" (`DCHECK(!is_handling_touch_sequence || !is_handling_touch_sequence_)`). The page process sets the flag on a first-finger `touchstart` and clears it on the matching `touchend` / `touchcancel` (`third_party/blink/renderer/platform/widget/input/input_handler_proxy.cc:623-633`).

How the leak gets there, by reading the code:

- The one emulator tracks one touch stream, and the router sends touches to one "current touch target", which it picks only when no touch is active (`RenderWidgetHostInputEventRouter::DispatchTouchEvent`, `render_widget_host_input_event_router.cc:923-939`).
- With the leak, mouse input of **two different widgets** feeds that one stream: the host (a real or automated click on Erfana's UI) and the guest (Erfana's own synthetic clicks into the page – the spike hands focus back "with a synthetic click on a dead spot", and Select mode sends input too).
- Mouse-down on widget A → `touchstart` to A. Before A's mouse-up, a mouse-down for widget B arrives → the emulator emits a second first-finger `touchstart` (`touch_emulator_impl.cc:331-338`), and the router, which still has A as its target, sends it to **A** again. A's process sees a second sequence start → the self-check fires. Which process dies depends on who was pressed first, which matches the report ("the second time it was the renderer of Erfana's own window").

With the fix the host's mouse events never enter the emulator, so the two streams cannot mix. **Inferred, not reproduced.** Two honest limits: (a) the self-check exists only in test builds (`DCHECK`); a release build would not crash here, it would carry on with a confused touch state; (b) two overlapping mouse-downs aimed at the *same* emulated page could still trip it – that is Chromium's existing behaviour for any page in device mode and is not changed here.

## 5. The test

`SurfaceEmbedConnectorImplBrowserTest.TouchEmulationFromMouseStaysInChild`, added to the existing browser test file (already in `content_browsertests`, so no build-file change).

What it does: embeds two pages in a parent, switches touch emulation on for one through the real DevTools command (`Emulation.setEmitTouchEventsForMouse`), then asks the shared emulator whether it would take a mouse move aimed at each of the three widgets.

| Check | Before the fix | After |
|---|---|---|
| Emulated child's mouse is converted | yes | yes |
| Parent's mouse is converted | **yes – test fails here** | no |
| The other child's mouse is converted | **yes** | no |
| Second child switches on, then off – first child still emulating | **no** (one switch for all) | yes |
| Last child switches off – emulator off | yes | yes |
| Child destroyed while emulating – parent's mouse converted | **yes** | no, emulator off |

The test uses only calls that exist before the fix, so it compiles against unpatched Chromium and fails on its assertions, not on a build error.

Run (after a build): `out/<dir>/content_browsertests --gtest_filter='SurfaceEmbedConnectorImplBrowserTest.TouchEmulation*'`. The existing unit tests `TouchEmulatorTest.*` (`content_unittests`) cover the unchanged, unscoped path and should stay green.

## 6. What only a build can prove

1. **That it compiles** (C++ on 155, 160 and 162; never compiled anywhere).
2. **That the new browser test passes** and `TouchEmulatorTest.*` stays green.
3. **In Erfana** (spike branch, `ERFANA_BROWSER_WEBVIEW=1`), for each of the four touch presets: a click on the toolbar reports `pointerType: mouse` and no `touchstart` in the host document; a click in the page still reports touch; automated toolbar clicks no longer hang; no `input_handler.cc:2690` crash over a longer run.
4. **Two tabs:** tab A in Phone mode keeps touch after tab B goes to Full width, and after a new tab opens.
5. **The cursor**, by eye: finger circle over the page, normal pointer over Erfana's UI. One small glitch is possible and not checkable on paper: right after the pointer leaves the page, Erfana's UI may show the plain arrow until it next changes cursor (for example over a text field it entered directly).
6. **A drag that starts in the page and ends over Erfana's UI** still ends its touch correctly (by reading: yes, the mouse stays captured by the page until the button is released).

## 7. Limits and choices

- **A top-level page keeps today's behaviour** (the whole window converts). So Chrome-style device mode on a normal tab is unchanged, and the patch is small enough to offer upstream.
- **Mixed case not handled:** device mode switched on for Erfana's *own* window (from its own DevTools) at the same time as for a tab. The tab's scope then wins and the window itself is not converted. Erfana never does this.
- **Wheel and keyboard are left alone.** The emulator only swallows a wheel event while an emulated finger is down, and never blocks a key.
- **A page that switched touch on before it was embedded** keeps the pre-existing behaviour (it then talks to a different emulator). Erfana switches device mode on after the tab exists.
- **Erfana's code needs no change.** It keeps sending the same two CDP commands.

## 8. Where it went in the port

- `series/chromium/surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` and a line in `series/chromium/order.txt` (4th Chromium patch); the four files added to `tools/chromium-patch-files.txt`.
- Local commits, author and committer `Qodeca <noreply@qodeca.com>`, not pushed: `erfana/46-x-y` `e246409df9`, `erfana/main` `b173d66347`.
- `./port-check.sh origin/46-x-y` → PASS (Chromium 160.0.8195.20, patch applies exact). `./port-check.sh origin/main` → PASS (Chromium 162.0.8220.0, all hunks match, 5 at shifted line numbers). Run on 2026-12-17.
- The existing local tag `v46.0.0-beta.5-erfana.1` still points at the previous tip (`a88bc456d3`); it was not moved.

## 9. Build and test results (2026-12-17)

### 9.1 What was built

`5-touch-emulation-scope.chromium-155.patch` applied with `git apply` from the Chromium `src` root of the local tree (with fix 4), then incremental builds of the `electron` target (`build/logs/build-5.log`, `build-6-fix5b.log`, `build-7-fix5c.log`). The first version **compiled without changes**. The browser test was compiled but not run (§ 9.4).

Test tool: `probe/` (new) – a host window with its own button and two `<webview>` guests, A and B. It switches device mode on for A with the same three CDP commands Erfana sends (`Emulation.setDeviceMetricsOverride` with Erfana's preset sizes, `setTouchEmulationEnabled {maxTouchPoints: 1}`, `setEmitTouchEventsForMouse {configuration: 'mobile'}`), clicks, and reads `pointerdown.pointerType`, `touchstart` / `touchend` / `touchcancel` / `mousedown` / `click` counts in the clicked document. Clicks: `webContents.sendInputEvent` (button held 80 ms) and CDP `Input.dispatchMouseEvent`. Run: `<Electron>/Contents/MacOS/Electron probe --out=probe/out --tag=<name>`. Results and logs: `probe/out/`.

### 9.2 Results

| Check | Before fix 5 (build with fixes 1–3, `run/darwin_arm64-patched`) | After (final patch) |
|---|---|---|
| Host button, real mouse path, Phone | **touch** (`touchstart` 1, no click) | mouse, click 1 – all 4 presets |
| Host button, CDP `Input.dispatchMouseEvent` | **hangs** (3 s timeout), then "Internal error" | answers at once, mouse, click 1 – all 4 presets |
| Page A (in device mode), real mouse path | touch | touch, `touchstart` 1, `touchend` 1, click 1 – twice in each of the 4 presets |
| Page B (not in device mode) | **touch** | mouse – all 4 presets |
| Renderer crash `cc/input/input_handler.cc:2690` | **yes, on the second click** (`before-fixes1-3.log`) – the crash from the Erfana spike, reproduced | none in 18 runs of the final build (and none in the runs of the intermediate one) |
| A and B in device mode, B leaves: A still touch? | – (crashes before) | yes; host stays mouse |
| A destroyed while in device mode: host and B | – | mouse, mouse |

Full runs: `probe/out/result-after-fix5-full-1.json` (pass), the two-tab scenario `result-two-*.json`, `result-two-delay-*.json`.

**CDP click into the emulated page** (`Input.dispatchMouseEvent` on page A's own session): the page gets the touch (`touchstart` 1, `touchend` 1), but the command never answers (3 s timeout). Inferred to be Chromium's normal behaviour in device mode – the mouse event is turned into touch, so the mouse acknowledgement the command waits for never comes – and not caused by this patch. Erfana should not send synthetic CDP mouse clicks into a page in Phone / Tablet mode, or must not wait for their answer.

### 9.3 The two defects the build found, and the changes

Every change below is in all copies: `5-touch-emulation-scope.chromium-155.patch` (155), `5-touch-emulation-scope.patch` (160, also applies to 162), `src/` + `orig/` (160 files; `render_widget_host_impl.cc` added to both), `electron/patches/chromium/…webcontents.patch` and the port series (§ 8). The first version is kept in `v1-before-build/`.

1. **A click on the host, then a tap in the page lost the tap and crashed the next one.** Debug logging in the emulator showed it: when focus moves from the host to the page on the page's `touchstart`, `RenderWidgetHostImpl::SetFocus(false)` of the **host** widget calls `CancelTouch()` on the shared emulator, which cancels the page's new touch. The page's `touchend` is then dropped, the page's renderer keeps a touch sequence open, and the next tap trips the same `input_handler.cc:2690` self-check. (The pre-fix build has this too – `tap-then-off-before.json`: `touchstart` 1, `touchend` 0 – but there the host clicks were touches anyway.) **Change:** new `TouchEmulatorImpl::CancelTouchForView(view)`; with a scope it cancels only a touch that this widget started. `RenderWidgetHostImpl::SetFocus(false)` and `LostCapture()` call it instead of `CancelTouch()` (+2 / −2 lines in `render_widget_host_impl.cc`, +8 in the emulator, +6 in its header).
2. **Page B leaving device mode right after a tap while A stays in it** tripped a renderer self-check, `third_party/blink/renderer/core/scroll/scrollable_area.cc:916` (`GetPageScrollbarTheme().BlinkControlsOverlayVisibility()` – the overlay scrollbars of the mobile theme). Without a scope the emulator was simply disabled, which shuts its gesture recogniser down; with A still in scope it stayed alive. **Change:** `DisableForContents()` re-creates the gesture recogniser when other pages stay in scope (as `Enable()` does on a configuration change), so the leaving page's pending gestures are dropped (+13 lines).

**Open – a timing race that remains.** After change 2 the same self-check still fired in **2 of 5** two-tab runs when B left device mode 0.3 s after its tap, and in **0 of 5** when it left 3 s after the tap (`two-*.log`, `two-delay-*.log`). B alone leaving device mode after taps: **0 of 5**. With no input at all: never. So it is a timer in the page's renderer (most likely the overlay-scrollbar fade started under the mobile theme and firing after the theme changed back), not input routing. A DCHECK exists only in test builds; a release build skips the check (inferred effect: at most a scrollbar shown or hidden at the wrong time). Not proven whether stock Chrome's device mode has the same race. Worth a Chromium bug if it shows up in a release build. Later findings: § 9.6.

**Size now:** 4 product files, 148 lines added, 7 removed (155 version); plus the browser test, 113 lines.

### 9.4 Not done

- **Browser test compiled, not run.** Compiled on its own (`build/logs/build-8-test-objects.log`), it failed: `'set_agent_host_can_close' is a protected member of 'content::TestDevToolsProtocolClient'` – protected in 155, 160 and 162 alike, so the test could not have compiled anywhere. Fix: a four-line subclass `TouchEmulationTestClient` in the test file that makes that one method public, used for `child_client` (+7 lines). It now compiles (`build-9-test-objects.log`); in all copies of the patch. Linking `content_browsertests` needs 3,278 build steps on this tree (`ninja -n`), about two hours on this machine today – not run, as agreed. The test does not cover changes 1 and 2 of § 9.3 yet; the probe does.
- Run on a build machine: `out/Testing/content_browsertests --gtest_filter='SurfaceEmbedConnectorImplBrowserTest.TouchEmulation*'` and `content_unittests --gtest_filter='TouchEmulatorTest.*'`.
- **Real mouse on the real screen**: the screen was locked; `sendInputEvent` goes straight to a widget, while real OS input is routed by hit testing. The cursor rule (finger circle only over the page) is unchecked.
- **In Erfana itself** (spike branch, `ERFANA_BROWSER_WEBVIEW=1`) – not run; the probe uses Erfana's exact CDP parameters instead.

### 9.5 Port series

`series/chromium/surface_embed_keep_touch_emulation_inside_the_embedded_webcontents.patch` replaced, `tools/chromium-patch-files.txt` gained `content/browser/renderer_host/render_widget_host_impl.cc`. Local commits amended (author and committer `Qodeca <noreply@qodeca.com>`, not pushed): `erfana/46-x-y` `b2910ee27b`, `erfana/main` `9d9b4d9c1a` (the fix 4 commit before it was amended too, for the fix 4 test-file change: `348ebd2741` / `20ea63ea3d`). `./port-check.sh origin/46-x-y` → **PASS** (Electron `3234b44733`, Chromium 160.0.8195.20; this patch: all hunks match, 2 at shifted lines). `./port-check.sh origin/main` → **FAIL on the Electron side only**: upstream commit `5859457913` (#56291 "detach guest WebContents on dispose", merged 2026-12-17) conflicts with PR #54314's refactor in `shell/browser/api/electron_api_web_contents_impl.cc` – needs a person; all four Chromium patches still apply to 162.0.8220.0 (this one with 7 hunks at shifted lines). The series still passes on the previous main commit `680d2661dc`.

### 9.6 The "race20" failure (2026-12-23, Chromium 160.0.8195.45)

"race20" is the two-tab scenario of § 9.3, run 20 times: page B leaves device mode 0.3 s after its tap. On the Linux Testing build it failed with `Check failed: !errors.` This is a different failure from the timing race in § 9.3, and this fix (5) is not its cause. The repair is fix 10, `series/electron/erfana-fix-10-network-hints-browser-context.diff`.

**Cause**

| What | Where |
|---|---|
| The check that fails | `CHECK(!errors)`, `base/allocator/partition_alloc_support.cc:792`, at app exit |
| The object | `electron::ElectronBrowserContext`, the data of a session |
| The line that frees it | In `ElectronBrowserContext::DestroyAllContexts()`, `shell/browser/electron_browser_context.cc`: `std::erase_if(map, …)` at line 378 for the sessions with a partition (the two `<webview>` pages of the probe), and `map.clear()` at line 381 for the default session (the host page). The logs show both. Called from `ElectronBrowserMainParts::PostMainMessageLoopRun()`, `electron_browser_main_parts.cc:735` |
| The line that still points at it | The member `raw_ptr<content::BrowserContext> browser_context_` of `NetworkHintsHandlerImpl`, `shell/browser/network_hints_handler_impl.h:35` before the repair |

`NetworkHintsHandlerImpl::Create()` gives the handler to its mojo pipe (`MakeSelfOwnedReceiver`), so the handler goes away only when the UI thread handles the closing of the pipe. At app exit the message loop can end before that. The handler then outlives the session. A build with `enable_backup_ref_ptr_instance_tracer = true` named this member in every report. The code is stock Electron. A small app with two `<webview>` pages, mouse clicks and no touch emulation failed in the same way (4 of 8 runs), so touch emulation is not needed.

**Show the failure on the code before the repair**

1. Take a build root with a finished Testing build (`build/BUILD.md` § 5).
2. In `src/electron`, take the repair out: `git apply -R <repo>/series/electron/erfana-fix-10-network-hints-browser-context.diff`.
3. In `src`, build again: `e d autoninja -C out/Testing electron`.
4. From the repo root, run `surface-embed-pr54314/fixes/5-touch-emulation-scope/probe/race20.sh <root>/electron/src/out/Testing/electron`. Run nothing else at the same time: a spec run at the same moment disturbed it.
5. Expected: it stops with `Check failed: !errors.` Seen on Linux x64 in run 1 (the build also had no fix 11). In the first series of runs, 12 of 12 finished runs failed.
6. Put the repair back with `git apply`, and build again. Expected: `race20: PASS, 20 of 20 runs` (seen on Linux x64, 2026-12-23, series of commit `ed07144`).

**What `race20.sh` checks.** Each run must end with exit code 0, log no line that matches `(DCHECK|Check) failed`, and have the right input in every step: touch in a page in phone or tablet mode, mouse everywhere else. It stops at the first bad run. It refuses a build without DCHECKs.

**Does the older timing race in `scrollable_area.cc` still exist? Not seen in 20 macOS runs.** The check is still in the code: `SetScrollbarsHiddenIfOverlay()`, now line 904 (line 916 on 155). It fails only when `BlinkControlsOverlayVisibility()` is false. Only the macOS scrollbar theme returns false (`scrollbar_theme_mac.h:53`), so, from the code, it cannot fail on Linux or Windows, and only macOS runs count.

- **Result (macOS arm64, 2026-12-23):** 20 starts of `race20.sh` with 1 run each: 0 failures, 0 lines that match `(DCHECK|Check) failed`. Testing build of v46.0.0-beta.7 with fixes 10 to 14. Electron ran through a small wrapper that only adds `-ApplePersistenceIgnoreState YES`, so that macOS does not ask to reopen windows.
- **Before:** 2 of 5 runs failed on Chromium 155 with the same delay (§ 9.3).
- **Limit:** this does not prove that the race is gone. No build that shows the race was run next to it, so it is not known if the script can still show it, or what change removed it.
