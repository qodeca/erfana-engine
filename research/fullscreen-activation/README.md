# Full screen after a click – probe

**Question:** on Electron 46, when may a page go full screen if the app's `automatic-fullscreen` permission check answers deny? Engine issue #1.

```bash
<Electron>.app/Contents/MacOS/Electron research/fullscreen-activation --out=<file>
node research/fullscreen-activation/compare.js research/fullscreen-activation/out/stock-44.9.3-macos-arm64.json <file>
```

It opens real windows, so it needs an unlocked desktop that nobody uses meanwhile. The expected values are the results of stock Electron 44.9.3, recorded before the fix.

**Results on macOS arm64:**

| Engine | Result |
|---|---|
| Stock 44.9.3 | The expected values: a click works once, for 5 s; without a click, and in a frame without permission, it is refused |
| Stock 46.0.0-beta.7 | 16 of 18 cases are the same. A click in a view **without keyboard focus** is refused with "not granted" (`unfocused-click`, `unfocused-one-click-used-twice`) |

**Our patched engine** (46.0.0-beta.7 with fixes 11 and 12, Testing build, 2026-12-23): all 18 cases are the same as on 44.9.3 (`out/patched-46.0.0-beta.7-macos-arm64.json`). Without fix 12 a Testing build stops in `webview-click` and `unfocused-webview-click` on a wrong debug check; a release build does not have that check.

On Linux x64 (fixes 10 to 14, release build, under Xvfb, 2026-12-24, 1 run) all 18 cases are also the same as on 44.9.3 for macOS (`out/patched-46.0.0-beta.7-linux-x64.json`). Stock 44.9.3 was not measured on Linux.

**Cause:** Chromium 160 turns on `SuppressFullscreenFromUnfocusedView` (`RenderFrameHostImpl::EnterFullscreen`). Allowing `automatic-fullscreen` hid this, because it skips the whole check. Fix 11 turns the feature off.

**Key press and second window** (spec 027 of qodeca/erfana, 027-AC-005 and 027-AC-026):

```bash
<Electron>.app/Contents/MacOS/Electron research/fullscreen-activation --rules --out=<file>
```

Six cases with their expected values in `main.js`; the exit code is 1 when a result is wrong. A key press `F` opens full screen, in a `WebContentsView` and in a `<webview>`. With a second window open, a page that asks 1 s after a click goes full screen while its own window is active, and is refused with "not granted" when another window is active by then (fix 14).

| Engine (macOS arm64, Testing build, 2026-12-23) | Result |
|---|---|
| Fixes 10 to 14 | 6 of 6 as expected (`out/rules-patched-46.0.0-beta.7-macos-arm64.json`) |
| Without fixes 13 and 14 | The 2 cases where the second window is active go full screen, so they are wrong; the other 4 are as expected |

On Linux x64 (2026-12-23), fixes 10 to 14 give the same 6 results, 1 run each on a release build and on a Testing build, under Xvfb (`out/rules-patched-46.0.0-beta.7-linux-x64.json`, release build).

**Finished build, all cases:** `v46.0.0-beta.7-erfana.1` gave 0 differences of 18 and 6 of 6 with `--rules` on macOS, Windows and Linux (2026-12-24; see [the build reports](../../build/reports)).

**Limits:** the clicks and key presses are synthetic (`sendInputEvent`, and the debugger for frames in another process). `sendInputEvent` does not move the focus, a real mouse click may. The two `unfocused-webview` cases do not prove what happens in a `<webview>` guest without focus: the probe does not check that the guest has no focus. On Windows, a release test build of 46.0.0-beta.7 with fixes 10 to 14 gave 0 differences of 18, and 6 of 6 with `--rules` (reported on 2026-12-24; the result files are not kept here).
