#!/bin/bash
# Self-test for the G1 summary parser (g1_summary in build/lib/common.sh, G1-Summary in build/build-windows.ps1),
# then one forced-failure test per release guard (both scripts).
#   bash build/tests/run.sh       – exits non-zero on a mismatch; the PowerShell halves run only if pwsh is installed
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/../lib/common.sh"
fails=0
check() { # check <what> <got> <want>
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: got [$2], want [$3]"; fails=$((fails + 1)); fi
}
want_names=$'spec/chromium.spec.ts > navigator.usb > supports device.forget()\nspec/chromium.spec.ts > font fallback > should use Helvetica for sans-serif on Mac, and Arial on Windows and Linux'

# A failing run: counts from the "Tests" summary line, names from the FAIL lines (with and without |project|,
# colour codes stripped, each once).
T="$HERE/../../.local/tmp"; mkdir -p "$T"; T="$(cd "$T" && pwd)"   # temporary files stay in .local/ (CLAUDE.md)
tmp="$(mktemp "$T/g1.XXXXXX")"; trap 'rm -f "$tmp"' EXIT
sed $'s/^ FAIL  |parallel|/ \x1b[31mFAIL\x1b[39m  |parallel|/' "$HERE/g1-vitest-fail.log" > "$tmp"
g1_summary "$tmp"
check "sh fail: failed count" "$G1_FAILED" 2
check "sh fail: passed count" "$G1_PASSED" 497
check "sh fail: names" "$G1_NAMES" "$want_names"
# Without FAIL lines the × lines name the failures.
grep -v 'FAIL' "$HERE/g1-vitest-fail.log" > "$tmp"
g1_summary "$tmp"
check "sh ×-only: names" "$G1_NAMES" $'navigator.usb > supports device.forget()\nfont fallback > should use Helvetica for sans-serif on Mac, and Arial on Windows and Linux'
g1_summary "$HERE/g1-vitest-pass.log"
check "sh pass: failed count" "$G1_FAILED" 0
check "sh pass: passed count" "$G1_PASSED" 208
check "sh pass: names" "$G1_NAMES" ""
# No summary line (a crash): unknown counts, which step_test treats as FAIL.
printf 'RUN  v3.2.4\nSegmentation fault\n' > "$tmp"
g1_summary "$tmp"
check "sh no summary: failed count" "$G1_FAILED" "?"

if command -v pwsh >/dev/null; then
  # Only the G1-Summary function is loaded from the script (by its syntax tree); the script itself is not run.
  got="$(G1_PS1="$HERE/../build-windows.ps1" G1_FAIL="$HERE/g1-vitest-fail.log" G1_PASS="$HERE/g1-vitest-pass.log" \
    pwsh -NoProfile -NonInteractive -Command '
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($env:G1_PS1, [ref]$null, [ref]$null)
    $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "G1-Summary" }, $true)
    . ([scriptblock]::Create($fn.Extent.Text))
    foreach ($f in $env:G1_FAIL, $env:G1_PASS) { $r = G1-Summary (Get-Content $f); "$($r.Failed)|$($r.Passed)|$($r.Names -join ";")" }
  ')"
  got="${got//$'\r'/}"   # pwsh on Windows ends lines with CRLF
  check "ps1 fail+pass" "$got" "2|497|${want_names//$'\n'/;}"$'\n'"0|208|"
else
  echo "skip ps1 (pwsh not installed)"
fi

[ "$fails" -eq 0 ] && echo "g1 parser self-test: PASS" || { echo "g1 parser self-test: $fails FAILED"; exit 1; }

# ---- release guards: one forced-failure test each (BUILD.md § 6 Guards) ----
# Every guard is called on a fixture built to fail it; the test passes when the guard stops with its message.
# Nothing here touches GitHub or a real build root: git remotes are local bare repositories, gh and e are stubs.
fails=0
W="$(mktemp -d "$T/guards.XXXXXX")"; trap 'rm -f "$tmp"; rm -rf "$W"' EXIT
LOGDIR="$W/logs"; STATE="$W/state"; ROOT="$W/root"; BT="$W/bt"; OUT="$ROOT/electron/src/out/Release"
mkdir -p "$LOGDIR" "$STATE" "$ROOT" "$BT/configs" "$OUT"
PLAT=test; ARCH=x64; KEYPLAT=testkey; REV=0; VERSION=1.2.3
refuses() { # refuses <what> <text the refusal must contain> <command...>
  local what="$1" want="$2" out rc; shift 2
  out="$( ( "$@" ) 2>&1 )"; rc=$?
  if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -qF -- "$want"; then
    echo "ok   $what – refused: $(printf '%s\n' "$out" | grep -F 'FAILED:' | head -1 | sed 's/^\[[^]]*\] FAILED: //' | cut -c1-150)"
  else echo "FAIL $what: exit $rc, output [$out]"; fails=$((fails + 1)); fi
}
passes() { # passes <what> <command...>
  local what="$1" out rc; shift
  out="$( ( "$@" ) 2>&1 )"; rc=$?
  if [ "$rc" -eq 0 ]; then echo "ok   $what – accepted"; else echo "FAIL $what: exit $rc, output [$out]"; fails=$((fails + 1)); fi
}
# The fixtures must not depend on the user's git config (a Mac with tag.gpgSign=true could not create the test tag):
# every git call below, in the scripts' functions too, sees an empty global config and no system config.
: > "$W/gitconfig-empty"; export GIT_CONFIG_GLOBAL="$W/gitconfig-empty" GIT_CONFIG_NOSYSTEM=1
g() { git -c user.name=t -c user.email=t@t -c init.defaultBranch=main -c core.autocrlf=false -c commit.gpgSign=false -c tag.gpgSign=false "$@"; }

# 1. clean checkout of a pushed commit
g init -q --bare "$W/origin.git"; g clone -q "$W/origin.git" "$W/src" 2>/dev/null
echo a > "$W/src/f"; g -C "$W/src" add f; g -C "$W/src" commit -qm one; g -C "$W/src" push -q origin HEAD:main 2>/dev/null
passes "1 source: clean, pushed commit" guard_source_pushed "$W/src"
echo dirt > "$W/src/untracked"
refuses "1 source: dirty tree" "local changes" guard_source_pushed "$W/src"
rm "$W/src/untracked"; echo b > "$W/src/f"; g -C "$W/src" commit -qam two
refuses "1 source: unpushed commit" "is not on GitHub" guard_source_pushed "$W/src"
refuses "1 electron: base not upstream" "not on an upstream branch or tag" guard_electron_upstream "$W/src" v9.9.9 "$(git -C "$W/src" rev-parse HEAD)"

# 2. BUILD-INFO hand-edited after the package step
printf '{"tag":"v1.2.3-erfana.0"}\n' > "$W/BUILD-INFO.json"; record_build_info_hash "$W/BUILD-INFO.json" "$W/bi.sha256"
passes "2 BUILD-INFO: unchanged" check_build_info_hash "$W/BUILD-INFO.json" "$W/bi.sha256"
printf '{"tag":"v1.2.3-erfana.0","edited":true}\n' > "$W/BUILD-INFO.json"
refuses "2 BUILD-INFO: hand-edited" "differs from the file the package step wrote" check_build_info_hash "$W/BUILD-INFO.json" "$W/bi.sha256"

# 3. promoted release (gh stub answers isPrerelease=false)
refuses "3 publish: promoted release" "is promoted (not a pre-release)" bash -c "$(declare -f log die guard_prerelease); LOGDIR='$LOGDIR'; GH_REPO=x/y; gh() { echo false; }; guard_prerelease v1.2.3-erfana.0"

