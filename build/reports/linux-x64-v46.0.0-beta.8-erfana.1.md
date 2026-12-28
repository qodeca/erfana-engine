```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK (G1 has 2 known host failures, accepted by the owner by name before the publish step)
PLATFORM: linux-x64
TAG: v46.0.0-beta.8-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1
MACHINE: Fedora Linux 45 (Workstation Edition), Intel Core i7-12700 (12 cores, 20 threads), 32 GB RAM, build root <clone>/.local/build, free disk before/after: 193 GB / 177 GB
TOOLCHAIN: Fedora 45, kernel 7.3.9-300.fc45.x86_64, clang 24.0.0git (87a9299d09d9) from the checkout, Node 26.15.1, Python 3.15.3, git 2.56.1, gh 2.104.0, minisign 2.0.1
ELECTRON_REF: v46.0.0-beta.8   ELECTRON_VERSION: 46.0.0-beta.8   CHROMIUM: 160.0.8195.45
ELECTRON_BASE: 124b4cc442a241c2697ad72807513546a6cd80a9   ELECTRON_PATCHED: aef27d8b522b356df528cf45b4b31f12af8065ce (tree a5ebf89153d8a9004245d6adb17a269f759b2310, the same value as posted for macOS in #57 and Windows in #64)
SERIES_COMMIT: aeae7cc53d449307062101508390144c4c2ff7f5
TIMINGS: preflight, tools, checkout, init, package 0 min each (rounded down); sync 2 min; build about 121 min until it was interrupted, then 25 min after the resume; test 3 to 4 min for each of the 2 runs; publish 6 min; total about 160 min of running time
TESTS:
  G0 patches + manifests: PASS
  G7 versions: PASS (46.0.0-beta.8 160.0.8195.45 26.15.1)
  G1 spec subset: FAIL, 2 failed, 987 passed, 1051 skipped, the same in both runs. Both failures are known host failures of this machine (build/BUILD.md § 3), and the owner accepted both by name for this build on 2026-12-26:
    - chromium.spec.ts:5082 > font fallback > should use Helvetica for sans-serif on Mac, and Arial on Windows and Linux
    - chromium.spec.ts:6484 > navigator.usb > supports device.forget()
    Each was retried 3 times by the runner and failed each time.
    First run (13:43 UTC): "web workers > Worker with nodeIntegrationInWorker has access to self.module.paths" in chromium.spec.ts failed once and passed on its retry.
    Second run (13:48 UTC, ALLOW_TEST_FAILURES=1 for this one command): no other test needed a retry.
  G3 probe: PASS (G3 PASS: 0 problems, engine 46.0.0-beta.8 160.0.8195.45). In check 11 the accessibility tool saw no elements, so that check proves nothing
CHECKS ON THE FINISHED BUILD (all on 2026-12-26, before the publish step; times in UTC):
  source state (10:57): last line "--- complete". Series: OK, 19 commits on top of 124b4cc442. electron: empty. src: 8 changed folders, all dependencies that carry the patch commits of Electron's own sync: third_party/angle, third_party/boringssl/src, third_party/ffmpeg, third_party/libaddressinput/src, third_party/skia, third_party/sqlite/src, third_party/webrtc, v8. Nothing from series/chromium/testing/
  full screen, clicks (13:52): PASS (46.0.0-beta.8 against 44.9.3: 0 different of 18)
  full screen, --rules (13:53): PASS (exit 0, 6 cases)
  same files directly before publishing (15:10): same
  crash read with the kept files (13:54): PASS (0  electron!electron::ElectronBindings::Crash() [electron_bindings.cc : 121 + 0x0]); without them the name is missing: yes (0  electron + 0x673faf4)
  real dialogs, #16 (13:54): PASS (32 cases, 0 not valid, all as expected; the 12 <webview> cases that must close do close, and the controls stay)
  the two specs "with an open JavaScript dialog" (13:59): passed by name, in a run of spec/webview.spec.ts on the program from the release zip (129 passed, 0 failed)
  start on Wayland, GNOME desktop (13:56): exit 0, window and <webview> loaded, no process ended early
  chromedriver (13:55): ChromeDriver 160.0.8195.45. mksnapshot (13:56): exit 0, made a snapshot from a one-line script
  crash report read by a new session with only build/BUILD.md § 8 (14:41): electron::ElectronBindings::Crash(), electron_bindings.cc, line 121
FILES (sha256  bytes  name):
  d00f52adde332dbe2faf0b93ae91816ed46a94c84de2c60b3840313fa54c0dce  820  BUILD-INFO-linux-x64.json
  22bbae4c0a35fc501329a06b9ced82d12471acb378ffe2cdde86154648a1f2ee  40455801  chromedriver-v46.0.0-beta.8-linux-x64.zip
  f240da7cf2564bce14412007d73bd6afe56a74d83517fbd1c0898c9f93596f80  130880383  electron-v46.0.0-beta.8-linux-x64.zip
  324bf99c43ddaffae33164d5e0634b34e1ff1dbae143aeff5fc670638a20318d  109684899  mksnapshot-v46.0.0-beta.8-linux-x64.zip
  a56435590657ad7e99bab0681011a283f0685ca147cbc0744e5968ff7ebceaa6  358688  node-v46.0.0-beta.8-headers.tar.gz
SIGNATURE: SHASUMS256-linux-x64.txt verified with build/keys/linux-x64.pub
NEW_KEY: none (existing key used)
WARNINGS:
  - The build process got a stop signal at 12:59 UTC, at step 48,395 of 49,015, because the session that started it ended. No compile error. It went on at 13:17 UTC in the same output folder, with 8 jobs in place of 14. --clean-out had emptied that folder at the start of this build.
  - systemd-inhibit gave no sleep lock for the build and both test runs. Automatic suspend was off.
  - Linux was the first system to publish, so it uploaded node-v46.0.0-beta.8-headers.tar.gz, and only the Linux checksum file lists it.
  - The guide for the crash report test (BUILD.md § 8) names the same function, file and line in its own examples, so the answer alone proves little. The proof is the output of the reader for this crash report, with the build ID that only the files of this build have.
  - The host is Fedora, not Ubuntu 24.04.
NOT CHECKED: G3 checks 7c (a heavy site) and 12 (input method), which are not part of the gate. chromedriver printed its version but opened no session.
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
