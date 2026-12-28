# erfana-engine – Erfana's custom Electron build

> **Not official Electron.** erfana-engine is a modified build of [Electron](https://www.electronjs.org/) made by Qodeca, first for the Erfana app. It is not made, endorsed or supported by the Electron project or the OpenJS Foundation. "Electron" is used here only to name the upstream project this build is based on. Pre-releases marked "test build, not for use" are for our own tests only.

> **Known risk – full screen.** Up to about 5 seconds after a user click, a page may switch to full screen, also when the user has already moved to another part of the app, such as an address bar. It then stays full screen until somebody closes it. Stock Electron 46 refuses that. This build turns that check off (Chromium feature `SuppressFullscreenFromUnfocusedView`, fix 11) for every page, and an app cannot turn it on again. Electron 44 behaved the same way. When another window is active, the page is refused (fix 14), but only if the app's permission check refuses `automatic-fullscreen`; an app with no check handler allows it. A page still needs a click, as long as the app's permission check refuses `automatic-fullscreen`; with no check handler, or one that allows it, no click is needed. An app that refuses `fullscreen` itself stops all of it. The owner accepted this on 2026-12-23 (engine issue #1).

An independent project: Erfana uses this engine and can open an issue here to ask for a change, but the work and the releases here do not wait for Erfana ([CLAUDE.md](CLAUDE.md)). This repository holds the patch series, the scripts that build and release it, and the research behind it. The normal release is [`v46.0.0-beta.8-erfana.1`](https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1), for macOS, Windows and Linux, since 2026-12-28. Since 2026-12-24 the `develop` branch of [qodeca/erfana](https://github.com/qodeca/erfana) runs only on this engine; [`electron-engine.lock.json`](https://github.com/qodeca/erfana/blob/develop/electron-engine.lock.json) there says which release. It also backs up everything about the first custom Electron build that Erfana evaluated for its browser tab: Electron draft PR [electron/electron#54314](https://github.com/electron/electron/pull/54314) ("refactor: host `<webview>` guests through Surface Embed", head `d2ebbd30a541893d96f9ecfa5b9cb26b50bd6745`, Chromium 155.0.8046.0), the fixes written for it, the build scripts and logs, the probe apps and their results, and the research reports.

Backup taken on 2026-12-17. The originals stay where they were; `surface-embed-pr54314/` and the older folders in `research/` are copies.

## Building and updating (start here)

| Path | What it is |
|---|---|
| [`build/BUILD.md`](build/BUILD.md) | Runbook: prerequisites per OS, build, test gates, per-machine signing keys, publishing a GitHub Release `v<electron-version>-erfana.<n>`, and reading a crash report (§ 8) |
| [`build/UPDATE.md`](build/UPDATE.md) | Moving to a newer official Electron, and the steps for each new build, with the issue that tells Erfana about it (§ 3) |
| [`build/RELEASE.md`](build/RELEASE.md) | How the owner starts, verifies and promotes the three platform builds |
| [`build/agent-prompts/`](build/agent-prompts) | Paste-ready prompts for the build agents on macOS arm64, Windows x64 and Linux x64 |
| `build/build-macos.sh`, `build/build-linux.sh`, `build/build-windows.ps1`, `build/lib/common.sh` | The build scripts |
| `build/g3-windows.ps1` | The Surface Embed probe as test gate G3 on Windows ([BUILD.md § 5](build/BUILD.md#5-test-gates)) |
| `build/g3-linux.sh` | The same probe on Linux, in a container ([BUILD.md § 5](build/BUILD.md#5-test-gates)) |
| `build/finished-checks-linux.sh` | The checks on the finished Linux build before the publish step ([BUILD.md § 5](build/BUILD.md#checks-on-the-finished-build-before-publishing)) |
| `build/tests/run.sh` | Self-tests of the build scripts: the G1 summary parser and one forced failure per release guard |
| [`build/reports/`](build/reports) | The build agents' reports, named `<platform>-<tag>.md`, and `<platform>-<tag>-verify.md` for the check of the published files; not every tag has them |
| [`docs/plans/`](docs/plans) | Plans. So far one, the record of the work up to the first normal release: [the work for this engine](docs/plans/2026-12-22-erfana-engine-remaining-work.md) |
| [`docs/erfana-workarounds.md`](docs/erfana-workarounds.md) | Engine behaviours that Erfana works around. Look here first for a `<webview>` bug report |
| `build/keys/<platform>.pub` | Each build machine's own minisign public key (`macos-arm64`, `windows-x64`, `linux-x64`). A platform's release files are verified with `SHASUMS256-<platform>.txt`, its `.minisig` and that key. Secret keys stay on their machine (`.local/keys/`, git-ignored) and in 1Password – never in git ([BUILD.md § 4](build/BUILD.md#4-signing-keys)) |
| [`series/`](series) | The patch series applied onto an official `electron/electron` checkout: `chromium/` (our Chromium patches + `order.txt`, and `testing/` for Testing builds only), `electron/` (Erfana fixes 3, 6, 7, 9, 10, 11, 12, 13, 14 and 15, our own specs, PR #54314's commits as `pr54314.bundle` and as patch files, and two `hotfix-46-*.delta.patch` files that are not part of the series: they were used once, on beta.5 builds already in progress), `orig-155/` (first versions, reference), `PORT-REPORT.md` (its last section lists every fix by number) |
| [`tools/`](tools) | `port.sh` (applies the series), `port-check.sh` (the "does it still fit" canary for any Electron ref) and helpers |
| [`SDLC.md`](SDLC.md), [`docs/sdlc-details.md`](docs/sdlc-details.md) | The delivery process: rules for every change, and rules for special cases |

The full Electron history is not stored here: the build clones `electron/electron` and applies `series/` on top.

## What is where (backup of the evaluation material)

Small text and code files are in git. Large binaries are GitHub Release assets on this repository.

### In git

| Folder | What it is | Original location |
|---|---|---|
| `surface-embed-pr54314/fixes/` | The three fixes: `1-transform-scale.patch`, `2-focus-return-to-host.patch`, `3-guest-lifetime-on-embedder-reload.patch`, all three in `combined.patch` (apply to the Electron checkout at `d2ebbd30`); the raw Chromium diffs (`chromium/`), the commit message headers (`headers/`), evidence logs (`evidence/`) and the re-test script (`retest/run.sh`) | `.local/downloads/electron-surface-embed-pr54314/fixes/` |
| `surface-embed-pr54314/fixes/4-select-outline-layer/` | Fix 4 – `Overlay.setPersistentOutline`, a Select outline drawn by Chromium in the element's own paint state: the Chromium patch (155), the Electron-format patch, changed/original files, the Erfana glue sketch, and the lag measurement tool with its results (`measure/out/`). README §§ 12–13: build and measurement results | `…/fixes/4-select-outline-layer/` |
| `surface-embed-pr54314/fixes/5-touch-emulation-scope/` | Fix 5 – device mode (touch emulation) kept inside the embedded page: patches for Chromium 155 and 160/162, the Electron-format patch, changed/original files, the first version (`v1-before-build/`) and the touch probe with its results (`probe/`). README § 9: build, tests and the two corrections | `…/fixes/5-touch-emulation-scope/` |
| `surface-embed-pr54314/fixes/retest/` | Re-test of fixes 1–3: `run.sh`, results and logs of the latest run (fixes 1–5 build), the first run in `run-1-fixes1-3/` | `…/fixes/retest/` |
| `surface-embed-pr54314/run/darwin_arm64-patched-v2/` | Version string and sha256 of the fixes 1–5 build (the app itself is a release asset) | `…/run/darwin_arm64-patched-v2/` |
| `surface-embed-pr54314/probe-app/` | Probe app (Electron main process + generated host pages) used to test Surface Embed on stock builds | `…/probe-app/` |
| `surface-embed-pr54314/probe-app-fixed/` | The same probe, adjusted for the patched build | `…/probe-app-fixed/` |
| `surface-embed-pr54314/probe-app-linux/` | The probe adapted for Linux (adds an AT-SPI accessibility dump) | `…/probe-app-linux/` |
| `surface-embed-pr54314/probe-linux-ctl/` | Dockerfiles and scripts that ran the Linux probe (X11, Wayland, x64). `start.sh` is a record with paths of one Mac; to run the probe, use `build/g3-linux.sh` | `…/probe-linux-ctl/` |
| `surface-embed-pr54314/probe-out-linux/` | Linux probe results: JSON results, logs, accessibility trees, screenshots | `…/probe-out-linux/` |
| `surface-embed-pr54314/build/REBUILD.sh` | **How to rebuild** – the exact commands used for the local macOS build, step by step | `…/build/REBUILD.sh` |
| `surface-embed-pr54314/build/sync.sh` | `gclient sync` wrapper used by REBUILD.sh | `…/build/sync.sh` |
| `surface-embed-pr54314/build/logs/` | Sync, init, gen and build logs. `build-3.log` is a snapshot: that build was still running when the backup was taken | `…/build/logs/` |
| `surface-embed-pr54314/build/args.gn`, `dot-gclient`, `evm.se54314.json` | GN args, `.gclient` file and Electron build-tools config of the local build | `/Users/marcinobel/Projects/erfana-electron-build/electron-src/src/out/Testing/args.gn`, `…/electron-src/.gclient`, `…/build/build-tools/configs/evm.se54314.json` |
| `surface-embed-pr54314/build/build-tools-version.txt` | Remote and commit of `electron/build-tools` (not copied – it is re-installable) | `…/build/build-tools/` |
| `surface-embed-pr54314/build/electron-fixes-checkout/` | The `build/electron-fixes` folder is a git checkout of `electron/electron` at `d2ebbd30` with the fixes applied but not committed. Recorded here instead of copied: `CHECKOUT.txt` (remote, commit, status), `local-changes.diff` (tracked changes), `untracked/` (the two new Chromium patch files). Diff + untracked files = `fixes/combined.patch`. The build checkout in `erfana-electron-build/electron-src/src/electron` carries the same changes (compared on 2026-12-17; identical apart from abbreviated blob ids) | `…/build/electron-fixes/` |
| `surface-embed-pr54314/source/` | Small source files: `PR-INFO.txt`, `pr54314.patch` (the whole PR as one patch), Chromium tarball hashes, Node `SHASUMS256.txt`, extract logs, `electron-checkout.txt` (the clean `source/electron` checkout: remote + commit) | `…/source/` |
| `surface-embed-pr54314/run/*/version` | Version strings of the unpacked Electron builds that the probes ran (the binaries themselves come from the `dist.zip` release assets; `stock-44.9.3` is stock Electron 44.9.3) | `…/run/` |
| `research/browser-tab-direction/` | Reports, handoffs and screenshots: recommendation, macOS and Linux tests of Surface Embed, fixes, security/a11y/IME, migration map, upstream and shipping, Windows test handoff | `.local/browser-tab-direction/` |
| `research/browser-tab-direction/own-electron-build-plan.md` and `own-build-plan-work/` | Plan for maintaining Erfana's own Electron build, plus its working files: diffs (`pr54314.diff`, `our-chromium.diff`, `build-electron.diff`), copies of the Surface Embed Chromium files per version (`cr-152.0.7977.169/`, `cr-156.0.8078.157/`, `cr-160.0.8195.20/`), and port dry-run notes for Electron 44 and 45 (`electron-clone/t44.txt`, `t45.txt`). Not copied: `electron-clone/e/` (see "Not backed up") and the empty `.git/` folders inside the `cr-*` copies (initialised, no commits, no remote) | `.local/browser-tab-direction/own-build-plan-work/` |
| `research/select-outline-without-page-injection/` | Report, probe results, raw research notes, probes and screenshots for drawing the Select-mode outline without injecting into the page | `.local/select-outline-without-page-injection/` |
| `research/a0-probes/` | A0 early measurements of the Surface Embed `<webview>` on `v46.0.0-beta.6-erfana.0` (Linux, Windows, macOS): probe app, one results file per platform plus an addendum for real input on macOS, raw logs and screenshots. In the logs, `<repo>` replaces the local path of the clone, and `probes/a0` is the folder's old name | – |
| `research/fullscreen-activation/` | Probe for the full screen rules (engine issue #1, spec 027 of `qodeca/erfana`) with its results; also a check on each finished build ([BUILD.md § 5](build/BUILD.md#checks-on-the-finished-build-before-publishing)) | – |
| `research/dialog-check/` | Test with real `alert()` and `confirm()` boxes: which ones stay on screen after their page is gone (engine issue #16). Runs on Linux, Windows and macOS ([README-macos.md](research/dialog-check/README-macos.md)). The cases are shared; each system has its own box counter | – |
| `research/crash-check/` | Small app that crashes on purpose, to prove that a crash report can be read with the kept crash files ([BUILD.md § 8](build/BUILD.md#8-crash-files-read-a-crash-report)) | – |
| `MANIFEST.sha256`, `RELEASE-ASSETS.sha256` | sha256 of every file in git (`shasum -a 256 -c MANIFEST.sha256` from the repo root, or `sha256sum -c MANIFEST.sha256` where `shasum` is not installed, as on our Fedora build machine; regenerate with the command in its header, there with `sha256sum` in place of `shasum -a 256`; on Windows as [SDLC.md](SDLC.md) § The checks says) and of the files of the three `pr54314-*` releases, kept apart so the git check does not look for assets. The engine builds are not in `RELEASE-ASSETS.sha256`: each platform has its own signed `SHASUMS256-<platform>.txt` in the release | – |

All "Original location" paths are under `/Users/marcinobel/Projects/erfana/.local/downloads/electron-surface-embed-pr54314/` unless they say otherwise.

### Release assets

| Release | Contents |
|---|---|
| [`v<electron-version>-erfana.<n>`](../../releases) | The engine builds: one set of files per platform ([BUILD.md](build/BUILD.md), first table). Some tags are test builds or hold only one or two platforms; not every tag has a report in [`build/reports/`](build/reports) |
| [`pr54314-ci-builds-2026-12-17`](../../releases/tag/pr54314-ci-builds-2026-12-17) | The PR #54314 CI test builds for 6 platforms (`darwin_arm64`, `darwin_x64`, `linux_arm64`, `linux_x64`, `win_arm64`, `win_x64`): `dist.zip` (the runnable Electron), `chromedriver.zip`, `mksnapshot.zip`, `node_headers.tar.gz`, `xcache.zip`, `electron_ninja_log`, `siso-report-*.tgz`, plus `linux_arm64` cross-arch snapshots. Asset name = `<platform>__<file name>` (a `/` in the original path became `__`). These expire on GitHub's CI on 2026-12-23 and cannot be downloaded again after that |
| [`pr54314-erfana-fixes-1-5-macos-arm64`](../../releases/tag/pr54314-erfana-fixes-1-5-macos-arm64) | The locally built Electron with PR #54314 and Erfana's fixes 1–5 (macOS arm64, Chromium 155.0.8046.0, testing build with DCHECKs, ad-hoc signed): `electron-pr54314-erfana-fixes-1-5-macos-arm64.zip` (`Electron.app`) and its `.sha256`. Built 2026-12-17; results in `research/browser-tab-direction/surface-embed-fixes.md` § 8 |
| [`pr54314-source-2026-12-17`](../../releases/tag/pr54314-source-2026-12-17) | `chromium-155.0.8046.0.tar.xz` split into three parts, `node-v24.21.0.tar.xz`, their hash files and `pr54314.patch` |

Original locations of the `pr54314-*` files: `…/builds/<platform>/` and `…/source/`.

## Rejoining the Chromium tarball

GitHub caps a release asset at 2 GB, so the 4.4 GB tarball was split with `split -b 1900m`:

```bash
gh release download pr54314-source-2026-12-17 -R qodeca/erfana-engine -p 'chromium-155.0.8046.0.tar.xz.part-*'
cat chromium-155.0.8046.0.tar.xz.part-aa chromium-155.0.8046.0.tar.xz.part-ab chromium-155.0.8046.0.tar.xz.part-ac > chromium-155.0.8046.0.tar.xz
shasum -a 256 chromium-155.0.8046.0.tar.xz
# expect d8689f66f486058df14d1f6253e2f9ba4dae8889374f54c6ff69b545ae6146c0 (also in surface-embed-pr54314/source/chromium-155.0.8046.0.tar.xz.hashes)
```

## Rebuilding the old evaluation build (Chromium 155)

For a current build, use [`build/BUILD.md`](build/BUILD.md). To repeat the old one, follow [`surface-embed-pr54314/build/REBUILD.sh`](surface-embed-pr54314/build/REBUILD.sh). In short:

1. Install `electron/build-tools` at the commit in `build/build-tools-version.txt`.
2. Check out `electron/electron` at `d2ebbd30a541893d96f9ecfa5b9cb26b50bd6745` and `git apply fixes/combined.patch`.
3. Run `build/sync.sh --no-history` (shallow `gclient sync`, about 33 GB), then `e init` and `e build` as in REBUILD.sh.
4. Keep the checkout **outside** the Erfana folder: Chromium's TypeScript build steps find Erfana's `node_modules/` and fail (see the note in REBUILD.sh).
5. Re-test with `fixes/retest/run.sh` and `probe-app-fixed/`.

## Not backed up, and why

| Item | Why |
|---|---|
| `/Users/marcinobel/Projects/erfana-electron-build/` (40 GB checkout and the local `out/Testing` build) | Reproducible from `d2ebbd30` + `combined.patch` + `sync.sh`; a build was running there during the backup. Its `.gclient` and `args.gn` are copied. Once the build finishes, back up `out/Testing/Electron.app` (zipped) as a new release |
| `.local/browser-tab-direction/own-build-plan-work/electron-clone/e/` (100 MB) | Partial clone (`--filter=blob:none`, no checkout) of `https://github.com/electron/electron.git`; nothing local in it. HEAD: branch `main` at `d1d092e2ecabb4b53cb78d03478d17bfde81f815` ("test: measure exact cpp heap usage in the cpp-heap leak specs (#56369)", 2026-12-16); local branch `pr54314` at `d2ebbd30a541893d96f9ecfa5b9cb26b50bd6745`. Re-create with `git clone --filter=blob:none --no-checkout https://github.com/electron/electron.git e`; the results are the diffs and `t44.txt`/`t45.txt` next to it |
| `build/build-tools/` | Re-installable; version recorded in `build/build-tools-version.txt` |
| `source/electron/` | Clean checkout of `d2ebbd30`; remote and commit in `source/electron-checkout.txt` |
| `source/chromium-src/` | Partial extract of the Chromium tarball (which is in the release) |
| `run/` binaries | Unpacked copies of the `dist.zip` release assets and of stock Electron 44.9.3 |
| `probe-tmp/`, `fixes/evidence/tmp/`, `fixes/retest/tmp/` | Throw-away Chromium profile folders (caches, cookies, session storage); no results in them |

## Licence

- Qodeca's own work in this repository – build scripts, tools, documentation and the Electron-side patches – is under the [MIT licence](LICENSE), the same licence as Electron.
- Qodeca's Chromium-side patches (`series/chromium/`) are under the [BSD 3-Clause licence](LICENSE-BSD-3-Clause), the same licence as Chromium.
- Upstream code that the build fetches or that the patches touch stays under its own licence: Electron (MIT), Chromium (BSD 3-Clause and the licences of its third-party parts). Each published build ships the Chromium licence notices made from its own build tree.