# 4. licence notices: a zip without the file and a zip with stub credits
python3 - "$W" <<'PY'
import sys, zipfile
w = sys.argv[1]
with zipfile.ZipFile(w + '/none.zip', 'w') as z: z.writestr('electron.exe', 'x')
with zipfile.ZipFile(w + '/stub.zip', 'w') as z: z.writestr('LICENSES.chromium.html', '<!-- sample -->' + '<div class="product">x</div>' * 3)
with zipfile.ZipFile(w + '/real.zip', 'w') as z: z.writestr('LICENSES.chromium.html', '<div class="product">x</div>\n' * 120)
import os, shutil
for d in ('allreal', 'onebad', 'nozip'): os.makedirs(w + '/' + d, exist_ok=True)
shutil.copy(w + '/real.zip', w + '/allreal/electron-v1-x.zip'); shutil.copy(w + '/real.zip', w + '/allreal/chromedriver-v1-x.zip')
shutil.copy(w + '/real.zip', w + '/onebad/electron-v1-x.zip'); shutil.copy(w + '/none.zip', w + '/onebad/mksnapshot-v1-x.zip')
PY
refuses "4 licences: file missing" "LICENSES.chromium.html is missing, empty or not" guard_licence_notices "$W/none.zip"
refuses "4 licences: stub credits" "(3 products, need >= 100)" guard_licence_notices "$W/stub.zip"
passes "4 licences: real credits" guard_licence_notices "$W/real.zip"
refuses "4 licences: one zip of the release without notices" "mksnapshot-v1-x.zip: LICENSES.chromium.html is missing" guard_every_zip_licensed "$W/onebad"
refuses "4 licences: no zip at all" "no zip in" guard_every_zip_licensed "$W/nozip"
passes "4 licences: every zip has real credits" guard_every_zip_licensed "$W/allreal"
check "4 licences: count in BUILD-INFO (sh)" "$(licence_products "$W/real.zip")" 120
check "4 licences: package writes licence_products (sh)" "$(declare -f step_package | grep -c '"licence_products": \$licences')" 1
check "4 licences: package checks every zip (sh)" "$(declare -f step_package | grep -c 'guard_every_zip_licensed')" 1
check "4 licences: publish checks every zip (sh)" "$(declare -f step_publish | grep -c 'guard_every_zip_licensed')" 1

# 5. --clean-out outside a build run; --drop of the current root, of a non-root and of an old root
refuses "5 --clean-out with --only publish" "allowed only in a run that includes the build step" bash -c "$(declare -p STEPS); $(declare -f log die guard_clean_out); LOGDIR='$LOGDIR'; OUT='$OUT'; CLEAN_OUT=1; ONLY=publish; FROM=''; guard_clean_out"
refuses "5 --drop the current root" "current build root" drop_root "$ROOT"
mkdir -p "$W/notaroot"
refuses "5 --drop a folder that is not a build root" "does not look like a build root" drop_root "$W/notaroot"
mkdir -p "$W/oldroot/electron"; : > "$W/oldroot/electron/.gclient"
passes "5 --drop an old build root" drop_root "$W/oldroot"
[ ! -e "$W/oldroot" ] && echo "ok   5 --drop: old root deleted" || { echo "FAIL 5 --drop: old root still there"; fails=$((fails + 1)); }

# 6. keep-awake: caffeinate that exits at once
refuses "6 keep-awake (macOS): caffeinate exits" "caffeinate exited at once" bash -c "$(declare -f log die keep_awake); LOGDIR='$LOGDIR'; KEEP_AWAKE_OS=Darwin; caffeinate() { return 1; }; keep_awake"
# The Bluetooth question comes before G1 (issue #46): a stub app that never ends is a question nobody answers.
printf '#!/bin/sh\nexec sleep 60\n' > "$W/app-waits"; printf '#!/bin/sh\nexit 3\n' > "$W/app-fails"; printf '#!/bin/sh\nexit 0\n' > "$W/app-ok"
chmod +x "$W"/app-*
refuses "Bluetooth question: nobody answers" "nobody answered the macOS question" ask_bluetooth_question "$W/app-waits" 2
refuses "Bluetooth question: the app fails" "Bluetooth question app failed (exit 3)" ask_bluetooth_question "$W/app-fails" 5
passes "Bluetooth question: answered" ask_bluetooth_question "$W/app-ok" 5
# The macOS script must define the hook, and the test step must call it before it runs the specs.
check "Bluetooth question: build-macos.sh asks it" "$(grep -c '^platform_pretest() { ask_bluetooth_question ' "$HERE/../build-macos.sh")" 1
check "Bluetooth question: asked before G1" "$(declare -f step_test | grep -oE '^ *platform_pretest;|--runners=main' | tr -d ' ' | tr '\n' ' ')" "platform_pretest; --runners=main "

# Linux: the script must look at the lock itself. systemd-inhibit is a stub program that answers as STUB says:
#   granted – holds the lock and lists it;  refused – says no after 2 s, as a password question that nobody answers;
#   silent  – never answers;  other – never answers, and lists a lock of another run
mkdir -p "$W/bin"
cat > "$W/bin/systemd-inhibit" <<'STUBEND'
#!/bin/bash
if [ "$1" = --list ]; then
  [ "$STUB" = granted ] && echo "erfana-engine 1000 user $(cat "$STUB_PID") systemd-inhibit sleep:idle erfana-engine build block"
  [ "$STUB" = other ] && echo "erfana-engine 1000 user 1 systemd-inhibit sleep:idle erfana-engine build block"
  exit 0
fi
case "$STUB" in
  granted) echo $$ > "$STUB_PID"; sleep 3;;
  refused) sleep 2; echo "Failed to inhibit: Connection timed out" >&2; exit 1;;
  *) sleep 5;;
esac
STUBEND
printf '#!/bin/bash\nshift; exec "$@"\n' > "$W/bin/timeout"   # macOS has no timeout
chmod +x "$W/bin/systemd-inhibit" "$W/bin/timeout"
awake() { # awake <stub answer>: the log lines of keep_awake on Linux
  STUB="$1" STUB_PID="$W/stub.pid" PATH="$W/bin:$PATH" bash -c "$(declare -f log die keep_awake sleep_lock_held); LOGDIR='$LOGDIR'; KEEP_AWAKE_OS=Linux; KEEP_AWAKE_WAIT=4; keep_awake" 2>&1 | grep -o 'keep-awake: systemd-inhibit holds\|WARNING: no sleep lock'
}
check "6 keep-awake (Linux): lock held" "$(awake granted)" "keep-awake: systemd-inhibit holds"
check "6 keep-awake (Linux): refused after 2 s" "$(awake refused)" "WARNING: no sleep lock"
check "6 keep-awake (Linux): no answer" "$(awake silent)" "WARNING: no sleep lock"
check "6 keep-awake (Linux): only another run holds a lock" "$(awake other)" "WARNING: no sleep lock"

# 7. remote cache: config not switched; token invalid (e stub fails)
echo '{"remoteBuild":"none"}' > "$BT/configs/evm.erfana-release.json"
refuses "7 remote cache: config still none" "remoteBuild is 'none' but this run wants 'siso'" bash -c "$(declare -f log die guard_remote_cache); LOGDIR='$LOGDIR'; BT='$BT'; REMOTE_CACHE=1; guard_remote_cache"
echo '{"remoteBuild":"siso"}' > "$BT/configs/evm.erfana-release.json"
refuses "7 remote cache: token missing" "build cache token is missing or invalid" bash -c "$(declare -f log die guard_remote_cache); LOGDIR='$LOGDIR'; BT='$BT'; REMOTE_CACHE=1; e() { return 1; }; guard_remote_cache"

