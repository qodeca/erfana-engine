```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK – published as a pre-release; the owner accepted 2 G1 failures by name before the publish step (24 December 2026)
PLATFORM: windows-x64
TAG: v46.0.0-beta.7-erfana.1
TIMES: all times are local time, UTC+1 (24 December 2026)
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
MACHINE: Windows 11 Enterprise build 26200, Intel Xeon W-2295 (18 cores / 36 threads), 64 GB RAM, Dell Precision 5820, SATA SSD. Build root C:\b. Free disk on C: 578 GB before, 569 GB after (the output of the earlier build was deleted by -CleanOut)
TOOLCHAIN: Windows 10.0.26200; Electron's packaged Windows toolchain 8254f4cd2f (VS "2026"), Windows SDK 10.0.28000.0. Installed, not used by the compile: Visual Studio 18.13.12514.329. Node v24.22.2, Python 3.14.7, git 2.56.0.windows.4, gh 2.103.3, minisign 2.0.1, build-tools ed66b88160bda3f2297af1fbb610e505ee144e76
ELECTRON_REF: v46.0.0-beta.7   ELECTRON_VERSION: 46.0.0-beta.7   CHROMIUM: 160.0.8195.45
ELECTRON_BASE: 529c88e1dfaaa93c707f4041df51256a56503b88   ELECTRON_PATCHED: b6256061d5f493c4d9395e24d77c5cba7772fb15 (tree 34908262d81fcff1b62b69dff2f22b486b34ff5d)
SERIES_COMMIT: 9b48437a14a4ce6e65eafe11ee156cac4373e2d5
TIMINGS: preflight 0, tools 0, checkout 0, init 0, sync 6, build 151 (29 of them for -CleanOut; 47,563 ninja steps), package 0, symbols 3, test 5 (G1 round 1) + 5 (G1 round 2) + 3 (G3), publish 6 – about 180 min of run time (waiting time between runs not counted)
TESTS (all on the same six release files and the same out\Release; nothing was built or packaged again between the rounds):
  G0 patches + manifests: PASS
  G7 versions: PASS (46.0.0-beta.7 160.0.8195.45 26.15.1)
  G1 spec subset: FAIL, both failures accepted by the owner. Two full rounds on the final build; each failing test passed in the other round:
    - Round 1, 11:27, administrator window: 968 passed, 3 failed – chromium.spec.ts:3840, :3908 and :3951 (navigator.mediaDevices, screen capture). Passed here: :2151 and api-web-contents.spec.ts:2597
    - Short screen test (only these three), 12:37, administrator window: 3 failed. The full round did not start
    - Short screen test (only these three), 12:42, normal window: PASS
    - Round 2, 12:42, normal window: 969 passed, 2 failed – chromium.spec.ts:2151 "applies Chrome's local UNC path rules" and api-web-contents.spec.ts:2597 "searchInPath > finds matching files in an indexed workspace until it is removed"
    - searchInPath group alone, 12 runs after round 2: 12 passed
  G3 probe: PASS, no check with ERROR. Run at 12:47 with build\g3-windows.ps1 by itself, because the test step stops at a red G1 before G3
CHECKS ON THE FINISHED BUILD (all before the publish step):
  source state: saved at 08:52, after sync and before the build. "electron": no change. "src": " M" for angle, boringssl/src, ffmpeg, libaddressinput/src, skia, sqlite/src, webrtc (all in third_party) and v8. Reason: all 8 are in Electron's own list electron/patches/config.json; sync applies those patches. Series: 17 commits on top of 529c88e1df, every step OK, nothing from series/chromium/testing/
  full screen, clicks: PASS, 12:50 ("46.0.0-beta.7 against 44.9.3: 0 different of 18"; the same result at 12:20)
  full screen, --rules: PASS, 12:52 (exit 0, 6 cases; the same result at 12:22)
  same files directly before publishing: same (13:01)
  crash read with the kept files: PASS (line 00: electron!electron::ElectronBindings::Crash, "private pdb symbols"); without them the name is missing: yes (line 00: electron!cppgc::Platform::GetForegroundTaskRunner+0x2e750, "export symbols"). The crash was made at 12:52, after the last full test round (12:47) and G3 (12:50), and read at 12:55. Only the 12 single searchInPath runs came later (12:56 to 13:00); they changed no release file
FILES (sha256  bytes  name):
  e01bf9a66faeeb24e27db030b8ffb3c72d3c4025bc703e8ad06e7e576e076cea  1013  BUILD-INFO-win32-x64.json
  81f4a656c5862ac74173d16fceaf1002e6a2e8b78d63e07af7fe3a2c34581497  33033257  chromedriver-v46.0.0-beta.7-win32-x64.zip
  a73a58fd940c929b9c25881a03bfcbd627435eefba41a258beef1762e0e8eecb  165407045  electron-v46.0.0-beta.7-win32-x64.zip
  83b2e66817b79f3598e1b257eb2f0fa0a8374353213f49a1401bcc8b8d97014c  138210490  mksnapshot-v46.0.0-beta.7-win32-x64.zip
  ed1a3af80e9f9ef35c964a32bd5a26195bbdf585471ad3c56384c5bb4e3b267e  1343206  node-v46.0.0-beta.7-win-x64.lib
  (node-v46.0.0-beta.7-headers.tar.gz was already on the release and was not replaced)
SIGNATURE: SHASUMS256-windows-x64.txt verified with build/keys/windows-x64.pub
NEW_KEY: none (existing key used)
WARNINGS:
  - An administrator window and a normal window each break part of G1 on this machine. In the administrator window Windows refuses the screen capture ("CreateForMonitor failed with hr: -2147024891", access denied). In the normal window "net share" fails (System error 5), a known host failure (build/BUILD.md § 5). No single round can be green here.
  - searchInPath: "waitUntil timed out after 10000ms" while it waited for indexingDone, one time. Cause not known: issue #40.
  - The publish step went on without the rerun of the test step with ALLOW_TEST_FAILURES=1 that build/RELEASE.md describes. ALLOW_TEST_FAILURES was not set in any run. The owner accepted both failures by name first, and G3 ran by itself.
  - Python is 3.14.7; build/BUILD.md § 3 asks for 3.12. No step failed because of it.
  - Between the end of round 1 and 12:20 the test window stood still, probably because text in it was marked. The first full screen checks ran after that.
  - The source tag was made and checked locally, not pushed (no source fork set: ERFANA_SOURCE_GIT).
  - The crash files are kept only on the build machine, in .local\crash-files\v46.0.0-beta.7-erfana.1-windows-x64.
  - § 8 of build/BUILD.md (reading a crash report) was not run in a sandbox.
ERROR: n/a
QUESTIONS: none
=== END REPORT ===
```
