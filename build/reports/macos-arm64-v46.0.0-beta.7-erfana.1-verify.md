```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: macos-arm64
TAG: v46.0.0-beta.7-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
All times: 24 December 2026, UTC, if no other date is given
FILES ON ANOTHER MACHINE: PASS, on the Linux build machine with a fresh download (25 December 2026), with the block in build/RELEASE.md § 3: "ALL COMMANDS PASSED". Signature valid with build/keys/macos-arm64.pub from origin/main, all 5 listed files OK; release tag at 9b48437, still a pre-release; series_repo_commit 9b48437 and electron_patched_tree 34908262 in all three BUILD-INFO files
SMOKE RUN ON THE PLATFORM:
  download: fresh, new folder under .local/verify/
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.7-erfana.1 macos-arm64", public key from origin/main
  sha256: electron-v46.0.0-beta.7-darwin-arm64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 13:33:09): exit 0, electron 46.0.0-beta.7, chrome 160.0.8195.45, node 26.15.1, modules 154
  --version: exit 0, v46.0.0-beta.7
  window with a <webview> on about:blank, 5 s (ended 13:33:16): exit 0, webview loaded about:blank, no process ended early
WARNINGS: none
NOT RUN: chromedriver and mksnapshot
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
