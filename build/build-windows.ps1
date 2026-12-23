# Build Erfana's Electron for Windows x64, test it, sign its own SHASUMS256-<platform>.txt and upload.
#   pwsh -File build\build-windows.ps1 -Ref v46.0.0-beta.5 -Rev 1        (see BUILD.md)
#   pwsh -File build\build-windows.ps1 -Drop <old build root>            (delete a stale root and exit)
# Toolchain: Electron's packaged Windows toolchain by default (as stock Electron); -UseLocalVs uses the installed VS 2026.
# Same steps as build/lib/common.sh (macOS/Linux); keep the two in step. One difference: `symbols` is a step here, so that
# -Only symbols can pack a build that is packaged already; macOS and Linux keep the crash files inside `package`.
# Needs PowerShell 7 (pwsh): Windows PowerShell 5.1 turns native stderr into errors.
#Requires -Version 7.2
param(
  [string]$Ref = '',
  [ValidatePattern('^(\d+)?$')][string]$Rev = '',
  # Default C:\b: a short, real folder outside the clone (BUILD.md § 3 Windows, long paths).
  # Never the drive root, a subst drive or a junction; no node_modules in any parent.
  [string]$Root = $(if ($env:ERFANA_BUILD_ROOT) { $env:ERFANA_BUILD_ROOT } else { 'C:\b' }),
  [string]$Version = '',
  # Where the symbols step keeps the crash files, one folder per release tag and platform. Default:
  # .local\crash-files of this clone. Outside the build root, so that -CleanOut, -Drop or a deleted root
  # cannot take them (BUILD.md § 8).
  [string]$SymbolsDir = '',
  [ValidateSet('', 'preflight', 'tools', 'checkout', 'init', 'sync', 'build', 'package', 'symbols', 'test', 'publish')][string]$From = '',
  [ValidateSet('', 'preflight', 'tools', 'checkout', 'init', 'sync', 'build', 'package', 'symbols', 'test', 'publish')][string]$Only = '',
  [switch]$SkipTests,
  [switch]$SkipG3,
  [switch]$NoUpload,
  # Build with the installed Visual Studio 2026 instead of Electron's packaged Windows toolchain (the default).
  [switch]$UseLocalVs,
  # Delete the build output (out\Release) before the build step; the run must include the build step.
  [switch]$CleanOut,
  # Build with Electron's remote build cache (siso); stops if its token is missing or invalid.
  [switch]$RemoteCache,
  # Delete an old, stale build root (never the current one) and exit; -Ref/-Rev are not needed.
  [string]$Drop = ''
)
if (-not $Drop -and (-not $Ref -or -not $Rev)) { Write-Error 'need -Ref <electron ref> and -Rev <n> (or -Drop <old root>); see BUILD.md § 6'; exit 2 }
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $SymbolsDir) { $SymbolsDir = Join-Path $Repo '.local\crash-files' }
# .NET and PowerShell can have different current folders: make a relative path absolute once, here.
$SymbolsDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SymbolsDir)
$BuildToolsRepo = 'https://github.com/electron/build-tools.git'
$BuildToolsCommit = 'ed66b88160bda3f2297af1fbb610e505ee144e76'
$ElectronGit = 'https://github.com/electron/electron.git'
$GhRepo = 'qodeca/erfana-engine'
$Steps = 'preflight', 'tools', 'checkout', 'init', 'sync', 'build', 'package', 'symbols', 'test', 'publish'
$MinFreeGB = 200
$Plat = 'win32'; $Arch = 'x64'; $ZipOs = 'win'
$KeyPlat = 'windows-x64'   # names build\keys\<KeyPlat>.pub, the default key path and SHASUMS256-<KeyPlat>.txt

