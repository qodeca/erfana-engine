# The dialog test on macOS

How to run the [shared test](README.md) on macOS, and its result. The screen must be unlocked; one run takes about 85 s. The Xcode command line tools must be installed, because `count-darwin.js` compiles `boxes-macos.swift` at the start of each run.

```bash
N=<name>; mkdir -p .local/dialog-check
<path>/Electron.app/Contents/MacOS/Electron research/dialog-check --out="$PWD/.local/dialog-check/$N.json" \
  --user-data-dir="$PWD/.local/dialog-check/profile-$N" -ApplePersistenceIgnoreState YES
python3 research/dialog-check/table.py .local/dialog-check "$N" [<other name> ...]
```

**How the boxes are counted.** On macOS a box can be a sheet with no title, so the titles `BOX-…` do not help. `boxes-macos.swift` counts every visible window of the app without the app's own windows, whose numbers Electron gives with `win.getMediaSourceId()`. It reads no titles and no pixels, so it needs no permission.

**Result on macOS arm64** (2026-12-25, 1 run each, 32 cases, 0 not valid; all controls stayed):

| Case, the same for `confirm` and `alert` | `v46.0.0-beta.7-erfana.1` (no fix 15) | Local release build of `v46.0.0-beta.8` with fix 15 |
|---|---|---|
| `webview`: `remove`, `host-reload`, `guest-destroy`; `view`: `wc-close` | **Stays** | Closes |
| `webview`: `host-close`, `host-destroy`; `plain`: `close`, `destroy` | Closes | Closes |
| `plain` and `webview`: `navigate` | Closes | Closes |
| `plain`: `reload`; `view`: `remove-view` | Stays | Stays |
| The controls | Stays | Stays |

With fix 15, every case is as [README.md](README.md) expects. Unlike on Linux, a box closes with its window on macOS also without the fix.

**Not measured:** official Electron on macOS.
