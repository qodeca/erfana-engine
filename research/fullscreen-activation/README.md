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

**Our patched engine: not measured yet** (2026-12-23). The owner moved this run to just before the release, because it needs an unlocked screen.

**Cause:** Chromium 160 turns on `SuppressFullscreenFromUnfocusedView` (`RenderFrameHostImpl::EnterFullscreen`). Allowing `automatic-fullscreen` hid this, because it skips the whole check. Fix 10 turns the feature off.

**Limits:** the clicks are synthetic (`sendInputEvent`, and the debugger for frames in another process). `sendInputEvent` does not move the focus, a real mouse click may. Windows and Linux were not measured with this probe.
