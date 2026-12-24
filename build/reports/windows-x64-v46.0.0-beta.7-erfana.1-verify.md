```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: windows-x64
TAG: v46.0.0-beta.7-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
All times: 24 December 2026, UTC
FILES ON ANOTHER MACHINE: PASS, on the macOS build machine with a fresh download. Signature valid with build/keys/windows-x64.pub, all 5 listed files OK, sizes as in the build report; tag, versions, series_repo_commit 9b48437 and electron_patched_tree 34908262 as in the other two BUILD-INFO files
  How: a script on the Mac with the same checks as the block in build/RELEASE.md § 3 (12:10). It did not check the commit of the release tag and the pre-release mark; both were checked later the same day and are right
SMOKE RUN ON THE PLATFORM (run on the platform's build machine; its results were sent to the Mac and written down there):
  download: fresh, new folder under .local\verify\, 13:34:41 to 13:35:07
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.7-erfana.1 windows-x64", public key from origin/main
  sha256: electron-v46.0.0-beta.7-win32-x64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 13:55:34, normal window on the unlocked desktop): exit 0, electron 46.0.0-beta.7, chrome 160.0.8195.45, node 26.15.1
  --version (13:55:34): exit 0, v46.0.0-beta.7
  window with a <webview> on about:blank, 5 s (13:55:34 to 13:55:39): exit 0, window and webview loaded, no crash output, no process ended early
WARNINGS: an earlier run at 13:35:28 in session 0, which has no desktop, does not count: the window run ended with exit 1, because the GPU process exited once (exit_code=34)
NOT RUN: chromedriver and mksnapshot; the test gates; a real mouse click
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
