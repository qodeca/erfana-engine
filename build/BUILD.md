# Building Erfana's Electron – runbook

How to build Erfana's own Electron (stock Electron + the patch series in [`series/`](../series)) on one machine, test it, and publish it as a GitHub Release on `qodeca/erfana-engine`. Written so a coding agent can follow it step by step. One machine builds one platform:

| Machine | Script | Release files it adds |
|---|---|---|
| macOS arm64 | `build/build-macos.sh` | `electron-v<ver>-darwin-arm64.zip`, `chromedriver-…`, `mksnapshot-…`, `BUILD-INFO-darwin-arm64.json`, `SHASUMS256-macos-arm64.txt` + `.minisig` |
| Windows x64 | `build/build-windows.ps1` | `electron-v<ver>-win32-x64.zip`, `chromedriver-…`, `mksnapshot-…`, `BUILD-INFO-win32-x64.json`, `SHASUMS256-windows-x64.txt` + `.minisig` |
| Linux x64 | `build/build-linux.sh` | `electron-v<ver>-linux-x64.zip`, `chromedriver-…`, `mksnapshot-…`, `BUILD-INFO-linux-x64.json`, `SHASUMS256-linux-x64.txt` + `.minisig` |

Every machine writes its **own** checksum file `SHASUMS256-<platform>.txt` and signs it with **its own** minisign key (`SHASUMS256-<platform>.txt.minisig`); it never touches another platform's files. `<platform>` here is the key name – `macos-arm64`, `windows-x64`, `linux-x64` – not the Electron file-name platform (`darwin-arm64`, `win32-x64`, `linux-x64`). The first machine to finish uploads `node-v<ver>-headers.tar.gz` (built the same way on every platform) and lists it in its own checksum file. Windows also uploads `node-v<ver>-win-x64.lib` – `electron.lib` under the name native modules link against (`node.lib`), as stock Electron publishes it; rename it to `node.lib` when you build a native module against these headers.

**Names.** Release tag: `v<electron-version>-erfana.<n>`, e.g. `v46.0.0-beta.5-erfana.1`. `<n>` starts at 1 and goes up whenever our series changes on the same Electron version. File names follow stock Electron, so electron-builder's `electronDist` (pattern `electron-v${version}-${platformName}-${arch}.zip`) takes them as they are. The version text inside the binary stays upstream's (`override_electron_version`), so `process.versions.electron` equals stock and native-module headers match.

## 1. What the build does

The scripts run these steps in order; each can be re-run (`--from <step>`, `--only <step>`; Windows `-From`, `-Only`):

