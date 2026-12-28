```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK – published as a pre-release. In a normal window G1 has 1 known host failure, accepted by the owner by name on 2026-12-26, before the publish step
PLATFORM: windows-x64
TAG: v46.0.0-beta.8-erfana.1
TIMES: all times are local time, UTC+1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1
MACHINE: Windows 11 Enterprise build 26200, Intel Xeon W-2295 (18 cores / 36 threads), 64 GB RAM. Build root C:\b. Free disk on C: 566 GB before the build
TOOLCHAIN: Windows 10.0.26200; Electron's packaged Windows toolchain 8254f4cd2f (VS "2026"). Node v24.22.2, Python 3.14.7, git 2.56.0.windows.4, gh 2.103.3, minisign 2.0.1, PowerShell 7.6.11, build-tools ed66b88160bda3f2297af1fbb610e505ee144e76
ELECTRON_REF: v46.0.0-beta.8   ELECTRON_VERSION: 46.0.0-beta.8   CHROMIUM: 160.0.8195.45
ELECTRON_BASE: 124b4cc442a241c2697ad72807513546a6cd80a9   ELECTRON_PATCHED: acb1b250677bbdc5abd897a69d3a2562ee3a6501 (tree a5ebf89153d8a9004245d6adb17a269f759b2310, the same as on macOS and Linux)
SERIES_COMMIT: aeae7cc53d449307062101508390144c4c2ff7f5
TIMINGS: preflight, tools, checkout, init, package 0 min each; sync 6; build 35 until it was interrupted (19 of them for -CleanOut), then 114 after the resume; symbols 2; test 9 (round 1), 15 (round 2), 9 (round 4), 4 (administrator window); publish 6
TESTS (all on the same release files and the same out\Release; nothing was built or packaged again between the rounds):
  G0 patches + manifests: PASS
  G7 versions: PASS (46.0.0-beta.8 160.0.8195.45 26.15.1)
  G1 spec subset: FAIL in each round, 975 tests in each complete round. No round can be green on this machine (build/BUILD.md § 5). Each of the 975 tests passed in round 4 or in the administrator round:
    - Round 1, 2026-12-26 19:30, normal window: 974 passed, 1 failed – chromium.spec.ts:2151 "applies Chrome's local UNC path rules" (net share, System error 5)
    - Round 2, 2026-12-27 20:18, normal window, ALLOW_TEST_FAILURES=1: 966 passed, 9 failed – :2151, and 8 failures that nobody accepted: webview.spec.ts:386, :407, :692; chromium.spec.ts:5016; api-web-contents.spec.ts:3387, :3720, :5496, :5537. One more test passed only on a retry: chromium.spec.ts "clears device metrics overrides when a client disconnects without detaching". Probable cause, not proven: a window of another program over the tests. It did not allow the publish step
    - Round 3, 2026-12-28 10:10: stopped after about 2 minutes, no result. A record of the windows showed a window of another program fully over the test window, and 2 tests had needed a retry
    - Round 4, 2026-12-28 10:12, normal window, ALLOW_TEST_FAILURES=1: 974 passed, 1 failed – :2151 only. No other retry. A record every 5 seconds shows no window over the tests. This is the round that counts
    - Administrator window, 2026-12-28 11:01, started by the owner: 972 passed, 3 failed – chromium.spec.ts:3840, :3908, :3951 (screen capture, "CreateForMonitor failed", access denied). :2151 passed here
  G3 probe: PASS, no check with ERROR or SKIPPED (round 4)
CHECKS ON THE FINISHED BUILD (2026-12-28, all after the last test step and before the publish step):
  source state: saved 2026-12-26 13:23, after sync and before the build; last line "--- complete". "electron": no change. "src": " M" for angle, boringssl/src, ffmpeg, libaddressinput/src, skia, sqlite/src, webrtc (all in third_party) and v8; reason: Electron's own sync patches them. Series: 19 commits on top of 124b4cc442, every step OK, nothing from series/chromium/testing/
  full screen, clicks (11:05): PASS (46.0.0-beta.8 against 44.9.3: 0 different of 18)
  full screen, --rules (11:06): PASS (exit 0, 6 cases)
  same files directly before publishing (12:09): same
  crash read with the kept files (11:08): PASS (00 electron!electron::ElectronBindings::Crash, "private pdb symbols"); without them the name is missing: yes (00 electron!cppgc::Platform::GetForegroundTaskRunner+0x2e750, "export symbols")
  real dialogs, #16: all 32 cases as expected (11:16, 0 not valid), with a copy of research/dialog-check that has one more clean-up step. The unchanged test ran twice: 11:08 gave 1 case not valid, 11:13 gave 0 not valid but 1 unexpected count. Both come from a counting flaw of the test, see WARNINGS
  crash report read with only build/BUILD.md § 8 (11:49, 027-AC-016): found the build and electron::ElectronBindings::Crash. The reader was a new helper agent of the build session, not a separate session
FILES (sha256  bytes  name):
  b4c92e9a7592b071f45d72f0a40bcbd4682654c3128f76ab349b6f48450ae240  1013  BUILD-INFO-win32-x64.json
  1a883ff0d189309768b58ebdcb7010b0eb3926a1e2ebdf5434dc46e972845dc4  33033262  chromedriver-v46.0.0-beta.8-win32-x64.zip
  ab44ceb49ce342ad6582d2442674989adc5399da168087e2ded8874b518f3eb2  165403349  electron-v46.0.0-beta.8-win32-x64.zip
  6146ae9e01f93766b8661173ed9db7e099487ba8dda81cbf9978dc735b3ffdfd  138210497  mksnapshot-v46.0.0-beta.8-win32-x64.zip
  ed1a3af80e9f9ef35c964a32bd5a26195bbdf585471ad3c56384c5bb4e3b267e  1343206  node-v46.0.0-beta.8-win-x64.lib
  (node-v46.0.0-beta.8-headers.tar.gz was already on the release and was not replaced)
SIGNATURE: SHASUMS256-windows-x64.txt verified with build/keys/windows-x64.pub
NEW_KEY: none (existing key used)
WARNINGS:
  - Exception, allowed by the owner on 2026-12-26: the build ran in a session that had done other work before. SDLC.md § Untrusted input asks for a session with no other task.
  - The steps ran as background tasks of that session, not detached, because Start-Process is blocked there. The owner chose this.
  - The owner restarted the computer on 2026-12-26 at 13:59, at step 15,877 of 47,563. Windows closed cleanly and the source tree was unchanged. The build went on at 17:32 with -From build -NoUpload in the same output folder, which -CleanOut had emptied at the start of this build.
  - The test in research/dialog-check does not destroy the page of a WebContentsView after its case. With fix 15 the old box then closes later, at garbage collection, and makes the count of another case too low. A short copy that forces the garbage collector gives the same "-1". The test is not changed, because the code is frozen.
  - The guide build/BUILD.md § 8 has 6 small gaps for a reader on Windows. They are listed in #64.
  - Python is 3.14.7; build/BUILD.md § 3 asks for 3.12. No step failed because of it.
  - The source tag was made and checked locally, not pushed (no source fork set: ERFANA_SOURCE_GIT).
  - The second copy of the crash files is in a private project on GitHub, not on another disk as build/BUILD.md § 8 and build/RELEASE.md said at aeae7cc. The owner decided this on 2026-12-28.
NOT CHECKED: the dialog test clicks no box, so it does not show what confirm() returns. The crash report was not read in a sandbox.
ERROR: none
QUESTIONS: please name chromium.spec.ts:2151 in the release notes (build/RELEASE.md § 2)
=== END REPORT ===
```
