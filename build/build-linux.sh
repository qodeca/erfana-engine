#!/bin/bash
# Build Erfana's Electron for Linux x64, test it, sign its own SHASUMS256-<platform>.txt and upload.
#   build/build-linux.sh --ref v46.0.0-beta.5 --rev 1        (see --help, BUILD.md)
source "$(dirname "$0")/lib/common.sh"
PLAT=linux; ARCH=x64; ZIP_OS=linux
KEYPLAT=linux-x64       # names build/keys/<KEYPLAT>.pub, the default key path and SHASUMS256-<KEYPLAT>.txt
ELECTRON_BIN="electron"
TEST_WRAPPER=(env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 ELECTRON_OZONE_PLATFORM_HINT=x11 xvfb-run -a -s "-screen 0 1280x1024x24 -noreset")   # Xvfb, never the live desktop; screen as Electron CI (BUILD.md § Test gates)
platform_preflight() {
  [ "$(uname -s)-$(uname -m)" = "Linux-x86_64" ] || die "this script builds on Linux x86-64"
  for t in zip xvfb-run pkg-config; do command -v "$t" >/dev/null || die "missing tool: $t (BUILD.md § Linux)"; done
  local mmc; mmc="$(cat /proc/sys/vm/max_map_count)"
  [ "$mmc" -ge 262144 ] || die "vm.max_map_count is $mmc; release links need >= 262144 (sudo sysctl -w vm.max_map_count=262144 – ask the owner)"
}
platform_gn_args() { :; }
# A reused root keeps split-DWARF files and the ThinLTO cache from the earlier build; stale entries gave a
# dwo_id mismatch in electron_app_symbols (2026-12-19). Clear both so the link writes them fresh.
platform_prebuild() {
  local d
  for d in "$OUT/electron-dwo" "$OUT/thinlto-cache"; do
    [ -e "$d" ] || continue
    rm -rf "$d" || die "cannot clear $d"
    log "reused root: cleared $d"
  done
}
platform_toolchain_json() {
  printf '{"os":"%s","kernel":"%s","node":"%s"}' "$(. /etc/os-release; echo "$PRETTY_NAME")" "$(uname -r)" "$(node -v)"
}
main "$@"
