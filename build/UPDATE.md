# Moving to a newer official Electron

Our build is stock Electron plus the patch series in [`series/`](../series). Moving to a newer Electron means: check the series still fits → fix what does not → build → test → release. Background and the conflicts solved so far: [`series/PORT-REPORT.md`](../series/PORT-REPORT.md).

## 1. Check the series against the new ref (minutes, no build)

```bash
tools/port-check.sh v46.0.3          # any tag, branch (origin/46-x-y) or commit; default origin/main
```

It clones `electron/electron` once (partial clone, into `.local/electron`, or `ELECTRON_CLONE=<path>`), replays the series in a throw-away clone, downloads only the Chromium files our patches touch at the version the ref pins in `DEPS`, trial-applies each Chromium patch and checks the Chromium API names we compile against. Exit 0 = ports; exit 1 = read the `FAILED` / `MISSING` lines. Log: `.local/scratch/port-check-<commit>.log`.

Run it weekly on `origin/main` and on the release line we ship from: a break shows up on `main` weeks before it reaches a stable release.

## 2. If it fails, refresh the series

| What failed | Fix |
|---|---|
| `STEP\|pr54314-…\|FAILED\|unexpected conflict in <file>` | Resolve the conflict once by hand in the throw-away clone (`KEEP_CLONE=1 tools/port-check.sh <ref>` keeps it in `.local/scratch/clone-<commit>`), then teach `tools/port.sh` (or a resolver like `tools/resolve_wc.py`) to do it the same way, so the next run is automatic |
| `STEP\|erfana-fix-3…\|FAILED` | Re-make `series/electron/erfana-fix-3-guest-lifetime-on-embedder-reload.diff` against the new code |
| `STEP\|erfana-fix-6…\|FAILED` | Re-make `series/electron/erfana-fix-6-webview-fullscreen-mirror.diff` against the new code (drop it if upstream's `<webview>` mirrors guest fullscreen itself and `spec/webview.spec.ts` "should make parent frame element fullscreen too" passes without it) |
| `STEP\|erfana-fix-7…\|FAILED` | Re-make `series/electron/erfana-fix-7-fullscreen-resync-after-transition.diff` against the new code |
| `STEP\|erfana-fix-9…\|FAILED` | Re-make `series/electron/erfana-fix-9-webview-attach-specs.diff` against the new specs |
| `STEP\|erfana-fix-10…\|FAILED` | Re-make `series/electron/erfana-fix-10-network-hints-browser-context.diff` against the new code (drop it if upstream's `NetworkHintsHandlerImpl` no longer holds a `raw_ptr` to the browser context). `SKIPPED` is not an error: Electron has its own fix ([#55573](https://github.com/electron/electron/pull/55573), on `main`), and `tools/port.sh` sees that. Delete the diff and its step when no version that we ship needs them |
| `STEP\|erfana-fix-11…\|FAILED` | Re-make `series/electron/erfana-fix-11-fullscreen-after-click.diff` against the new code (drop it if Chromium removed the feature `SuppressFullscreenFromUnfocusedView` and `spec/erfana-fullscreen-activation.spec.ts` passes without it; fix 14 stays, and then takes over the spec file) |
| `STEP\|erfana-fix-12…\|FAILED` | Re-make `series/electron/erfana-fix-12-webview-fullscreen-focus-check.diff` against the new code (drop it if upstream changed the check and the `requestFullscreen from webview` tests in `spec/webview.spec.ts` pass on a Testing build without it) |
| `STEP\|erfana-fix-13…\|FAILED` | Re-make `series/electron/erfana-fix-13-late-guest-fullscreen-mirror.diff` against the new code (drop it only together with fix 6, or if the `when the mirror request is late` tests in `spec/webview.spec.ts` pass without its engine part; fix 14 then takes over `CanEnterFullscreenModeForTab`, its declaration and its override in `NativeLifecycle`) |
| `STEP\|erfana-fix-14…\|FAILED` | Re-make `series/electron/erfana-fix-14-fullscreen-active-window.diff` against the new code (it changes the same function as fix 13; drop it only if the two tests with a second window in `spec/erfana-fullscreen-activation.spec.ts` pass without its engine part) |
| `STEP\|erfana-fix-15…\|FAILED` | Re-make `series/electron/erfana-fix-15-close-dialogs-of-destroyed-guest.diff` against the new code (drop it if the two tests of the group "with an open JavaScript dialog" in `spec/webview.spec.ts` pass without its change in `lib/browser/api/web-contents.ts`, and a dialog also closes after `guest.destroy()`, which no spec checks) |
| `STEP\|stale-specs\|FAILED` | An upstream spec still calls the removed `attachToIframe`: rewrite it in the fix 9 diff |
| `STEP\|erfana-test-theme-color\|FAILED` | Re-make `series/electron/erfana-test-theme-color-window-on-top.diff` (one line in the test "is triggered with correct theme color" in `spec/api-web-contents.spec.ts`). Drop it, with its step in `tools/port.sh`, if the unchanged test passes on official Electron on Windows while a full-size window covers its window all the time (upstream then changed the test, or Chromium sends the event without a drawn page) |
| `STEP\|erfana-tests-surface-embed-fixes\|FAILED` | Re-make `series/electron/erfana-tests-surface-embed-fixes.diff` (it adds one new spec file) |
| `RESULT\|<patch>\|FAILED` with `No such file or directory` | First look for a `Chromium <ver> has no <file>` line in the output: then upstream moved or deleted the file, see that row. Without such a line, `tools/chromium-patch-files.txt` does not list a file the patch changes, so the check did not download it: compare the patch's files with the list (the output names at most 4), add the missing ones and run the check again. |
| `RESULT\|<patch>\|FAILED` with any other error, for a patch in `series/chromium/order.txt` | Refresh that file in `series/chromium/` against the new Chromium: fix the hunk, keep **minimal context** (1 line each side) in sorted lists such as `build.gni` – Electron's "minimizing patch shear" advice. Keep the `From: Qodeca <noreply@qodeca.com>` header |
| `upstream now has <file>, which our patch creates` / `Chromium <ver> has no <file>` | Upstream moved or added the file: re-target the patch; update `tools/chromium-patch-files.txt` |
| `RESULT\|tolerate_a_stale_content_id…\|FAILED` | This patch is not in `series/chromium/`, because Chromium has the fix itself. The check no longer finds that fix: re-add the patch from `series/orig-155/`, or check the Chromium code by hand. The check looks at Chromium before our patches, so it stays red in both cases until you also change step 3 of `tools/chromium-check.sh`. Teach step 3 to recognise the new form of the fix, or the re-added patch; never remove it |
| `RESULT\|-\|FAILED\|could not fetch…` or `could not read chromium_version…` | The check could not get its input, so it says nothing about our patches. Check the network and the ref, then run it again |
| `RESULT\|<patch>\|FAILED\|upstream Electron patch does not apply to fetched files` | This is Electron's own patch, not ours. The error is in a file that `tools/chromium-patch-files.txt` lists. First look for a `Chromium <ver> has no <file>` line. Without one, run `git apply` by hand with one `--include=<file>` per listed file in the folder of the `INFO\|scratch` line, to see the error. That folder already holds the later patches, so first check out the last commit before the failing patch there. The patch file is in `.local/electron-patches/<commit>/patches/chromium/` |
| `STEP\|fetch-pr\|FAILED` | The commits of PR #54314 could not be read from `series/electron/pr54314.bundle` or from GitHub. Check that the clone is complete and that the network works |
| `STEP\|chromium-<patch>\|FAILED` | `order.txt` lists a patch that must not be there (one for Testing builds only), or its commit failed; the line says which |
| `STEP\|final\|FAILED` | The series left uncommitted files in the clone. Find the step in `tools/port.sh` that left them |
| `STEP\|sanity\|FAILED` | The PR commits applied, but the result is wrong; the line names the problem (conflict markers, a listed patch without its file, code that refers to what the PR removed, or an expected addition that is missing). Our fixes and patches were not tried yet. Teach `tools/port.sh` or a resolver to handle it |
| `API\|MISSING\|…` | Chromium changed or moved a name that our Electron code compiles against: adapt the Electron side of the series, then update `tools/chromium-check.sh` |
| A patch is no longer needed (upstream fixed it) | Remove it from `series/chromium/order.txt` and say why in the commit message, as was done for `tolerate_a_stale_content_id…` |
| Chromium removed or reshaped Surface Embed / GuestContents | Not a refresh – stop and tell the owner. There is no ready fallback: since 2026-12-24 Erfana's `develop` branch runs only on this engine, and on stock Electron its browser tab has no `<webview>` host |

A new Chromium patch: add the file to `series/chromium/`, a line to `order.txt` (`<file>|<commit subject>`), its touched files to `tools/chromium-patch-files.txt`. Re-run `port-check.sh` until it passes, then commit (`fix:` / `chore:`) and open a pull request. The build uses the commit that is merged into `main`.

## 3. Build, test, release

On each machine, with the new ref and a revision number (`1` for a new Electron version; +1 when only our series changed):

```bash
build/build-macos.sh --ref v46.0.3 --rev 1 --no-upload      # build/build-linux.sh, build\build-windows.ps1 -Ref v46.0.3 -Rev 1 -NoUpload
```

When an Electron line goes stable (e.g. `v46.0.0` after the betas), just use the stable tag. Then, for each new build, also when only `REV` is new:

1. **Test and publish** the pre-release `v46.0.3-erfana.1`: [BUILD.md § 5](BUILD.md#5-test-gates), with the checks on the finished build, then `--only publish`.
2. **Verify** the files and their signatures: [RELEASE.md § 3](RELEASE.md#3-verify-a-platform-result). Erfana's install script checks the sha256, but not the signature.
3. **Move Erfana** with a change in `qodeca/erfana`: the `electron` version in `package.json` and `package-lock.json`, and one pin for each of `darwin-arm64`, `win32-x64` and `linux-x64` in `electron-engine.lock.json` (`node scripts/engine-lock.mjs pin <platform> <tag>`). Then compare each `sha256` in the lock with the checksum file that you verified in step 2, and run `npm ci`, which also brings the new types. After a new Electron version, record `device-parity.golden.json` again (`e2e/fixtures/browser/README.md` there). Its guide is [dependencies.md](https://github.com/qodeca/erfana/blob/develop/docs/build/dependencies.md#erfanas-own-electron-build-engine-lock). If the build changes one of the [behaviours that Erfana works around](../docs/erfana-workarounds.md), open an issue there.
4. **Promote** after Erfana's checks: [RELEASE.md § 5](RELEASE.md#5-promote).

## 4. Moving to a new major line

Same steps with the new branch (`port-check.sh origin/47-x-y`). Expect more work: Visual Studio, Windows SDK and macOS SDK versions can change – re-read them from the new line (`build/vs_toolchain.py`, `build/config/mac/mac_sdk.gni` in its Chromium; Electron's `docs/development/build-instructions-*.md`) and update BUILD.md § 3 and the preflight checks. Bump `BUILD_TOOLS_COMMIT` in `build/lib/common.sh` and `build/build-windows.ps1` only when the old one fails.
