```
=== ERFANA-ENGINE BUILD REPORT ===
STATUS: OK
PLATFORM: linux-x64
TAG: v46.0.0-beta.8-erfana.1
RELEASE: https://github.com/qodeca/erfana-engine/releases/tag/v46.0.0-beta.8-erfana.1
All times: 26 December 2026, UTC
SMOKE RUN ON THE PLATFORM (on the build machine, with the published files):
  download (15:17): fresh, new folder under .local/verify/
  signature: "Signature and comment signature verified", trusted comment "erfana-engine v46.0.0-beta.8-erfana.1 linux-x64", public key from origin/main
  sha256: electron-v46.0.0-beta.8-linux-x64.zip: OK
  versions (ELECTRON_RUN_AS_NODE=1, 15:19): exit 0, electron 46.0.0-beta.8, chrome 160.0.8195.45, node 26.15.1, modules 154
  --version (xvfb-run -a): exit 0, v46.0.0-beta.8
  window with a <webview> on about:blank, 5 s (xvfb-run -a, --ozone-platform=x11): exit 0, window and webview loaded, no process ended early
WARNINGS: one line per process "atom_cache.cc:239 Add _GTK_WORKAREAS to kAtomsToCache". No crash output
NOT RUN: the check of these files on another machine (build/RELEASE.md § 3); a user's Ubuntu desktop
ERROR: none
QUESTIONS: none
=== END REPORT ===
```
