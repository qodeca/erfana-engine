```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: macos-arm64
TAG: v46.0.0-beta.8-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1
MACHINE: macOS 27.2, Apple M5 Pro, 18 cores, 64 GB RAM, build root <clone>/.local/build (used before by v46.0.0-beta.7-erfana.1), free disk 224 GB before / 226 GB after
TOOLCHAIN: macOS 27.2, Xcode 27.3 (27C47), SDK 26.5 (from the pinned build-tools), Node 24.22.2, Python 3.9.6, git 2.54.0, gh 2.103.3, minisign 2.0.1
ELECTRON_REF: v46.0.0-beta.8   ELECTRON_VERSION: 46.0.0-beta.8   CHROMIUM: 160.0.8195.45
ELECTRON_BASE: 124b4cc442a241c2697ad72807513546a6cd80a9   ELECTRON_PATCHED: f472e29a59c259e34bd6e8ae22bf54e7c3108517 (tree a5ebf89153d8a9004245d6adb17a269f759b2310)
SERIES_COMMIT: aeae7cc53d449307062101508390144c4c2ff7f5
TIMINGS: preflight 0, tools 0, checkout 0, init 0, sync 19, build 82 (with --clean-out), package 0, test 3 (second run; the first failed, see WARNINGS), publish 6; total 110 minutes, without the first test run
TESTS:
  G0 patches + manifests: PASS
  G7 versions: PASS (46.0.0-beta.8 160.0.8195.45 26.15.1)
  G1 spec subset: PASS (983 passed, 0 failed, no test needed a retry)
  G3 probe: PASS (by hand, 2026-12-27 18:24-18:26 UTC, program from the release zip, without --with-network: 7 steps with exit 0, no ERROR, no SKIPPED; the values in the result files were not compared)
CHECKS ON THE FINISHED BUILD (2026-12-27, all before the publish step, which started at 18:33 UTC; program from the release zip):
  source state (2026-12-26 11:03:40 UTC, before the build step): electron: no change. src: third_party/angle, third_party/boringssl/src, third_party/ffmpeg, third_party/libaddressinput/src, third_party/skia, third_party/sqlite/src, third_party/webrtc, v8 - all changed by Electron's own patches. Series: OK, 19 commits on top of 124b4cc442. Nothing from series/chromium/testing/. Last line "--- complete".
  full screen, clicks (18:22:16 UTC): PASS (46.0.0-beta.8 against 44.9.3: 0 different of 18)
  full screen, --rules (18:23:31 UTC): PASS (exit 0, 6 of 6 cases)
  real dialogs, #16 (18:26:15 UTC): PASS (32 cases, 0 not valid, all as expected; v46.0.0-beta.7-erfana.1 leaves the box open in 8 of them)
  Select outline, 027-AC-001 (18:26:05 UTC): PASS (6 of 6 places, 0 px difference; v46.0.0-beta.6-erfana.2 is wrong in all 6)
  same files directly before publishing (18:33:00 UTC, in the same command as the publish step): same
  crash read with the kept files (crash 18:23:58 UTC, read 18:26 UTC): PASS (0  Electron Framework!electron::ElectronBindings::Crash() [electron_bindings.cc : 121 + 0x4]); without them the name is missing: yes (0  Electron Framework + 0x3054ae4)
FILES (sha256  bytes  name):
  5a48390c89bbea7c29885f775fb14db818bcf775b6fc24a70cf7e408eb2eb6b3  883  BUILD-INFO-darwin-arm64.json
  49119f550e52989a9bad1ed7451737638f8d017322946238d7a6f33d56d2c0af  21383858  chromedriver-v46.0.0-beta.8-darwin-arm64.zip
  bdb88ae50c99dd8aaefdedaa792423034bf6f12531cc7bec33dd88bb015bb02c  125321118  electron-v46.0.0-beta.8-darwin-arm64.zip
  ad3cf6bea2125223e384d116617811372e117e8ff2ddec0f00d8c296555674da  87030546  mksnapshot-v46.0.0-beta.8-darwin-arm64.zip
SIGNATURE: SHASUMS256-macos-arm64.txt verified with build/keys/macos-arm64.pub
NEW_KEY: none (existing key used)
WARNINGS:
  - The first G1 run (2026-12-27 18:03 UTC) had 982 passed and 1 failed: api-web-contents.spec.ts:6317 "leaves a hidden WebContentsView paintable once its window is shown". It expects pure red 255,0,0 and got 255,1,0. The cause is the colour profile of the external screen: a copy of the test gave 255,1,0 in 6 of 6 rounds on this build, on v46.0.0-beta.7-erfana.1 and on official 46.0.0-beta.7 and 44.9.3, and 255,0,0 in 6 of 6 with --force-color-profile=srgb. The owner set the profile of the screen to sRGB IEC61966-2.1, and the second full run passed. No file of the build changed between the two runs. BUILD.md does not say this yet.
  - Both test runs were started in the Terminal app by the build session (open -a Terminal), at the owner's request.
  - build, package and test ran as single steps with --no-upload.
  - node-v46.0.0-beta.8-headers.tar.gz was already on the release (from Linux) and was not replaced.
  - The source tag was made and checked locally, not pushed: no source fork is set (ERFANA_SOURCE_GIT).
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
