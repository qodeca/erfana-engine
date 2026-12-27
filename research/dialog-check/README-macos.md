# The dialog test on macOS

How to run the [shared test](README.md) on macOS, and its result. The screen must be unlocked; one run takes about 85 s. The Xcode command line tools must be installed, because `count-darwin.js` compiles `boxes-macos.swift` at the start of each run.

```bash
N=<name>; mkdir -p .local/dialog-check
<path>/Electron.app/Contents/MacOS/Electron research/dialog-check --out="$PWD/.local/dialog-check/$N.json" \
  --user-data-dir="$PWD/.local/dialog-check/profile-$N" -ApplePersistenceIgnoreState YES
python3 research/dialog-check/table.py .local/dialog-check "$N" [<other name> ...]
```

**How the boxes are counted.** On macOS a box can be a sheet with no title, so the titles `BOX-…` do not help. `boxes-macos.swift` counts every visible window of the app without the app's own windows, whose numbers Electron gives with `win.getMediaSourceId()`. It reads no titles and no pixels, so it needs no permission.

**Result on macOS arm64** (1 run on each date in the table, 32 cases, 0 not valid; all controls stayed). The program of `v46.0.0-beta.8-erfana.1` came from its release zip:

| Case, the same for `confirm` and `alert` | Official 46.0.0-beta.8 (2026-12-27) | `v46.0.0-beta.7-erfana.1`, no fix 15 (2026-12-25 and 2026-12-27) | `v46.0.0-beta.8-erfana.1`, with fix 15 (2026-12-27) |
|---|---|---|---|
| `webview`: `remove`, `host-reload` | Closes | **Stays** | Closes |
| `webview`: `guest-destroy`; `view`: `wc-close` | Stays | Stays | Closes |
| `webview`: `host-close`, `host-destroy`; `plain`: `close`, `destroy` | Closes | Closes | Closes |
| `plain` and `webview`: `navigate` | Closes | Closes | Closes |
| `plain`: `reload`; `view`: `remove-view` | Stays | Stays | Stays |
| The controls | Stays | Stays | Stays |

With fix 15, every case is as [README.md](README.md) expects. A local release build of `v46.0.0-beta.8` with the fix gave the same on 2026-12-25. Unlike on Linux, a box closes with its window on macOS also without the fix, on official Electron too. So on macOS `v46.0.0-beta.8-erfana.1` differs from official Electron only in the second row (`guest-destroy` and `wc-close`).
