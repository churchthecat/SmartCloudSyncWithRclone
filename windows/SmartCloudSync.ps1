# SmartCloudSyncWithRclone - Windows engine (Windows PowerShell 5.1 or PowerShell 7+)
# Options (also accepted with one dash, e.g. -DryRun):
#   --dry-run | --live | --mode live|dry-run | --delete | --no-delete
#   --parallel N | --extra "rclone flags" | --validate | --version | --help
# NOTE: keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

$ErrorActionPreference = 'Continue'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib\Common.ps1')

$Version = 'unknown'
$verFile = Join-Path $ProjectRoot 'VERSION'
if (Test-Path -LiteralPath $verFile) { $Version = (Get-Content -LiteralPath $verFile -Raw).Trim() }

function Show-Usage {
    @"
SmartCloudSyncWithRclone $Version (Windows)

Usage: smartcloud [options]

  --mode live|dry-run   live (default) or preview only
  --dry-run             same as --mode dry-run
  --delete              mirror: delete remote files that no longer exist locally
  --no-delete           never delete on the remote (default)
  --parallel N          folders to sync at the same time
  --extra "ARGS"        extra rclone flags (split on spaces, no quoting)
  --validate            only check the configuration
  --version, --help

Settings live in config\config.psd1; command-line options override them.
"@
}

function Stop-WithError {
    param([string]$Message)
    Write-Host "[FAIL] $Message"
    exit 2
}

# ---- command line ----------------------------------------------------------------
$cli = @{}
$validateOnly = $false
$argv = @($args)
$ai = 0
while ($ai -lt $argv.Count) {
    $name = ([string]$argv[$ai]).TrimStart('-').ToLower()
    switch -Regex ($name) {
        '^dry-?run$'     { $cli['Mode'] = 'dry-run' }
        '^live$'         { $cli['Mode'] = 'live' }
        '^mode$'         { $ai++; if ($ai -ge $argv.Count) { Stop-WithError '--mode needs a value' }; $cli['Mode'] = ([string]$argv[$ai]).ToLower() }
        '^delete$'       { $cli['Delete'] = $true }
        '^no-?delete$'   { $cli['Delete'] = $false }
        '^parallel$'     { $ai++; if ($ai -ge $argv.Count) { Stop-WithError '--parallel needs a value' }; $cli['ParallelJobs'] = $argv[$ai] }
        '^extra$'        { $ai++; if ($ai -ge $argv.Count) { Stop-WithError '--extra needs a value' }; $cli['ExtraArgs'] = [string]$argv[$ai] }
        '^validate$'     { $validateOnly = $true }
        '^(version|v)$'  { Write-Host "SmartCloudSyncWithRclone $Version"; exit 0 }
        '^(help|h|\?)$'  { Show-Usage; exit 0 }
        default          { Show-Usage; Stop-WithError "Unknown option: $($argv[$ai])" }
    }
    $ai++
}

# ---- settings: defaults < config\config.psd1 < command line ------------------------
try {
    $s = Get-Settings -ProjectRoot $ProjectRoot
    foreach ($k in @($cli.Keys)) { $s[$k] = $cli[$k] }
    $s['Delete']    = ConvertTo-Bool $s['Delete']
    $s['SizeOnly']  = ConvertTo-Bool $s['SizeOnly']
    $s['SkipEmpty'] = ConvertTo-Bool $s['SkipEmpty']
} catch {
    Stop-WithError $_.Exception.Message
}

if (-not (Test-Setup -ProjectRoot $ProjectRoot -Settings $s)) { exit 1 }
if ($validateOnly) { exit 0 }

$LogDir = Join-Path $ProjectRoot 'logs'
$folders = Read-Folders -Path (Join-Path $ProjectRoot 'config\folders.conf')
$entries = @($folders.Entries)

Write-Host ''
Write-Host '================================'
Write-Host "SmartCloudSyncWithRclone v$Version"
Write-Host "Started: $(Get-Date)"
Write-Host '================================'
if ($s['Mode'] -eq 'dry-run') { Write-Host 'Mode: DRY RUN (nothing will be changed)' } else { Write-Host 'Mode: live' }
if ($s['Delete']) { Write-Host "Mirror delete: ON (max $($s['MaxDelete']) deletions per folder)" } else { Write-Host 'Mirror delete: off (copy only)' }
Write-Host "Parallel folders: $($s['ParallelJobs'])"
Write-Host ''