| Step | What |
|---|---|
| `preflight` | Refuses to run under a folder with a `node_modules` ancestor; checks tools, versions, free disk, `gh auth`, this machine's signing key and its `build/keys/<platform>.pub`, that this repo is a clean checkout of a pushed commit (§ 6 Guards); writes the build-only git config `<root>/gitconfig-build` (see § 3 Git config) |
| `tools` | Installs [`electron/build-tools`](https://github.com/electron/build-tools) (the `e` command) at a pinned commit into `<root>/build-tools`, auto-update off |
| `checkout` | Clones `electron/electron` into `<root>/electron/src/electron`, checks that `--ref` is an upstream branch or tag, checks it out as branch `erfana-build`, and applies our series with [`tools/port.sh`](../tools/port.sh): PR #54314's commits (pinned in `series/electron/pr54314.bundle`), Erfana fixes 3, 6, 7, 9, 10, 11, 12, 13, 14 and 15, our own specs, one change of an Electron spec (issue #54), and our Chromium patches appended to `patches/chromium/.patches` |
| `init` | `e init erfana-release -i release -o Release --remote-build none --use-https`, then writes the gn args (below) into the build-tools config; with `--remote-cache` it switches the config to `siso` (§ 6 Guards) |
| `sync` | `e sync -- --no-history --reset`: shallow `gclient sync` of Chromium and all dependencies (about 33 GB), resetting them first (no `-D`: on a reused root it deletes `src/electron` once gclient checks `src` out again), then Electron's hook applies Electron's patches and ours |
| `build` | `e build --target electron:release_build electron:electron_chromedriver_zip third_party/breakpad:minidump_stackwalk` (Electron's release CI target: `dist.zip`, `mksnapshot.zip`, `node_headers.tar.gz`, symbols; and, on macOS and Linux, the crash report reader – § 8); adds `mksnapshot_args` + `gen/v8/embedded.S` to `mksnapshot.zip` as Electron's CI does; checks `dist.zip` and `chromedriver.zip` against Electron's `script/zip_manifests/*.manifest` |
| `package` | Copies the files under stock names to `<root>/release/<tag>/` and writes `BUILD-INFO-<platform>.json` (refs, commits, the patched tree hash, Chromium version, gn args, toolchain); its sha256 goes to `<root>/state/`. On macOS and Linux it also packs the crash files and keeps them outside the build root (§ 8) |
| `symbols` (Windows only) | Packs the crash files of the shipped program files with Electron's `script/zip-symbols.py` and keeps them in `.local\crash-files\<tag>-windows-x64\` of this clone (§ 8); macOS and Linux do this inside `package` |
| `test` | The test gates in section 5 |
| `publish` | Checks BUILD-INFO, the licence notices, on Windows the kept crash files, and that the release is still a pre-release (§ 6 Guards); creates the GitHub pre-release if missing, writes `SHASUMS256-<platform>.txt` for this platform's files, signs it with this machine's key and checks the signature against `build/keys/<platform>.pub` before anything is uploaded, uploads the files and the signed checksum file, then verifies (API size, sha256 of a fresh download, signature of the re-downloaded checksum file) |

**gn args** (same release settings as stock Electron):

```
import("//electron/build/args/release.gn")      # is_official_build = true, PGO profiles, is_component_ffmpeg
override_electron_version = "<upstream version>"
# macOS arm64 only, as Electron's release CI:
v8_snapshot_toolchain = "//electron/build/toolchain/mac:clang_arm64_snapshot"
```

`release.gn` imports `all.gn`, which sets `proprietary_codecs = true` and `ffmpeg_branding = "Chrome"` – the same codecs as stock Electron. Nothing else is changed.

**Logs.** Everything goes to `<root>/logs/<date>-<ref>-erfana.<n>/` (`main.log` plus one log per step, `timings.txt`, `REPORT-draft.md`); `<root>/logs/latest` points at the newest on macOS/Linux. State between steps is in `<root>/state/`.

## 2. Where the build lives

- **Root**: default `<this repo>/.local/build` on macOS and Linux (`.local/` is git-ignored, so the build never shows up in `git status`); on Windows the default is `C:\b`, a short real folder outside the clone, because of the 260-character limit (§ 3 Windows, long paths) – the clone itself stays where it is. Override with `--root <dir>` / `-Root`, or env `ERFANA_BUILD_ROOT`. The Windows script refuses a drive root such as `C:\`, a `subst` drive, a junction, and a root whose `electron\src\` is longer than 40 characters.
- **Never under a folder that has a `node_modules` ancestor** (for example inside a JavaScript project). Chromium's TypeScript build steps (`tools/typescript/ts_library.py`) walk up the folder tree, find that `node_modules/@types` and fail with "Undeclared dependencies to definition files". The scripts refuse such a root and refuse to run from such a folder.
- So clone this repository to a folder with no `node_modules` in any parent, and never put a `node_modules` in the repository itself (outside `.local/`). The script finds its `series/` and `tools/` from its own location.
- Disk: **250 GB free** for the first build (the script stops below 200 GB): ~16–30 GB git cache, ~35 GB source, 100+ GB output. Keep the root between builds – the output folder is the cache, and the next build is much faster.
- Time (first build): sync about 1–2 h (29 min on the M5 Pro below); the `build` step of `v46.0.0-beta.7-erfana.1` from an empty output folder took 79 min on an Apple M5 Pro (64 GB), 129 min on a Core i7-12700 (32 GB, Linux) and about 122 min on a Xeon W-2295 (64 GB, Windows), where `-CleanOut` first took 29 min more to delete the old output. Each report records its timings. Memory: 32 GB works, 64 GB recommended.

## 3. Prerequisites per machine

Versions are what Electron 46 / Chromium 160.0.8195.20 require. Items marked **admin** need an administrator or a licence: an agent asks the owner first.

### Git config (all platforms)
The pinned build-tools requires `branch.autosetuprebase=always` in the **global** git config (and recommends `core.fscache` / `core.preloadindex` on Windows). The scripts never write your real global config (`~/.gitconfig`). Instead, preflight writes `<root>/gitconfig-build` – an `[include]` of your own global config (so your identity and credential helpers keep working) followed by `core.autocrlf=false`, `core.filemode=false`, `core.longpaths=true`, `branch.autosetuprebase=always`, and on Windows `core.fscache=true`, `core.preloadindex=true` – and every step runs with `GIT_CONFIG_GLOBAL` pointing at it (also on `--from` / `--only` runs, which create the file if it is missing). If you run `git` or `e` by hand inside the build root, export `GIT_CONFIG_GLOBAL=<root>/gitconfig-build` first. A `git config --global` write found in an older run of these scripts can be undone by hand; current scripts make none.

**Commits made on Windows: check the executable bit.** In a clone with `core.filemode=false`, Git does not compare the executable bit of a file on the disk with the last commit. A commit made on Windows on 2026-12-25 (`d48c64c`) still removed this bit from 10 scripts, `build/build-macos.sh` and `build/build-linux.sh` included; the cause is not known. Without the bit, macOS and Linux refuse `build/build-macos.sh …` with "Permission denied". Before each commit, `git diff --cached --summary` must show no `mode change 100755 => 100644`, and no `create mode 100644` for a new script that macOS or Linux starts directly. To repair a file: `git update-index --chmod=+x <file>`; the summary of that repair shows `100644 => 100755`, which is right. Before the push, check the whole branch in the same way: `git diff --summary origin/main...HEAD`. `bash build/tests/run.sh` stops when a tracked `.sh` file or `tools/resolve_56291.py` has no executable bit in the Git index; it does not know other files that macOS or Linux start directly, and `MANIFEST.sha256` does not notice a lost bit.

### macOS arm64

| Need | Version / command |
|---|---|
| macOS | 12 or newer; in practice the macOS that runs the Xcode below |
| Xcode (**admin**: install from the App Store or developer.apple.com, licence) | Xcode with the macOS 27.2 SDK or newer (proven: Xcode 27.3). `sudo xcode-select -s /Applications/Xcode.app`, `sudo xcodebuild -license accept`. build-tools downloads the exact SDK Electron pins by itself |
| Metal toolchain | `xcodebuild -downloadComponent MetalToolchain`. Preflight checks that `xcodebuild -showComponent MetalToolchain` reports `Status: installed` (`xcrun -f metal` succeeds even without the component) |
| Rosetta 2 (**admin**, optional) | Not needed for the arm64 build so far (this Mac built without it); install only if a step asks: `softwareupdate --install-rosetta --agree-to-license` |
| Node.js | 22.18 or newer (24 LTS is fine) |
| Python | 3.9+ (`python3`); system or Homebrew |
| git, curl, zip | Xcode command line tools |
| gh, minisign | `brew install gh minisign`; `gh auth login` with write access to `qodeca/erfana-engine` |

### Windows x64

Use **PowerShell 7** (`pwsh`) to start the script; the script runs `e` through `cmd` because build-tools does not work well in PowerShell. Start it from a normal PowerShell 7 window, not an administrator one (§ 5). Do not start it from Git Bash, also not through `pwsh -File` (§ 7).

**Toolchain.** By default the build uses **Electron's packaged Windows toolchain** – the same one stock Electron is built with: build-tools sets `DEPOT_TOOLS_WIN_TOOLCHAIN=1` and the sync downloads the MSVC + Windows SDK package whose hash Chromium's `build/vs_toolchain.py` asks for (remapped by build-tools, e.g. to `8254f4cd2f`, from `dev-cdn-experimental.electronjs.org/windows-toolchains/_`) into `depot_tools\win_toolchain\vs_files\<hash>`. An installed Visual Studio is then not needed; preflight still looks for it and only warns. Pass **`-UseLocalVs`** to build with the installed Visual Studio 2026 instead: the script then sets `ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN=0` and `DEPOT_TOOLS_WIN_TOOLCHAIN=0` (setting only the second has no effect – build-tools overrides it) and `vs2026_install`, and preflight requires the Visual Studio, SDK and Debugging Tools rows below. `BUILD-INFO-win32-x64.json` records what was used: `toolchain.mode` `packaged` with `packaged_toolchain_hash` (from `src\build\win_toolchain.json`), or `local` with the installed `visual_studio` version. Use the same mode for every step of one build (the mode is recorded at `sync` and `build`).

| Need | Version / command |
|---|---|
| Windows | 10 or 11 x64, build drive formatted **NTFS** |
| Only with `-UseLocalVs`: Visual Studio **Community 2026** (or another 2026 edition) **or Build Tools 2026** (**admin**, licence – Community allowed by the owner) | Version 18.x (e.g. 18.13), toolset **v145**, with "Desktop development with C++" (MSVC x64/x86 build tools) and "C++ ATL/MFC for latest build tools" (Chromium 160 `build/vs_toolchain.py`). Electron's own page still says VS 2019/2022 – out of date for this line. The script finds any edition with `vswhere -products *` and sets `vs2026_install=<install path>` for depot_tools; set `vs2026_install` yourself to pick one when several are installed |
| Only with `-UseLocalVs`: Windows SDK (**admin**) | Windows 11 SDK **10.0.28000.x** (e.g. .2270 or .2957) (VS Installer > Individual components), plus "Debugging Tools for Windows" **10.0.26100.3323 or newer** (Settings > Apps > Windows Software Development Kit > Modify) |
| Git for Windows | Current; provides the `bash.exe` the script uses for `tools/port.sh`. Git for Windows defaults to `core.autocrlf=true`, which corrupts patch files: clone this repo with `git clone -c core.autocrlf=false -c core.longpaths=true …`. The script sets `core.autocrlf=false` and `core.longpaths=true` on this repo and on the Electron checkout, and adds `core.fscache=true` and `core.preloadindex=true` (Windows only) to the build-only git config (§ 3 Git config); your global git config is not changed. `.gitattributes` keeps patches and scripts LF |
| Python | 3.12 from python.org, on `PATH` as `python`. 3.14.7 works too: our build machine used it for `v46.0.0-beta.5-erfana.1`, `v46.0.0-beta.7-erfana.1` and `v46.0.0-beta.8-erfana.1` |
| Node.js | 22.18 or newer |
| PowerShell 7 | `winget install Microsoft.PowerShell` |
| gh, minisign | `winget install GitHub.cli jedisct1.minisign`; `gh auth login` |
| Windows Security (**admin**) | Exclude the build root from real-time scanning, or Defender deletes a source file and breaks the sync (Electron's Windows doc) |
| Env | Default: the script clears `ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN` and `DEPOT_TOOLS_WIN_TOOLCHAIN` so build-tools picks the packaged toolchain. With `-UseLocalVs`: it sets both to `0` and sets `vs2026_install` |

**Long paths – build in a short real folder (default `C:\b`).** Chromium's generated files sit deep: one Blink header alone is about 195 characters below `src\` (`out\Release\gen\third_party\blink\renderer\bindings\modules\v8\v8_union_cssimagevalue_htmlcanvaselement_…_videoframe.h`). Some build tools call the old ANSI Windows file APIs (for example `GetFullPathNameA`), which stay limited to 260 characters **even with `LongPathsEnabled`** and `core.longpaths`; a Windows build under `<clone>\.local\build\electron\src\` (86 characters) failed there with error 206 (file name too long). So the Windows root defaults to `C:\b` (`C:\b\electron\src\` is 16 characters) and preflight stops when `<root>\electron\src\` is longer than 40 characters. Some Electron spec code puts the Windows path into a string literal without escaping it, so a root path segment that starts with `b`, `f`, `n`, `r`, `t` or `v` after a backslash turns into a control character there (seen with `C:\b`: `webview.spec.ts` logged `file:///C:/%08electronsrc…` but still passed). It has not failed a test so far; for a new machine prefer a root such as `C:\e`.

**No `subst` drive or junction as the root.** The root must be the real folder. Chromium's `tools/typescript/ts_library.py` (and `validate_tsconfig.py`) call `os.path.realpath`, and `tsc`/`node` resolve real paths too, so a short alias undoes itself: a build from a `subst B:` drive failed with `ValueError: path is on mount 'C:', start on mount 'B:'` (`os.path.relpath(f, _CWD)`), and a junction is resolved the same way. Preflight compares the root with its resolved real path (`GetFinalPathNameByHandle`) and stops when they differ. (An earlier `-SubstDrive` option was removed for this reason.)

**Moving an existing build to a short root.** A build already under a long path need not start over:
1. Stop the build. Move the folder with a rename on the same drive, for example `Move-Item <clone>\.local\build C:\b` (a rename, so nothing is copied).
2. Leave a junction at the old location: `New-Item -ItemType Junction -Path <clone>\.local\build -Target C:\b`. The checked-out repositories' git alternates (`.git\objects\info\alternates`) and some generated files keep the old absolute path to `git-cache` and the toolchain; the junction keeps them working. The junction is only a back door for old paths – never pass it as `-Root`.
3. The build-tools config `build-tools\configs\evm.erfana-release.json` still names the old root. The script updates it itself on the next run (`init`, or any `-From`/`-Only` run after `init`): it backs the file up (`….json.bak-<time>`), changes only `root` and `env.GIT_CACHE_PATH`, runs `e use erfana-release` and does not run `e init` again, so the existing checkout is reused.
4. Re-add the Windows Security exclusion for the new root `C:\b` (**admin**); the exclusion on the old path does not cover it.
5. Resume: `pwsh -File build\build-windows.ps1 -Ref <ref> -Rev <rev> -From build -NoUpload` (with `-Root <dir>` only if you did not use `C:\b`). If the build then fails on a stale path, resume `-From sync -NoUpload`, which regenerates the toolchain files.
6. **Regenerate gen/ after moving a root.** Some generated files whose build action does not re-run keep the old absolute root (seen: `out\Release\gen\…\ui_unscaled_resources.rc` with its `.d` and `.d.stamp`, 1 of 445 generated `.rc`/`.d` files; the build then failed on `ui_unscaled_resources.res`). Preflight, and a `-From`/`-Only` run that reaches `build`, scan the generated `.rc`, `.d` and `.stamp` files under `out\Release\gen` for every old root named in the build-tools config or its backups, and stop with "regenerate gen/ after moving a root" and the list of files. Delete the listed files so the build re-creates them, then resume.

`BUILD-INFO-win32-x64.json` records `build_root`.

### Linux x64

| Need | Version / command |
|---|---|
| Distro | Ubuntu 24.04 LTS x86-64 (what Chromium documents) |
| Build packages (**admin**) | After the first `checkout` + `sync`: `sudo <root>/electron/src/build/install-build-deps.sh --no-prompt`. Before that, at least: `sudo apt-get install -y git curl python3 python3-pip zip unzip xz-utils lsb-release pkg-config build-essential xvfb libnotify-dev libgtk-3-dev libnss3-dev libxss1 libasound2-dev libxtst-dev gperf`. Only for the web tests in § 5: `x11-utils`, which holds `xdpyinfo` (from Ubuntu's package list for 24.04; not run on Ubuntu) |
| Sysroot | Downloaded automatically by the sync (`script/sysroots.json`); nothing to do |
| Kernel setting (**admin**) | `sudo sysctl -w vm.max_map_count=262144` (and add it to `/etc/sysctl.d/` to keep it) – release links need it |
| Node.js | 22.18 or newer |
| gh, minisign | `sudo apt-get install -y gh minisign` (or GitHub's apt repo for a current `gh`); `gh auth login` |

### Linux x64 on Fedora

Proven on Fedora 45 Workstation (v46.0.0-beta.5-erfana.1). Chromium documents Ubuntu, but the build does not depend on the host distro: it links against Chromium's own Debian sysroot (`use_sysroot = true`, installed by the sync), so the binary needs nothing newer than `GLIBC_2.25` (check: `objdump -T out/Release/electron | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1`). Do **not** set `use_sysroot = false`.

| Need | Version / command |
|---|---|
| `install-build-deps.sh` | Does **not** work on Fedora (it uses `apt`/`dpkg` and refuses other distros). Use the `dnf` line below instead |
| Build and test packages (**admin**) | `sudo dnf install -y alsa-lib-devel atk-devel bison bluez-libs-devel brlapi-devel bzip2-devel cairo-devel cups-devel dbus-devel dbus-glib-devel dejavu-sans-fonts expat-devel fontconfig-devel freetype-devel glib2-devel glibc.i686 gperf gtk3-devel libcap-devel libffi-devel libgcc.i686 libjpeg-turbo-devel libnotify-devel libstdc++.i686 libX11-devel libxkbcommon-x11-devel libXrandr-devel libXScrnSaver-devel libXtst-devel mesa-libgbm-devel minisign ncurses-compat-libs nspr-devel nss-devel pam-devel pango-devel pciutils-devel pulseaudio-libs-devel python3-dbusmock xorg-x11-server-Xvfb zlib-ng-compat.i686` – from Chromium's `docs/linux/build_instructions.md` § Fedora, minus its web-test server packages (`httpd`, `mod_ssl`, `php`), Java, `python-psutil` and `wdiff`, plus Electron's needs (`libnotify-devel`, `libXrandr-devel`, `mesa-libgbm-devel`), `python3-dbusmock` (G1's `script/dbus_mock.py`; pulls `dbus-x11`) and `minisign`. Only for the web tests in § 5: `sudo dnf install -y xdpyinfo`. Already on Fedora Workstation: git, curl, zip, unzip, xz, gcc-c++, pkgconf |
| `vm.max_map_count` | Fedora's default is already 1048576 – nothing to do |
| Node.js, gh | Node 22.18+ (nvm is fine); `gh` from the Fedora repo, `gh auth login` |
| Memory | 32 GB: when memory runs out, build with `ERFANA_BUILD_JOBS=14`. On our 20-thread machine with 31 GiB RAM, `v46.0.0-beta.7-erfana.1` built without it (22 processes) |

**Known G1 results on a Fedora desktop** (with the clean-Xvfb wrapper and `CI=1` from § 5; everything else passes; one test once only on its retry, see "Open G1 failures" in § 5):

| Spec | Why it fails on Fedora | Proof |
|---|---|---|
| `chromium.spec.ts` font fallback ("… Arial on Windows and Linux") | The spec expects `DejaVu Sans`. Fedora's fontconfig maps Chromium's default sans font to `Liberation Sans` (metric alias for Arial), even with `dejavu-sans-fonts` installed | Passes with a fontconfig that sees only `/usr/share/fonts/dejavu-sans-fonts` (`FONTCONFIG_FILE`) – host fonts, not our build |
| `chromium.spec.ts` navigator.usb "supports device.forget()" | Runs its checks only when the host has a real USB device (a desktop's built-in Bluetooth counts); Electron CI has none, so the branch never runs there | The spec's own `if (haveDevices)` guard |

Both are accepted host failures for a release (`ALLOW_TEST_FAILURES=1`, only after the owner has accepted them by name for this build and the list holds only these two). After that yes, run the tests again with the variable set, for this one command only: `ALLOW_TEST_FAILURES=1 build/build-linux.sh --ref <ref> --rev <n> --from test --no-upload`. Then do the checks on the finished build (§ 5), then `--only publish`. The script accepts every failure in this run, so first read its result as § 5 says ("Read the rerun").

## 4. Signing keys

Each platform's `SHASUMS256-<platform>.txt` is signed with a minisign key that belongs to **that build machine only** and is used only for Electron builds (not Erfana's update key). There is one key pair per platform; no secret key ever moves between machines or enters git.

| Platform | Public key (in git) | Secret key (on that machine only, default path) |
|---|---|---|
| macOS arm64 | `build/keys/macos-arm64.pub` | `<repo>/.local/keys/erfana-electron-macos-arm64.key` |
| Windows x64 | `build/keys/windows-x64.pub` | `<repo>\.local\keys\erfana-electron-windows-x64.key` |
| Linux x64 | `build/keys/linux-x64.pub` | `<repo>/.local/keys/erfana-electron-linux-x64.key` |

- **Two key types, one verify command.** minisign 0.x makes Ed25519 keys; minisign 2.x makes SLH-DSA (post-quantum) keys by default and Ed25519 only with `-E`. The macOS key is Ed25519 (made with 0.12); the Linux and Windows keys are SLH-DSA (made with 2.x). Both are valid. The `.minisig` file of an SLH-DSA key has about 10 KB, that of an Ed25519 key about 300 bytes. An SLH-DSA signature needs minisign **2.0 or newer** to verify, and minisign 2 looks for `<file>.minisig2` unless told otherwise – our files are named `.minisig`, so always pass the signature file: `minisign -V -p build/keys/<platform>.pub -x SHASUMS256-<platform>.txt.minisig -m SHASUMS256-<platform>.txt`.
- The scripts read the secret key from `ERFANA_MINISIGN_KEY`, or the default path above when it is not set. `.local/` and `*.key` are git-ignored. The default file name keeps the repository's old name (`erfana-electron-<platform>.key`, from before the rename to `qodeca/erfana-engine`) because the keys on the build machines are stored under it; signatures made from now on carry the trusted comment `erfana-engine <tag> <platform>`.
- The secret key is **never** committed, printed, `cat`-ed, copied to another machine, pasted into a chat or a log. The owner keeps a backup copy in 1Password; restoring it onto the same machine is the only time it moves.
- Keys are created without a password (`-W`). If an older key has one, put the password in a file and set `ERFANA_MINISIGN_PASSWORD_FILE` (fed on stdin; chmod 600 / owner-only ACL).
- **First build on a machine** (no `build/keys/<platform>.pub` on `main` yet): the build agent creates the pair in the clone, never showing the secret key:
  ```bash
  mkdir -p .local/keys && chmod 700 .local/keys
  minisign -G -W -p build/keys/<platform>.pub -s .local/keys/erfana-electron-<platform>.key
  chmod 600 .local/keys/erfana-electron-<platform>.key
  ```
  ```powershell
  New-Item -ItemType Directory -Force .local\keys | Out-Null
  minisign -G -W -p build\keys\windows-x64.pub -s .local\keys\erfana-electron-windows-x64.key
  ```
  Preflight refuses an untracked or changed file (§ 6 Guards, guard 1), so the new `.pub` must be on `main` before the build. The agent commits only the `.pub` and `MANIFEST.sha256` on the branch `reports/<platform>-key` (never `main`), opens its pull request, reports the secret key's path so the owner can store it in 1Password, and stops. The owner merges it ([RELEASE.md](RELEASE.md) § 2) and starts the build in a new session.
- A lost or leaked key is replaced the same way: a new pair on that machine, the new `.pub` through the `reports/<platform>-key` branch, and the next `REV` signed with it.

## 5. Test gates

| Gate | What | Where | If red |
|---|---|---|---|
| G0 | Series applies (`port.sh` sanity checks), Electron and our Chromium patches apply during sync, zips match Electron's manifests | Script, every build | Build stops |
| G7 | `process.versions` of the built binary equals the upstream Electron and Chromium versions (run with `ELECTRON_RUN_AS_NODE=1`, no display needed) | Script, every build | Build stops |
| G1 | Electron's spec subset: `spec/webview.spec.ts`, `api-web-contents`, `api-debugger`, `chromium`, `api-session`, `erfana-surface-embed-fixes` (the series' own specs for Chromium fixes 1, 2, 4 and 5), `erfana-fullscreen-activation` (fixes 11 and 14) via `CI=1 node script/yarn.js test --runners=main --files …` (under Xvfb on Linux; macOS and Windows need a logged-in desktop) | Script, every build unless `--skip-tests` | The run stops at the test step (a later `--only publish` does not look at this result). For a build that will be published, `--skip-tests` also needs the owner's yes. G1 is FAIL when the run exits non-zero **or** vitest's summary line (`Tests  N failed \| M passed`) counts any failure; `tests.txt` lists the failed tests from the `FAIL` / `×` lines. Known failures: see below. If every failure is explained and the owner has accepted each one by name for this build, re-run `--from test --no-upload` with `ALLOW_TEST_FAILURES=1`, read its result ("Read the rerun" below), then do the checks on the finished build, then `--only publish`; the report must list them |
| G3 | Surface Embed probe | macOS: manual, `APP=<path>/Electron.app surface-embed-pr54314/fixes/retest/run.sh` on an unlocked desktop. It writes to `.local/g3/` and ends with PASS or FAIL, by the same rule as on Windows; the step with a heavy real site runs only with `--with-network`, but check 13 always loads `https://example.com/`. It takes about 2 minutes (PASS on 2026-12-27 with `v46.0.0-beta.8-erfana.1`). Windows: automatic in the test step, `build\g3-windows.ps1` (below). Linux: by hand, `build/g3-linux.sh` (below); the build script records `MANUAL` | Report it; recorded, not a stop yet |
| G4–G6 | Erfana's own e2e and packaging smoke against this build | By the Erfana project in `qodeca/erfana`, if and when it wants | Not part of this project and not a gate for our release ([RELEASE.md § 5](RELEASE.md#5-promote)). A fault of the engine comes here as an issue |

**G3 on Windows.** `build-windows.ps1`'s test step runs `build\g3-windows.ps1` (skip it with `-SkipG3`; `-SkipTests` skips it too). It runs the macOS steps of `fixes/retest/run.sh` plus checks 11 (accessibility tree) and S (native `<select>` popup), each in a fresh probe process, and writes `g3-summary.txt` and `g3-summary.json` (one line per check: ok, ERROR or SKIPPED). The test step copies the text summary into `tests.txt`. PASS means every step finished and no check reported ERROR or SKIPPED; it does not compare values – read the result files for that, as on macOS. Real keys, the foreground window, screen grabs and the UI Automation tree come from one helper process, `probe-app-fixed\win\probe-input.ps1`, which sends keys only while the probe owns the foreground. **It needs a visible, unlocked desktop:** a disconnected Remote Desktop session occludes every window, Chromium then draws no frames, and the own engine's `<webview>` never attaches (stock Electron attaches anyway; it attaches within ~30 ms once the window is shown – probe check H). The script refuses such a session with `NOT RUN`. A build over Remote Desktop that is left disconnected therefore records `NOT RUN`; run G3 by itself from a connected session, or on a VM's console desktop.

To run G3 by itself, start this from the root of the clone, with a new folder for `-Out`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build\g3-windows.ps1 -Electron C:\b\electron\src\out\Release\electron.exe -Out C:\b\logs\g3-<time>
```

This run writes its summary and result files into that folder and does not change `tests.txt`.

**G3 on Linux.** `build/g3-linux.sh` runs the probe `surface-embed-pr54314/probe-app-linux/` on a finished build, in an Ubuntu 24.04 container with its own X11 screen. It needs Docker and the internet: the first run builds the image, and check 13 opens `https://example.com`. Give it the folder of the unpacked Electron zip, for example the `app` folder that `build/finished-checks-linux.sh` made:

```bash
build/g3-linux.sh .local/finished/<tag>-<time>/app
```

It takes about 4 minutes and runs checks 1, 2, 3, 3os, 4, 5, 5b, 5c, 6, 7 (56 cycles), 7b, 8, 8b, 8f, 8os, 9, 10, 11, 13 and S. PASS means that every check finished, none reported ERROR, and check 7 destroyed every guest; it compares no other values, so read the result files in `.local/g3/<time>/raw/` for that. The summary is `.local/g3/<time>/g3-summary.txt`. Only the group with check 13 gets a network, and the engine folder is mounted read-only. The base image is pinned by its digest; the Ubuntu packages in it are not pinned, so two machines can have different versions. **Docker is a trust decision:** a user who can start containers without `sudo` can read every file of the machine, the signing key included. Use only the image that this script builds. Checks 7c (a heavy internet site) and 12 (input method) are not part of it. **Check 11 proves nothing today:** the accessibility tool sees no elements at all in the container, not even those of the app's own page; the script says so. Checked on 2026-12-25 with `v46.0.0-beta.7-erfana.1` and on 2026-12-26 with `v46.0.0-beta.8-erfana.1`: PASS.

**How G1 runs, and why.** Run no other engine test at the same time: on Linux, a spec run disturbed `race20.sh` (`surface-embed-pr54314/fixes/5-touch-emulation-scope/probe/`). The spec run gets `CI=1` on all three platforms, so Electron's own CI skip rules apply (for example specs guarded by `hasCapturableScreen()`); without it a spec can run on a host it was never meant for and fail for reasons unrelated to our build. On Linux the run is wrapped in `env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 ELECTRON_OZONE_PLATFORM_HINT=x11 xvfb-run -a -s "-screen 0 1280x1024x24 -noreset"`: this keeps Electron off the live desktop (a run from a GNOME Wayland session drew on the real desktop instead of Xvfb; unsetting `WAYLAND_DISPLAY` alone is not enough, because with `XDG_SESSION_TYPE=wayland` Chromium still finds the default `wayland-0` socket – check that `test.log` has no `--ozone-platform=wayland` line), and the screen matches Electron CI (`pipeline-segment-electron-test.yml`) – Fedora's `xvfb-run` otherwise starts a 640x480x24 screen. The G1 summary parser has a self-test: `bash build/tests/run.sh` (it also checks the PowerShell copy when `pwsh` is installed).

**Show that one test passed.** `test.log` does not name every test that passed. For a file with no failure, it names only the slow tests (more than 300 ms) and counts the rest (`✓ <webview> tag (136)`). So a name that is missing there proves nothing. To get the name, run that test alone on the program from the release zip, with a result file. On Linux, from the root of the clone, with `T` set to a part of the test's name:

```bash
T='with an open JavaScript dialog'; SPEC=spec/webview.spec.ts; TAG=v46.0.0-beta.8-erfana.1
ROOT=$PWD/.local/build; D=$PWD/.local/one-spec-$(date +%Y%m%d-%H%M%S)
mkdir -p "$D/dist/gen" && unzip -q "$ROOT/release/$TAG"/electron-v*-linux-x64.zip -d "$D/dist" &&
tar xzf "$ROOT/release/$TAG"/node-v*-headers.tar.gz -C "$D/dist/gen" &&
ln -sfn "$D/dist" "$ROOT/electron/src/out/FinishedZip" &&
( cd "$ROOT/electron/src/electron" && CI=1 ELECTRON_OUT_DIR=FinishedZip ELECTRON_SPEC_JUNIT_FILE="$D/result.xml" \
  env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 ELECTRON_OZONE_PLATFORM_HINT=x11 \
  xvfb-run -a -s "-screen 0 1280x1024x24 -noreset" node script/yarn.js test --runners=main -g "$T" --files "$SPEC" )
rm "$ROOT/electron/src/out/FinishedZip"    # the link only
grep -A1 "$T" "$D/result.xml"
```

- **Passed:** one entry of the test has no `<skipped/>` and no `<failure>` below it, and the output of the run has no `[retried]` line for it. `result.xml` writes `<webview>` as `&lt;webview&gt;`.
- **Two entries for one test** are normal in a file with tests that need the screen for themselves (the tag `serial`): the runner reads the file two times and skips the test in one of them. When every entry has `<skipped/>`, the test did not run.
- **The name filter is `-g`.** The runner does not know `-t` and then runs the whole file. Without `-g "$T"`, the whole file runs too (`webview.spec.ts`: 129 passed, about 90 s).
- **The checks on the finished build stay valid,** because this run uses a copy from the zip and not `out/Release`. The `--same` check directly before the publish step (below) proves it.

Checked on 2026-12-26 on Fedora 45: 2 passed, 0 failed, about 10 s.

**Chromium fix tests (Testing build, manual).** The gtests for Chromium fixes 4 and 5 (`InspectorPersistentOutline*` in `blink_unittests`, `TouchEmulatorTest.*` in `content_unittests`, `SurfaceEmbedConnectorImplBrowserTest.TouchEmulation*` in `content_browsertests`) need a Testing build. These commands make one on macOS or Linux, from a fresh clone in a folder with no `node_modules` in any parent. First do § 3 for your machine.

**Step 1 – get the source and apply the series.** This makes no Release build, signs nothing and uploads nothing. On macOS, use `build/build-macos.sh` in the second line.

```bash
git clone https://github.com/qodeca/erfana-engine.git <clone folder> && cd <clone folder>
SCRIPT=build/build-linux.sh
REPO=$PWD
ROOT=$REPO/.local/build
for step in preflight tools checkout init sync; do
  "$SCRIPT" --ref v46.0.0-beta.8 --rev 0 --root "$ROOT" --no-upload --only "$step" || break
done
```

Go on only when each of the five steps ends with a `DONE` line. If a step says `FAILED`, repair the cause and run the loop again. On Ubuntu, now install the build packages (§ 3 Linux x64: `install-build-deps.sh`, needs an administrator).

**Step 2 – prepare**, in the same terminal. In a new terminal, set `REPO` and `ROOT` again first.

```bash
export GIT_CONFIG_GLOBAL=$ROOT/gitconfig-build
cd "$ROOT/electron/src" &&
git apply "$REPO/series/chromium/testing/erfana_test_helpers_for_electron_dialog_and_pointer_lock.patch" &&
mkdir -p out/Testing &&
echo 'import("//electron/build/args/testing.gn")' > out/Testing/args.gn
```

On macOS only, also use the SDK that Electron pins (`sync` downloaded it), and allow more open files:

```bash
SDK=$(basename "$ROOT"/build-tools/third_party/SDKs/MacOSX*.sdk)
cd "$ROOT/electron/src" &&
test -f out/Testing/args.gn &&
mkdir -p out/Testing/xcode_links/electron &&
ln -sfn "$ROOT/build-tools/third_party/SDKs/$SDK" "out/Testing/xcode_links/electron/$SDK" &&
echo "mac_sdk_path = \"//out/Testing/xcode_links/electron/$SDK\"" >> out/Testing/args.gn
ulimit -n 10000
```

**Step 3 – build.** Go on only when step 2 showed no error.

```bash
cd "$ROOT/electron/src" &&
test -f out/Testing/args.gn &&
node "$ROOT/build-tools/src/e" d gn gen out/Testing &&
node "$ROOT/build-tools/src/e" d autoninja -j 10 -C out/Testing electron content_browsertests content_unittests blink_unittests
```

- `-j 10` limits the parallel jobs for a machine with about 32 GB of memory; with more memory, leave it out. `ERFANA_BUILD_JOBS` works only in the build scripts, not here.
- To build again after a stop, run only the last command. `git apply` fails when the patch is already in.
- **Checked on Linux** (Fedora 45, 2026-12-23) from an empty folder: steps 1 and 2, and `gn gen` of step 3. The compile was stopped at 31,763 of 52,666 steps with no error, so the whole of step 3 is not shown there. On 2026-12-25 the build of `v46.0.0-beta.8` in an older build root ended with exit code 0, with `-j 8` and the targets below added.

`e` elsewhere in this guide means `node <root>/build-tools/src/e`. Run each test binary with `--gtest_filter=…` (on Linux under the G1 Xvfb wrapper). When a test crashes, the launcher skips the rest of its batch: `--test-launcher-batch-limit=1` runs each test alone. On macOS, `content_browsertests` first needs `cp out/Testing/libffmpeg.dylib "out/Testing/Content Shell.app/Contents/Frameworks/Content Shell Framework.framework/Versions/C/"` (a copy, not a link: the sandbox refuses a link); without it every test ends with "GPU process isn't usable". The patch exists because two stock Electron patches change interfaces that Chromium's content test helpers implement, so the content test binaries do not compile without it. It is test-only: `order.txt` never lists it (`port.sh` stops if it does), so release builds never carry it. Revert it (`git apply -R`) before a release build in the same tree. Run specs on a release build with `ELECTRON_OUT_DIR=Release`: without it the spec runner takes `out/Testing` first, and the targets above do not make the `gen/node_headers` it needs.

**Specs on the Testing build.** Make the Node headers too, and run the specs with `ELECTRON_OUT_DIR=Testing` (on Linux under the G1 Xvfb wrapper):

```bash
cd "$ROOT/electron/src" &&
node "$ROOT/build-tools/src/e" d autoninja -j 10 -C out/Testing electron:node_headers &&
grep -E '#define NODE_(MAJOR|MINOR|PATCH)_VERSION' out/Testing/gen/node_headers/include/node/node_version.h &&
grep -A1 "'node_version'" electron/DEPS
```

The version in the header must be the `node_version` of `DEPS`. The date of the header can be older than the build: ninja writes it again only when its source, the script or its arguments changed. `v46.0.0-beta.7` and `v46.0.0-beta.8` both have Node 26.15.1. Checked on Linux x64 (Fedora 45) on 2026-12-25: the three commands ran one by one, with full paths and `-j 8`; the block as written here was not run as a whole.

**Web tests of our fixes (after step 3).** Two of our Chromium patches also hold a web test. Chromium's runner needs a few more small targets, and it starts a web server on the ports 8000, 8080 and 8443. On Linux, end the command with `content_shell image_diff minidump_stackwalk dump_syms`; without the last one the runner stops with `Unable to find dump_syms`:

```bash
cd "$ROOT/electron/src" &&
node "$ROOT/build-tools/src/e" d autoninja -j 10 -C out/Testing content_shell image_diff minidump_stackwalk
```

On Linux, the runner starts Xvfb itself and needs the program `xdpyinfo` for that (§ 3: package `xdpyinfo` on Fedora, `x11-utils` on Ubuntu). It brings its own web server, so `httpd` is not needed.

On macOS, now copy `libffmpeg.dylib` into `Content Shell.app` (the `cp` command above); a new build of `content_shell` can remove it. Then:

```bash
export DEPOT_TOOLS_UPDATE=0
export PATH=$ROOT/build-tools/third_party/depot_tools:$PATH
vpython3 third_party/blink/tools/run_web_tests.py -t Testing --no-show-results --no-retry-failures --repeat-each=5 \
  --results-directory="$REPO/.local/web-tests" \
  http/tests/inspector-protocol/emulation/emulation-oopifs.js \
  inspector-protocol/overlay/overlay-persistent-outline.js
```

It must say `All 10 tests ran as expected`. Checked on macOS arm64 and on Linux x64 (Fedora 45) on 2026-12-23. On Linux, `xdpyinfo` came from the unpacked Fedora package; the install command in § 3 was not run.

### Checks on the finished build, before publishing

Also do the extra checks that the build issue of this release names, or an open plan in [`docs/plans/`](../docs/plans) if there is one.

Each platform does these checks on the program from its own release zip, after the test step and before the publish step (spec 027 of qodeca/erfana, 027-AC-005, 006, 015, 017, 022 and 026). **Nothing in the scripts enforces this**, and the publish step does not read the test results either: `--only publish` also uploads a build with a red G1. Publish such a build only when the owner accepted each failure by name ([RELEASE.md](RELEASE.md) § 2). So every command that builds, tests or resumes a release build has `--no-upload` (`-NoUpload`), and the only command that uploads is `--only publish` (`-Only publish`), after the checks. Do not change the commit of this clone (`git pull`, `git switch`) from part 1 until the publish step has finished.

A shell may lose its variables between two parts, so set them again each time. On macOS and Linux, from the root of the clone:

```bash
REF=v46.0.0-beta.8; REV=1; ROOT=$PWD/.local/build     # the ref, revision and build root of this build
TAG=$REF-erfana.$REV
# export ERFANA_MINISIGN_KEY=<path>                   # only if the key is not at the default path: parts 1 and 3
```

1. **Up to the source.** On a build root that was used before, first look for leftover files: `git -C "$ROOT/electron/src" status --porcelain`. A line that starts with `??` can stop `sync` (§ 7). Then run `preflight`, `tools`, `checkout`, `init` and `sync` one by one with `--only <step>` (`-Only`). Only here leave out `--no-upload`, so that preflight also checks the signing key; none of these steps uploads. All five must end with `DONE`. Then save the state of the source; nobody can check it later:

```bash
mkdir -p .local/finished; export GIT_CONFIG_GLOBAL=$ROOT/gitconfig-build
STATE=.local/finished/source-state-$TAG.txt
{ date -u && git rev-parse HEAD && echo "--- src" && git -C "$ROOT/electron/src" status --porcelain \
  && echo "--- electron" && git -C "$ROOT/electron/src/electron" status --porcelain \
  && echo "--- patches" && grep 'STEP|' "$(ls -t "$ROOT"/logs/*/port.log | head -1)" && echo "--- complete"; } > "$STATE"
tail -1 "$STATE"
```

   The last line must be `--- complete`; without it a command failed and the file proves nothing. The lists `src` and `electron` must be empty, or hold only what the series and Electron's own sync make; write the reason for each line in the report. Nothing from `series/chromium/testing/` may be in the file. On Windows, run these lines in Git Bash with `ROOT=/c/b`.

2. **Build and test:** `--from build --no-upload` (`-From build -NoUpload`; on Windows, a shell in session 0 cannot run the test step: see "The window and the session for the tests on Windows" below; on macOS, first check the colour profile of the screen and the right to record it: see "Before the test step on macOS" below). When the root held an earlier build, add `--clean-out` (`-CleanOut`). It must end with `DONE`. When it stops, resume with the same `--no-upload`; when it stops in the test step, only the owner decides how to go on.
3. **The checks below, then** `--only publish` (`-Only publish`), only when all of them pass. When one fails, publish nothing: report it.

The checks open windows. On macOS and Windows they need an unlocked desktop that nobody uses meanwhile. Each run gets a new folder, so it can never read old results. After any new build, package or test step, do all checks again. On macOS:

```bash
CHECK=$PWD/.local/finished/$TAG-$(date +%Y%m%d-%H%M%S)
APP=$CHECK/app/Electron.app/Contents/MacOS/Electron
QUIET=(-ApplePersistenceIgnoreState YES)     # after a crash, macOS asks at the next start to reopen the windows, and the program waits for the answer
mkdir -p "$CHECK/app" && shasum -a 256 "$ROOT/release/$TAG"/* > "$CHECK/files.sha256" \
  && unzip -q "$ROOT/release/$TAG"/electron-v*-darwin-arm64.zip -d "$CHECK/app" && echo "ready: $CHECK"
{ date -u; "$APP" research/fullscreen-activation --out="$CHECK/clicks.json" --user-data-dir="$CHECK/profile-1" "${QUIET[@]}"
  node research/fullscreen-activation/compare.js research/fullscreen-activation/out/stock-44.9.3-macos-arm64.json "$CHECK/clicks.json"
  date -u; "$APP" research/fullscreen-activation --rules --out="$CHECK/rules.json" --user-data-dir="$CHECK/profile-2" "${QUIET[@]}"; echo "rules: exit $?"
  date -u; "$APP" research/crash-check --dumps="$CHECK/dumps" "${QUIET[@]}"; } 2>&1 | tee "$CHECK/checks.txt"
```

The last command of this block makes the program crash on purpose. macOS can then show a crash report for "Electron": this is expected. The owner closes it after the last check that opens windows.

On Linux, one script does all of this, the crash included, and prints PASS or FAIL for each check (about 2 minutes; checked on 2026-12-25 with `v46.0.0-beta.7-erfana.1` and on 2026-12-26 with `v46.0.0-beta.8-erfana.1`):

```bash
build/finished-checks-linux.sh "$TAG"
```

It writes `.local/finished/<tag>-<time>/checks.txt`, and ends with exit code 0 only when every check passed. Then its last line gives the command for the `same` check directly before the publish step (`--same <folder>`). To do the steps by hand on Linux instead: use `linux-x64` in the zip name, set `APP=$CHECK/app/electron`, leave out `QUIET` and `"${QUIET[@]}"`, start each `"$APP"` line under the G1 Xvfb wrapper, and add `--no-sandbox --ozone-platform=x11`. On Linux, the `research/crash-check` line prints `Segmentation fault` (exit code 139): that is the expected crash. Where `shasum` is not installed (Fedora), use `sha256sum` in place of `shasum -a 256`, here and in the `same` check below. On Windows, in PowerShell 7 (`| Out-Host` makes PowerShell wait for the program):

```powershell
$Ref = 'v46.0.0-beta.8'; $Rev = 1; $Root = 'C:\b'; $Tag = "$Ref-erfana.$Rev"
$Check = "$PWD\.local\finished\$Tag-$(Get-Date -Format yyyyMMdd-HHmmss)"; $App = "$Check\app\electron.exe"
New-Item -ItemType Directory "$Check\app" | Out-Null
Get-FileHash "$Root\release\$Tag\*" | ForEach-Object { "$($_.Hash) $($_.Path)" } | Set-Content "$Check\files.sha256"
Expand-Archive (Get-Item "$Root\release\$Tag\electron-v*-win32-x64.zip") "$Check\app" -ErrorAction Stop
Start-Transcript "$Check\checks.txt"
Get-Date; & $App research/fullscreen-activation "--out=$Check\clicks.json" "--user-data-dir=$Check\profile-1" | Out-Host
node research/fullscreen-activation/compare.js research/fullscreen-activation/out/stock-44.9.3-macos-arm64.json "$Check\clicks.json" | Out-Host
Get-Date; & $App research/fullscreen-activation --rules "--out=$Check\rules.json" "--user-data-dir=$Check\profile-2" | Out-Host; "rules: exit $LASTEXITCODE"
Get-Date; & $App research/crash-check "--dumps=$Check\dumps" | Out-Host
Stop-Transcript
```

| Check | Pass |
|---|---|
| Clicks (027-AC-005, 006) | `compare.js` says `0 different of 18`. Many lines with `case-timeout` mean that the desktop was locked or in use: this run does not count, unlock and repeat all checks |
| Key press and second window (027-AC-005, 026) | `rules: exit 0`, and `rules.json` holds 6 cases |
| Crash (027-AC-015) | `dumps` holds one `.dmp` file. Read it as § 8 says (Windows: this needs "Debugging Tools for Windows"): line `0` names `electron::ElectronBindings::Crash`. Read it once more without the crash files (macOS, Linux: the reader with the report only; Windows: `-y` on an empty folder): this name is not there. Add both lines `0`, with the time, to `checks.txt` |

Directly before the publish step, prove that the release folder still holds exactly the checked files. It must print `same`. On macOS, and on Linux after the steps by hand (after the Linux script, use its `--same` command):

```bash
shasum -a 256 "$ROOT/release/$TAG"/* | diff - "$CHECK/files.sha256" && echo same
```

On Windows:

```powershell
$now = Get-FileHash "$Root\release\$Tag\*" | ForEach-Object { "$($_.Hash) $($_.Path)" }
if (Compare-Object (Get-Content "$Check\files.sha256") $now) { 'NOT the same: do all checks again' } else { 'same' }
```

Put the output of each check, with its time, in the build report. **Checked** on 2026-12-24 on macOS, in bash and zsh, with the program of `v46.0.0-beta.6-erfana.2`: saving the source state, unpacking, the crash and the comparison of the files. The full screen commands ran there only on a locked desktop, so that run does not count. On the same day all checks passed on the finished `v46.0.0-beta.7-erfana.1` on all three systems ([reports](reports)). The Windows report does not say if its commands were exactly the ones here.

### Showing that a new spec can fail

[SDLC.md](../SDLC.md) asks for a recorded failing run of each new test. For a spec of our Chromium fixes 1, 2, 4 or 5 you do not need to compile: release `pr54314-ci-builds-2026-12-17` holds CI builds of PR #54314 without our fixes (Electron 46 nightly, Chromium 155.0.8046.0).

You need a build root that has finished `sync`, with the new spec in its `electron/src/electron/spec/`. `checkout` puts our specs there from `series/electron/`. For a spec that is not in the series yet, copy the file in for the test only and remove it after; its lasting place is a diff in `series/electron/`. These commands were run on Linux x64; the release has the same files for other platforms (`darwin_arm64__`, `win_x64__`), not tried.

```bash
# from the root of the clone; <root> is the build root, by default .local/build (use its full path)
T=pr54314-ci-builds-2026-12-17
gh release download $T -R qodeca/erfana-engine -D .local/$T -p linux_x64__dist.zip -p linux_x64__node_headers.tar.gz
(cd .local && grep -E 'linux_x64__(dist.zip|node_headers.tar.gz)$' ../RELEASE-ASSETS.sha256 | sha256sum -c)
mkdir -p .local/pr-only/gen && unzip -q .local/$T/linux_x64__dist.zip -d .local/pr-only
tar xzf .local/$T/linux_x64__node_headers.tar.gz -C .local/pr-only/gen
ln -s "$PWD/.local/pr-only" <root>/electron/src/out/PrOnly
cd <root>/electron/src/electron
CI=1 ELECTRON_OUT_DIR=PrOnly env -u WAYLAND_DISPLAY -u DISPLAY XDG_SESSION_TYPE=x11 ELECTRON_OZONE_PLATFORM_HINT=x11 \
  xvfb-run -a -s "-screen 0 1280x1024x24 -noreset" node script/yarn.js test --runners=main --files spec/<name>.spec.ts
rm ../out/PrOnly    # the link only
```

The run counts when each test fails on its own check, not at start-up. The spec runner needs `gen/node_headers` in the output folder to build native test add-ons.

**Known host-dependent G1 failures** – explained, not caused by our series:

| Test | When it fails | Why / fix |
|---|---|---|
| `chromium.spec.ts` `navigator.usb > supports device.forget()` | Only when the host has a real USB device | The assert runs only if devices exist; CI machines have none |
| `chromium.spec.ts` `font fallback` | Linux hosts whose fontconfig does not resolve Chromium's default sans font to DejaVu Sans – e.g. Ubuntu without `fonts-dejavu-core`, and Fedora even with `dejavu-sans-fonts` (it maps to `Liberation Sans`) | Host fonts: on Fedora it passes only with a DejaVu-only fontconfig (§ 3 Linux x64 on Fedora) |
| `chromium.spec.ts:2151` `File System Access permission scope > applies Chrome's local UNC path rules` | Windows hosts where the spec run cannot create a network share (`net share` needs an administrator; the build runs as a normal user) | Host rights: the spec shares a local folder to get a UNC path. Our series has no UNC code |
| `chromium.spec.ts` `navigator.mediaDevices`: `provides a securityOrigin …` (:3840), `reports desktop getUserMedia …` (:3908), `applies the display-capture permissions policy …` (:3951); on macOS also the 3 transparency tests of `webview.spec.ts` (:1083, :1092, :1102) | macOS: the run was started over SSH, or from an app that may not record the screen. Windows: the run was started in an administrator window (`CreateForMonitor failed`, access denied) | The tests capture the screen, and the system refuses it. macOS: start the test step in the Terminal app on the desktop, with Terminal switched on in System Settings > Privacy & Security > Screen & System Audio Recording (restart Terminal after that). Windows: use a normal window. Seen with v46.0.0-beta.7-erfana.1 on 2026-12-24; the same builds passed these tests when the capture was allowed |
| `api-web-contents.spec.ts` `did-change-theme-color event > is triggered with correct theme color` | Windows: when another window fully covers the window of the test. Only builds up to `v46.0.0-beta.7-erfana.1` | Chromium sends the event only after the page was drawn (from its source), and a covered page is not drawn. Official Electron 46.0.0-beta.8 does the same (5 of 5 runs of a small app with the same steps, 2026-12-25). Since then the series keeps this window on top (`erfana-test-theme-color-window-on-top.diff`): in a copy of the test, 1 run of each under a full-size normal window, the old form fails with `Test timed out in 30000ms` and the changed form passes; the changed test itself passed 3 of 3 runs without a cover. A window that itself always stays on top can still cover it. A timeout with the changed test is a new failure. The old test timed out once with v46.0.0-beta.5-erfana.1 and in 1 of 10 rounds with v46.0.0-beta.7-erfana.1; if the window was covered in those runs is not known, so this row explains such a timeout only when a window did cover the test. Use no other window while G1 runs, also not the one that shows the agent ([issue #54](https://github.com/qodeca/erfana-engine/issues/54)) |
| `api-web-contents.spec.ts` `setBackgroundThrottling() > leaves a hidden WebContentsView paintable once its window is shown` (:6317) | macOS: when the colour profile of the screen changes pure red. Seen on 2026-12-27 with a Dell P3424WE and its own profile: `expected 1 to be +0`, in the line that checks the green value | The test paints a red page, captures it and wants exactly `255,0,0`. With that profile the capture gives `255,1,0`. A copy of the test gave this in 6 of 6 rounds on `v46.0.0-beta.8-erfana.1`, on `v46.0.0-beta.7-erfana.1` and on official Electron 46.0.0-beta.7 and 44.9.3, and `255,0,0` in 6 of 6 on all four with `--force-color-profile=srgb`. Fix: report the failure, ask the owner to set the profile as "Before the test step on macOS" below says, and run the whole test step again, without `ALLOW_TEST_FAILURES`. With the sRGB profile, G1 of `v46.0.0-beta.8-erfana.1` passed on 2026-12-27 (983 tests) |
| `api-web-contents.spec.ts` `unresponsive event > is not followed by responsive just because the window is hidden` | Intermittently on macOS in the full subset run (seen once: 90 s timeout, v46.0.0-beta.6-erfana.0, macOS arm64, display on) | Timing-sensitive upstream spec (#53529, since 46 alpha.1): it waits for a second hang report after hide/show of a real window. Our series does not touch the hang monitor or window visibility (only `CancelTouch` → `CancelTouchForView` in `render_widget_host_impl.cc`). Re-run alone it passed 5/5, with its group 3/3 and in the full `api-web-contents.spec.ts` file 1/1 (about 34 s each) |

**Read the rerun with `ALLOW_TEST_FAILURES=1`.** In this run the script accepts every failure, also a new one or a crash of the test run itself, and still ends with `DONE`. The publish step does not look at the result. Set the variable for this one command only, so that a later build in the same shell still stops at a red G1: on macOS and Linux as a prefix (`ALLOW_TEST_FAILURES=1 build/build-macos.sh …` or `… build/build-linux.sh …`), on Windows with `$env:ALLOW_TEST_FAILURES = '1'` before the command and `Remove-Item Env:ALLOW_TEST_FAILURES` after it. Before the checks on the finished build, read the G1 line and the test names in this run's `REPORT-draft.md`, and its `test.log`. Go on only when G1 is PASS, or when all of this is true:

- The G1 line has numbers for failed and passed tests. A `?` means that the test run did not finish. `FAIL – 0 failed` means that something other than a test failed, so publish nothing.
- There are as many test names as failed tests, and the owner accepted each of them for this build.
- Failed plus passed gives the same total as in the first full run.
- `test.log` shows no crash of the test run and no unhandled error.

If one point is not true, publish nothing and ask the owner again.

**On Windows, one G1 round cannot be green on a host like ours:** the network share test (:2151) needs an administrator window, and the 3 screen capture tests need a normal one. Run the test step in a normal window, so that only :2151 fails. To show that :2151 passes too, ask the owner to start a second round in an administrator window; do it before the checks on the finished build, because every test step makes them stale. Report both rounds; the owner decides about each failure by name. The script stops at a red G1, before G3: G3 runs only in the rerun with `ALLOW_TEST_FAILURES=1` that the owner approved ([RELEASE.md](RELEASE.md)), or by itself ("G3 on Windows" above).

**The window and the session for the tests on Windows:**

- Use a normal PowerShell 7 window on the desktop, in the clone folder: `pwsh -File build\build-windows.ps1 -Ref <ref> -Rev <n> -Only test -NoUpload`. To open a normal window from an administrator window: `explorer.exe "C:\Program Files\PowerShell\7\pwsh.exe"`.
- Before the round, close or minimize every other window, also the one that shows the agent. Open no window until the round ends, and keep a Remote Desktop connection open. A covered test window is the probable cause of 8 failures in one round ("8 failures in one Windows round" below).
- Do not click in the window that runs the tests, and do not copy text from it. Marked text can stop the script at its next line of output, with no message, until the mark is removed (the probable cause of a stop of 48 minutes on 2026-12-24). The logs are in `<root>\logs\`. During the round, the agent can read them in its own shell; do not open a window for that.
- An agent's shell can run in Windows session 0, which has no desktop, and tests that need a screen fail in it. To check, run `(Get-Process -Id $PID).SessionId`. If it prints `0`, the owner runs the test step and the checks on the finished build on the desktop: follow "Without a desktop" in § 5 of the [Windows prompt](agent-prompts/windows-x64.md).

**Repeat G1 on a finished Windows build,** for example to see how often a test fails. This runs only the tests: it does not build or package the engine (the test runner may reinstall its own packages and rebuild a small test add-on). The build root needs one finished test step. Run the rounds before the checks on the finished build or after the publish step, not between them: each test run makes these checks stale. The block runs 10 rounds, about 4 to 6 minutes each on our machine (2026-12-25); change `1..10` for another number, and `C:\b` if your build root is another folder. Use a new normal PowerShell 7 window on the desktop, and close it at the end: the variables and the folder stay set in it.

```powershell
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # else signs such as ✓ are broken in the logs
$env:GIT_CONFIG_GLOBAL = 'C:\b\gitconfig-build'; $env:ELECTRON_OUT_DIR = 'Release'; $env:CI = '1'
Set-Location C:\b\electron\src\electron
$files = 'webview', 'api-web-contents', 'api-debugger', 'chromium', 'api-session', 'erfana-surface-embed-fixes', 'erfana-fullscreen-activation' | ForEach-Object { "spec/$_.spec.ts" }
$logs = "C:\b\logs\g1-$(Get-Date -Format yyyyMMdd-HHmmss)"; New-Item -ItemType Directory $logs | Out-Null
1..10 | ForEach-Object { node script/yarn.js test --runners=main --files @files *> "$logs\round-$_.log"; "round ${_}: exit $LASTEXITCODE" }
Get-ChildItem $logs\round-*.log | ForEach-Object { $_.Name; (Get-Content $_) -replace "\x1b\[[0-9;]*m" | Select-String '^\s*(FAIL|Tests) |^\[retried\]' }
```

The file list is the one of `Step-Test` in `build/build-windows.ps1`; when that list changes, change it here too. In a normal window each round ends with exit 1, because of `chromium.spec.ts:2151`, so read the names after `FAIL`. A round without a `Tests` line did not finish and does not count. To see the result of one test, look for its name after `FAIL` and in the `[retried]` lines (a retried test does not count as passed). If it is in neither, it did not fail, but it can be skipped. The log does not name every test that passed ("Show that one test passed" above; its commands are for Linux).

**Before the test step on macOS:**

- **Screen recording:** the app that starts the tests needs the right to record the screen (the `navigator.mediaDevices` row above). This guide has no command that checks the right. When you do not know if the agent's session has it, run the test step by itself in the Terminal app, and ask the owner if Terminal is switched on in that list.
- **Colour profile:** `osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.colorSpace.localizedName.js'` prints the profile of the main screen. When it is not `sRGB IEC61966-2.1`, the test at `api-web-contents.spec.ts:6317` can fail (row above). Only the owner changes it: System Settings > Displays > Color profile. The owner may set it back after the checks on the finished build.

When the owner asks for it, the agent can open the test step in Terminal. Terminal knows neither the clone folder nor the variables of the agent's shell. So the file goes to the clone folder itself, and it needs every option of this build: the right `--ref` and `--rev`, and `--root <path>` when the build root is not the default one. Save this as `.local/run-tests.command`, with the full path of the clone:

```bash
#!/bin/bash
cd "<full path of the clone>" || exit 1
build/build-macos.sh --ref v46.0.0-beta.8 --rev 1 --only test --no-upload 2>&1 | tee .local/run-tests.out
echo "TEST STEP EXIT ${PIPESTATUS[0]}" | tee -a .local/run-tests.out
```

Then run `rm -f .local/run-tests.out && chmod u+x .local/run-tests.command && open -a Terminal .local/run-tests.command`. The `rm` removes the result of an earlier run, so that nobody reads it as the new one. `open` returns at once and gives no result: wait for the line `TEST STEP EXIT` in `.local/run-tests.out`. This worked on 2026-12-27 from a session on the same Mac, with the owner logged in and the screen unlocked; it was not tried over SSH. The checks on the finished build can start in the same way.

**The Bluetooth question on macOS** (explained, [issue #46](https://github.com/qodeca/erfana-engine/issues/46)). The `navigator.serial` tests also look for Bluetooth ports. When macOS has no answer yet for the program that starts the tests (such as Terminal), it asks "Allow … to use Bluetooth?", and the whole app stands still until a person answers. On 2026-12-24 that took 129 s in the middle of G1, so `does not return a port if select-serial-port event is not defined` passed only on its retry. The macOS log shows the question at 10:51:17 and the answer at 10:53:26. The test step now starts a small app first (`build/lib/bluetooth-question/`), so the question comes before the tests: **answer it on the screen**. "Allow" is the tested answer; "Don't Allow" was not tried. You can take the right back later in System Settings > Privacy & Security > Bluetooth. After 10 minutes with no answer, the step stops.

**Open G1 failures** (not explained, so not a reason to set `ALLOW_TEST_FAILURES=1`): `api-web-contents.spec.ts:2597` `searchInPath > finds matching files in an indexed workspace until it is removed` timed out once on Windows (v46.0.0-beta.7-erfana.1); its cause is not known, but the owner closed [issue #40](https://github.com/qodeca/erfana-engine/issues/40) on 2026-12-25, after it passed 12 of 12 times alone and in 10 of 10 full rounds. `chromium.spec.ts:2670` `web workers > Worker with nodeIntegrationInWorker has access to self.module.paths` passed only on its retry once on Linux (2026-12-26, v46.0.0-beta.8-erfana.1, 1 of 2 full runs); its cause is not known ([issue #89](https://github.com/qodeca/erfana-engine/issues/89)). `CI=1` turns on retries, which can hide a test that fails at random: look for `[retried]` in the log. The script still reports G1 PASS then, but such a test has not passed ([SDLC.md](../SDLC.md) § The checks). Write its name in the report under WARNINGS, with its issue. If it has no issue, tell the owner before the publish step, and wait for the answer. Fix 13 closed an earlier one ([issue #26](https://github.com/qodeca/erfana-engine/issues/26)).

**8 failures in one Windows round** (2026-12-27, `v46.0.0-beta.8-erfana.1`). The probable cause is a window of another program over the test window, because Chromium does not draw a covered page; this is not proven. The Remote Desktop connection was also lost for a moment in that round. The next complete round on the same files, with no window over the tests, had none of these failures ([issue #64](https://github.com/qodeca/erfana-engine/issues/64)). The line numbers are those of `v46.0.0-beta.8`:

- `webview.spec.ts`: "is emitted when a webview has been attached" (:386), "emits when theme color changes" (:407), "should make parent frame element fullscreen too (non-macOS)" (:692)
- `chromium.spec.ts`: "should include script attribution on custom protocols if AlwaysLogLOAFURL is enabled" (:5016)
- `api-web-contents.spec.ts`: "scrollToBottom() and scrollToTop() scroll the document" (:3387), "wake locks are enabled by default" (:3720), "is not followed by responsive just because the window is hidden" (:5496), "is emitted for a hang with no suspend involved" (:5537)

Do not accept them for this reason: free the desktop as "The window and the session for the tests on Windows" above says, and run the whole test step again. When one of them fails again with no window over the tests, it is a new failure: report it to the owner.

**Known failures outside G1** – first seen on Linux x64, v46.0.0-beta.7-erfana.0, 2026-12-22. The causes were examined there on 2026-12-25. No run of these tests on macOS or Windows is recorded:

| Test | Result |
|---|---|
| `spec/api-web-contents-view.spec.ts`, `when moved to another window`, the four `<webview>` guest tests | Time out after 30 s. They pass on official Electron 46.0.0-beta.7. Cause (2026-12-25, [issue #18](https://github.com/qodeca/erfana-engine/issues/18)): on this engine a `<webview>` attaches only when its page is visible, and these tests put it in a `WebContentsView` with no size in a hidden window. It attached within 14 ms after the view was shown with a size. With visible views, the same four moves worked in 3 of 3 rounds on `v46.0.0-beta.7-erfana.1`. Fix 9 (`series/electron/erfana-fix-9-webview-attach-specs.diff`) does not change these tests |
| `spec/cpp-heap.spec.ts`, `keeps a ChunkedDataPipeReadableStream alive while a read is pending and releases it after` | Passes in some runs and fails in others, on official Electron 46.0.0-beta.7 as on our build, so our series does not cause it ([issue #19](https://github.com/qodeca/erfana-engine/issues/19)). On 2026-12-25 the fast runs (about 520 ms) failed: official 3 of 3, ours 1 of 1. Later runs were slower (about 720 ms) and passed: official 9 of 9, ours 6 of 6. Inferred, not proven, also that the speed decides: the 50 garbage collections of the test can end before the network code lets the stream go. Fix 9 does not change this test |

### Building one TypeScript change in a second output folder

**Do this only in a build root whose release build is already published:** a mistake writes into `out/Release`. Use it for a quick test of one change in `<root>/electron/src/electron/lib/`, without a full build. It is for the test only: the lasting place of the change is a diff in `series/electron/`, so undo the edit in the checkout after the test ([UPDATE.md](UPDATE.md) § 2).

A copy was built with these steps on Linux x64 on 2026-12-25; the block as written here was not run as a whole. `--reflink=always` makes the copy at once and with almost no extra disk space; it needs a file system that supports it, such as Btrfs.

```bash
ROOT=$PWD/.local/build                                  # from the root of the clone
COPY=MyTest                                             # the name of the new folder
cd "$ROOT/electron/src"
export PATH="$ROOT/build-tools/third_party/depot_tools:$PATH" DEPOT_TOOLS_UPDATE=0
if [ -e "out/$COPY" ]; then echo "out/$COPY exists already: take a new name"; else
  cp -a --reflink=always out/Release "out/$COPY" &&
  touch "$ROOT/before-copy-build" &&
  buildtools/linux64/gn gen "out/$COPY" &&              # never leave this out, see below
  third_party/ninja/ninja -C "out/$COPY" -j 14 electron
  find out/Release -newer "$ROOT/before-copy-build" -type f    # must print nothing
fi
```

Without `gn gen`, the copied build files still hold the full path of `out/Release` (`build/bundle/bundle.gni` in the Electron source, `--output-path`). The build then writes the new bundle into `out/Release`, and the copy keeps the old code. So also check that your change is in `out/<copy>/gen/internal/electron/js2c/`. To run a spec on the copy, use the test command of "Showing that a new spec can fail" with the name of the copy in `ELECTRON_OUT_DIR`.

## 6. Run it

```bash
# no node_modules in any parent of the clone folder
git clone https://github.com/qodeca/erfana-engine.git <clone folder>
cd <clone folder>
# ERFANA_MINISIGN_KEY defaults to .local/keys/erfana-electron-<platform>.key; set it only if the key is elsewhere
# ERFANA_BUILD_JOBS limits parallel compile jobs (macOS/Linux), e.g. 14 on a 32 GB machine; unset = build-tools default
# on Linux: build/build-linux.sh
build/build-macos.sh --ref v46.0.0-beta.8 --rev 1 --no-upload
```

```powershell
git clone -c core.autocrlf=false -c core.longpaths=true https://github.com/qodeca/erfana-engine.git <clone folder>
cd <clone folder>
# $env:ERFANA_MINISIGN_KEY defaults to .local\keys\erfana-electron-windows-x64.key; set it only if the key is elsewhere
pwsh -File build\build-windows.ps1 -Ref v46.0.0-beta.8 -Rev 1 -NoUpload    # builds in C:\b (§ 3 Windows, long paths)
```

Useful options: `--no-upload` (build and test only), `--from build --no-upload` (resume after a fix), `--only publish` (upload an existing build, only after the checks on the finished build, § 5; without `--no-upload`, a run that reaches the end uploads by itself), `--skip-tests` (`-SkipG3` on Windows skips only G3). A long build should run detached, so a closed terminal does not stop it: on Linux `setsid nohup <command> > <file> 2>&1 < /dev/null &`, on macOS `nohup … &` or `tmux`, on Windows a scheduled task. A background task of an agent's session is not detached: it stops when the session ends (§ 7). To see on Linux if the detached build still runs, use `pgrep -af 'build/build-linux[.]sh'` and look for your `--ref` and `--rev`. Do not use `$!`: after `setsid` it can be the number of another process. One build can show two lines, because the script starts a copy of itself; the main script is the parent of the other (`ps -o pid,ppid,args -p <numbers with commas>`). On macOS and Windows the test step needs the desktop: when the shell that builds has none, run that step by itself in a window on the desktop (§ 5).

| Option (Windows) | What it does |
|---|---|
| `--version <x.y.z>` (`-Version`) | The Electron version text. **Required** when `--ref` is not exactly an upstream `v*` tag (a branch, a commit, or a tag plus commits): the scripts no longer take the nearest tag, which labelled `9001cc02` as `46.0.0-beta.6` though it is 6 commits past that tag |
| `--clean-out` (`-CleanOut`) | Deletes the build output `<root>/electron/src/out/Release` at the start of the build step, for a build from zero on a kept checkout. Allowed only when the run includes the build step (not with `--only package/test/publish` or `--from package` and later) |
| `--drop <dir>` (`-Drop <dir>`) | Deletes an old, stale build root and exits; `--ref`/`--rev` are not needed. It refuses the current root (`--root`, default `C:\b` on Windows), anything inside it, this repository, the home folder and their parents, a link, junction or subst drive, and a folder without `electron/.gclient` or `electron/src/out` |
| `--remote-cache` (`-RemoteCache`) | Builds with Electron's remote build cache (siso). Run it from `init` (`--from init --no-upload`) so the build-tools config switches to `siso`. The build step stops if the config does not match the option, or if `e d rbe status` fails (no or invalid token; sign in with `node <root>/build-tools/src/e d rbe login`). On Windows it cannot be combined with `-UseLocalVs`, because build-tools then turns remote execution off. Without the option the build is local, and the log says so |
| `-SymbolsDir <dir>` (Windows only) | Where the `symbols` step keeps the crash files; default `.local\crash-files` of this clone. It must be outside the build root |

### Guards

Each guard stops the run with a message that names the fix. `bash build/tests/run.sh` runs one forced-failure test per guard for both scripts (the PowerShell half needs `pwsh`).

| # | Guard | Where | Stops when |
|---|---|---|---|
| 1 | Clean, pushed source | preflight; checkout | This repository has any local change (tracked or untracked, ignored files aside), or `HEAD` is on no remote branch or pushed tag; the Electron base commit is on no upstream branch and is not the commit of the upstream tag `--ref` names |
| 2 | BUILD-INFO from the script only | package records, publish checks | `BUILD-INFO-<platform>.json` differs from the sha256 the package step stored in `<root>/state/build-info-<tag>-<platform>.sha256`, or that hash is missing |
| 3 | No `--clobber` on a promoted release | publish, before and after the create | The release is no longer a pre-release |
| 4 | Licence notices | package, publish | Any zip of the release (`electron-`, `chromedriver-`, `mksnapshot-`) has no `LICENSES.chromium.html`, or it lists fewer than 100 products (a full build lists about 500), or the release folder has no zip. The file is Chromium's real credits, made by the build (`tools/licenses/licenses.py` through Electron's GN targets); the package step records the Electron zip's count as `licence_products` in BUILD-INFO (494 on the macOS beta.6 build) |
| 5 | `--clean-out` / `--drop` | start of the run | See the table above |
| 6 | Keep-awake | start of the run | macOS: `caffeinate` is missing or exits at once. Windows: `SetThreadExecutionState([uint32]2147483651)` (continuous, system, display) returns 0 – the flags are a `[uint32]`, because the pwsh hex literal `0x80000003` is a negative `Int32`. Linux: never stops the run. The script asks `systemd-inhibit` for a lock on sleep and idle, and looks for that lock in the system's list for up to 30 s. The log then says `keep-awake: systemd-inhibit holds the sleep lock`, or `WARNING: no sleep lock` (§ 7) |
| 7 | Remote cache | build | See `--remote-cache` above |
| 8 | Explicit version | checkout | `--ref` is not exactly an upstream `v*` tag and `--version` is not given |
| 9 | Patched tree hash | checkout records, package checks | `<root>/state/electron-head-tree` is missing. `BUILD-INFO` records `electron_patched_tree` (`git rev-parse HEAD^{tree}` of the patched checkout) next to `electron_patched_commit`: the commit differs per machine (commit dates), the tree must be the same on every platform for one tag |
| 10 | Source tag (PLAN E8) | publish, before the release is made | The patched Electron commit gets the release tag `v<version>-erfana.<n>` in the build checkout, and its tree must equal `BUILD-INFO`'s `electron_patched_tree`. With `ERFANA_SOURCE_GIT` set (the source fork), the tag is pushed there; when another platform pushed it first, its tree is checked instead (same tree, other commit is accepted). Without it the tag is only made and checked locally. The scripts have no default. The fork is `qodeca/electron`; one machine pushes the tag there by hand after all platforms have published ([RELEASE.md § 5](RELEASE.md#5-promote)) |
| 11 | Crash files of this build | macOS, Linux: package. Windows: start of the run; symbols; publish, before the source tag | **macOS, Linux:** `symbols.zip` has no symbols with the module id of the built engine binary (a reused root also holds symbols of older builds), or they are empty. The BUILD-INFO hash is recorded after this step, so publish refuses a build whose crash files were not kept. **Windows:** `-SymbolsDir` is inside the build root (or holds it). Symbols: a program file of the Electron zip that we build has no PDB in the output folder, or a PDB with another ID; no Breakpad file has the ID of this `electron.exe`, or that file is empty; `zip-symbols.py` left a file out. Publish: the kept crash files are missing, damaged, or of another build than the Electron zip |

`ERFANA_ALLOW_DIRTY_SOURCE=1` skips guard 1's clean-and-pushed check of this repository. It is only for testing the scripts; a build for release never sets it.

### Publishing rules

- The release is created as a **pre-release**, tagged at the commit of this repository the build used – so that commit must be pushed first (the script checks).
- A machine uploads only its own platform's files (`--clobber` replaces only its own earlier upload of the same name). It never deletes assets and never replaces another platform's file; `node-v<ver>-headers.tar.gz` is uploaded only if missing.
- Each machine uploads only `SHASUMS256-<platform>.txt` and its `.minisig` for its own files (format `<sha256> *<file>`, as Electron's `SHASUMS256.txt`). There is no shared, merged checksum file, so machines finishing at the same moment cannot overwrite each other. A re-publish from the same machine replaces only its own checksum file.
- Clearing the pre-release flag is the owner's call. It does not wait for Erfana's checks ([RELEASE.md § 5](RELEASE.md#5-promote)).

## 7. When something fails

Add `--no-upload` (`-NoUpload`) to every `--from` command that this table or a message of the scripts names: without it the run uploads by itself (§ 5, "Checks on the finished build").

| Symptom | Likely cause | What to do |
|---|---|---|
| `port.sh` `STEP\|…\|FAILED` | Upstream changed a file our series touches | See [UPDATE.md](UPDATE.md); do not hand-edit the build checkout |
| `sync` fails applying a patch in `patches/chromium` | One of our Chromium patches no longer fits this Chromium | Run `tools/port-check.sh <ref>` to see which; refresh it per UPDATE.md |
| `sync` fails with `<file>: already exists in working directory`; the next run says `Already in a conflict, i.e. (no branch)` | A file that one of our patches adds is still in `<root>/electron/src` as an untracked file, for example from tests by hand. `gclient sync --reset` and `--clean-out` do not delete it. The second message comes from the half-finished `git am` of the first run | An agent that runs a build prompt reports it after one retry, and repairs it only with the owner's yes. The repair (on Windows, run the `git` commands in Git Bash and write `<root>` as `/c/b`): export `GIT_CONFIG_GLOBAL=<root>/gitconfig-build`. `git -C <root>/electron/src status --porcelain` lists the leftover files with `??`; move each of them into a new folder in `.local/` of the clone, and keep their relative paths, so that no file replaces another. Then `git -C <root>/electron/src -c user.name=Qodeca -c user.email=noreply@qodeca.com am --abort` (without a name and an email it stops with `Committer identity unknown`). Close that shell, and run `--only sync` again (on Windows `-Only sync`, from a normal PowerShell 7 window). Check with `git -C <root>/electron/src status --porcelain`: no line may start with `??` |
| TypeScript step fails with "Undeclared dependencies to definition files" | A `node_modules` above the root | Move the root |
| Windows: sync fails on a missing file | Defender quarantined it | Exclude the root, re-run `--from sync --no-upload` |
| Windows: `checkout` stops with `Git Bash not found at …\ucrt64\bin\bash.exe` | The script was started from Git Bash. There, `git` is found in another folder of Git for Windows, and the script looks for `bash.exe` next to it | Start the script from a PowerShell 7 window |
| Windows: the script stands still in the test step, with no message and no new log lines | Text is marked in the window that runs the script | Remove the mark (§ 5, "The window and the session for the tests on Windows") |
| Windows: compile fails with error 206 or "file name too long" (`GetFullPathNameA`) | A path passed 260 characters; an ANSI tool ignores `LongPathsEnabled` | Move the build to a short real root such as `C:\b` and resume `-From build -NoUpload` (§ 3 Windows, long paths – moving an existing build) |
| Windows: preflight stops with "regenerate gen/ after moving a root" | Generated files still name the root the build was moved from | Delete the files it lists and resume (§ 3 Windows, long paths – moving an existing build, step 6) |
| Windows: TypeScript step fails with `ValueError: path is on mount 'C:', start on mount 'B:'` (`ts_library.py` / `validate_tsconfig.py`) | The build ran from a `subst` drive (or a junction); Chromium's tools resolve real paths | Use the real folder as the root – move the build to a short real root, not an alias (§ 3 Windows, long paths) |
| Link killed / out of memory | Too many parallel links | Re-run `--from build --no-upload`; if it repeats, set `ERFANA_BUILD_JOBS` (macOS and Linux) to a lower number, for example 14 on a 32 GB machine; on Windows, report it to the owner |
| The build stops with no failed step: near its end, `build.log` says `ninja: build stopped: interrupted by user.` (a table of times follows), and the output of the script says `Terminated` | Something stopped the process from outside. On 2026-12-26 (Linux) the build was a background task of an agent's session, and it stopped when that session ended | First search `build.log` for a line that starts with `FAILED`: it names a compile error. If there is none, start the same command again with `--from build --no-upload` and **without** `--clean-out`, detached: ninja goes on where it stopped (that day at step 48,395 of 49,015; the rest took 25 min). How to start it detached: § 6, "Useful options" |
| The computer was restarted during the `build` step | – | Start the same command again in the same build root, with the same options and `--from build --no-upload` (`-From build -NoUpload`), but **without** `--clean-out` (`-CleanOut`): that option empties the output folder again. Use it again only when the restart came while it was still deleting: then `main.log` of that run ends with the line about the deletion. After a restart in an earlier step, start from that step, and keep `--clean-out` if the first command had it, because nothing was deleted yet. How to start it detached: § 6, "Useful options". On Windows without a desktop, do not use `-From`: § 5 of the [Windows prompt](agent-prompts/windows-x64.md), "Without a desktop", has the steps. Done once, on 2026-12-26 on Windows: a normal restart at step 15,877 of 47,563, with the source tree unchanged after it. Not tried after a power cut |
| Linux: the log says `WARNING: no sleep lock`, often after `Failed to inhibit: Connection timed out`, `Method call timed out` or `Access denied` | The system did not give the sleep lock, so the machine can sleep and stop the build. A known cause on our Fedora 45 machine (2026-12-25): the desktop session is a remote one (`loginctl show-session <id> -p Remote` says `yes`). For such a session, the system wants an administrator password for `org.freedesktop.login1.inhibit-block-sleep`; nobody types it, and the request ends after 25 s. A session at the machine itself gets the lock without a password, by the system's default rules (not tried here). On 2026-12-26 the same machine gave the lock to the five short steps of part 1 and to the publish step, but not to the build and the two test runs. Why is not known, and nobody wrote down if the session was a remote one then ([issue #88](https://github.com/qodeca/erfana-engine/issues/88)) | The build itself can go on. Read the first lines of `main.log` of each run: a lock in one run says nothing about the next. Switch off automatic suspend until the build ends. On GNOME, `gsettings get org.gnome.settings-daemon.plugins.power sleep-inactive-ac-type` must say `'nothing'` (this is for mains power); if not, change it in the system settings, under Power. Do not suspend the machine by hand |
| `minisign signing failed` | Encrypted key without a password file | Set `ERFANA_MINISIGN_PASSWORD_FILE` |
| macOS: link fails with `ld64.lld: error: … Too many open files in system` | The whole system's file table is full (`sysctl kern.num_files` near `kern.maxfiles`). Seen with a long-running Colima/Docker VM that held about 218,000 files of shared `node_modules` | Find the holder with `lsof -n \| awk '{print $1" "$2}' \| sort \| uniq -c \| sort -rn \| head`; restart that VM when idle (`colima restart`), then resume `--from build --no-upload` |
| macOS: G7 fails with `got ''`, and `test.log` shows `dyld: Library not loaded: @rpath/Electron Framework.framework/Electron Framework` | An incremental relink of the framework (after a failed link, and also after a normal patch rebuild) leaves the bundle without its `Versions/Current` links, and ninja still sees the package step as done. The link step can also stop with `framework not found for -framework Electron Framework` (2026-12-25). The build step now deletes the stamp of that step itself | Should not happen any more. If it does: delete `out/Release/obj/electron/run_electron_framework_package.stamp` and resume `--from build --no-upload` |
| `minisign signing failed`, `publish.log` shows `<key>: No such file or directory` | The key is not at the default `.local/keys/erfana-electron-<platform>.key` of this clone | Set `ERFANA_MINISIGN_KEY` to the key's real path on this machine |
| `the signature does not verify against build/keys/<platform>.pub` | `ERFANA_MINISIGN_KEY` points at another machine's or an old key | Point it at this machine's key; never copy a key from another machine |
| `missing public key build/keys/<platform>.pub` | First build on this machine | Create the pair as in § 4 |
| Preflight stops with "this repository has local changes" and lists `electron/`, `scratch/`, `chromium-files/` or `electron-patches/` | Working folders that older versions of the `tools/` scripts made in the repository root. Git ignored them there until 2026-12-22; the scripts now use `.local/` | `chromium-files/` and `electron-patches/` are download caches: delete them. Then run `git -C electron worktree list`. If it lists more than `electron/` itself, an old git worktree depends on this clone: leave `electron/` and `scratch/` where they are and report it to the owner ([SDLC.md](../SDLC.md) § One folder, one branch, one pull request); preflight stays blocked until the owner decides. If not, move both folders into a new folder such as `.local/old-root/`. Delete them only with the owner's yes: they can hold local commits, changed files, stashes or a conflict solved by hand. Run preflight again |

## 8. Crash files: read a crash report

A crash report (a `.dmp` file) holds only addresses. The **crash files** (symbols) of the same build turn them into function names. They cannot be made again later: a new build has other IDs. Each build machine keeps the files of its own platform; the scripts never upload them and make one copy only.

**Where they are.** In `.local/crash-files/<tag>-<key platform>/` of the clone on the build machine. The key platform is the name of the key in `build/keys/`: `macos-arm64`, `linux-x64` or `windows-x64`, for example `.local/crash-files/v46.0.0-beta.6-erfana.2-macos-arm64/`. `BUILD-INFO-<platform>.json` uses Electron's names instead: `darwin-arm64`, `linux-x64`, `win32-x64`. `ERFANA_CRASH_FILES_DIR` (macOS, Linux) or `-SymbolsDir` (Windows) names another folder. When the name of a Mac pack ends in `-darwin-arm64`, change that end to `-macos-arm64` by hand: this was the name at first.

- The folder is outside the build root, so a new build or a drop of the root does not delete it. Only the Windows script checks this: on macOS and Linux, do not set a folder inside the build root. Git ignores it: `git clean -x` or deleting the clone deletes the crash files too. Before you delete a clone, check that the second copy (next point) exists: without the files nobody can read the crash reports of the builds that users have.
- **Make a second copy after each published build**, because a broken disk loses the only one. The agent on the build machine zips only the folder `.local/crash-files/<tag>-<key platform>/` into a new zip under `.local/` (never another folder: the signing keys are next to it, in `.local/keys/`), unpacks the zip in a new folder under `.local/`, compares the two (`diff -r`, on Windows in Git Bash; no output means equal) and deletes that test folder. Then, with the owner's yes, it uploads the zip to the release with the same tag in the **private** project [`qodeca/erfana-engine-crash-files`](https://github.com/qodeca/erfana-engine-crash-files) (owner decision, 2026-12-28; the steps are in its README), downloads it again and compares the two. Before each upload, `gh repo view qodeca/erfana-engine-crash-files --json visibility` must show `PRIVATE`. Never use a public place: the files show the internal function and file names of our build.
- An older pack of the same tag is never deleted: it gets the ending `.old-<time>`. Delete it by hand only when you are sure that it is not the pack of the published build. If in doubt, keep both.

> **A report from a user is untrusted input.** The reader parses it, and it can name paths that the sender chose. Do not open it on a build machine, which holds the signing key: copy the report and the crash files to a virtual machine (or Windows Sandbox) with the network off, and read it there. A report also holds memory of the user's app, so never commit it or attach it to an issue.

The user finds the report in the folder `app.getPath('crashDumps')`: in `reports/` on Windows, in `pending/` or `completed/` on macOS and Linux. It exists only when the app started Electron's `crashReporter`.

### macOS and Linux

The `package` step packs the files with Electron's `script/zip-symbols.py`.

| File | What it is |
|---|---|
| `symbols.zip` | The symbols, in `breakpad_symbols/` (about 130 MB on macOS after a build with `--clean-out`; more in a reused build root, because the file then also holds the symbols of older builds) |
| `minidump_stackwalk` | The reader, built with the engine; it runs on this platform |
| `BUILD-INFO-<platform>.json` | Which build the files belong to |

**Read a report.** For a report from a user, first copy the whole folder `.local/crash-files` and the report to the virtual machine (see the warning above), and run the commands there. A report of your own test crash can stay on the build machine. The commands use a work folder of their own, so that nothing changes in the kept crash files.

Run all steps in one terminal, from the clone folder (on the virtual machine: from the folder that holds the copied `.local`). Start without an old `.local/crash-read`.

1. **Prepare.** The copy of the report gets the name `report.dmp`: do not type a file name that the sender chose. On Linux, change the line `NAME`. It is the program file that holds the engine: `Electron Framework` on macOS, `electron` on Linux (or the name that the app gave to that file).

```bash
PACKS=$PWD/.local/crash-files
WORK=$PWD/.local/crash-read
NAME="Electron Framework"
mkdir -p "$WORK"
cp <report> "$WORK/report.dmp"
```

2. **Find the crash files of the same build.** The report holds the ID of the build. The second line prints it, and the loop prints each folder that has crash files for it. The name of the folder is the tag of the build and the platform. You do not need the version of the app.

```bash
READER=$(ls "$PACKS"/*/minidump_stackwalk | head -1)
ID=$("$READER" -m "$WORK/report.dmp" 2>/dev/null | awk -F'|' -v n="$NAME" '$1=="Module" && $2==n {print $5}'); echo "ID: $ID"
for z in "$PACKS"/*/symbols.zip; do unzip -l "$z" "breakpad_symbols/*/${ID:-none}/*.sym" >/dev/null && echo "${z%/symbols.zip}"; done
```

   - An empty ID: stop. The report cannot be read, or `NAME` is wrong. `"$READER" -m "$WORK/report.dmp"` shows the errors and, in its `Module` lines, the names of all program files.
   - No folder: we do not have the crash files of that build. Stop here; other crash files give no names.
   - More than one folder: each of them works, because a pack can also hold symbols of older builds. The build of the report is then the oldest of these tags.

3. **Read it.** Set `C` to a folder that the loop printed. Only the symbols of this build are unpacked (about 0.7 GB on macOS).

```bash
C="$PACKS/<tag>-<key platform>"
unzip -q "$C/symbols.zip" "breakpad_symbols/*/$ID/*" -d "$WORK"
"$C/minidump_stackwalk" "$WORK/report.dmp" "$WORK/breakpad_symbols" > "$WORK/report.txt" 2> "$WORK/reader.log"
grep -E '^Crash|\(crashed\)' "$WORK/report.txt"
awk '/\(crashed\)/ {p=1} p && /^$/ {exit} p' "$WORK/report.txt" | grep -E '^ ?[0-9]+  '
```

On Linux, when the app renamed `electron`, the lines show only an address such as `erfana + 0x6746464`, because the reader looks for symbols with the new name. Give them that name, then run the last three commands of step 3 again:

```bash
mkdir -p "$WORK/breakpad_symbols/$NAME/$ID"
ln -s "../../electron/$ID/electron.sym" "$WORK/breakpad_symbols/$NAME/$ID/$NAME.sym"
```

The line ` 0` names the function, the source file and the line. The lines after it are the calls that led there. Lines with only an address are normal: system libraries and JavaScript code have no names. A line after ` 0` can show an odd function name, because the compiler joins functions with the same code. When you are done, delete the work folder, because it holds memory of the app: `rm -r "$WORK"`.

**Checked:** macOS arm64 on 2026-12-22, `v46.0.0-beta.6-erfana.2`, a crash on purpose with `process.crash()`. The report read with the kept files says `0  Electron Framework!electron::ElectronBindings::Crash() [electron_bindings.cc : 121 + 0x4]`. On 2026-12-27 the test crash of `v46.0.0-beta.8-erfana.1` gave the same line, and only an address without the kept files. **Linux x64 on 2026-12-23, `v46.0.0-beta.7-erfana.0`:** the Linux machine called the step alone on an existing build; its report names `electron!electron::ElectronBindings::Crash()`, and `erfana!electron::ElectronBindings::Crash()` when the program file was renamed to `erfana`. On 2026-12-24 the step ran inside the full Linux build of `v46.0.0-beta.7-erfana.1`, and its test crash was read with the kept files. On 2026-12-26 a new agent session got only this § 8, the crash files of two builds and the report of the `v46.0.0-beta.8-erfana.1` test crash. It chose the right build and found the function, the file and the line. This § 8 shows the same three in its examples, so the proof is the output of the reader, with the build ID of that build.

### Windows

The `symbols` step keeps about 0.9 GB per build in `.local\crash-files\<tag>-windows-x64\`.

| File | What |
|---|---|
| `pdb.zip` | The PDB of each `.exe` and `.dll` in the Electron zip that we build. `cdb` and WinDbg read these. `electron_wer.dll` uses `crashpad_wer.dll.pdb` |
| `symbols.zip` | The Breakpad file of `electron.exe`, for tools such as `minidump_stackwalk` |
| `SYMBOLS-INFO.json` | The tag, and the sha256, PDB name and ID of each program file |

`d3dcompiler_47.dll` comes from Microsoft, so we have no PDB for it. The `symbols` step makes the pack in each build. The pack of the published build is the one whose `SYMBOLS-INFO.json` lists the sha256 of **every** `.exe` and `.dll` in the published Electron zip; `electron.exe` alone is not enough. A release without kept crash files cannot be published again once its output folder is gone: use a new `<n>`. For a build that is packaged already, and only while its output folder is still there: `pwsh -File build\build-windows.ps1 -Ref <ref> -Rev <n> -Only symbols`.

**Read a report.** All work happens in one new folder, `.local\crash-read`, that step 1 makes. It needs about 6 GB of free space. A report of your own test crash can stay on the build machine. For a report from a user, do all steps in the virtual machine or the sandbox (see the warning above), and never copy that report to the build machine. The sandbox has no network, so copy these from the build machine first: the whole folder `.local\crash-files`, the folder `C:\Program Files (x86)\Windows Kits\10\Debuggers\x64` ("Debugging Tools for Windows"), and the `electron-v<ver>-win32-x64.zip` of each release that the report can come from.

1. **Prepare.** The folder needs two things: the report with the name `report.dmp`, and a copy of the debugger with the name `x64`. Start in the clone folder (in the sandbox: in the folder that holds the copied `.local`), and write full paths. In the sandbox, `$Debugger` is the folder `x64` that you copied there:

```powershell
$Report = '<full path of the report>'
$Debugger = 'C:\Program Files (x86)\Windows Kits\10\Debuggers\x64'
if (Test-Path .local\crash-read) { 'Stop: delete the old .local\crash-read first' } else {
  New-Item -ItemType Directory .local\crash-read | Out-Null; Set-Location .local\crash-read
  Copy-Item -LiteralPath $Report report.dmp; Copy-Item $Debugger x64 -Recurse
}
```

2. **Find the crash files of the same build.** The ID of a program file is its GUID, then its age. The report holds it, and `SYMBOLS-INFO.json` lists it for each pack. These lines read it from the bytes of the report and open no other file. In PowerShell 5.1 or 7, in that folder; `$Packs` is the folder with the crash files:

```powershell
$Packs = "$PWD\..\crash-files"
$b = [IO.File]::ReadAllBytes("$PWD\report.dmp"); $t = [Text.Encoding]::GetEncoding(28591).GetString($b)
$m = [regex]::Match($t, '(?s)RSDS(.{16})(.{4})electron\.exe\.pdb\x00')
if (-not $m.Success) { 'no electron.exe ID in this report' } else {
  $ID = [guid]::new([byte[]]$b[($m.Index+4)..($m.Index+19)]).ToString('N').ToUpper() + [BitConverter]::ToUInt32($b, $m.Index+20).ToString('X'); "ID: $ID"
  Get-ChildItem "$Packs\*\SYMBOLS-INFO.json" | Where-Object { (Get-Content $_.FullName -Raw) -match "`"$ID`"" } | ForEach-Object DirectoryName
}
```

   - No folder: we do not have the crash files of that build. Stop here.
   - More than one folder (for example one with `.old-<time>`): each of them works.
   - The name of the folder is the tag of the build and the platform; the debugger shows only the Electron version.
   - The ID is the same when the app renamed `electron.exe`.

3. **Read it.** You need two more files, and the first line of the block copies them: `pdb.zip` from the folder (or one of the folders) that step 2 printed, and `electron-v<ver>-win32-x64.zip` of the same tag. The second one is in the GitHub release, and on the build machine in `<root>\release\<tag>\` (`<root>` is the build root, for example `C:\b`; `<ver>` is the tag without `v` and without `-erfana.<n>`). In PowerShell 5.1, unpacking can take more than 10 minutes; in PowerShell 7 the copy and the unpacking took 23 seconds on our build machine. In the work folder:

```powershell
Copy-Item '<folder of step 2>\pdb.zip' .; Copy-Item '<full path>\electron-v<ver>-win32-x64.zip' electron.zip
Expand-Archive pdb.zip pdb -Force; Expand-Archive electron.zip engine -Force
.\x64\cdb.exe -sins -sicv -y "$PWD\pdb" -i "$PWD\engine" -z "$PWD\report.dmp" -c '.ecxr; kn 30; lmvm electron; q'
```

`-sins` ignores the symbol paths in the environment, and `-sicv` ignores the PDB paths stored in the report. Read the output in this order:

   - **The `lmvm electron` block,** near the end. It must say `private pdb symbols`. When it says `export symbols`, the crash files are of another build, and the names in the stack are **wrong**, although they look real.
   - **The stack,** under `Call Site`, after about 60 lines of the debugger. Line `00` is the function that crashed.
   - **Harmless:** a few lines of the debugger after the block, and `Unable to verify checksum` for `electron.exe`, `ntdll.dll` or `KERNEL32.DLL`.
   - **When the app renamed `electron.exe`** (for example to `Erfana.exe`), the stack shows that name: write it in place of `electron` after `lmvm`. The rest of the command stays the same.

The debugger can open a program file at a path stored in the report, so a report from a user stays in the sandbox for this step too.

4. **Clean up.** Delete the work folder, because it holds memory of the app. From inside it, this goes back to the clone folder and deletes it: `Set-Location ..\..; Remove-Item -Recurse -Force .local\crash-read`.

**Checked:** Windows x64 on 2026-12-23, `v46.0.0-beta.6-erfana.1`, a crash on purpose with `process.crash()`: the report names `electron!electron::ElectronBindings::Crash`, and with crash files of another build it does not. The step ran alone on a finished build. On 2026-12-24 it ran inside the full build of `v46.0.0-beta.7-erfana.1`, and that test crash was read too. On 2026-12-28 a helper agent of the build session read the test crash of `v46.0.0-beta.8-erfana.1` with the text of this § 8, and the guide was made clearer after it. **Not run yet:** the commands inside a sandbox, and on Windows the copy and delete commands in the form above.