# 8. version: a ref past a tag without --version
g init -q "$W/el"; g -C "$W/el" commit -q --allow-empty -m base; g -C "$W/el" tag v1.2.3; g -C "$W/el" commit -q --allow-empty -m past
passes "8 version: exact tag" bash -c "$(declare -f log die resolve_version); LOGDIR='$LOGDIR'; VERSION=''; resolve_version '$W/el' \"\$(git -C '$W/el' rev-parse HEAD~1)\"; [ \"\$VERSION\" = 1.2.3 ]"
refuses "8 version: ref past a tag" "is not exactly an upstream v* tag" bash -c "$(declare -f log die resolve_version); LOGDIR='$LOGDIR'; VERSION=''; REF=main; resolve_version '$W/el' \"\$(git -C '$W/el' rev-parse HEAD)\""

# 9. patched tree hash missing at package time
refuses "9 BUILD-INFO: no patched tree hash" "no patched tree hash" require_patched_tree

# 10. source tag (PLAN E8): the tag's tree must equal BUILD-INFO's electron_patched_tree. Three "platforms": a and b
#     built the same tree as different commits (commit dates differ per machine), c built another tree.
g init -q --bare "$W/srcfork.git"
for r in ea eb ec; do g init -q "$W/$r"; mkdir -p "$W/st-$r"; done
echo same > "$W/ea/f"; g -C "$W/ea" add f; g -C "$W/ea" commit -qm "platform a"
echo same > "$W/eb/f"; g -C "$W/eb" add f; GIT_COMMITTER_DATE="2001-01-01T00:00:00" g -C "$W/eb" commit -qm "platform b" --date "2001-01-01T00:00:00"
echo other > "$W/ec/f"; g -C "$W/ec" add f; g -C "$W/ec" commit -qm "platform c"
for r in ea eb ec; do g -C "$W/$r" rev-parse HEAD > "$W/st-$r/electron-head"; done
t1="$(g -C "$W/ea" rev-parse 'HEAD^{tree}')"; t2="$(g -C "$W/ec" rev-parse 'HEAD^{tree}')"
printf '{"electron_patched_tree":"%s"}\n' "$t1" > "$W/bi-t1.json"; printf '{"electron_patched_tree":"%s"}\n' "$t2" > "$W/bi-t2.json"; printf '{}\n' > "$W/bi-none.json"
check "10 source tag: fixture a and b differ by commit, not by tree" "$( [ "$(cat "$W/st-ea/electron-head")" != "$(cat "$W/st-eb/electron-head")" ] && g -C "$W/eb" rev-parse 'HEAD^{tree}')" "$t1"
passes "10 source tag: tree equals BUILD-INFO" guard_source_tag_tree "$W/ea" HEAD "$W/bi-t1.json"
refuses "10 source tag: tree differs from BUILD-INFO" "the tag does not hold the source that was built" guard_source_tag_tree "$W/ea" HEAD "$W/bi-t2.json"
refuses "10 source tag: tag missing" "does not exist" guard_source_tag_tree "$W/ea" refs/tags/nope "$W/bi-t1.json"
refuses "10 source tag: BUILD-INFO without the tree" "has no electron_patched_tree" guard_source_tag_tree "$W/ea" HEAD "$W/bi-none.json"
pst() { EDIR="$W/$1"; STATE="$W/st-$1"; SOURCE_GIT="$2"; publish_source_tag v1.2.3-erfana.0 "$3"; }
passes "10 source tag: no fork set – made and checked locally" pst ea "" "$W/bi-t1.json"
check "10 source tag: made locally, nothing pushed" "$(g -C "$W/ea" rev-parse -q --verify 'refs/tags/v1.2.3-erfana.0^{tree}')|$(g -C "$W/srcfork.git" tag)" "$t1|"
passes "10 source tag: first platform pushes" pst ea "$W/srcfork.git" "$W/bi-t1.json"
check "10 source tag: on the fork with the built tree" "$(g -C "$W/srcfork.git" rev-parse -q --verify 'refs/tags/v1.2.3-erfana.0^{tree}')" "$t1"
passes "10 source tag: second platform, same tree, other commit" pst eb "$W/srcfork.git" "$W/bi-t1.json"
refuses "10 source tag: fork's tag holds another tree" "the tag does not hold the source that was built" pst ec "$W/srcfork.git" "$W/bi-t2.json"
check "10 source tag: publish checks the tag before the release exists" "$(declare -f step_publish | grep -A1 'guard_every_zip_licensed' | grep -c 'publish_source_tag')" 1

# 11. Windows crash files (the PowerShell half tests them): minimal program files and PDBs. sym/: a release zip, an
#     out folder with the matching crash files, plus the Breakpad file of an older build, which must stay out of the pack.
mkdir -p "$W/sym"
"$(command -v python3 || command -v python)" - "$W/sym" <<'PY'
import os, struct, sys, uuid, zipfile
w = sys.argv[1]
def guid(n): return uuid.UUID(int=n)
def image(pdb, g):  # PE32+ with one section that holds a CodeView (RSDS) debug entry
    cv = b'RSDS' + g.bytes_le + struct.pack('<I', 1) + pdb.encode() + b'\0'
    sec = (struct.pack('<IIHHIIII', 0, 0, 0, 0, 2, len(cv), 0x101c, 0x21c) + cv).ljust(512, b'\0')
    dirs = b''.join(struct.pack('<II', *((0x1000, 28) if i == 6 else (0, 0))) for i in range(16))
    opt = struct.pack('<HBBIIIIIQIIHHHHHHIIIIHHQQQQII', 0x20b, 14, 0, 0, 512, 0, 0, 0x1000, 0x140000000, 0x1000, 512, 6, 0, 0, 0, 6, 0, 0, 0x2000, 512, 0, 3, 0, 0, 0, 0, 0, 0, 16) + dirs
    head = b'MZ'.ljust(60, b'\0') + struct.pack('<I', 64) + b'PE\0\0' + struct.pack('<HHIIIHH', 0x8664, 1, 0, 0, 0, len(opt), 0x22) + opt
    head += b'.rdata\0\0' + struct.pack('<IIIIIIHHI', 512, 0x1000, 512, 512, 0, 0, 0, 0, 0x40000040)
    return head.ljust(512, b'\0') + sec
def pdb(g):  # MSF 7.00, 512-byte blocks: 3 = directory map, 4 = directory, 5 = stream 0, 6 = stream 1 (PDB info)
    b = [b''] * 7
    b[0] = b'Microsoft C/C++ MSF 7.00\r\n\x1aDS\0\0\0' + struct.pack('<6I', 512, 1, 7, 20, 0, 3)
    b[3] = struct.pack('<I', 4); b[4] = struct.pack('<5I', 2, 8, 28, 5, 6)
    b[6] = struct.pack('<III', 20000404, 0, 1) + g.bytes_le
    return b''.join(x.ljust(512, b'\0') for x in b)
def put(name, data):
    os.makedirs(os.path.dirname(w + '/' + name), exist_ok=True); open(w + '/' + name, 'wb').write(data)
def release(name, exe, dll='helper.dll.pdb', tail=b''):
    with zipfile.ZipFile(w + '/' + name, 'w') as z:
        z.writestr('electron.exe', exe); z.writestr('helper.dll', image(dll, guid(2)) + tail); z.writestr('d3dcompiler_47.dll', image('D3DCompiler_47.pdb', guid(9)))
