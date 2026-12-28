# Dialogs of a page that is gone – test

**Question:** when a page has an open `alert()` or `confirm()` box and the page goes away, does the box leave the screen? [Engine issue #16](https://github.com/qodeca/erfana-engine/issues/16), closed by fix 15.

The two specs of fix 15 replace the box with a stand-in. This test opens real boxes and counts them on the screen: 16 cases, each with `confirm()` and with `alert()`, so 32.

**Run it on Linux** (X11 on a virtual screen, about 80 s), from the root of the clone:

```bash
research/dialog-check/run-dialogs.sh <electron program> <name>
python3 research/dialog-check/table.py .local/dialog-check <name> [<other name> ...]
```

The first command writes `<name>.json` and `<name>.log` into `.local/dialog-check/`. The second one prints a table and marks each case that is not the same in all runs.

**Run it on Windows** (about 2.5 minutes), in PowerShell from the root of the clone. The desktop must be unlocked, and nobody may click in the test windows:

```powershell
New-Item -ItemType Directory -Force .local\dialog-check | Out-Null
& <electron.exe> research\dialog-check "--out=$PWD\.local\dialog-check\<name>.json" "--user-data-dir=$PWD\.local\dialog-check\profile-<name>" | Out-Host
if ($LASTEXITCODE -ne 0) { "exit code ${LASTEXITCODE}: do not use the numbers" } else { python research\dialog-check\table.py .local\dialog-check <name> [<other name> ...] }
```

**Run it on macOS:** [README-macos.md](README-macos.md), with the result there.

**The control cases** show that the counter works. In `nothing` the page stays, and in `app-box other-page-destroyed` the box belongs to the app and another page is destroyed. These boxes must stay on every engine. When one of them is gone, or a box never opened, the run prints `NOT VALID` and ends with exit code 1: do not use its numbers.

**Result on Linux x64** (2026-12-25, 1 run each; all controls stayed):

| Case, the same for `confirm` and `alert` | Official 46.0.0-beta.7 | `v46.0.0-beta.7-erfana.1` (no fix 15) | Expected with fix 15 |
|---|---|---|---|
| `webview`: `remove`, `host-reload`, `host-close`, `host-destroy` | Closes | **Stays** | Closes |
| `webview`: `guest-destroy` | Stays | Stays | Closes |
| `plain`: `close`, `destroy`; `view`: `wc-close` | Stays | Stays | Closes (accepted by the owner, 2026-12-25) |
| `plain` and `webview`: `navigate` | Closes | Closes | Closes |
| `plain`: `reload`; `view`: `remove-view` | Stays | Stays | Stays |
| The controls | Stays | Stays | Stays |

So the two engines differ in 8 cases: the four in the first row, for `confirm` and `alert`. **Windows x64** gives the same result in all 32 cases, with official 46.0.0-beta.8 and the same `erfana.1` (2026-12-25, 1 run on the official one and 3 on ours; all controls stayed). The last column comes from the code of fix 15. On macOS, a build with fix 15 gives this last column in all 32 cases ([README-macos.md](README-macos.md)); on Linux, the published `v46.0.0-beta.8-erfana.1` gives it too (2026-12-26, 1 run, 32 cases, 0 not valid; [issue #16](https://github.com/qodeca/erfana-engine/issues/16)). On Windows, a copy of this test with one more clean-up step gives it for the published `v46.0.0-beta.8-erfana.1` (2026-12-28, 1 run, 32 cases, 0 not valid). **Known fault of the test:** after a `view` case it does not destroy the page of the `WebContentsView`. With fix 15 the old box can close during a later case, and then the count of that case is too low. On Windows this gave 1 wrong case in each of 2 runs of the unchanged test. The repair, `wc.destroy()` after each such case, is not in this folder yet. Before the 32-case test, an older, smaller app ran on Linux, on a release build with the fix: the boxes closed after `remove`, `guest-destroy` and `host-reload` (`series/PORT-REPORT.md`, fix 15).

**Files:** `main.js` holds the cases and the steps for all systems. `count-<platform>.js` counts the boxes on one system; its name uses Node's platform name (`linux`, `darwin`, `win32`). Linux uses `boxes.py`, which asks the X server for visible windows with the title `BOX-…`; macOS uses `boxes-macos.swift`; Windows uses `boxes-windows.ps1`, which counts the visible windows of the class `#32770` of the app's own process. For another system, add a `count-<platform>.js` that exports a function: it returns the number of visible boxes, or a promise of it, and fails when it cannot look. Then start the app itself:

```bash
<electron program> research/dialog-check --out=<file> --user-data-dir=<new folder>
```

**Limit:** the test never clicks a box. It does not show what `confirm()` returns to the page.
