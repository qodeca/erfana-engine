```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK for the smoke run; the check of the files on another machine is open
PLATFORM: macos-arm64
TAG: v46.0.0-beta.7-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
All times: 24 December 2026, UTC
FILES ON ANOTHER MACHINE: NOT DONE. Only the machine that built them has checked the files (signature valid, all 5 listed files OK), and that does not count (build/RELEASE.md § 3)
SMOKE RUN ON THE PLATFORM:
  download: fresh, new folder under .local/verify/
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.7-erfana.1 macos-arm64", public key from origin/main
  sha256: electron-v46.0.0-beta.7-darwin-arm64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 13:33:09): exit 0, electron 46.0.0-beta.7, chrome 160.0.8195.45, node 26.15.1, modules 154
  --version: exit 0, v46.0.0-beta.7
  window with a <webview> on about:blank, 5 s (ended 13:33:16): exit 0, webview loaded about:blank, no process ended early
WARNINGS: none
NOT RUN: chromedriver and mksnapshot; the check of the files on another machine
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