exe = image('electron.exe.pdb', guid(1)); release('good.zip', exe)
release('dll.zip', exe, 'helper.dll.pdb', b'relinked')
release('stale.zip', image('electron.exe.pdb', guid(7))); release('nopdb.zip', exe, 'gone.dll.pdb')
with zipfile.ZipFile(w + '/noid.zip', 'w') as z: z.writestr('electron.exe', image('x', guid(1)).replace(struct.pack('<II', 0x1000, 28), bytes(8)))
put('notapdb.pdb', b'X' + pdb(guid(1))[1:]); put('out/electron.exe.pdb', pdb(guid(1))); put('out/helper.dll.pdb', pdb(guid(2))); put('out/buildtool.exe.pdb', pdb(guid(3)))
for n in ('LICENSE', 'LICENSES.chromium.html', 'version'): put('out/' + n, b'x')
for n in (1, 5): put('out/breakpad_symbols/electron.exe.pdb/%032X1/electron.exe.sym' % n, b'MODULE')
PY

# 11. macOS and Linux crash files: the kept symbols must be those of the built binary; an earlier set of the same tag stays
python3 - "$W" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1] + '/symbols.zip', 'w') as z:
    z.writestr('breakpad_symbols/My App/AAAA0/My App.sym', 'MODULE x'); z.writestr('breakpad_symbols/My App/CCCC0/My App.sym', '')
PY
passes "11 crash files: symbols of the built binary" guard_crash_files "$W/symbols.zip" "My App" AAAA0
refuses "11 crash files: symbols of another build only" "$W/symbols.zip has no symbols for the built My App (module id BBBB0)" guard_crash_files "$W/symbols.zip" "My App" BBBB0
refuses "11 crash files: the symbols of the built binary are empty" "$W/symbols.zip: the symbols for the built My App (module id CCCC0) are empty – to make them again, delete $W/gen/electron/electron_*_sym*.stamp, then run --only build and --only package" guard_crash_files "$W/symbols.zip" "My App" CCCC0
refuses "11 crash files: module id not readable" "cannot read the module id" guard_crash_files "$W/symbols.zip" "My App" ""
refuses "11 crash files: no zip" "cannot read" guard_crash_files "$W/nosuch.zip" "My App" AAAA0
keep_twice() {
  SRC="$W"; CRASH_ROOT="$W/crash"; CRASH_MODULE="My App"; platform_module_id() { echo AAAA0; }; run_logged() { :; }
  cp "$W/symbols.zip" "$OUT/symbols.zip"; echo reader > "$OUT/minidump_stackwalk"
  keep_crash_files "$W/BUILD-INFO.json" && keep_crash_files "$W/BUILD-INFO.json"
}
passes "11 crash files: kept, then kept again" keep_twice
check "11 crash files: files in the folder of the tag" "$(ls "$W/crash/v1.2.3-erfana.0-testkey" | tr '\n' ' ')" "BUILD-INFO.json minidump_stackwalk symbols.zip "
check "11 crash files: the earlier set is kept" "$(ls -d "$W/crash/v1.2.3-erfana.0-testkey.old-"* | wc -l | tr -d ' ')" 1
keep_fails() { # keep_fails <module id of the built binary> <exit code of zip-symbols.py>
  local id="$1" rc="$2"; SRC="$W"; CRASH_ROOT="$W/crash-fail"; CRASH_MODULE="My App"
  platform_module_id() { echo "$id"; }; run_logged() { return "$rc"; }
  keep_crash_files "$W/BUILD-INFO.json"
}
refuses "11 crash files: the step refuses symbols of another build" "has no symbols for the built My App" keep_fails BBBB0 0
refuses "11 crash files: zip-symbols.py fails" "zip-symbols.py failed" keep_fails AAAA0 1
check "11 crash files: nothing kept after a refusal" "$(ls -A "$W/crash-fail" 2>/dev/null)" ""
for f in build/lib/common.sh build/build-windows.ps1; do
  check "release notes name the full screen risk ($f)" "$(grep 'gh release create' -A1 "$HERE/../../$f" | grep 'SuppressFullscreenFromUnfocusedView' | grep 'stays full screen until' | grep -c 'every page')" 1
done
check "11 crash files: kept before the hash that publish needs" "$(declare -f step_package | grep -oE '^ *(rm -f -- "\$\(build_info_hash_file\)|keep_crash_files|record_build_info_hash)' | awk '{print $1}' | tr '\n' ' ')" "rm keep_crash_files record_build_info_hash "
# The id rule for Linux: Breakpad reads the first 16 bytes as a GUID, so its first three fields are byte-swapped
# (breakpad common/linux/file_id_unittest.cc).
check "11 crash files: ELF build id to module id" "$(bash -c "$(sed -n '/^module_id_from_build_id()/,/^}/p' "$HERE/../build-linux.sh"); module_id_from_build_id 000102030405060708090a0b0c0d0e0f10111213")" 030201000504070608090A0B0C0D0E0F0

