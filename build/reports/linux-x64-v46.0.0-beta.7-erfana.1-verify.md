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
LATER CHECKS (25 December 2026, on the platform's build machine, with the published files):
  Wayland (GNOME desktop, --ozone-platform=wayland): exit 0, window and webview loaded, no process ended early
  chromedriver: exit 0, 160.0.8195.45; it started the published Electron and opened a session
  mksnapshot: exit 0, made a snapshot from a one-line script
  G3 probe (surface-embed-pr54314/probe-app-linux, Ubuntu 24.04 container, X11): checks 1, 2, 3, 3os, 4, 5, 5b, 5c, 6, 7 (56 cycles), 7b, 8, 8b, 8f, 8os, 9, 10, 11, 13 and S finished, none with ERROR. The accessibility tool in check 11 saw no elements at all, not even of the app's own page, so that check says nothing about the system accessibility tree
  dialog of a removed page (issue #16): FOUND on Linux too. The confirm() dialog stayed on screen after its <webview> was removed, in 2 of 2 runs with pictures; on official Electron 46.0.0-beta.7 it closed in 2 of 2
NOT RUN: G3 check 7c (needs the network) and 12 (input method); a user's Ubuntu desktop
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
