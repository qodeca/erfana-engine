# G3 - the Surface Embed probe on Windows, unattended (engine plan M10 / W1).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File build\g3-windows.ps1 -Electron <dir>\electron.exe -Out <dir>
#
# Runs surface-embed-pr54314\probe-app-fixed with the steps of fixes\retest\run.sh (the macOS G3 run) plus the
# accessibility check (11) and the native <select> popup (S), each step a fresh probe process, then writes
# <Out>\g3-summary.txt and <Out>\g3-summary.json: one line per check - ok, ERROR or SKIPPED - and the run's verdict.
# Verdict PASS: every step finished (no watchdog, no fatal) and no check reported ERROR or SKIPPED. The heavy-site
# step (7c) needs the internet and runs only with -WithNetwork; without that switch it is not in the summary.
#
# Needs an unlocked, interactive desktop (real keys, screen grabs, the foreground window), as G1 does. The probe's
# Windows helper (probe-app-fixed\win\probe-input.ps1) sends keys only while the probe owns the foreground.
# Exit: 0 PASS, 1 FAIL, 2 bad arguments. Windows PowerShell 5.1 compatible.
param(
  [Parameter(Mandatory = $true)][string]$Electron,
  [Parameter(Mandatory = $true)][string]$Out,
  [switch]$WithNetwork
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Electron -PathType Leaf)) { Write-Error "no electron.exe at $Electron"; exit 2 }
# A disconnected Remote Desktop session (or a locked one) occludes every window: Chromium then draws no frames, and
# the own engine's <webview> never attaches (the stock engine does). Refuse such a session instead of failing every check.
$me = @(& query.exe session 2>$null | Where-Object { $_ -match '^>' }) | Select-Object -First 1
if ($me -and $me -notmatch '\sActive(\s|$)') {
  New-Item -ItemType Directory -Force -Path $Out | Out-Null
  $msg = "G3 Surface Embed probe (Windows, unattended): NOT RUN - this desktop session is not active ($(($me -replace '\s+', ' ').Trim())); run it on a visible, unlocked desktop"
  [IO.File]::WriteAllText((Join-Path $Out 'g3-summary.txt'), $msg + "`r`n"); Write-Host $msg; exit 1
}
$Probe = (Resolve-Path (Join-Path $PSScriptRoot '..\surface-embed-pr54314\probe-app-fixed')).Path
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$Tmp = Join-Path $Out 'tmp'; New-Item -ItemType Directory -Force -Path $Tmp | Out-Null
$Logs = Join-Path $Out 'logs'; New-Item -ItemType Directory -Force -Path $Logs | Out-Null

# tag, arguments - the macOS run's steps (fixes\retest\run.sh) and the two checks it runs elsewhere
$steps = @(
  @('p-a', @('--checks=1,2,3,6,5,9,10,13')),
  @('p-b', @('--checks=1,2,4,5b')),
  @('p-t5c', @('--checks=5c')),
  @('p-rl', @('--checks=7b', '--watchdog=120000')),
  @('p-dbg', @('--checks=7', '--cycles=56')),
  @('p-k3', @('--checks=8')),
  @('p-k4', @('--checks=8b')),
  @('p-ax', @('--checks=11')),
  @('p-s', @('--checks=S'))
)
if ($WithNetwork) { $steps += , @('p-dbg2', @('--checks=7c', '--cycles=50', '--heavy-site=https://www.bbc.com/', '--allow-host=www.bbc.com')) }

$lines = New-Object System.Collections.Generic.List[string]
$rows = New-Object System.Collections.Generic.List[object]
$fail = $false
foreach ($s in $steps) {
  $tag = $s[0]; $extra = $s[1]
  $t0 = Get-Date
  # electron.exe is a GUI-subsystem program: piping its output makes PowerShell wait for it and keep its exit code.
  # Windows PowerShell 5.1 turns each native stderr line into an error record: with 'Stop' the first one would end
  # this script, so the probe runs under 'Continue' and its stderr only goes to the step log.
  $ErrorActionPreference = 'Continue'
  & $Electron $Probe "--out=$Out" "--tag=$tag" "--tmp=$Tmp" '--emulate-fix3=0' @extra 2>&1 | ForEach-Object { "$_" } | Out-File -FilePath (Join-Path $Logs "$tag.log") -Encoding utf8
  $exit = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  $sec = [int]((Get-Date) - $t0).TotalSeconds
  $file = Join-Path $Out "results-$tag.json"
  if (-not (Test-Path $file)) { $lines.Add("${tag}: FAIL - no results file (exit $exit, $sec s)"); $fail = $true; continue }
  $r = Get-Content -Raw $file | ConvertFrom-Json
  $stepNote = "exit $exit, $sec s"
  if ($r.fatal) { $stepNote += ", fatal: $(([string]$r.fatal).Split([Environment]::NewLine)[0])"; $fail = $true }
  if ($r.watchdog) { $stepNote += ", watchdog: $($r.watchdog)"; $fail = $true }
  if ($exit -ne 0) { $fail = $true }
  if (-not $r.finished) { $stepNote += ', not finished'; $fail = $true }
  $lines.Add("$tag ($stepNote)")
  foreach ($p in $r.checks.PSObject.Properties) {
    if ($p.Name -match '-(ms|progress)$') { continue }
    $v = $p.Value
    $state = if ($null -ne $v.ERROR) { 'ERROR' } elseif ($null -ne $v.SKIPPED) { 'SKIPPED' } else { 'ok' }
    $why = if ($state -eq 'ERROR') { ([string]$v.ERROR).Split([Environment]::NewLine)[0] } elseif ($state -eq 'SKIPPED') { [string]$v.SKIPPED } else { '' }
    if ($state -ne 'ok') { $fail = $true }
    $lines.Add(("  check {0}: {1}{2}" -f $p.Name, $state, $(if ($why) { " - $why" } else { '' })))
    $rows.Add([ordered]@{ step = $tag; check = $p.Name; state = $state; why = $why })
  }
}
$verdict = if ($fail) { 'FAIL' } else { 'PASS' }
$lines.Insert(0, "G3 Surface Embed probe (Windows, unattended): $verdict - electron $Electron")
[IO.File]::WriteAllText((Join-Path $Out 'g3-summary.txt'), ($lines -join "`r`n") + "`r`n")
[IO.File]::WriteAllText((Join-Path $Out 'g3-summary.json'), ([ordered]@{ verdict = $verdict; electron = $Electron; checks = $rows } | ConvertTo-Json -Depth 4))
$lines | ForEach-Object { Write-Host $_ }
if ($fail) { exit 1 } else { exit 0 }