if ($entries.Count -eq 0) { Write-Host '[WARN] No folders configured in folders.conf'; exit 0 }

# ---- single-instance lock (released automatically when the process ends) -------------
$lockPath = Join-Path $env:LOCALAPPDATA 'SmartCloudSyncWithRclone.lock'
$lockStream = $null
try {
    $lockStream = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate,
        [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
} catch {
    Write-Host '[WARN] Another sync is already running.'
    exit 1
}

if (-not (Test-Path -LiteralPath $LogDir)) { [void](New-Item -ItemType Directory -Path $LogDir) }

# ---- rclone arguments shared by every folder ---------------------------------------
$common = @('--fast-list', '--check-first',
            '--min-age', [string]$s['MinAge'],
            '--transfers', [string]$s['Transfers'],
            '--checkers', [string]$s['Checkers'],
            '--retries', '3', '--low-level-retries', '5',
            '--stats', '10s', '--log-level', 'INFO')
if ($s['SizeOnly'])  { $common += '--size-only' }
if ($s['SkipEmpty']) { $common += @('--min-size', '1B') }
if (([string]$s['BwLimit']) -ne '' -and ([string]$s['BwLimit']) -ne '0') { $common += @('--bwlimit', [string]$s['BwLimit']) }
if (Test-Path -LiteralPath $s['ExcludeFile']) {
    $common += @('--exclude-from', [string]$s['ExcludeFile'])
} else {
    Write-Host "[WARN] Exclude file not found ($($s['ExcludeFile'])) - continuing without excludes"
}

if ($s['Delete']) {
    $subCmd = 'sync'
    $modeArgs = @('--delete-during', '--max-delete', [string]$s['MaxDelete'])
} else {
    $subCmd = 'copy'
    $modeArgs = @()
}
if ($s['Mode'] -eq 'dry-run') { $modeArgs += '--dry-run' }

$extraArgs = @()
if (([string]$s['ExtraArgs']).Trim() -ne '') { $extraArgs = @(([string]$s['ExtraArgs']).Trim() -split '\s+') }

$ctx = @{
    Remote      = [string]$s['Remote']
    HomeDir     = [string]$s['HomeDir']
    SubCmd      = $subCmd
    Mode        = [string]$s['Mode']
    Common      = $common
    ModeArgs    = $modeArgs
    ExtraArgs   = $extraArgs
    TpsLimit    = [int]$s['TpsLimit']
    MaxAttempts = [int]$s['MaxAttempts']
    RetryDelay  = [int]$s['RetryDelay']
    MaxLogBytes = [long]$s['MaxLogBytes']
    LogDir      = $LogDir
}

# ---- one folder, with retries (runs in a background job) ----------------------------
$worker = {
    param([int]$Index, [string]$Src, [string]$Dest, $Ctx)
    $ErrorActionPreference = 'Continue'

    $p = $Src.Replace('/', '\')
    if ($p -match '^[A-Za-z]:') { $local = $p } else { $local = Join-Path $Ctx.HomeDir $p }
    $logName = ($Src -replace '[\\/:\s*?"<>|]+', '_')
    $log = Join-Path $Ctx.LogDir ($logName + '.log')
    $target = '{0}:{1}' -f $Ctx.Remote, $Dest

    Write-Output ('> [{0}] {1} -> {2}' -f $Src, $local, $target)
    Write-Output ('  [{0}] log: {1}' -f $Src, $log)

    if (-not (Test-Path -LiteralPath $local -PathType Container)) {
        Write-Output ('[WARN] [{0}] local folder missing - skipped' -f $Src)
        return [pscustomobject]@{ Index = $Index; Status = 'skipped'; Src = $Src }
    }

    if (Test-Path -LiteralPath $log) {
        if ((Get-Item -LiteralPath $log).Length -gt $Ctx.MaxLogBytes) {
            Move-Item -LiteralPath $log -Destination ($log + '.1') -Force
        }
    }
    $header = "`r`n=== {0} | {1} | {2} ===`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Ctx.SubCmd, $Ctx.Mode
    [System.IO.File]::AppendAllText($log, $header)

    $tps = $Ctx.TpsLimit
    $attempt = 1
    $rc = 1
    while ($attempt -le $Ctx.MaxAttempts) {
        Write-Output ('  [{0}] attempt {1}/{2} (tpslimit {3})' -f $Src, $attempt, $Ctx.MaxAttempts, $tps)

        $rcArgs = @($Ctx.SubCmd, $local, $target) + @($Ctx.Common) + @($Ctx.ModeArgs) +
                  @('--tpslimit', [string]$tps, '--log-file', $log) + @($Ctx.ExtraArgs)
        try {
            & rclone @rcArgs
            $rc = $LASTEXITCODE
        } catch {
            Write-Output ('[WARN] [{0}] could not run rclone: {1}' -f $Src, $_.Exception.Message)
            $rc = 127
        }

        if ($rc -eq 0) {
            Write-Output ('[OK] [{0}] done' -f $Src)
            return [pscustomobject]@{ Index = $Index; Status = 'ok'; Src = $Src }
        }

        Write-Output ('[WARN] [{0}] rclone exited with code {1}' -f $Src, $rc)
        if ($tps -gt 1) { $tps = $tps - 1 }
        $attempt = $attempt + 1
        if ($attempt -le $Ctx.MaxAttempts) {
            Write-Output ('  [{0}] lowering tpslimit to {1} and retrying in {2}s' -f $Src, $tps, $Ctx.RetryDelay)
            Start-Sleep -Seconds $Ctx.RetryDelay
        }
    }
    Write-Output ('[FAIL] [{0}] failed after {1} attempts (last exit code {2})' -f $Src, $Ctx.MaxAttempts, $rc)
    return [pscustomobject]@{ Index = $Index; Status = 'failed'; Src = $Src }
}

$results = @{}
function Receive-AllJobs {
    foreach ($j in @(Get-Job)) {
        foreach ($o in @(Receive-Job -Job $j -ErrorAction Continue)) {
            if ($o -is [string]) { Write-Host $o }
            elseif ($null -ne $o -and $o.PSObject.Properties['Status']) { $results[[int]$o.Index] = $o }
            elseif ($null -ne $o) { Write-Host ($o | Out-String).TrimEnd() }
        }
    }
}

$interrupted = $true
try {
    for ($n = 0; $n -lt $entries.Count; $n++) {
        while (@(Get-Job -State Running).Count -ge [int]$s['ParallelJobs']) {
            Receive-AllJobs
            Start-Sleep -Milliseconds 300
        }
        $e = $entries[$n]
        [void](Start-Job -ScriptBlock $worker -ArgumentList $n, $e.Src, $e.Dest, $ctx)
    }
    while (@(Get-Job -State Running).Count -gt 0) {
        Receive-AllJobs
        Start-Sleep -Milliseconds 300
    }
    Receive-AllJobs
    $interrupted = $false
} finally {
    if ($interrupted) {
        Write-Host ''
        Write-Host '[WARN] Interrupted - stopping running syncs'
        # rclone.exe children of our jobs are found by their --log-file path inside our logs folder
        try {
            Get-CimInstance Win32_Process -Filter "Name='rclone.exe'" |
                Where-Object { $_.CommandLine -and $_.CommandLine.Contains($LogDir) } |
                ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        } catch { }
    }
    Get-Job | Stop-Job -ErrorAction SilentlyContinue
    Get-Job | Remove-Job -Force -ErrorAction SilentlyContinue
    if ($null -ne $lockStream) { $lockStream.Dispose() }
}

# ---- summary ---------------------------------------------------------------------
$ok = 0; $skipped = 0; $failed = 0; $failedList = @()
for ($n = 0; $n -lt $entries.Count; $n++) {
    $status = 'failed'
    if ($results.ContainsKey($n)) { $status = $results[$n].Status }
    if ($status -eq 'ok') { $ok++ }
    elseif ($status -eq 'skipped') { $skipped++ }
    else { $failed++; $failedList += $entries[$n].Src }
}

Write-Host ''
Write-Host '================================'
if ($failed -eq 0) {
    Write-Host "[OK] SYNC COMPLETE - ok: $ok, skipped: $skipped, failed: 0"
} else {
    Write-Host "[FAIL] SYNC FINISHED WITH ERRORS - ok: $ok, skipped: $skipped, failed: $failed"
    foreach ($f in $failedList) { Write-Host "   - $f" }
}
Write-Host "Logs: $LogDir"
Write-Host '================================'

if ($failed -gt 0) { exit 1 }
exit 0
