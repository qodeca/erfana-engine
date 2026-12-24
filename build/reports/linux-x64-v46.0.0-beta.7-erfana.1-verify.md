```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: linux-x64
TAG: v46.0.0-beta.7-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.7-erfana.1
All times: 24 December 2026, UTC
FILES ON ANOTHER MACHINE: PASS, on the macOS build machine with a fresh download. Signature valid with build/keys/linux-x64.pub, all 4 listed files OK, sizes as in the build report; tag, versions, series_repo_commit 9b48437 and electron_patched_tree 34908262 as in the other two BUILD-INFO files
  How: a script on the Mac with the same checks as the block in build/RELEASE.md § 3 (12:10). It did not check the commit of the release tag and the pre-release mark; both were checked later the same day and are right
SMOKE RUN ON THE PLATFORM (run on the platform's build machine; its results were sent to the Mac and written down there):
  download: fresh, new folder under .local/verify/
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.7-erfana.1 linux-x64", public key from origin/main
  sha256: electron-v46.0.0-beta.7-linux-x64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 13:32:57 to about 13:33:47 for the whole run): exit 0, electron 46.0.0-beta.7, chrome 160.0.8195.45, node 26.15.1, modules 154
  --version (xvfb-run -a): exit 0, v46.0.0-beta.7
  window with a <webview> on about:blank, 5 s (xvfb-run -a, --ozone-platform=x11): exit 0, window and webview loaded, no process ended early. With --no-sandbox: the same
WARNINGS: a Fontconfig cache warning of the host; one line per process "atom_cache.cc:239 Add _GTK_WORKAREAS to kAtomsToCache". No crash output
NOT RUN: chromedriver and mksnapshot; Ubuntu; Wayland
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