if command -v pwsh >/dev/null; then
  # The same guards in build-windows.ps1: its functions are loaded from the syntax tree (the script is not run);
  # Die throws and Log is quiet; gh, E and SetThreadExecutionState are stubs.
  wp() { if command -v cygpath >/dev/null; then cygpath -w "$1"; else echo "$1"; fi; }
  mkdir -p "$W/oldroot2/electron/src/out"
  E3_PS1="$(wp "$HERE/../build-windows.ps1")" E3_W="$(wp "$W")" E3_ROOT="$(wp "$ROOT")" E3_REPO="$(wp "$REPO")" E3_BT="$(wp "$BT")" E3_STATE="$(wp "$STATE")" E3_EL="$(wp "$W/el")" E3_SRC="$(wp "$W/src")" \
  pwsh -NoProfile -NonInteractive -Command '
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($env:E3_PS1, [ref]$null, [ref]$null)
    foreach ($a in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq "Add-Type" -and $n.Extent.Text -match "-Name (RealPath|Power)" }, $true)) { . ([scriptblock]::Create($a.Extent.Text)) }
    foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) { . ([scriptblock]::Create($f.Extent.Text)) }
    function Log([string]$m) { }
    function J([string]$n) { Join-Path $env:E3_W $n }
    function Die([string]$m) { throw "DIE: $m" }
    $W = $env:E3_W; $Root = $env:E3_ROOT; $Repo = $env:E3_REPO; $BT = $env:E3_BT; $State = $env:E3_STATE
    $Steps = "preflight", "tools", "checkout", "init", "sync", "build", "package", "symbols", "test", "publish"
    $Plat = "test"; $Arch = "x64"; $Rev = "0"; $GhRepo = "x/y"; $Out = Join-Path $Root "electron/src/out/Release"; $LicenceMinProducts = 100
    $script:fails = 0
    function Refuses([string]$what, [string]$want, [scriptblock]$b) {
      try { & $b; "FAIL ps1 ${what}: not refused"; $script:fails++ }
      catch { $m = $_.Exception.Message; if ($m.StartsWith("DIE: ") -and $m.Contains($want)) { "ok   ps1 $what – refused: $($m.Substring(5, [Math]::Min(150, $m.Length - 5)))" } else { "FAIL ps1 ${what}: $m"; $script:fails++ } }
    }
    function Passes([string]$what, [scriptblock]$b) { try { & $b; "ok   ps1 $what – accepted" } catch { "FAIL ps1 ${what}: $($_.Exception.Message)"; $script:fails++ } }

    # 1. src is at an unpushed commit (from the bash half)
    Refuses "1 source: unpushed commit" "is not on GitHub" { Assert-SourcePushed $env:E3_SRC }
    Set-Content (Join-Path $env:E3_SRC "untracked") "dirt"
    Refuses "1 source: dirty tree" "local changes" { Assert-SourcePushed $env:E3_SRC }
    Refuses "1 electron: base not upstream" "not on an upstream branch or tag" { Assert-ElectronUpstream $env:E3_SRC "v9.9.9" (git -C $env:E3_SRC rev-parse HEAD) }
    # 2.
    Set-Content (J "bi.json") "{}"; Save-BuildInfoHash (J "bi.json") (J "bi.ps.sha256")
    Passes "2 BUILD-INFO: unchanged" { Assert-BuildInfoHash (J "bi.json") (J "bi.ps.sha256") }
    Set-Content (J "bi.json") "{""edited"":true}"
    Refuses "2 BUILD-INFO: hand-edited" "differs from the file the package step wrote" { Assert-BuildInfoHash (J "bi.json") (J "bi.ps.sha256") }
    # 3.
    function gh { $global:LASTEXITCODE = 0; "false" }
    Refuses "3 publish: promoted release" "is promoted (not a pre-release)" { Assert-PreRelease "v1.2.3-erfana.0" }
    Remove-Item Function:\gh
    # 4.
    Refuses "4 licences: file missing" "LICENSES.chromium.html is missing" { Assert-LicenceNotices (J "none.zip") }
    Refuses "4 licences: stub credits" "(3 products, need >= 100)" { Assert-LicenceNotices (J "stub.zip") }
    Passes "4 licences: real credits" { Assert-LicenceNotices (J "real.zip") }
    Refuses "4 licences: one zip of the release without notices" "mksnapshot-v1-x.zip: LICENSES.chromium.html is missing" { Assert-EveryZipLicensed (J "onebad") }
    Refuses "4 licences: no zip at all" "no zip in" { Assert-EveryZipLicensed (J "nozip") }
    Passes "4 licences: every zip has real credits" { Assert-EveryZipLicensed (J "allreal") }
    if ((Get-LicenceProducts (J "real.zip")) -eq 120) { "ok   ps1 4 licences: count is 120" } else { "FAIL ps1 4 licences: count"; $script:fails++ }
    # 5.
    $CleanOut = $true; $Only = "publish"; $From = ""
    Refuses "5 -CleanOut with -Only publish" "allowed only in a run that includes the build step" { Assert-CleanOut }
    $CleanOut = $false; $Only = ""
    if ($IsWindows) {
      Refuses "5 -Drop the current root" "current build root" { Remove-StaleRoot $Root }
      Refuses "5 -Drop a folder that is not a build root" "does not look like a build root" { Remove-StaleRoot (J "notaroot") }
      Passes "5 -Drop an old build root" { Remove-StaleRoot (J "oldroot2") }
      if (Test-Path (J "oldroot2")) { "FAIL ps1 5 -Drop: old root still there"; $script:fails++ } else { "ok   ps1 5 -Drop: old root deleted" }
    } else { "skip ps1 5 -Drop (build-windows.ps1 only runs on Windows: the guard uses kernel32 and cmd.exe)" }
    # 6.
    $script:SetExecState = { param([uint32]$f) [uint32]0 }
    Refuses "6 keep-awake: SetThreadExecutionState returns 0" "SetThreadExecutionState failed" { Set-KeepAwake }
    # 7.
    $RemoteCache = $true; $UseLocalVs = $false
    Set-Content "$BT\configs\evm.erfana-release.json" "{""remoteBuild"":""none""}"
    Refuses "7 remote cache: config still none" "but this run wants" { Assert-RemoteCache }
    Set-Content "$BT\configs\evm.erfana-release.json" "{""remoteBuild"":""siso""}"
    function E { $false }
    Refuses "7 remote cache: token missing" "build cache token is missing or invalid" { Assert-RemoteCache }
    $UseLocalVs = $true
    Refuses "7 remote cache: with -UseLocalVs" "cannot be used with -UseLocalVs" { Assert-RemoteCache }
    # 8.
    $script:Version = ""; $Ref = "main"
    Passes "8 version: exact tag" { if ((Resolve-Version $env:E3_EL (git -C $env:E3_EL rev-parse HEAD~1)) -ne "1.2.3") { throw "wrong version" } }
    Refuses "8 version: ref past a tag" "is not exactly an upstream v* tag" { Resolve-Version $env:E3_EL (git -C $env:E3_EL rev-parse HEAD) }
    # 9.
    Refuses "9 BUILD-INFO: no patched tree hash" "no patched tree hash" { Assert-PatchedTree }
    # 10. (fixtures from the bash half: ea and eb share a tree as different commits, ec has another; tag v1.2.3-erfana.ps)
    Passes "10 source tag: tree equals BUILD-INFO" { Assert-SourceTagTree (J "ea") "HEAD" (J "bi-t1.json") }
    Refuses "10 source tag: tree differs from BUILD-INFO" "the tag does not hold the source that was built" { Assert-SourceTagTree (J "ea") "HEAD" (J "bi-t2.json") }
    Refuses "10 source tag: tag missing" "does not exist" { Assert-SourceTagTree (J "ea") "refs/tags/nope" (J "bi-t1.json") }
    Refuses "10 source tag: BUILD-INFO without the tree" "has no electron_patched_tree" { Assert-SourceTagTree (J "ea") "HEAD" (J "bi-none.json") }
    function Pst([string]$r, [string]$fork, [string]$bi) { $script:EDir = J $r; $script:State = J "st-$r"; $script:SourceGit = $fork; Publish-SourceTag "v1.2.3-erfana.ps" (J $bi) }
    $LogDir = J "logs"
    Passes "10 source tag: no fork set – made and checked locally" { Pst "ea" "" "bi-t1.json" }
    if (-not (git -C (J "srcfork.git") tag -l "v1.2.3-erfana.ps")) { "ok   ps1 10 source tag: nothing pushed without a fork" } else { "FAIL ps1 10 source tag: pushed without a fork"; $script:fails++ }
    Passes "10 source tag: first platform pushes" { Pst "ea" (J "srcfork.git") "bi-t1.json" }
    if ((git -C (J "srcfork.git") rev-parse "refs/tags/v1.2.3-erfana.ps^{tree}") -eq (git -C (J "ea") rev-parse "HEAD^{tree}")) { "ok   ps1 10 source tag: on the fork with the built tree" } else { "FAIL ps1 10 source tag: fork tree"; $script:fails++ }
    Passes "10 source tag: second platform, same tree, other commit" { Pst "eb" (J "srcfork.git") "bi-t1.json" }
    Refuses "10 source tag: the fork tag holds another tree" "the tag does not hold the source that was built" { Pst "ec" (J "srcfork.git") "bi-t2.json" }
    # 11.
    $Root = $env:E3_ROOT; $Out = J "sym/out"; $bin = J "sym/bin"; New-Item -ItemType Directory -Force $bin | Out-Null
    function Is([string]$what, $got, $want) { if ("$got" -ceq "$want") { "ok   ps1 $what" } else { "FAIL ps1 ${what}: got [$got], want [$want]"; $script:fails++ } }
    $rows = @(Get-ShippedSymbols (J "sym/good.zip") $bin)
    Is "11 crash files: each shipped file with its PDB and ID" (($rows | ForEach-Object { "$($_.file)=$($_.pdb)/$($_.id)" }) -join " ") "electron.exe=electron.exe.pdb/000000000000000000000000000000011 helper.dll=helper.dll.pdb/000000000000000000000000000000021 d3dcompiler_47.dll=/"
    Refuses "11 crash files: PDB of another build" "belongs to another build" { $null = Get-ShippedSymbols (J "sym/stale.zip") $bin }
    Refuses "11 crash files: PDB missing" "its crash file gone.dll.pdb is not in $Out" { $null = Get-ShippedSymbols (J "sym/nopdb.zip") $bin }
    [IO.File]::WriteAllBytes((Join-Path $Out "gone.dll.pdb"), [byte[]]@())
    Refuses "11 crash files: PDB empty" "$(Join-Path $Out "gone.dll.pdb") is not a PDB file" { $null = Get-ShippedSymbols (J "sym/nopdb.zip") $bin }
    Remove-Item (Join-Path $Out "gone.dll.pdb")
    Refuses "11 crash files: program file without a PDB name" "names no PDB" { Get-ShippedSymbols (J "sym/noid.zip") $bin }
    Is "11 crash files: a file that is not a PDB has no ID" (Get-PdbGuid (J "sym/notapdb.pdb")) ""
    Refuses "11 crash files: release not packaged" "run -From package" { Get-ShippedSymbols (J "sym/none.zip") $bin }
    $SymbolsDir = Join-Path $Root "kept"
    Refuses "11 crash files: kept inside the build root" "must be separate folders" { Assert-SymbolsDir }
    $SymbolsDir = Split-Path $Root -Parent
    Refuses "11 crash files: kept in a folder that holds the build root" "must be separate folders" { Assert-SymbolsDir }
    if ($IsWindows) {
      New-Item -ItemType Junction -Path (J "sym/link") -Target $Root | Out-Null; $SymbolsDir = J "sym/link/kept"
      Refuses "11 crash files: kept inside the build root through a junction" "must be separate folders" { Assert-SymbolsDir }
      [IO.Directory]::Delete((J "sym/link"))
    }
    $SymbolsDir = J "sym/kept"
    Passes "11 crash files: kept outside the build root" { Assert-SymbolsDir }
    if ($IsWindows) {
      # The whole step, with a stub in place of python: like zip-symbols.py, it packs all that the folder holds.
      $script:State = J "sym/state"; $Plat = "win32"; $KeyPlat = "windows-x64"; $script:Version = "1.2.3"; $Src = $W
      New-Item -ItemType Directory -Force $script:State, (Stage-Dir) | Out-Null; Set-Content (Join-Path $script:State "electron-head") "later-checkout"
      Set-Content (Join-Path (Stage-Dir) "BUILD-INFO-win32-x64.json") "{""tag"":""v1.2.3-erfana.0"",""electron_patched_commit"":""abc""}"
      $stage = Join-Path (Stage-Dir) "electron-v1.2.3-win32-x64.zip"; Copy-Item (J "sym/good.zip") $stage
      function Run([string]$n, [string]$exe, [string[]]$argv, [string]$cwd) {
        $d = $argv[-1]; Compress-Archive (Join-Path $d "breakpad_symbols") (Join-Path $d "symbols.zip"); Compress-Archive (Join-Path $d "*.pdb") (Join-Path $d "pdb.zip"); return $true
      }
      function Names([string]$zip) { $z = [IO.Compression.ZipFile]::OpenRead($zip); try { ($z.Entries | Where-Object { $_.Name } | ForEach-Object { $_.FullName -replace "\\", "/" } | Sort-Object) -join " " } finally { $z.Dispose() } }
      $kept = Join-Path $SymbolsDir "v1.2.3-erfana.0-windows-x64"
      Passes "11 crash files: the step" { Step-Symbols }
      Is "11 crash files: only the matching Breakpad file" (Names (Join-Path $kept "symbols.zip")) "breakpad_symbols/electron.exe.pdb/000000000000000000000000000000011/electron.exe.sym"
      Is "11 crash files: only PDBs of shipped files" (Names (Join-Path $kept "pdb.zip")) "electron.exe.pdb helper.dll.pdb"
      Is "11 crash files: the build folder still has its files" (@(Get-ChildItem $Out -Recurse -File).Count) 8
      Is "11 crash files: the commit is the one of the packaged build" (Get-Content (Join-Path $kept "SYMBOLS-INFO.json") -Raw | ConvertFrom-Json).electron_patched_commit "abc"
      Passes "11 crash files: same build again" { Step-Symbols }
      Is "11 crash files: the same build is not packed twice" @(Get-ChildItem $SymbolsDir -Directory).Count 1
      foreach ($broken in "", "{", "{}") {
        Set-Content (Join-Path $kept "SYMBOLS-INFO.json") $broken
        Refuses "11 publish: SYMBOLS-INFO.json holds [$broken]" "cannot be read" { Assert-CrashFiles $kept $stage }
      }
      Passes "11 crash files: the kept pack has a broken SYMBOLS-INFO.json" { Step-Symbols }
      Is "11 crash files: the broken pack is set aside" "$(@(Get-ChildItem $SymbolsDir -Directory).Count) $(Get-CrashFilesFault $kept $stage)" "2 "
      Get-ChildItem $SymbolsDir -Directory -Filter "*.old-*" | Remove-Item -Recurse -Force
      Passes "11 publish: the crash files of this build are kept" { Assert-CrashFiles $kept $stage }
      Refuses "11 publish: no crash files" "are not kept in" { Assert-CrashFiles (J "sym/nothing") $stage }
      Refuses "11 publish: only a DLL differs" "belong to another build" { Assert-CrashFiles $kept (J "sym/dll.zip") }
      Copy-Item (J "sym/dll.zip") $stage -Force
      $open = [IO.File]::OpenRead((Join-Path $kept "symbols.zip")); $refused = $false
      try { Step-Symbols } catch { $refused = $true } finally { $open.Dispose() }
      Is "11 crash files: with a file of the old pack open, nothing is moved" "$refused $(@(Get-ChildItem $kept -File).Count) $(@(Get-ChildItem $SymbolsDir -Directory -Filter "*.old-*").Count)" "True 3 0"
      Passes "11 crash files: a rebuild where only a DLL differs" { Step-Symbols }
      $aside = @(Get-ChildItem $SymbolsDir -Directory -Filter "*.old-*")
      Is "11 crash files: the pack of the first build is set aside" $aside.Count 1
      Passes "11 crash files: the pack that was set aside is whole" { Assert-CrashFiles $aside[0].FullName (J "sym/good.zip") }
      Add-Content (Join-Path $kept "pdb.zip") "x"
      Refuses "11 publish: damaged pack" "is missing or damaged" { Assert-CrashFiles $kept $stage }
      $script:Rev = "9"; New-Item -ItemType Directory -Force (Stage-Dir) | Out-Null; Copy-Item $stage (Stage-Dir)
      Set-Content (Join-Path (Stage-Dir) "BUILD-INFO-win32-x64.json") "{""tag"":""v1.2.3-erfana.0"",""electron_patched_commit"":""abc""}"
      Refuses "11 crash files: BUILD-INFO of another tag" "not v1.2.3-erfana.9" { Step-Symbols }
      $script:Rev = "0"; $packAll = ${function:Run}
      function Run([string]$n, [string]$exe, [string[]]$argv, [string]$cwd) { Remove-Item (Join-Path $argv[-1] "helper.dll.pdb"); & $packAll $n $exe $argv $cwd }
      Refuses "11 crash files: the packer leaves a PDB out" "left helper.dll.pdb out of pdb.zip" { Step-Symbols }
      ${function:Run} = $packAll; $symDir = Join-Path $Out "breakpad_symbols/electron.exe.pdb/000000000000000000000000000000011"
      [IO.File]::WriteAllBytes((Join-Path $symDir "electron.exe.sym"), [byte[]]@())
      $again = " - to make it again, delete $(Join-Path $Out "gen\electron\electron_app_symbols.stamp"), then run -Only build and -Only symbols"
      Refuses "11 crash files: the Breakpad file is empty" "electron.exe.sym in $Out is empty$again" { Step-Symbols }
      Remove-Item -Recurse -Force $symDir
      Refuses "11 crash files: only an old Breakpad file" "electron.exe.sym is not in $Out$again" { Step-Symbols }
    } else { "skip ps1 11 the whole step (build-windows.ps1 only runs on Windows)" }
    "PSFAILS=$script:fails"
  ' > "$W/ps.out" 2>&1
  # Strip Windows line ends portably: BSD sed (macOS) needs an argument after -i, GNU sed refuses one.
  tr -d '\r' < "$W/ps.out" > "$W/ps.out.lf" && mv "$W/ps.out.lf" "$W/ps.out"; grep -v '^PSFAILS=' "$W/ps.out"
  psf="$(grep '^PSFAILS=' "$W/ps.out" | cut -d= -f2)"
  [ "${psf:-x}" = 0 ] || { [ -n "$psf" ] || echo "FAIL ps1 guard tests did not finish"; fails=$((fails + ${psf:-1})); }