New-Item -ItemType Directory -Force -Path $Root | Out-Null
$Root = (Resolve-Path $Root).Path
# Long paths: some build tools call ANSI Win32 APIs (GetFullPathNameA, error 206) that stay limited to 260
# characters even with LongPathsEnabled, and Chromium's generated headers alone reach ~195 characters below src\.
# So the root must be short (preflight: <root>\electron\src\ at most 40 characters) and real: Chromium's
# tools/typescript/ts_library.py calls os.path.realpath and tsc/node resolve real paths, so a subst drive or a
# junction as the root fails ("path is on mount 'C:', start on mount 'B:'"). Preflight refuses both.
Add-Type -Namespace ErfanaBuild -Name RealPath -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr sa, uint disposition, uint flags, IntPtr template);
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
static extern uint GetFinalPathNameByHandleW(Microsoft.Win32.SafeHandles.SafeFileHandle h, System.Text.StringBuilder buf, uint size, uint flags);
public static string Get(string path) {
  // FILE_SHARE_READ|WRITE|DELETE, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS (needed to open a directory)
  using (var h = CreateFileW(path, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero)) {
    if (h.IsInvalid) { return null; }
    var sb = new System.Text.StringBuilder(32768);
    uint n = GetFinalPathNameByHandleW(h, sb, (uint)sb.Capacity, 0);
    if (n == 0 || n >= sb.Capacity) { return null; }
    var r = sb.ToString();
    if (r.StartsWith(@"\\?\UNC\")) { return @"\\" + r.Substring(8); }
    if (r.StartsWith(@"\\?\")) { return r.Substring(4); }
    return r;
  }
}
'@
Add-Type -Namespace ErfanaBuild -Name Power -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern uint SetThreadExecutionState(uint esFlags);
'@
$GclientRoot = Join-Path $Root 'electron'
$Src = Join-Path $GclientRoot 'src'
$EDir = Join-Path $Src 'electron'
$BT = Join-Path $Root 'build-tools'
$OutName = 'Release'
$Out = Join-Path $Src "out\$OutName"
$State = Join-Path $Root 'state'; New-Item -ItemType Directory -Force -Path $State | Out-Null
# Each build machine signs with its own key; the secret key never leaves the machine. The default file name
# keeps the repo's old name (erfana-electron-…): the keys already on the build machines are named so.
$MinisignKey = if ($env:ERFANA_MINISIGN_KEY) { $env:ERFANA_MINISIGN_KEY } else { Join-Path $Repo ".local\keys\erfana-electron-$KeyPlat.key" }
$MinisignPub = Join-Path $Repo "build\keys\$KeyPlat.pub"
$Sums = "SHASUMS256-$KeyPlat.txt"
$LogDir = if ($Drop) { Join-Path $Root ("logs\{0}-drop" -f (Get-Date -Format 'yyyyMMdd-HHmmss')) } else { Join-Path $Root ("logs\{0}-{1}-erfana.{2}" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), ($Ref -replace '[\\/]', '_'), $Rev) }
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$env:GIT_CACHE_PATH = Join-Path $Root 'git-cache'
# Toolchain. Default: Electron's packaged Windows toolchain, as stock Electron builds use. build-tools
# (src/utils/depot-tools.ts platformOpts) sets DEPOT_TOOLS_WIN_TOOLCHAIN=1 and a download base URL on Windows
# unless ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN=0, so setting only DEPOT_TOOLS_WIN_TOOLCHAIN=0 here has no effect.
# -UseLocalVs sets both to 0: depot_tools then uses the installed Visual Studio 2026 found below.
$ToolchainMode = if ($UseLocalVs) { 'local' } else { 'packaged' }
if ($UseLocalVs) {
  $env:ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN = '0'
  $env:DEPOT_TOOLS_WIN_TOOLCHAIN = '0'
} else {
  foreach ($v in 'ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN', 'DEPOT_TOOLS_WIN_TOOLCHAIN') { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
}
# Installed Visual Studio / Build Tools 2026: required with -UseLocalVs (depot_tools finds it through
# vs2026_install), only reported otherwise.
$VsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$VsInfo = $null
if ($env:vs2026_install -and (Test-Path "$env:vs2026_install\VC\Tools\MSVC") -and (Test-Path $VsWhere)) {
  $VsInfo = & $VsWhere -path $env:vs2026_install -format json | ConvertFrom-Json | Select-Object -First 1   # explicit choice wins
} elseif (Test-Path $VsWhere) {
  # Any edition: Community/Professional/Enterprise 2026 or Build Tools 2026
  $VsInfo = & $VsWhere -products * -version '[18.0,19.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 Microsoft.VisualStudio.Component.VC.ATLMFC -format json | ConvertFrom-Json | Select-Object -First 1
  if ($VsInfo -and $UseLocalVs) { $env:vs2026_install = $VsInfo.installationPath }
}

# build-tools (pinned) requires branch.autosetuprebase=always in the *global* git config and recommends
# core.fscache/core.preloadindex. Rather than change the user's real global config, every step runs with
# GIT_CONFIG_GLOBAL pointing at <root>\gitconfig-build: it includes the user's own global config (identity
# and credential helpers keep working) and adds the build's settings. The user's ~\.gitconfig is never written.
$BuildGitConfig = Join-Path $Root 'gitconfig-build'
if ($env:GIT_CONFIG_GLOBAL -and $env:GIT_CONFIG_GLOBAL -ne $BuildGitConfig) { $env:ERFANA_USER_GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL }
function Write-BuildGitConfig {
  Set-Content -Path $BuildGitConfig -Value '' -NoNewline
  $xdg = if ($env:XDG_CONFIG_HOME) { Join-Path $env:XDG_CONFIG_HOME 'git\config' } else { Join-Path $HOME '.config\git\config' }
  foreach ($src in @($env:ERFANA_USER_GIT_CONFIG_GLOBAL, $xdg, (Join-Path $HOME '.gitconfig'))) {
    if ($src -and (Test-Path -PathType Leaf $src) -and $src -ne $BuildGitConfig) { & git config --file $BuildGitConfig --add include.path ($src -replace '\\', '/') }
  }
  foreach ($kv in @(@('core.autocrlf', 'false'), @('core.filemode', 'false'), @('core.longpaths', 'true'),
                    @('branch.autosetuprebase', 'always'), @('core.fscache', 'true'), @('core.preloadindex', 'true'))) {
    & git config --file $BuildGitConfig $kv[0] $kv[1]
  }
}

function Log([string]$m) { $l = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m; Write-Host $l; Add-Content -Path "$LogDir\main.log" -Value $l }
function Die([string]$m) { Log "FAILED: $m"; Log "Logs: $LogDir"; Write-Report; exit 1 }
# Run a native command, full output to <name>.log; on failure show the tail. Returns $true/$false.
function Run([string]$name, [string]$exe, [string[]]$argv, [string]$cwd = $Root) {
  Log "RUN ($name): $exe $($argv -join ' ')"
  Push-Location $cwd
  try { & $exe @argv *>> "$LogDir\$name.log"; $rc = $LASTEXITCODE } finally { Pop-Location }
  if ($rc -ne 0) { Get-Content "$LogDir\$name.log" -Tail 40 | Tee-Object -FilePath "$LogDir\main.log" -Append | Out-Host }
  return ($rc -eq 0)
}
# build-tools does not work well in PowerShell (its README); run `e` through cmd.
function E([string]$name, [string[]]$argv) { return (Run $name 'cmd.exe' (@('/d', '/c', 'node', "$BT\src\e") + $argv)) }

function Find-NodeModulesAncestor([string]$dir) {
  $d = (Resolve-Path $dir).Path
  while ($d) { if (Test-Path (Join-Path $d 'node_modules')) { return (Join-Path $d 'node_modules') }; $p = Split-Path $d -Parent; if ($p -eq $d) { break }; $d = $p }
  return $null
}
function Electron-Version { if ($script:Version) { return $script:Version }; $f = "$State\version"; if (Test-Path $f) { return (Get-Content $f -Raw).Trim() }; return $null }
function Tag-Name { "v$(Electron-Version)-erfana.$Rev" }
function Stage-Dir { Join-Path $Root "release\$(Tag-Name)" }
function Sha256([string]$f) { (Get-FileHash -Algorithm SHA256 -LiteralPath $f).Hash.ToLower() }

# The root must be a short, real folder (see "Long paths" above). Runs in preflight and, when a run skips
# preflight (-From/-Only), before its first step.
function Assert-RootPath {
  $real = [ErfanaBuild.RealPath]::Get($Root)
  if (-not $real) { Die "cannot resolve the real path of the root $Root" }
  if ($real.TrimEnd('\') -ne $Root.TrimEnd('\')) { Die "the root $Root is a subst drive or goes through a junction or link (real path: $real). Chromium's TypeScript steps (tools/typescript/ts_library.py) resolve real paths and fail with 'path is on mount ...'. Pass the real folder as -Root, or move the build to a short real folder (BUILD.md § 3 Windows, long paths)" }
  if ((Split-Path $Root -Parent) -eq $null -or $Root -match '^[A-Za-z]:\\?$') { Die 'do not build in a drive root; use the default C:\b or another short folder' }
  # Generated Blink headers reach ~195 characters below src\ and some tools are limited to 260.
  $srcPrefix = "$Src\"
  if ($srcPrefix.Length -gt 40) { Die "the source path $srcPrefix is $($srcPrefix.Length) characters (limit 40): Chromium's generated paths would pass 260 characters, which some build tools cannot open even with LongPathsEnabled. Use a short real root such as the default C:\b (-Root <dir>); to keep an existing build, move it (BUILD.md § 3 Windows, long paths)" }
}

# An existing build-tools config whose root differs (the build was moved): back it up and change only its root
# and GIT_CACHE_PATH, so the existing checkout is reused without `e init`. Runs in init and before a -From/-Only run.
function Update-EvmRoot {
  $cfg = "$BT\configs\evm.erfana-release.json"
  if (-not (Test-Path $cfg)) { return $false }
  $c = Get-Content $cfg -Raw | ConvertFrom-Json
  if (-not ($c.PSObject.Properties['root'] -and $c.root) -or $c.root.TrimEnd('\') -eq $GclientRoot.TrimEnd('\')) { return $false }
  $bak = "$cfg.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
  Copy-Item $cfg $bak
  $old = $c.root
  $c.root = $GclientRoot
  if ($c.PSObject.Properties['env'] -and $c.env) { $c.env | Add-Member -Force -NotePropertyName GIT_CACHE_PATH -NotePropertyValue $env:GIT_CACHE_PATH }
  [IO.File]::WriteAllText($cfg, ($c | ConvertTo-Json -Depth 10))
  Log "build-tools config root: $old -> $GclientRoot (backup $bak); e init not re-run"
  if (-not (E 'init' @('use', 'erfana-release'))) { Die 'e use erfana-release' }
  return $true
}

# After a root move, generated files whose action does not re-run keep the old absolute root: grit's
# ui_unscaled_resources.rc (+ .d, .d.stamp) did (ninja sees the same relative command line), and the build then
# failed on ui_unscaled_resources.res. The old roots are the build-tools config's root and the roots in its
# backups (Update-EvmRoot). Runs in preflight and before a -From/-Only run that reaches the build step.
function Assert-GenPaths {
  $gen = Join-Path $Out 'gen'
  if (-not (Test-Path $gen)) { return }
  $here = $GclientRoot.TrimEnd('\')
  $old = @(Get-ChildItem -Path "$BT\configs" -Filter 'evm.erfana-release.json*' -File -ErrorAction SilentlyContinue | ForEach-Object {
      $f = $_.FullName; $c = $null
      try { $c = Get-Content $f -Raw | ConvertFrom-Json } catch { Log "WARNING: gen check cannot read $f – $($_.Exception.Message)" }
      if ($c -and $c.PSObject.Properties['root'] -and $c.root) { $c.root.TrimEnd('\') }
    } | Where-Object { $_ -ne $here -and -not $here.StartsWith("$_\", [StringComparison]::OrdinalIgnoreCase) } | Select-Object -Unique)
  if ($old.Count -eq 0) { return }
  # .rc files escape backslashes; depfiles may use forward slashes.
  $needles = @($old | ForEach-Object { $_; ($_ -replace '\\', '\\'); ($_ -replace '\\', '/') } | Select-Object -Unique)
  $hits = @(Get-ChildItem -Path $gen -Recurse -File -Include '*.rc', '*.d', '*.stamp' -ErrorAction SilentlyContinue |
      Select-String -SimpleMatch -List -Pattern $needles | ForEach-Object { $_.Path })
  if ($hits.Count -eq 0) { Log "gen check OK: no generated .rc/.d file names an old root ($($old -join ', '))"; return }
  $hits | Add-Content "$LogDir\main.log"
  $shown = ($hits | Select-Object -First 10) -join '; '
  Die "regenerate gen/ after moving a root: $($hits.Count) generated file(s) under $gen still name the old root $($old -join ', ') (their build actions do not re-run, so the build fails, e.g. on ui_unscaled_resources.res). Delete these files so the build re-creates them, then resume (full list in main.log): $shown"
}

# ---- release guards (BUILD.md § 6 Guards; forced-failure tests: bash build/tests/run.sh) ----
# 1. A build comes from a clean checkout of a pushed commit of this repository: no local change (tracked or
#    untracked, ignored files aside) and HEAD on a remote branch or a pushed tag.
function Assert-SourcePushed([string]$repo) {
  if ($env:ERFANA_ALLOW_DIRTY_SOURCE -eq '1') { Log "WARNING: ERFANA_ALLOW_DIRTY_SOURCE=1 – clean-and-pushed check of $repo skipped"; return }
  $dirty = @(& git -C $repo status --porcelain); if ($LASTEXITCODE -ne 0) { Die "git status failed in $repo" }
  if ($dirty.Count -gt 0) { Die "this repository has local changes; a build must come from a clean checkout of a pushed commit – commit and push, or discard them: $(($dirty | Select-Object -First 5) -join '; ')" }
  & git -C $repo fetch -q origin; if ($LASTEXITCODE -ne 0) { Die "cannot fetch origin in $repo" }
  $head = (& git -C $repo rev-parse HEAD)
  if (@(& git -C $repo branch -r --contains $head).Count -gt 0) { return }
  if (@(& git -C $repo ls-remote --tags origin | ForEach-Object { ($_ -split '\s+')[0] }) -contains $head) { return }
  Die "commit $head of this repository is not on GitHub (no remote branch or tag holds it); push it first – a build must come from a pushed commit"
}
# 1. The Electron base commit must come from upstream: on a remote branch, or exactly the commit of the upstream tag -Ref names.
function Assert-ElectronUpstream([string]$edir, [string]$ref, [string]$base) {
  $t = @(& git -C $edir ls-remote origin "refs/tags/$ref^{}" "refs/tags/$ref" 2>$null | ForEach-Object { ($_ -split '\s+')[0] }) | Select-Object -Last 1
  if ($t -and $t -eq $base) { return }
  if (@(& git -C $edir branch -r --contains $base 2>$null).Count -gt 0) { return }
  Die "Electron commit $base ($ref) is not on an upstream branch or tag; build only from a pushed upstream ref"
}
# 8. The version text: -Version, or the exact upstream v* tag at the base commit. A ref past a tag needs -Version
#    (9001cc02 was labelled 46.0.0-beta.6 by "nearest tag" though it is 6 commits past v46.0.0-beta.6).
function Resolve-Version([string]$edir, [string]$base) {
  if ($script:Version) { return $script:Version }
  $exact = (& git -C $edir describe --tags --exact-match --match 'v[0-9]*' --exclude '*-erfana.*' $base 2>$null)
  if ($LASTEXITCODE -eq 0 -and $exact) { return ($exact -replace '^v', '') }
  $near = (& git -C $edir describe --tags --match 'v[0-9]*' --exclude '*-erfana.*' $base 2>$null)
  Die "-Ref $Ref ($base) is not exactly an upstream v* tag (git describe: $(if ($near) { $near } else { 'none' })); pass -Version <x.y.z> explicitly"
}
# 2. BUILD-INFO is written only by the package step: its sha256 goes to state, and publish refuses a file that differs.
function BuildInfo-HashFile { Join-Path $State "build-info-$(Tag-Name)-$Plat-$Arch.sha256" }
function Save-BuildInfoHash([string]$file, [string]$hashFile) { Set-Content -Path $hashFile -Value (Sha256 $file) -NoNewline }
function Assert-BuildInfoHash([string]$file, [string]$hashFile) {
  if (-not (Test-Path -PathType Leaf $file)) { Die "missing $file – run -From package" }
  if (-not (Test-Path -PathType Leaf $hashFile)) { Die "no recorded hash for $(Split-Path $file -Leaf) ($hashFile) – BUILD-INFO is written only by the package step; run -From package" }
  if ((Sha256 $file) -ne (Get-Content $hashFile -Raw).Trim()) { Die "$(Split-Path $file -Leaf) differs from the file the package step wrote (hand-edited?) – BUILD-INFO is written only by the script; run -From package" }
}
# 3. Publish never touches a promoted release (one that is no longer a pre-release): no --clobber there.
function Assert-PreRelease([string]$tag) {
  $pre = (& gh release view $tag -R $GhRepo --json isPrerelease -q .isPrerelease 2>$null)
  if ($LASTEXITCODE -ne 0) { return }   # no release yet
  if ("$pre".Trim() -ne 'true') { Die "release $tag is promoted (not a pre-release); publish never uploads to or replaces files on a promoted release" }
}
# 4. Licence notices: the Electron zip must hold Chromium's real credits (LICENSES.chromium.html, generated by
#    licenses.py), not a missing, empty or stub file. A full Chromium build lists ~500 products.
$LicenceMinProducts = 100
function Get-LicenceProducts([string]$zip) { # how many products LICENSES.chromium.html in the zip lists (0 when missing)
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $n = 0
  $z = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    $entry = $z.GetEntry('LICENSES.chromium.html')
    if ($entry) { $r = New-Object IO.StreamReader($entry.Open()); try { $n = ([regex]::Matches($r.ReadToEnd(), '<div class="product">')).Count } finally { $r.Dispose() } }
  } finally { $z.Dispose() }
  return $n
}
function Assert-LicenceNotices([string]$zip) {
  $n = Get-LicenceProducts $zip
  if ($n -lt $LicenceMinProducts) { Die "$(Split-Path $zip -Leaf): LICENSES.chromium.html is missing, empty or not Chromium's real credits ($n products, need >= $LicenceMinProducts); do not publish a build without its licence notices" }
}
# 5. -CleanOut deletes the build output, so it is allowed only in a run that includes the build step.
function Assert-CleanOut {
  if (-not $CleanOut) { return }
  $b = $Steps.IndexOf('build')
  if ($Only) { if ($Only -eq 'build') { return } }
  elseif (-not $From -or $Steps.IndexOf($From) -le $b) { return }
  Die "-CleanOut deletes $Out and is allowed only in a run that includes the build step"
}
# 5. -Drop deletes an old build root: a real folder (no link or junction) that looks like a build root, never the
#    current root, this repository, the home folder or anything that contains them.
function Remove-StaleRoot([string]$dir) {
  if (-not (Test-Path -PathType Container $dir)) { Die "-Drop: $dir does not exist" }
  $given = (Resolve-Path $dir).Path.TrimEnd('\')
  # No link or junction anywhere on the path, and no subst drive (the real drive differs). Short 8.3 names are fine.
  for ($p = $given; $p; $p = Split-Path $p -Parent) {
    if ((Get-Item -Force $p).Attributes -band [IO.FileAttributes]::ReparsePoint) { Die "-Drop: $p is a link or junction; pass the real folder" }
  }
  $full = [ErfanaBuild.RealPath]::Get($given)
  if (-not $full) { Die "-Drop: cannot resolve the real path of $dir" }
  $full = $full.TrimEnd('\')
  if ($full.Substring(0, 2) -ne $given.Substring(0, 2)) { Die "-Drop: $dir is on a subst drive (real path: $full); pass the real folder" }
  if ($full -match '^[A-Za-z]:$') { Die "-Drop: refusing to delete a drive root" }
  $rootReal = ([ErfanaBuild.RealPath]::Get($Root) ?? $Root).TrimEnd('\')
  foreach ($p in @($rootReal, $Repo, $HOME)) {
    $p = ([ErfanaBuild.RealPath]::Get($p) ?? $p).TrimEnd('\')
    if ("$p\".StartsWith("$full\", [StringComparison]::OrdinalIgnoreCase)) { Die "-Drop: $full is (or holds) the current build root, this repository or the home folder" }
  }
  if ("$full\".StartsWith("$rootReal\", [StringComparison]::OrdinalIgnoreCase)) { Die "-Drop: $full is inside the current build root $Root" }
  if (-not ((Test-Path -PathType Leaf "$full\electron\.gclient") -or (Test-Path -PathType Container "$full\electron\src\out"))) { Die "-Drop: $full does not look like a build root (no electron\.gclient or electron\src\out)" }
  Log "dropping stale build root $full"
  # cmd's rd removes junctions inside the tree without following them, and copes with long paths better than Remove-Item.
  & cmd.exe /d /c rd /s /q "$full"
  if (Test-Path $full) { Die "-Drop: could not delete all of $full" }
  Log "dropped $full"
}
# 6. Keep the machine awake for the whole run: ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED.
#    A pwsh hex literal 0x80000003 is a negative Int32, so the flags are written as [uint32]2147483651.
#    SetThreadExecutionState returns the previous state, 0 on failure.
$script:SetExecState = { param([uint32]$flags) [ErfanaBuild.Power]::SetThreadExecutionState($flags) }
function Set-KeepAwake {
  $r = & $script:SetExecState ([uint32]2147483651)
  if (-not $r -or [uint32]$r -eq 0) { Die 'SetThreadExecutionState failed (returned 0) – Windows could sleep during the build' }
  Log ('keep-awake: SetThreadExecutionState(0x80000003) OK (previous state 0x{0:x8})' -f [uint32]$r)
}
# 7. -RemoteCache: the build-tools config must use siso and the RBE credential helper must report a valid token;
#    otherwise stop instead of quietly building without the cache. Without the switch the build is local.
function Assert-RemoteCache {
  $want = if ($RemoteCache) { 'siso' } else { 'none' }
  if ($RemoteCache -and $UseLocalVs) { Die '-RemoteCache cannot be used with -UseLocalVs: build-tools turns remote execution off when ELECTRON_DEPOT_TOOLS_WIN_TOOLCHAIN=0' }
  $cfg = "$BT\configs\evm.erfana-release.json"
  $c = $null; try { $c = Get-Content $cfg -Raw | ConvertFrom-Json } catch { Die "cannot read $cfg" }
  $mode = if ($c.PSObject.Properties['remoteBuild']) { $c.remoteBuild } else { '' }
  if ($mode -ne $want) { Die "build-tools config remoteBuild is '$mode' but this run wants '$want' (-RemoteCache $(if ($RemoteCache) { 'given' } else { 'not given' })); run -From init" }
  if ($RemoteCache) {
    if (-not (E 'build' @('d', 'rbe', 'status'))) { Die "-RemoteCache: the build cache token is missing or invalid (e d rbe status failed); run: node $BT\src\e d rbe login" }
    Log 'remote cache: on (siso, token valid)'
  } else { Log 'remote cache: off (-RemoteCache not given) – local build' }
}
# 9. The patched Electron tree hash, recorded next to the commit: the commit differs per machine (commit dates), the tree must not.
function Assert-PatchedTree { if (-not (Test-Path "$State\electron-head-tree") -or -not (Get-Content "$State\electron-head-tree" -Raw)) { Die "no patched tree hash in $State\electron-head-tree – run -From checkout" } }
# 10. Source tag (PLAN E8): the patched Electron commit carries the release tag, and the tag's tree must equal BUILD-INFO's
#     electron_patched_tree. A tag another platform pushed first is checked by its tree, not by its commit.
#     $SourceGit is empty until the owner names the source fork: the tag is then made and checked locally but not pushed.
$SourceGit = $env:ERFANA_SOURCE_GIT
function Assert-SourceTagTree([string]$dir, [string]$ref, [string]$bi) {
  $want = ''
  try { $want = [string](Get-Content $bi -Raw | ConvertFrom-Json).electron_patched_tree } catch { }
  if (-not $want) { Die "$bi has no electron_patched_tree – cannot check the source tag" }
  $got = (& git -C $dir rev-parse --verify -q "$ref^{tree}" 2>$null)
  if ($LASTEXITCODE -ne 0 -or -not $got) { Die "source tag $ref does not exist in $dir" }
  if ($got -ne $want) { Die "source tag $ref has tree $got but BUILD-INFO says $want – the tag does not hold the source that was built" }
}
function Publish-SourceTag([string]$tag, [string]$bi) {
  & git -C $EDir rev-parse --verify -q "refs/tags/$tag" *> $null
  if ($LASTEXITCODE -ne 0) {
    & git -C $EDir -c tag.gpgSign=false tag $tag (Get-Content "$State\electron-head" -Raw).Trim()
    if ($LASTEXITCODE -ne 0) { Die "cannot make the source tag $tag in $EDir" }
  }
  Assert-SourceTagTree $EDir "refs/tags/$tag" $bi
  if (-not $SourceGit) { Log "source tag ${tag}: made and checked locally, not pushed (no source fork set: ERFANA_SOURCE_GIT, PLAN E8)"; return }
  & git -C $EDir ls-remote --exit-code --tags $SourceGit "refs/tags/$tag" *> $null
  if ($LASTEXITCODE -eq 0) {
    & git -C $EDir fetch -q $SourceGit "+refs/tags/${tag}:refs/erfana/source-tag"
    if ($LASTEXITCODE -ne 0) { Die "cannot fetch the source tag $tag from $SourceGit" }
    Assert-SourceTagTree $EDir 'refs/erfana/source-tag' $bi
    Log "source tag ${tag}: already on $SourceGit with the same tree"
  } else {
    & git -C $EDir push $SourceGit "refs/tags/${tag}:refs/tags/$tag" *>> "$LogDir\publish.log"
    if ($LASTEXITCODE -ne 0) { Die "cannot push the source tag $tag to $SourceGit" }
    Log "source tag ${tag}: pushed to $SourceGit"
  }
}

function Step-Preflight {
  foreach ($d in @($Root, (Get-Location).Path)) {
    $hit = Find-NodeModulesAncestor $d
    if ($hit) { Die "$d sits under a folder with $hit – Chromium's TypeScript steps would pick it up. Use a root outside any JavaScript project." }
  }
  foreach ($t in 'git', 'node', 'python', 'curl.exe') { if (-not (Get-Command $t -ErrorAction SilentlyContinue)) { Die "missing tool: $t" } }
  & node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a===22&&b>=18)?0:1)'
  if ($LASTEXITCODE -ne 0) { Die "Node $(node -v) is too old; need 22.18 or newer" }
  Assert-RootPath
  Assert-GenPaths
  $drive = (Get-Item $Root).PSDrive
  $free = [int]($drive.Free / 1GB)
  if ($free -lt $MinFreeGB -and -not (Test-Path "$Src\out")) { Die "only $free GB free on $($drive.Name):; need $MinFreeGB GB for a first build" }
  if ((Get-Volume -DriveLetter $drive.Name).FileSystem -ne 'NTFS') { Die "the build drive must be NTFS" }
  # Installed Visual Studio 2026 (18.x) or Build Tools 2026, toolset v145 (Chromium 160 build/vs_toolchain.py),
  # Windows SDK and Debugging Tools: hard requirements with -UseLocalVs; with the packaged toolchain (default)
  # the sync downloads all of them, so a gap here is only a warning.
  $problems = @()
  if (-not (Test-Path $VsWhere)) { $problems += 'Visual Studio is not installed (vswhere.exe not found)' }
  elseif (-not $VsInfo) { $problems += 'Visual Studio 2026 (Community or other edition) or Build Tools 2026, 18.x, with "Desktop development with C++" and "C++ ATL/MFC" not found; set vs2026_install=<install path> to pick one' }
  $vs = if ($VsInfo) { $VsInfo.installationVersion } else { 'none' }
  $sdk = "${env:ProgramFiles(x86)}\Windows Kits\10\Include\10.0.28000.0"
  if (-not (Test-Path $sdk)) { $problems += 'Windows 11 SDK 10.0.28000.x is missing (Visual Studio Installer > Individual components)' }
  $cdb = "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe"
  if (-not (Test-Path $cdb)) { $problems += 'SDK "Debugging Tools for Windows" missing (Apps > Windows Software Development Kit > Modify)' }
  else {
    $dbgVer = [version](Get-Item $cdb).VersionInfo.ProductVersion
    if ($dbgVer -lt [version]'10.0.26100.3323') { $problems += "Debugging Tools $dbgVer is too old; need 10.0.26100.3323 or newer" }
  }
  foreach ($p in $problems) {
    if ($UseLocalVs) { Die "$p (BUILD.md § Windows; needed with -UseLocalVs)" }
    Log "WARNING: $p – not needed with the packaged toolchain (default); needed only with -UseLocalVs"
  }
  # build-tools requires these in the global git config; the script never writes the user's real one (see Write-BuildGitConfig).
  Write-BuildGitConfig
  if ((& git config --global branch.autosetuprebase) -ne 'always') { Die "build git config $env:GIT_CONFIG_GLOBAL is not in effect" }
  Log "build-only git config $env:GIT_CONFIG_GLOBAL"
  & git -C $Repo config core.autocrlf false; & git -C $Repo config core.longpaths true
  if (-not $NoUpload) {
    foreach ($t in 'gh', 'minisign') { if (-not (Get-Command $t -ErrorAction SilentlyContinue)) { Die "missing tool: $t" } }
    & gh auth status *> $null; if ($LASTEXITCODE -ne 0) { Die 'gh is not logged in (run: gh auth login)' }
    if (-not (Test-Path -PathType Leaf $MinisignKey)) { Die "no minisign secret key at $MinisignKey (set ERFANA_MINISIGN_KEY; see BUILD.md § 4 Signing keys)" }
    if (-not (Test-Path -PathType Leaf $MinisignPub)) { Die "missing public key build\keys\$KeyPlat.pub (BUILD.md § 4 Signing keys)" }
  }
  Assert-SourcePushed $Repo
  Log "preflight OK: node $(node -v), toolchain $ToolchainMode, installed VS $vs, $free GB free, root $Root"
}

function Step-Tools {
  if (-not (Test-Path "$BT\.git")) { if (-not (Run 'tools' 'git' @('clone', '-q', $BuildToolsRepo, $BT))) { Die 'clone build-tools' } }
  Run 'tools' 'git' @('-C', $BT, 'fetch', '-q', 'origin') | Out-Null
  if (-not (Run 'tools' 'git' @('-C', $BT, 'checkout', '-q', '-f', $BuildToolsCommit))) { Die "checkout build-tools $BuildToolsCommit" }
  if (-not (Run 'tools' 'cmd.exe' @('/d', '/c', 'npx', '--yes', 'yarn@1.22.22', 'install', '--frozen-lockfile') $BT)) { Die 'build-tools install' }
  E 'tools' @('auto-update', 'disable') | Out-Null
  Log "build-tools at $BuildToolsCommit"
}

function Step-Checkout {
  if (-not (Test-Path "$EDir\.git")) { New-Item -ItemType Directory -Force -Path $Src | Out-Null; if (-not (Run 'checkout' 'git' @('clone', '-c', 'core.autocrlf=false', '-c', 'core.longpaths=true', $ElectronGit, $EDir))) { Die 'clone electron' } }
  & git -C $EDir config core.autocrlf false; & git -C $EDir config core.longpaths true
  if (-not (Run 'checkout' 'git' @('-C', $EDir, 'fetch', '--tags', 'origin'))) { Die 'fetch electron' }
  $base = (& git -C $EDir rev-parse --verify -q "$Ref^{commit}"); if (-not $base) { $base = (& git -C $EDir rev-parse --verify -q "origin/$Ref^{commit}") }
  if (-not $base) { Die "unknown Electron ref $Ref" }
  Assert-ElectronUpstream $EDir $Ref $base
  & git -C $EDir cherry-pick --abort *> $null
  if (-not (Run 'checkout' 'git' @('-C', $EDir, 'checkout', '-q', '-f', '-B', 'erfana-build', $base))) { Die "checkout $base" }
  & git -C $EDir clean -q -fd -e node_modules
  $script:Version = Resolve-Version $EDir $base
  Set-Content -Path "$State\version" -Value $script:Version -NoNewline
  # tools/port.sh is bash: run it with Git for Windows' bash, with a python3 shim.
  $bash = Join-Path (Split-Path (Split-Path (Get-Command git).Source -Parent) -Parent) 'bin\bash.exe'
  if (-not (Test-Path $bash)) { Die "Git Bash not found at $bash" }
  $shim = Join-Path $Root 'shim'; New-Item -ItemType Directory -Force -Path $shim | Out-Null
  [IO.File]::WriteAllText("$shim\python3", "#!/bin/sh`nexec python `"`$@`"`n")
  $env:PATH = "$shim;$env:PATH"
  $wt = ($EDir -replace '\\', '/')
  if (-not (Run 'port' $bash @("$Repo/tools/port.sh", $wt))) { Die "the patch series does not apply to $Ref – see $LogDir\port.log and UPDATE.md" }
  Set-Content -Path "$State\electron-head" -Value (& git -C $EDir rev-parse HEAD) -NoNewline
  Set-Content -Path "$State\electron-base" -Value $base -NoNewline
  Set-Content -Path "$State\electron-head-tree" -Value (& git -C $EDir rev-parse 'HEAD^{tree}') -NoNewline
  Log "checkout OK: $Ref ($base) + series -> $(Get-Content "$State\electron-head") (tree $(Get-Content "$State\electron-head-tree")), version $script:Version"
}

function Write-GnArgs {
  $ver = Electron-Version; if (-not $ver) { Die 'cannot work out the Electron version (pass -Version)' }
  $cfg = "$BT\configs\evm.erfana-release.json"
  if (-not (Test-Path $cfg)) { Die "missing $cfg" }
  $c = Get-Content $cfg -Raw | ConvertFrom-Json
  $c.gen.args = @('import("//electron/build/args/release.gn")', "override_electron_version = `"$ver`"")
  if ($RemoteCache) { $c.gen.args += @('use_remoteexec = true', 'use_siso = true') }
  $c | Add-Member -Force -NotePropertyName remoteBuild -NotePropertyValue $(if ($RemoteCache) { 'siso' } else { 'none' })
  $c.env | Add-Member -Force -NotePropertyName GIT_CACHE_PATH -NotePropertyValue $env:GIT_CACHE_PATH
  [IO.File]::WriteAllText($cfg, ($c | ConvertTo-Json -Depth 10))
  Log "gn args: release.gn + override_electron_version=$ver$(if ($RemoteCache) { ' + remote cache (siso)' })"
}

function Step-Init {
  New-Item -ItemType Directory -Force -Path $GclientRoot, $env:GIT_CACHE_PATH | Out-Null
  if (-not (Update-EvmRoot)) {
    if (-not (E 'init' @('init', 'erfana-release', "--root=$GclientRoot", '-i', 'release', '-o', $OutName, '--remote-build', 'none', '--use-https', '--force'))) { Die 'e init' }
  }
  Write-GnArgs
}

function Step-Sync {
  Set-Content -Path "$State\toolchain-mode" -Value $ToolchainMode -NoNewline
  # No -D: on a reused root it deletes src\electron after gclient checks src out again (see build/lib/common.sh step_sync).
  if (-not (E 'sync' @('sync', '--', '--no-history', '--reset'))) { Die 'e sync (gclient sync / patch apply)' }
  Log 'sync OK'
}

function Step-Build {
  if ($CleanOut) { Log "-CleanOut: deleting $Out"; if (Test-Path $Out) { & cmd.exe /d /c rd /s /q "$Out" }; if (Test-Path $Out) { Die "cannot delete $Out" } }
  Assert-RemoteCache
  $t0 = Get-Date
  Set-Content -Path "$State\toolchain-mode" -Value $ToolchainMode -NoNewline
  $env:NINJA_SUMMARIZE_BUILD = '1'
  if (-not (E 'build' @('build', '--target', 'electron:release_build'))) { Die 'e build' }
  if (-not (E 'build' @('build', '--target', 'electron:electron_chromedriver_zip'))) { Die 'e build chromedriver' }
  Log ("build OK in {0:N0} min" -f ((Get-Date) - $t0).TotalMinutes)
  # mksnapshot_args, as Electron's CI adds them to mksnapshot.zip
  $env:ELECTRON_DEPOT_TOOLS_DISABLE_LOG = '1'
  Push-Location $Src
  try { $raw = & cmd.exe /d /c node "$BT\src\e" d gn desc "out/$OutName" v8:run_mksnapshot_default args 2>> "$LogDir\build.log" } finally { Pop-Location }
  $lines = @($raw); $i = 0; while ($i -lt $lines.Count -and -not $lines[$i].StartsWith('./')) { $i++ }
  $drop = 'builtins-pgo', 'pgo_profiles', '--turbo-profiling-input', '--reorder-builtins', '--warn-about-builtin-profile-data', '--abort-on-bad-builtin-profile-data'
  $keep = $lines[$i..($lines.Count - 1)] | Where-Object { $l = $_; -not ($drop | Where-Object { $l.Contains($_) }) } | ForEach-Object { $_ -replace '^\./clang_[a-z0-9_]*_snapshot/mksnapshot', './mksnapshot' }
  [IO.File]::WriteAllText("$Out\mksnapshot_args", (($keep -join "`n") + "`n"))
  Push-Location $Out
  try {
    Compress-Archive -Update -Path mksnapshot_args -DestinationPath mksnapshot.zip
    New-Item -ItemType Directory -Force -Path 'mktmp\gen\v8' | Out-Null
    Copy-Item 'gen\v8\embedded.S' 'mktmp\gen\v8' -Force
    Compress-Archive -Update -Path 'mktmp\gen' -DestinationPath mksnapshot.zip
  } finally { Pop-Location }
  foreach ($z in 'dist', 'chromedriver') {
    if (-not (Run 'build' 'python' @('electron/script/zip_manifests/check-zip-manifest.py', "out/$OutName/$z.zip", "electron/script/zip_manifests/${z}_zip.$ZipOs.$Arch.manifest") $Src)) { Die "$z.zip does not match Electron's manifest" }
  }
  Log 'zip manifests OK'
}

# What the build actually used. The mode comes from the sync/build run (a later -From package run may omit -UseLocalVs).
# Packaged: vs_toolchain.py writes src\build\win_toolchain.json during the sync; its "path" ends in the toolchain
# hash (…\depot_tools\win_toolchain\vs_files\<hash>, after build-tools' GYP_MSVS_HASH_* remap). Fallback: the
# hash Chromium asks for (TOOLCHAIN_HASH in src\build\vs_toolchain.py), marked as desired.
function Toolchain-Info {
  $mode = if (Test-Path "$State\toolchain-mode") { (Get-Content "$State\toolchain-mode" -Raw).Trim() } else { $ToolchainMode }
  $t = [ordered]@{ windows = [Environment]::OSVersion.VersionString; mode = $mode }
  if ($mode -eq 'packaged') {
    $hash = $null; $ver = $null
    $j = Join-Path $Src 'build\win_toolchain.json'
    if (Test-Path $j) {
      $tj = Get-Content $j -Raw | ConvertFrom-Json
      if ($tj.PSObject.Properties['path'] -and $tj.path) { $hash = Split-Path $tj.path -Leaf }
      if ($tj.PSObject.Properties['version']) { $ver = $tj.version }
    }
    if (-not $hash) {
      $m = Select-String -Path (Join-Path $Src 'build\vs_toolchain.py') -Pattern "^TOOLCHAIN_HASH\s*=\s*'([0-9a-f]+)'" -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($m) { $hash = "$($m.Matches[0].Groups[1].Value) (desired; win_toolchain.json missing)" }
    }
    $t.visual_studio = 'packaged'
    $t.packaged_toolchain_hash = $(if ($hash) { $hash } else { 'unknown' })
    if ($ver) { $t.packaged_toolchain_vs_version = $ver }
  } else {
    $t.visual_studio = $(if ($VsInfo) { $VsInfo.installationVersion } elseif (Test-Path $VsWhere) { & $VsWhere -products * -latest -property installationVersion } else { 'unknown' })
  }
  $t.node = (node -v)
  return $t
}

# Every zip a release carries (electron, chromedriver, mksnapshot) ships the notices, not only the Electron zip.
function Assert-EveryZipLicensed([string]$dir) {
  $zips = @(Get-ChildItem -Path $dir -Filter '*.zip' -File -ErrorAction SilentlyContinue)
  if ($zips.Count -eq 0) { Die "no zip in $dir – run -From package" }
  foreach ($z in $zips) { Assert-LicenceNotices $z.FullName }
}
function Step-Package {
  $ver = Electron-Version; $st = Stage-Dir
  Assert-PatchedTree
  if (Test-Path $st) { Remove-Item -Recurse -Force $st }; New-Item -ItemType Directory -Force -Path $st | Out-Null
  Copy-Item "$Out\dist.zip" "$st\electron-v$ver-$Plat-$Arch.zip"
  Copy-Item "$Out\chromedriver.zip" "$st\chromedriver-v$ver-$Plat-$Arch.zip"
  Copy-Item "$Out\mksnapshot.zip" "$st\mksnapshot-v$ver-$Plat-$Arch.zip"
  Copy-Item "$Out\gen\node_headers.tar.gz" "$st\node-v$ver-headers.tar.gz"
  # Stock Electron publishes electron.lib as node.lib for Windows native modules (upload-node-headers.py).
  Copy-Item "$Out\electron.lib" "$st\node-v$ver-win-$Arch.lib"
  Assert-EveryZipLicensed $st
  $licences = Get-LicenceProducts "$st\electron-v$ver-$Plat-$Arch.zip"
  $m = Select-String -Path "$EDir\DEPS" -Pattern "'chromium_version':" -Context 0, 1 | Select-Object -First 1
  $chromium = ($m.Context.PostContext[0] -replace "[ ',]", '')
  Set-Content -Path "$State\chromium-version" -Value $chromium -NoNewline
  $info = [ordered]@{
    tag = (Tag-Name); electron_version = $ver; electron_ref = $Ref
    electron_base_commit = (Get-Content "$State\electron-base"); electron_patched_commit = (Get-Content "$State\electron-head")
    electron_patched_tree = (Get-Content "$State\electron-head-tree")
    chromium_version = $chromium; licence_products = $licences; series_repo_commit = (& git -C $Repo rev-parse HEAD); build_tools_commit = $BuildToolsCommit
    platform = "$Plat-$Arch"; gn_args = (Get-Content "$BT\configs\evm.erfana-release.json" -Raw | ConvertFrom-Json).gen.args
    toolchain = (Toolchain-Info)
    build_root = $Root
    built_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  }
  [IO.File]::WriteAllText("$st\BUILD-INFO-$Plat-$Arch.json", ($info | ConvertTo-Json -Depth 5))
  Save-BuildInfoHash "$st\BUILD-INFO-$Plat-$Arch.json" (BuildInfo-HashFile)
  Log "package OK: $st"
}

# --- symbols: keep the crash files (PDBs and the Breakpad file) of the shipped program files (BUILD.md § 8) ---

# The PDB name and ID that a program file asks for (its CodeView debug entry), or $null when it has none.
function Get-ImageDebugId([string]$file) {
  $fs = [IO.File]::OpenRead($file)
  try {
    $pe = [Reflection.PortableExecutable.PEReader]::new($fs)
    foreach ($d in $pe.ReadDebugDirectory()) {
      if ($d.Type -ne [Reflection.PortableExecutable.DebugDirectoryEntryType]::CodeView) { continue }
      $cv = $pe.ReadCodeViewDebugDirectoryData($d)
      return [pscustomobject]@{ Pdb = ($cv.Path -split '[\\/]')[-1]; Guid = $cv.Guid.ToString('N').ToUpper(); Age = $cv.Age }
    }
  } finally { $fs.Dispose() }
  return $null
}
# The ID inside a PDB: a PDB is an MSF container (LLVM docs, PDB/MsfFile), and its stream 1 starts with version,
# signature, age and the GUID. Read directly: the Windows SDK's symbol tools are not a build requirement, and the
# tests need no toolchain this way (Chromium's llvm-pdbutil would need one).
function Get-PdbGuid([string]$file) {
  $fs = [IO.File]::OpenRead($file); $br = [IO.BinaryReader]::new($fs)
  try {
    $magic = [Text.Encoding]::ASCII.GetString($br.ReadBytes(32))
    if (-not $magic.StartsWith('Microsoft C/C++ MSF 7.00')) { return $null }
    $size = [long]$br.ReadUInt32(); $null = $br.ReadBytes(8); $dirBytes = [long]$br.ReadUInt32(); $null = $br.ReadUInt32(); $map = [long]$br.ReadUInt32()
    $fs.Position = $map * $size
    $dirBlocks = @(for ($i = 0; $i -lt [Math]::Ceiling($dirBytes / $size); $i++) { [long]$br.ReadUInt32() })
    $dir = [IO.MemoryStream]::new()
    foreach ($b in $dirBlocks) { $fs.Position = $b * $size; $buf = $br.ReadBytes([int]$size); $dir.Write($buf, 0, $buf.Length) }
    $dir.Position = 0; $dr = [IO.BinaryReader]::new($dir)
    $streams = $dr.ReadUInt32(); $len0 = [long]$dr.ReadUInt32()
    if ($len0 -eq [uint32]::MaxValue) { $len0 = 0 }
    $dir.Position = 4 + 4 * [long]$streams + 4 * [Math]::Ceiling($len0 / $size)   # first block of stream 1
    $fs.Position = [long]$dr.ReadUInt32() * $size + 12
    return ([guid]::new($br.ReadBytes(16))).ToString('N').ToUpper()
  } finally { $br.Dispose() }
}
# The real folder of a path that may not exist yet: its nearest existing parent with links and junctions resolved.
function Get-RealFolder([string]$path) {
  $rest = ''; $p = [IO.Path]::GetFullPath($path)
  while (-not (Test-Path -LiteralPath $p)) { $up = Split-Path $p -Parent; if (-not $up) { return $path }; $rest = Join-Path (Split-Path $p -Leaf) $rest; $p = $up }
  if ($IsWindows) { $real = [ErfanaBuild.RealPath]::Get($p); if ($real) { $p = $real } }
  if ($rest) { return (Join-Path $p $rest) }
  return $p
}
# A pack must survive the build root, so it may not lie inside it (or hold it). <clone>\.local\build can be a
# junction to the root (BUILD.md § 3), so real folders are compared.
function Assert-SymbolsDir {
  $d = (Get-RealFolder $SymbolsDir).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  $b = (Get-RealFolder $Root).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  if ($d.StartsWith($b, 'OrdinalIgnoreCase') -or $b.StartsWith($d, 'OrdinalIgnoreCase')) { Die "-SymbolsDir $SymbolsDir and the build root $Root must be separate folders: the crash files must outlive the build" }
}
# Every .exe and .dll of the release's Electron zip with its crash file. Stops when one that we build has no crash
# file, or one of another build: such a pack cannot read a crash report.
function Get-ShippedSymbols([string]$zip, [string]$tmp) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  if (-not (Test-Path $zip)) { Die "no $zip - run -From package" }
  $notOurs = 'd3dcompiler_47.dll'   # Microsoft's, copied from the Windows SDK: its PDB is only on Microsoft's symbol server
  $z = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    foreach ($e in @($z.Entries | Where-Object { $_.Name -match '\.(exe|dll)$' })) {
      $f = Join-Path $tmp $e.Name; [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $f, $true)
      $row = [ordered]@{ file = $e.FullName; sha256 = (Sha256 $f); pdb = $null; id = $null; built_by_us = ($e.Name -notin $notOurs) }
      if ($row.built_by_us) {
        $id = Get-ImageDebugId $f
        if (-not $id) { Die "$($e.Name) names no PDB: its crashes could not be read" }
        $pdb = Join-Path $Out $id.Pdb
        if (-not (Test-Path $pdb)) { Die "$($e.Name): its crash file $($id.Pdb) is not in $Out" }
        $have = Get-PdbGuid $pdb
        if (-not $have) { Die "$($e.Name): $pdb is not a PDB file" }
        if ($have -ne $id.Guid) { Die "$($e.Name): $($id.Pdb) in $Out belongs to another build (ID $have, the release needs $($id.Guid))" }
        $row.pdb = $id.Pdb; $row.id = '{0}{1:X}' -f $id.Guid, $id.Age
      }
      [pscustomobject]$row
    }
  } finally { $z.Dispose() }
}

# One line per program file (name and sha256), to compare two builds.
function Get-FileKey($files) { (@($files | ForEach-Object { "$($_.file)=$($_.sha256)" }) | Sort-Object) -join '|' }
function Get-ZipNames([string]$zip) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $z = [IO.Compression.ZipFile]::OpenRead($zip)
  try { return @($z.Entries | ForEach-Object { $_.FullName -replace '\\', '/' }) } finally { $z.Dispose() }
}
function Symbols-Pack { Join-Path $SymbolsDir "$(Tag-Name)-$KeyPlat" }
# Why <pack> does not hold the crash files of exactly the program files in <zip>, undamaged; $null when it does.
function Get-CrashFilesFault([string]$pack, [string]$zip) {
  $f = Join-Path $pack 'SYMBOLS-INFO.json'
  if (-not (Test-Path -LiteralPath $f)) { return "the crash files of this build are not kept in $pack" }
  try {
    $info = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
    if (-not $info.files -or -not $info.packs) { throw 'no files or packs' }
  } catch { return "$f cannot be read" }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $z = [IO.Compression.ZipFile]::OpenRead($zip)
  try {
    $want = Get-FileKey @($z.Entries | Where-Object { $_.Name -match '\.(exe|dll)$' } | ForEach-Object {
        $e = $_; $st = $e.Open(); try { [pscustomobject]@{ file = $e.FullName; sha256 = (Get-FileHash -Algorithm SHA256 -InputStream $st).Hash.ToLower() } } finally { $st.Dispose() } })
  } finally { $z.Dispose() }
  if ((Get-FileKey $info.files) -ne $want) { return "the crash files in $pack belong to another build than $(Split-Path $zip -Leaf)" }
  foreach ($p in $info.packs) {
    $q = Join-Path $pack $p.name
    if (-not (Test-Path -LiteralPath $q) -or (Sha256 $q) -ne $p.sha256) { return "$q is missing or damaged" }
  }
  return $null
}
function Assert-CrashFiles([string]$pack, [string]$zip) {
  $fault = Get-CrashFilesFault $pack $zip
  if ($fault) { Die "$fault; run -Only symbols while the output folder of this build is still there (or pass the -SymbolsDir it was kept in)" }
}

# Packs the crash files with Electron's own script/zip-symbols.py and copies them to <SymbolsDir>\<tag>-<platform>.
# That script packs everything it finds in a build folder, and out\Release keeps the Breakpad files of older builds.
# So it runs on a folder of hard links to only the files that match the release.
function Step-Symbols {
  Assert-SymbolsDir
  $ver = Electron-Version; $tag = Tag-Name; $dest = Symbols-Pack; $part = "$dest.partial"; $stage = Stage-Dir
  $zip = Join-Path $stage "electron-v$ver-$Plat-$Arch.zip"
  if ((Test-Path -LiteralPath $zip) -and -not (Get-CrashFilesFault $dest $zip)) { Log "symbols OK: $dest already keeps the crash files of this build"; return }
  $work = Join-Path $State "symbols-$tag"; $tmp = Join-Path $State "symbols-$tag-bin"
  foreach ($d in $work, $tmp, $part) { if (Test-Path -LiteralPath $d) { Remove-Item -Recurse -Force -LiteralPath $d }; New-Item -ItemType Directory -Force -Path $d | Out-Null }
  $files = @(Get-ShippedSymbols $zip $tmp)
  $exe = $files | Where-Object { $_.file -eq 'electron.exe' }
  if (-not $exe) { Die 'the Electron zip has no electron.exe' }
  # What was built comes from the packaged build, not from state\: a later checkout changes state\.
  $built = Get-Content -LiteralPath (Join-Path $stage "BUILD-INFO-$Plat-$Arch.json") -Raw | ConvertFrom-Json
  if ($built.tag -ne $tag) { Die "BUILD-INFO in $stage is for $($built.tag), not $tag" }
  $sym = "breakpad_symbols\$($exe.pdb)\$($exe.id)\electron.exe.sym"
  # The build watches only the stamp of the target that writes this file, not the file (electron/build/extract_symbols.gni).
  $again = " - to make it again, delete $(Join-Path $Out 'gen\electron\electron_app_symbols.stamp'), then run -Only build and -Only symbols"
  if (-not (Test-Path -LiteralPath (Join-Path $Out $sym))) { Die "no Breakpad file for this electron.exe: $sym is not in $Out$again" }
  if ((Get-Item -LiteralPath (Join-Path $Out $sym)).Length -eq 0) { Die "the Breakpad file of this electron.exe: $sym in $Out is empty$again" }
  New-Item -ItemType Directory -Force -Path (Split-Path (Join-Path $work $sym) -Parent) | Out-Null
  $pdbs = @($files | Where-Object { $_.pdb } | ForEach-Object { $_.pdb } | Sort-Object -Unique)
  foreach ($n in $pdbs + 'LICENSE', 'LICENSES.chromium.html', 'version', $sym) {
    New-Item -ItemType HardLink -Path (Join-Path $work $n) -Target (Join-Path $Out $n) | Out-Null
  }
  if (-not (Run 'symbols' 'python' @('electron/script/zip-symbols.py', '-b', $work) $Src)) { Die 'zip-symbols.py' }
  # Electron's script chooses what it packs (it has a list of PDBs to leave out), so look at the result.
  foreach ($c in @(@('symbols.zip', @($sym -replace '\\', '/')), @('pdb.zip', $pdbs))) {
    $names = Get-ZipNames (Join-Path $work $c[0])
    foreach ($n in $c[1]) { if ($n -notin $names) { Die "zip-symbols.py left $n out of $($c[0])" } }
    Copy-Item -LiteralPath (Join-Path $work $c[0]) $part
    if ((Sha256 (Join-Path $part $c[0])) -ne (Sha256 (Join-Path $work $c[0]))) { Die "the copy of $($c[0]) in $part differs from the original" }
  }
  $info = [ordered]@{ tag = $tag; electron_patched_commit = $built.electron_patched_commit; files = $files
    packs = @('symbols.zip', 'pdb.zip' | ForEach-Object { [ordered]@{ name = $_; sha256 = (Sha256 (Join-Path $part $_)) } }) }
  [IO.File]::WriteAllText((Join-Path $part 'SYMBOLS-INFO.json'), ($info | ConvertTo-Json -Depth 5))
  # The crash files of a build cannot be made again, so an older pack of this tag is set aside, never deleted.
  # Directory.Move moves all or nothing; Move-Item leaves half a pack behind when one of its files is open.
  if (Test-Path -LiteralPath $dest) {
    $aside = "$dest.old-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')"
    [IO.Directory]::Move($dest, $aside); Log "an older pack of this tag is now $aside"
  }
  [IO.Directory]::Move($part, $dest)
  Remove-Item -Recurse -Force -LiteralPath $work, $tmp
  Assert-CrashFiles $dest $zip
  Log "symbols OK: $dest"
}

# G1 summary of one vitest run log (Electron's spec runner), the same rules as g1_summary in build/lib/common.sh:
# Failed/Passed from the last "Tests  N failed | M passed (T)" line (a missing count is 0; both '?' without a
# summary line); Names from the " FAIL " / "FAIL |project|" lines, or the "×" lines when there are none.
# Self-test: bash build/tests/run.sh (needs pwsh)
function G1-Summary([string[]]$lines) {
  $clean = @($lines | ForEach-Object { $_ -replace "\x1b\[[0-9;]*[A-Za-z]", '' })
  $sum = @($clean | Where-Object { $_ -match '^\s*Tests\s+\d' }) | Select-Object -Last 1
  $failed = '?'; $passed = '?'
  if ($sum) {
    $failed = if ($sum -match '(\d+) failed') { $Matches[1] } else { '0' }
    $passed = if ($sum -match '(\d+) passed') { $Matches[1] } else { '0' }
  }
  $dur = '\s+\d+(\.\d+)?m?s$'
  $names = @($clean | Where-Object { $_ -match '^\s*FAIL\s' } | ForEach-Object { ($_ -replace '^\s*FAIL\s+(\|[^|]*\|\s+)?', '') -replace $dur, '' -replace ' \(retry x\d+\)', '' } | Select-Object -Unique)
  if ($names.Count -eq 0) { $names = @($clean | Where-Object { $_ -match "^\s*\u00d7\s" } | ForEach-Object { ($_ -replace "^\s*\u00d7\s+", '') -replace $dur, '' -replace ' \(retry x\d+\)', '' } | Select-Object -Unique) }
  return [pscustomobject]@{ Failed = $failed; Passed = $passed; Names = @($names | Where-Object { $_.Trim() } | Select-Object -Unique) }
}

$script:TestsRan = $false   # set by Step-Test; Write-Report shows state\tests.txt only when the gates ran in this run
function Step-Test {
  $script:TestsRan = $true
  $res = "$State\tests.txt"; Set-Content $res ''
  $env:ELECTRON_RUN_AS_NODE = '1'
  # electron.exe is a GUI-subsystem program: without the pipe, PowerShell neither waits for it nor captures its output.
  $got = (& "$Out\electron.exe" -p 'process.versions.electron+" "+process.versions.chrome+" "+process.versions.node' | Out-String).Trim()
  Remove-Item Env:ELECTRON_RUN_AS_NODE
  $want = "$(Electron-Version) $((Get-Content "$State\chromium-version").Trim())"
  if ("$got".StartsWith($want)) { Add-Content $res "G7 versions: PASS ($got)" } else { Add-Content $res "G7 versions: FAIL (got '$got', want $want)"; Die 'version check' }
  Add-Content $res 'G0 patches apply + zip manifests: PASS'
  if ($SkipTests) { Add-Content $res 'G1 spec subset: SKIPPED (-SkipTests)' }
  else {
    # Native spec fixtures link against node.lib; Electron's CI copies electron.lib there (script/actions/move-artifacts.sh).
    New-Item -ItemType Directory -Force "$Out\gen\node_headers\Release" | Out-Null
    Copy-Item "$Out\electron.lib" "$Out\gen\node_headers\Release\node.lib" -Force
    if (-not (Run 'test' 'node' @('script/yarn.js', 'install', '--immutable') $EDir)) { Die 'yarn install in electron/' }
    $env:ELECTRON_OUT_DIR = $OutName
    $files = 'spec/webview.spec.ts', 'spec/api-web-contents.spec.ts', 'spec/api-debugger.spec.ts', 'spec/chromium.spec.ts', 'spec/api-session.spec.ts', 'spec/erfana-surface-embed-fixes.spec.ts', 'spec/erfana-fullscreen-activation.spec.ts'
    # CI=1 so Electron's own CI skip rules apply (e.g. hasCapturableScreen()); BUILD.md § Test gates
    $start = 0; if (Test-Path "$LogDir\test.log") { $start = @(Get-Content "$LogDir\test.log").Count }
    $env:CI = '1'
    try { $ok = Run 'test' 'node' (@('script/yarn.js', 'test', '--runners=main', '--files') + $files) $EDir } finally { Remove-Item Env:CI -ErrorAction SilentlyContinue }
    $g1 = G1-Summary (@(Get-Content "$LogDir\test.log") | Select-Object -Skip $start)
    if ($ok -and $g1.Failed -eq '0') { Add-Content $res "G1 spec subset: PASS ($($g1.Passed) passed)" }
    else {
      Add-Content $res "G1 spec subset: FAIL – $($g1.Failed) failed, $($g1.Passed) passed, exit ok=$ok – see $LogDir\test.log"
      foreach ($n in $g1.Names) { Add-Content $res "  - $n" }
      if ($env:ALLOW_TEST_FAILURES -ne '1') { Die 'spec subset failed (known failures: BUILD.md § Test gates)' }
    }
  }
  # G3: the Surface Embed probe, unattended (build\g3-windows.ps1). Recorded, not a stop yet (BUILD.md § Test gates).
  if ($SkipTests -or $SkipG3) { Add-Content $res "G3 Surface Embed probe: SKIPPED ($(if ($SkipTests) { '-SkipTests' } else { '-SkipG3' }))" }
  else {
    $g3Out = "$LogDir\g3"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\g3-windows.ps1" -Electron "$Out\electron.exe" -Out $g3Out *>> "$LogDir\g3.log"
    if (Test-Path "$g3Out\g3-summary.txt") { Get-Content "$g3Out\g3-summary.txt" | Add-Content $res }
    else { Add-Content $res "G3 Surface Embed probe: FAIL - no summary, see $LogDir\g3.log" }
  }
  Get-Content $res | Add-Content "$LogDir\main.log"
}

function Sign-Sums([string]$dir) {
  $argv = @('-S', '-s', $MinisignKey, '-m', "$dir\$Sums", '-x', "$dir\$Sums.minisig", '-t', "erfana-engine $(Tag-Name) $KeyPlat")
  if ($env:ERFANA_MINISIGN_PASSWORD_FILE) { Get-Content -Raw $env:ERFANA_MINISIGN_PASSWORD_FILE | & minisign @argv *> $null }
  else { '' | & minisign @argv *> $null }
  if ($LASTEXITCODE -ne 0) { Die 'minisign signing failed (key needs a password? set ERFANA_MINISIGN_PASSWORD_FILE)' }
  & minisign -V -p $MinisignPub -m "$dir\$Sums" -x "$dir\$Sums.minisig" *>> "$LogDir\publish.log"
  if ($LASTEXITCODE -ne 0) { Die "the signature does not verify against build\keys\$KeyPlat.pub – the secret key at $MinisignKey does not belong to that public key" }
}

function Step-Publish {
  if ($NoUpload) { Log 'publish skipped (-NoUpload)'; return }
  $tag = Tag-Name; $st = Stage-Dir; $ver = Electron-Version
  $head = (& git -C $Repo rev-parse HEAD); & git -C $Repo fetch -q origin
  if (-not (& git -C $Repo branch -r --contains $head)) { Die "series commit $head is not on GitHub; the release tag must point at a pushed commit" }
  Assert-BuildInfoHash "$st\BUILD-INFO-$Plat-$Arch.json" (BuildInfo-HashFile)
  Assert-EveryZipLicensed $st
  Assert-CrashFiles (Symbols-Pack) "$st\electron-v$ver-$Plat-$Arch.zip"
  Publish-SourceTag $tag "$st\BUILD-INFO-$Plat-$Arch.json"
  Assert-PreRelease $tag
  & gh release view $tag -R $GhRepo *> $null
  if ($LASTEXITCODE -ne 0) {
    & gh release create $tag -R $GhRepo --prerelease --target $head --title "erfana-engine $ver-erfana.$Rev (modified build, based on Electron $ver)" --notes "Electron $ver with Erfana's patch series (series/ at $head). Built by build/ scripts; one platform per machine. Each platform has its own SHASUMS256-<platform>.txt and .minisig, signed by that machine's key; verify with build/keys/<platform>.pub. Known risk: up to about 5 seconds after a user click, a page may switch to full screen, also when the user has already moved to another part of the app. It then stays full screen until somebody closes it. Stock Electron 46 refuses that (Chromium feature SuppressFullscreenFromUnfocusedView). This build turns that check off for every page, and an app cannot turn it on again. Electron 44 behaved the same way.$(if ($SourceGit) { " Source: $($SourceGit -replace '\.git$', '')/tree/$tag" })" *>> "$LogDir\publish.log"
    & gh release view $tag -R $GhRepo *> $null; if ($LASTEXITCODE -ne 0) { Die "gh release create $tag" }
  }
  Assert-PreRelease $tag   # again: the release may have existed already
  $existing = @(& gh release view $tag -R $GhRepo --json assets -q '.assets[].name')
  $tmp = "$State\publish-$tag"
  if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }; New-Item -ItemType Directory -Force -Path "$tmp\check", "$tmp\prev", "$tmp\dl" | Out-Null
  $headers = "node-v$ver-headers.tar.gz"
  $mine = @(Get-ChildItem $st -File | Where-Object { -not ($_.Name -eq $headers -and $existing -contains $_.Name) } | ForEach-Object { $_.FullName })
  # This platform's own checksum file, signed with this machine's key. Other platforms' files are never touched.
  $lines = @($mine | ForEach-Object { "$(Sha256 $_) *$(Split-Path $_ -Leaf)" })
  if ((Test-Path "$st\$headers") -and $existing -contains $headers) {
    Log 'headers already on the release – not replaced'
    # If an earlier run of THIS platform uploaded them, keep listing them in our checksum file.
    if ($existing -contains $Sums) {
      & gh release download $tag -R $GhRepo -p $Sums -D "$tmp\prev" *> $null
      if (Test-Path "$tmp\prev\$Sums") { $lines += @(Get-Content "$tmp\prev\$Sums" | Where-Object { $_.EndsWith(" *$headers") }) }
    }
  }
  $lines = $lines | Sort-Object { $_ -replace '^[0-9a-f]+ \*', '' }
  [IO.File]::WriteAllText("$tmp\$Sums", (($lines -join "`n") + "`n"))
  Sign-Sums $tmp
  if (-not (Run 'publish' 'gh' (@('release', 'upload', $tag, '-R', $GhRepo, '--clobber') + $mine))) { Die 'upload' }
  if (-not (Run 'publish' 'gh' @('release', 'upload', $tag, '-R', $GhRepo, '--clobber', "$tmp\$Sums", "$tmp\$Sums.minisig"))) { Die "upload $Sums" }
  # Verify: API size, sha256 of a fresh download, signature
  $pubList = "$State\published-$tag.txt"; Set-Content $pubList ''
  foreach ($f in $mine) {
    $n = Split-Path $f -Leaf
    $api = (& gh release view $tag -R $GhRepo --json assets -q ".assets[] | select(.name==`"$n`") | .size")
    & gh release download $tag -R $GhRepo -p $n -D "$tmp\dl" *> $null
    $a = Sha256 $f; $b = Sha256 "$tmp\dl\$n"; $size = (Get-Item $f).Length
    if ($a -ne $b -or "$api" -ne "$size") { Die "upload check failed for $n (sha $a vs $b, size $size vs $api)" }
    Add-Content $pubList "$a  $size  $n"; Remove-Item "$tmp\dl\$n"
  }
  & gh release download $tag -R $GhRepo -p $Sums -p "$Sums.minisig" -D "$tmp\check" *> $null
  if (-not (Test-Path "$tmp\check\$Sums") -or (Sha256 "$tmp\$Sums") -ne (Sha256 "$tmp\check\$Sums")) { Die "$Sums on the release differs from the one just uploaded" }
  & minisign -V -p $MinisignPub -m "$tmp\check\$Sums" -x "$tmp\check\$Sums.minisig" *>> "$LogDir\publish.log"
  if ($LASTEXITCODE -ne 0) { Die "signature of $Sums does not verify against build\keys\$KeyPlat.pub" }
  Add-Content $pubList "signature: $Sums verified with build/keys/$KeyPlat.pub"
  Log "publish OK: https://github.com/$GhRepo/releases/tag/$tag"
}

function Write-Report {
  $tag = if (Electron-Version) { Tag-Name } else { 'unknown' }
  $r = @("PLATFORM: $Plat-$Arch", "TAG: $tag", "ELECTRON_REF: $Ref", "ELECTRON_VERSION: $(Electron-Version)")
  foreach ($k in 'chromium-version', 'electron-base', 'electron-head', 'electron-head-tree') { $p = "$State\$k"; $r += "$($k.ToUpper()): $(if (Test-Path $p) { Get-Content $p })" }
  $r += "SERIES_COMMIT: $(& git -C $Repo rev-parse HEAD)", '', 'TIMINGS:'
  if (Test-Path "$LogDir\timings.txt") { $r += Get-Content "$LogDir\timings.txt" }
  # state\tests.txt survives between runs; a run without the test step must not report an older run's gates.
  $r += '', 'TESTS:'
  if (-not $script:TestsRan) { $r += 'gates not run (the test step did not run in this run)' }
  elseif (Test-Path "$State\tests.txt") { $r += Get-Content "$State\tests.txt" }
  $r += '', 'FILES (sha256  bytes  name):'; $p = "$State\published-$tag.txt"; $r += $(if (Test-Path $p) { Get-Content $p } else { '(not published)' })
  Set-Content "$LogDir\REPORT-draft.md" $r
}

if ($Drop) { Log "erfana-engine: -Drop $Drop (current root $Root)"; Remove-StaleRoot $Drop; exit 0 }
Log "erfana-engine build: $Plat-$Arch ref=$Ref rev=$Rev root=$Root logs=$LogDir toolchain=$ToolchainMode"
Assert-CleanOut
Assert-SymbolsDir
Set-KeepAwake
# Every step, including --From/--Only runs that skip preflight, uses the build-only git config.
if (-not (Test-Path -PathType Leaf $BuildGitConfig)) { Write-BuildGitConfig }
$env:GIT_CONFIG_GLOBAL = $BuildGitConfig
# A run that skips preflight still checks the root and picks up a moved build.
$firstStep = if ($Only) { $Only } elseif ($From) { $From } else { 'preflight' }
if ($firstStep -ne 'preflight') {
  Assert-RootPath
  if ($Steps.IndexOf($firstStep) -gt $Steps.IndexOf('init')) { Update-EvmRoot | Out-Null }
  $reachesBuild = if ($Only) { $Only -eq 'build' } else { $Steps.IndexOf($firstStep) -le $Steps.IndexOf('build') }
  if ($reachesBuild) { Assert-GenPaths }
}
$started = $false
foreach ($s in $Steps) {
  if ($Only) { if ($s -ne $Only) { continue } }
  elseif ($From -and -not $started) { if ($s -ne $From) { continue } }
  $started = $true
  $t0 = Get-Date; Log "== step $s"
  # An unexpected error (a full disk, a locked file) must reach main.log and the report too.
  try { & "Step-$((Get-Culture).TextInfo.ToTitleCase($s))" } catch { Die "step ${s}: $($_.Exception.Message) ($($_.InvocationInfo.ScriptName):$($_.InvocationInfo.ScriptLineNumber))" }
  Add-Content "$LogDir\timings.txt" ("{0}: {1:N0} min" -f $s, ((Get-Date) - $t0).TotalMinutes)
}
Write-Report
Log "DONE. Report draft: $LogDir\REPORT-draft.md"
