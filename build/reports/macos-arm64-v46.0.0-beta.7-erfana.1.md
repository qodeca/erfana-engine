```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: macos-arm64
TAG: v46.0.0-beta.7-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
MACHINE: macOS 27.2, Apple M5 Pro, 18 cores, 64 GB RAM, build root <clone>/.local/build (new and empty at the start), free disk 375 GB before / 214 GB after
TOOLCHAIN: macOS 27.2, Xcode 27.3 (27C47), SDK 26.5 (from the pinned build-tools), Node 24.22.2, Python 3.9.6, git 2.54.0, gh 2.103.3, minisign 2.0.1
ELECTRON_REF: v46.0.0-beta.7   ELECTRON_VERSION: 46.0.0-beta.7   CHROMIUM: 160.0.8195.45
ELECTRON_BASE: 529c88e1dfaaa93c707f4041df51256a56503b88   ELECTRON_PATCHED: 20b9e3fe444859e2bf4e33376de7fc8ca0d17398 (tree 34908262d81fcff1b62b69dff2f22b486b34ff5d)
SERIES_COMMIT: 9b48437a14a4ce6e65eafe11ee156cac4373e2d5
TIMINGS: preflight 0, tools 0, checkout 1, init 1, sync 29, build 79, package 0, test 5 (second run; the first took 3 and failed, see WARNINGS), publish 3; total 118 minutes, without the first test run
TESTS:
  G0 patches + manifests: PASS
  G7 versions: PASS (46.0.0-beta.7 160.0.8195.45 26.15.1)
  G1 spec subset: PASS (979 passed, 0 failed; 1 test needed a retry, see WARNINGS)
  G3 probe: not run (manual)
CHECKS ON THE FINISHED BUILD (all before the publish step, which started at 09:58:31 UTC; program from the release zip):
  source state (08:20:22 UTC, before the build step): electron: no change. src: third_party/angle, third_party/boringssl/src, third_party/ffmpeg, third_party/libaddressinput/src, third_party/skia, third_party/sqlite/src, third_party/webrtc, v8 – all in Electron's own list, electron/patches/config.json. Series: OK, 17 commits on top of 529c88e1df. Nothing from series/chromium/testing/. Last line "--- complete".
  full screen, clicks (09:56:18 UTC): PASS (46.0.0-beta.7 against 44.9.3: 0 different of 18)
  full screen, --rules (09:57:33 UTC): PASS (exit 0, 6 of 6 cases)
  same files directly before publishing (09:58:30 UTC, in the same command as the publish step): same
  crash read with the kept files (crash 09:57:59 UTC, read 09:58:15 UTC): PASS (0  Electron Framework!electron::ElectronBindings::Crash() [electron_bindings.cc : 121 + 0x4]); without them the name is missing: yes (0  Electron Framework + 0x3052ba4)
FILES (sha256  bytes  name):
  6560e05bad9cbd59c3c59d4b6f188c4108a117aeab8a2c7d4e4e507a688374e1  883  BUILD-INFO-darwin-arm64.json
  cefb6611c7a08517386c6382b02bb4473a9dd86dfefc7a9646b8975900814087  21383856  chromedriver-v46.0.0-beta.7-darwin-arm64.zip
  8d37c92b7fc8fbe705177bcd41c00fb6e42781868cac0fd00e73edc255d0daac  125317500  electron-v46.0.0-beta.7-darwin-arm64.zip
  c0ff77072b6fce1cec56105b84255978b0d873c583d690c63d9f74591befc1a8  87030797  mksnapshot-v46.0.0-beta.7-darwin-arm64.zip
  0a897618c98538411d16c6f3680b3b7a67c0f0bb5245fd054959687e59b347d4  358728  node-v46.0.0-beta.7-headers.tar.gz
SIGNATURE: SHASUMS256-macos-arm64.txt verified with build/keys/macos-arm64.pub
NEW_KEY: none (existing key used)
WARNINGS:
  - The first G1 run had 973 passed and 6 failed: chromium.spec.ts:3840, 3908, 3951 and webview.spec.ts:1083, 1092, 1102. All 6 capture the screen. That run was started over SSH, where macOS answers "denied" for screen recording; a Testing build of the same Electron version gets the same answer there. The second run, started in the Terminal app with that right, passed. No file of the build changed between the two runs. BUILD.md does not say this yet.
  - "navigator.serial > does not return a port if select-serial-port event is not defined" (chromium.spec.ts) took 129.6 s and passed on its first retry. The cause is not known.
  - build and package ran as single steps with --no-upload, then test, so that the compile did not wait for an unlocked screen.
  - The source tag was made and checked locally, not pushed: no source fork is set (ERFANA_SOURCE_GIT).
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