else
  echo "skip ps1 guards (pwsh not installed)"
fi

# The sync step must not pass gclient's -D: on a reused root it deletes src/electron (build/lib/common.sh step_sync).
check "sh sync: no -D" "$(declare -f step_sync | grep -c -- ' -D ')" 0
check "ps1 sync: no -D" "$(grep -E "E 'sync'" "$HERE/../build-windows.ps1" | grep -c -- "'-D'")" 0
# The Windows package and publish steps check every zip and record the licence count (E7).
check "ps1 package writes licence_products" "$(grep -c 'licence_products = \$licences' "$HERE/../build-windows.ps1")" 1
check "ps1 package+publish check every zip" "$(grep -c '^  Assert-EveryZipLicensed \$st' "$HERE/../build-windows.ps1")" 2
# The crash files are kept after package and before test, and publish checks them first (group 11).
check "ps1 steps: package, symbols, test" "$(grep '^[$]Steps = ' "$HERE/../build-windows.ps1" | grep -c "'package', 'symbols', 'test'")" 1
check "ps1 publish checks the crash files before the source tag" "$(grep -A1 '^  Assert-CrashFiles (Symbols-Pack)' "$HERE/../build-windows.ps1" | grep -c '^  Publish-SourceTag \$tag')" 1
# The Windows publish step makes and checks the source tag before the release exists (E8).
check "ps1 publish checks the source tag" "$(grep -c '^  Publish-SourceTag \$tag' "$HERE/../build-windows.ps1")" 1
# port.sh writes its logs only to .local/scratch, the one folder it creates (a fresh clone has no scratch/ at the root).
check "port.sh: no log outside .local/scratch" "$(grep -c '"$here/scratch/' "$HERE/../../tools/port.sh")" 0
# A release series never lists a Testing-build patch.
S="$HERE/../../series/chromium"
check "order.txt: lists at least one patch" "$(grep -v '^#' "$S/order.txt" | grep -c '|' | sed 's/^[1-9][0-9]*$/yes/')" yes
check "order.txt: no Testing-build patch" "$(grep -v '^#' "$S/order.txt" | cut -d'|' -f1 | while read -r n; do case "$n" in ('') ;; (*/*) echo "$n";; (*) grep -l '^Testing builds only' "$S/$n";; esac; done)" ""
# port.sh and chromium-check.sh read order.txt to its end, also without a final newline (issue 22): the last patch is not skipped.
for f in port.sh chromium-check.sh; do
  loop="$(grep -E "^while IFS='\|' read -r name subject" "$HERE/../../tools/$f")"
  got="$(printf 'a.patch|one\nb.patch|two' | bash -c "$loop"$'\n  echo "$name"\ndone' | tr '\n' ' ')"
  check "$f: reads the last patch without a final newline" "$got" "a.patch b.patch "
