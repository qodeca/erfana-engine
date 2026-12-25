# Counting dialog boxes on macOS

`boxes-macos.swift` counts the visible dialog boxes of one app (engine issue #16). The shared test app with all cases comes from issue #62; this is only the counter for macOS.

```bash
swift research/dialog-check/boxes-macos.swift <pid> <window number of each own window>
```

In Electron, the window number is the middle part of `win.getMediaSourceId()` (`window:<number>:0`). The script prints the number of boxes, and one line for each box on stderr. Compile it with `swiftc` when a test calls it often: a start with `swift` takes about a second.

**Measured on 2026-12-25** on macOS arm64 with a small test app: a page in a `<webview>` opens a box, and the box is counted before it opens, while it is open, and 1.5 s after the step. `alert()` and `confirm()` gave the same numbers, 1 run each.

| Step | `v46.0.0-beta.7-erfana.1` (no fix 15) | Testing build of `v46.0.0-beta.8` with fix 15 |
|---|---|---|
| Nothing happens (control: the box must stay) | 0, 1, **1** | 0, 1, **1** |
| `<webview>` removed | 0, 1, **1** (stays) | 0, 1, **0** (closes) |
| Host page reloaded | 0, 1, **1** (stays) | 0, 1, **0** (closes) |
| `guest.destroy()` | 0, 1, **1** (stays) | 0, 1, **0** (closes) |
| Host window destroyed | 0, 1, **0** | 0, 1, **0** |

On macOS the box closed with its destroyed window also without fix 15.

**Not measured here:** a normal close of the host window, an app's own box, and official Electron.
