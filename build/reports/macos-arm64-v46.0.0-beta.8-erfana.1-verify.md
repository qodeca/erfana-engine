```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: macos-arm64
TAG: v46.0.0-beta.8-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1
All times: 27 December 2026, UTC
FILES ON ANOTHER MACHINE: not done yet
SMOKE RUN ON THE PLATFORM:
  download: fresh, new folder under .local/verify/
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.8-erfana.1 macos-arm64", public key from origin/main
  sha256: electron-v46.0.0-beta.8-darwin-arm64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 18:56:36): exit 0, electron 46.0.0-beta.8, chrome 160.0.8195.45, node 26.15.1, modules 154
  --version (18:56:38): exit 0, v46.0.0-beta.8
  window with a <webview> on about:blank, 5 s (18:56:38 to 18:56:44): exit 0, webview loaded about:blank, no process ended early
EXTRA CHECK, 027-AC-001, page scroll (18:56:44):
  An ordinary element outside a scroll box, the page scrolled by 100 px. This program: exit 0, the outline is right in both places, 0 px difference. v46.0.0-beta.6-erfana.2: exit 1, the outline stays at the old place after the scroll, so the check can fail. It ran with a changed copy of surface-embed-pr54314/fixes/4-select-outline-layer/plain-element/, which is not in the repository.
WARNINGS:
  - One line "sandbox_extension_issue_file failed ... Operation not permitted" in one start of the program. It was not in 4 more starts. Logs from before this release have the same line. No effect was seen; the cause was not examined.
NOT RUN: chromedriver and mksnapshot
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