done
# port.sh skips fix 10 only when Electron has its own fix (electron/electron#55573) and the old member is gone from both files.
cond="$(grep -F "if grep -qF 'frame_host->GetBrowserContext()'" "$HERE/../../tools/port.sh")"
H="$W/hints"; mkdir -p "$H"
fix10() { # fix10 <text of the .cc> <text of the .h>
  printf '%s\n' "$1" > "$H/h.cc"; printf '%s\n' "$2" > "$H/h.h"
  hints="$H/h" bash -c "$cond"$'\n  echo skip\nelse echo apply; fi'
}
new='electron::api::Session::FromBrowserContext( frame_host->GetBrowserContext());'
check "port.sh fix 10: old code - applied" "$(fix10 'FromBrowserContext(browser_context_);' 'raw_ptr<content::BrowserContext> browser_context_ = nullptr;')" apply
check "port.sh fix 10: upstream fix - skipped" "$(fix10 "$new" 'const content::GlobalRenderFrameHostId render_frame_host_id_;')" skip
check "port.sh fix 10: upstream call, but the pointer is still in the header - applied" "$(fix10 "$new" 'raw_ptr<content::BrowserContext> browser_context_ = nullptr;')" apply
check "port.sh fix 10: pointer gone, but no upstream call - applied" "$(fix10 'return;' 'const content::GlobalRenderFrameHostId render_frame_host_id_;')" apply
check "port.sh fix 10: upstream call, but the header is gone - applied" "$(printf '%s\n' "$new" > "$H/n.cc"; hints="$H/n" bash -c "$cond"$'\n  echo skip\nelse echo apply; fi')" apply
# The build step deletes the old macOS framework together with the stamp of its links; other stamps stay.
B="$W/oldapp"; mkdir -p "$B/Electron Framework.framework/Versions/A" "$B/Electron.app" "$B/obj/electron"
: > "$B/obj/electron/run_electron_framework_package.stamp"; : > "$B/obj/electron/other.stamp"
( OUT="$B"; delete_old_app )
check "build step: the old app, its framework and the stamp of the links are gone" "$(cd "$B" && find . -mindepth 1 | sort | tr '\n' ' ')" "./obj ./obj/electron ./obj/electron/other.stamp "
check "build step: deletes the old app before the build" "$(declare -f step_build | grep -oE 'delete_old_app|src/e" build' | tr '\n' ' ')" 'delete_old_app src/e" build '
# No loop in these scripts may drop the last line of a list file that has no final newline.
check "port.sh, chromium-check.sh, fetch-chromium.sh: no \"while IFS= read\" loop without the last-line guard" "$(cd "$HERE/../../tools" && grep -nE 'while IFS=[^ ]* read -r [a-z ]+; do' port.sh chromium-check.sh fetch-chromium.sh | cut -d: -f1,2 | tr '\n' ' ')" ""
# G3 on Linux: the reader of the probe results (g3-linux.sh --judge) must fail on an ERROR, a missing check, a program that
# did not finish, too few cycles, a missing result file and a mix of engines. Fixtures only: no container, no engine.
g3_case() { # g3_case <name> <JavaScript that changes the results r, by group>: PASS or FAIL, and the exit code
  mkdir -p "$W/g3-$1/raw"
  node -e '
    const fs = require("node:fs"), groups = { a: "1,2,3,6,5,9,10,13", b: "1,2,4,5b", k3: "8,8b", t5c: "5c", os: "3os,8os,8f", axs: "11,S", rl: "7b", dbg: "7" }, r = {};
    for (const [tag, list] of Object.entries(groups)) {
      r[tag] = { versions: { electron: "1.2.3", chrome: "9.9" }, finished: "now", initialWebview: { attached: true }, checks: {} };
      for (const id of list.split(",")) { r[tag].checks[id] = id === "7" ? { done: 56, allGuestsDestroyed: true } : {}; r[tag].checks[id + "-ms"] = 1; }
    }
    new Function("r", process.argv[2])(r);
    for (const tag in r) { const d = `${process.argv[1]}/raw/${tag}`; fs.mkdirSync(d); fs.writeFileSync(`${d}/results-${tag}.json`, JSON.stringify(r[tag])); }' "$W/g3-$1" "$2"
  bash "$HERE/../g3-linux.sh" --judge "$W/g3-$1" > "$W/g3-$1.out"; echo "$? $(grep -o '^G3 [A-Z]*: [0-9]* problems' "$W/g3-$1.out")"
}
check "G3 Linux: all checks finished" "$(g3_case good '')" "0 G3 PASS: 0 problems"
check "G3 Linux: a check reports ERROR" "$(g3_case error 'r.a.checks["9"] = { ERROR: "x" }')" "1 G3 FAIL: 1 problems"
check "G3 Linux: a check did not run" "$(g3_case missing 'delete r.os.checks["8f"]')" "1 G3 FAIL: 1 problems"
check "G3 Linux: the program stopped early" "$(g3_case early 'delete r.k3.finished')" "1 G3 FAIL: 1 problems"
check "G3 Linux: 7 with too few cycles" "$(g3_case cycles 'r.dbg.checks["7"].done = 50')" "1 G3 FAIL: 1 problems"
check "G3 Linux: 7 left a guest alive" "$(g3_case alive 'r.dbg.checks["7"].allGuestsDestroyed = false')" "1 G3 FAIL: 1 problems"
check "G3 Linux: no result file" "$(g3_case nofile 'delete r.rl')" "1 G3 FAIL: 1 problems"
check "G3 Linux: results of two engines" "$(g3_case mixed 'r.b.versions.electron = "1.2.4"')" "1 G3 FAIL: 1 problems"
check "G3 Linux: no new line in the summary from the results" "$(g3_case newline 'for (const t in r) r[t].versions.electron = "1\nG3 PASS: 0 problems"' >/dev/null; grep -c '^G3 ' "$W/g3-newline.out")" 1
# A link from the container could make the script write to another file of the build machine, so it must stop.
# (Git Bash on Windows makes a copy, not a link, unless the user may create links; then there is nothing to test.)
g3_case link '' >/dev/null; echo keep > "$W/victim"; ln -s "$W/victim" "$W/g3-link/raw/a/x" 2>/dev/null
if [ -L "$W/g3-link/raw/a/x" ]; then
  check "G3 Linux: a link in the results" "$(bash "$HERE/../g3-linux.sh" --judge "$W/g3-link" 2>&1 | grep -c 'not a plain file')" 1
  if [ "$(id -u)" != 0 ]; then   # root reads every folder
    chmod 0311 "$W/g3-link/raw/a"
    check "G3 Linux: a link in a folder that cannot be listed" "$(bash "$HERE/../g3-linux.sh" --judge "$W/g3-link" 2>&1 | grep -c 'not a plain file')" 1
    chmod 0755 "$W/g3-link/raw/a"
  fi
