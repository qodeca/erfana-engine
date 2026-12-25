#!/bin/bash
# Build Erfana's Electron for macOS arm64, test it, sign its own SHASUMS256-<platform>.txt and upload.
#   build/build-macos.sh --ref v46.0.0-beta.5 --rev 1        (see --help, BUILD.md)
source "$(dirname "$0")/lib/common.sh"
PLAT=darwin; ARCH=arm64; ZIP_OS=mac
KEYPLAT=macos-arm64     # names build/keys/<KEYPLAT>.pub, the default key path and SHASUMS256-<KEYPLAT>.txt
ELECTRON_BIN="Electron.app/Contents/MacOS/Electron"
TEST_WRAPPER=()
platform_preflight() {
  [ "$(uname -s)-$(uname -m)" = "Darwin-arm64" ] || die "this script builds on an Apple silicon Mac"
  xcode-select -p >/dev/null 2>&1 || die "no Xcode selected (sudo xcode-select -s /Applications/Xcode.app – ask the owner)"
  xcodebuild -version >>"$LOGDIR/preflight.log" 2>&1 || die "xcodebuild does not run – licence not accepted? (sudo xcodebuild -license accept – ask the owner)"
  # `xcrun -f metal` finds the metal stub even when the toolchain component is not installed; ask xcodebuild instead.
  local metal; metal="$(xcodebuild -showComponent MetalToolchain 2>&1)"; printf '%s\n' "$metal" >>"$LOGDIR/preflight.log"
  printf '%s\n' "$metal" | grep -qiE '^[[:space:]]*Status:[[:space:]]*installed[[:space:]]*$' \
    || die "Metal toolchain not installed (xcodebuild -showComponent MetalToolchain does not report Status: installed; run xcodebuild -downloadComponent MetalToolchain)"
  /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null || log "WARN: Rosetta 2 not installed – not needed so far for arm64 builds; install it if a step asks for it (softwareupdate --install-rosetta, admin)"
  command -v zip >/dev/null || die "missing tool: zip"
}
platform_gn_args() {
  # Same as Electron's release CI on macOS arm64: build the snapshot tools without LTO/PGO.
  echo 'v8_snapshot_toolchain = "//electron/build/toolchain/mac:clang_arm64_snapshot"'
}
platform_prebuild() { ulimit -n 10000 2>/dev/null || true; }
platform_pretest() { ask_bluetooth_question "$OUT/$ELECTRON_BIN" 600; }
CRASH_MODULE="Electron Framework"   # the binary that holds the engine, as its symbols name it
platform_module_id() { # breakpad module id: the Mach-O UUID without dashes, plus the age 0
  dwarfdump --uuid "$OUT/Electron.app/Contents/Frameworks/$CRASH_MODULE.framework/$CRASH_MODULE" | awk 'NR==1{gsub(/-/,"",$2); print $2 "0"}'
}
platform_toolchain_json() {
  printf '{"macos":"%s","xcode":"%s","node":"%s"}' "$(sw_vers -productVersion)" "$(xcodebuild -version 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')" "$(node -v)"
}
main "$@"