else echo "skip G3 Linux: a link in the results (this system made no link)"; fi
g3_case sumlink '' >/dev/null; rm "$W/g3-sumlink/g3-summary.txt"; ln -s "$W/victim" "$W/g3-sumlink/g3-summary.txt"; bash "$HERE/../g3-linux.sh" --judge "$W/g3-sumlink" >/dev/null
check "G3 Linux: the summary never follows a link" "$(cat "$W/victim")" keep

# The checks on the finished Linux build: what counts as a pass, and --same only after a run where all checks passed.
clicks() { ( source "$HERE/../finished-checks-linux.sh"; clicks_ok "$1" && echo pass || echo fail ); }
check "finished checks: 0 of 18 different" "$(clicks '46.0.0-beta.7 against 44.9.3: 0 different of 18')" pass
check "finished checks: 10 of 18 different" "$(clicks '46.0.0-beta.7 against 44.9.3: 10 different of 18')" fail
check "finished checks: no result" "$(clicks '')" fail
same() { ERFANA_BUILD_ROOT="$W/fc" bash "$HERE/../finished-checks-linux.sh" --same "$W/fc-run" 2>&1 | tail -1; }
sha() { if command -v sha256sum >/dev/null; then sha256sum -- "$@"; else shasum -a 256 -- "$@"; fi; }
mkdir -p "$W/fc/release/v1-erfana.0" "$W/fc-run"; echo zip > "$W/fc/release/v1-erfana.0/a.zip"; echo v1-erfana.0 > "$W/fc-run/tag"
(cd "$W/fc/release/v1-erfana.0" && sha *) > "$W/fc-run/files.sha256"
check "finished checks: --same after an interrupted run" "$(same)" "NOT ready: the checks in $W/fc-run did not all pass"
echo "== end, now: 1 failed" > "$W/fc-run/checks.txt"
check "finished checks: --same after a failed run" "$(same)" "NOT ready: the checks in $W/fc-run did not all pass"
echo "== end, now: 0 failed" > "$W/fc-run/checks.txt"
if command -v sha256sum >/dev/null; then
  check "finished checks: --same, nothing changed" "$(same)" same
  echo other > "$W/fc/release/v1-erfana.0/a.zip"
  check "finished checks: --same, a file changed" "$(same)" "NOT the same: do all checks again"
else echo "skip finished checks: --same compares files (the script is for Linux and needs sha256sum)"; fi

# A commit made on Windows can take the executable bit from the scripts, and macOS and Linux then refuse them (d48c64c).
# The Git index holds the bit on every system; the disk does not on Windows.
lost_exec_bits() { # prints each script in the index without mode 100755, on one line; a list with no script at all is an error
  local list
  # -z: without it Git puts names with a quote, a tab or a backslash in quotes, and the end is not .sh any more
  list="$(git -C "$HERE/../.." ls-files -s -z -- '*.sh' tools/resolve_56291.py | tr '\n\000' '?\n')"
  [ -n "$list" ] || { echo "no script found in the Git index"; return; }
  printf '%s\n' "$list" | awk '!/^100755 / {print substr($0, index($0, "\t") + 1)}' | tr '\n' ' '
}
check "index: every script is executable (repair: git update-index --chmod=+x <file>, then commit)" "$(lost_exec_bits)" ""
# Forced failures, on a copy of the index: the real one is not touched.
cp "$(git -C "$HERE/../.." rev-parse --path-format=absolute --git-path index)" "$W/index"
( export GIT_INDEX_FILE="$W/index"; git -C "$HERE/../.." update-index --chmod=-x build/build-macos.sh tools/resolve_56291.py )
check "index: a lost executable bit is found" "$(GIT_INDEX_FILE="$W/index" lost_exec_bits)" "build/build-macos.sh tools/resolve_56291.py "
( export GIT_INDEX_FILE="$W/index"; git -C "$HERE/../.." update-index --chmod=+x build/build-macos.sh tools/resolve_56291.py
  git -C "$HERE/../.." -c core.protectNTFS=false update-index --add --cacheinfo "100644,$(git -C "$HERE/../.." rev-parse :build/build-macos.sh),tools/a\"b.sh" )
check "index: a script with a quote in its name is found" "$(GIT_INDEX_FILE="$W/index" lost_exec_bits)" 'tools/a"b.sh '
check "index: an empty list is not a pass" "$(GIT_INDEX_FILE="$W/no-index" lost_exec_bits)" "no script found in the Git index"
[ "$fails" -eq 0 ] && echo "release guards forced-failure tests: PASS" || { echo "release guards forced-failure tests: $fails FAILED"; exit 1; }
