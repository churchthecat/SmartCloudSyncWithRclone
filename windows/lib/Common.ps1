# Shared helpers for the Windows version of SmartCloudSyncWithRclone.
# NOTE: keep this file ASCII-only. Windows PowerShell 5.1 reads BOM-less files as ANSI.

function Get-DefaultSettings {
    return @{
        Remote       = ''
        HomeDir      = $env:USERPROFILE
        Mode         = 'live'
        Delete       = $false
        MaxDelete    = 100
        SizeOnly     = $true
        SkipEmpty    = $true
        MinAge       = '10s'
        Transfers    = 2
        Checkers     = 1
        TpsLimit     = 5
        ParallelJobs = 2
        BwLimit      = '0'
        MaxAttempts  = 3
        RetryDelay   = 5
        MaxLogBytes  = 10485760
        ExcludeFile  = ''
        ExtraArgs    = ''
    }
}

function ConvertTo-Bool {
    param($Value)
    if ($Value -is [bool]) { return $Value }
    switch -Regex (([string]$Value).Trim().ToLower()) {
        '^(true|yes|1|on)$'  { return $true }
        '^(false|no|0|off)$' { return $false }
    }
    throw "Cannot interpret '$Value' as true/false"
}

# Defaults, overridden by config\config.psd1 (a PowerShell data file - it cannot run code).
function Get-Settings {
    param([string]$ProjectRoot)
    $s = Get-DefaultSettings
    $s['ExcludeFile'] = Join-Path $ProjectRoot 'config\exclude.conf'
    $cfg = Join-Path $ProjectRoot 'config\config.psd1'
    if (Test-Path -LiteralPath $cfg) {
        $user = Import-PowerShellDataFile -LiteralPath $cfg -ErrorAction Stop
        foreach ($k in @($user.Keys)) {
            if ($s.ContainsKey($k)) {
                if ($null -ne $user[$k] -and ([string]$user[$k]) -ne '') { $s[$k] = $user[$k] }
            } else {
                Write-Warning "Unknown setting '$k' in config.psd1 (ignored)"
            }
        }
    }
    $s['Remote'] = ([string]$s['Remote']).Trim().TrimEnd(':')
    return $s
}

# Parses config\folders.conf ("Local:Remote" per line).
# Local part may be relative to HomeDir ("Documents") or absolute ("D:\Photos").
function Read-Folders {
    param([string]$Path)
    $entries = New-Object System.Collections.ArrayList
    $bad = New-Object System.Collections.ArrayList
    foreach ($raw in [System.IO.File]::ReadAllLines($Path)) {
        $line = $raw.Trim()
        if ($line -eq '' -or $line.StartsWith('#')) { continue }
        $start = 0
        if ($line -match '^[A-Za-z]:[\\/]') { $start = 2 }      # skip the drive letter colon
        $i = $line.IndexOf(':', $start)
        if ($i -lt 0) { [void]$bad.Add($line); continue }
        $src  = $line.Substring(0, $i).Trim().Replace('\', '/').TrimEnd('/')
        $dest = $line.Substring($i + 1).Trim().Replace('\', '/').TrimEnd('/')
        if ($src -eq '' -or $dest -eq '') { [void]$bad.Add($line); continue }
        [void]$entries.Add([pscustomobject]@{ Src = $src; Dest = $dest })
    }
    return [pscustomobject]@{ Entries = @($entries); Bad = @($bad) }
}

function Test-SafeSource {
    param([string]$Src)
    if ($Src -eq '.' -or $Src -eq '..') { return $false }
    if ($Src.StartsWith('/')) { return $false }                  # ambiguous / UNC: not supported
    if ($Src -match '^[A-Za-z]:/?$') { return $false }           # a whole drive
    if (@($Src -split '/') -contains '..') { return $false }
    return $true
}

function Get-LocalPath {
    param([string]$HomeDir, [string]$Src)
    $p = $Src.Replace('/', '\')
    if ($p -match '^[A-Za-z]:') { return $p }
    return (Join-Path $HomeDir $p)
}

# Prints problems and returns $true when everything is fine.
function Test-Setup {
    param([string]$ProjectRoot, [hashtable]$Settings)
    $errors = 0
    $s = $Settings
    Write-Host 'Validating configuration...'

    $cfg = Join-Path $ProjectRoot 'config\config.psd1'
    $folders = Join-Path $ProjectRoot 'config\folders.conf'
    if (-not (Test-Path -LiteralPath $cfg)) {
        Write-Host "[FAIL] Missing $cfg (copy config\config.example.psd1)"; $errors++
    }
    if (-not (Test-Path -LiteralPath $folders)) {
        Write-Host "[FAIL] Missing $folders (copy config\folders.windows.example.conf)"; $errors++
    }

    if ($s['Mode'] -ne 'live' -and $s['Mode'] -ne 'dry-run') {
        Write-Host "[FAIL] Mode must be 'live' or 'dry-run' (got '$($s['Mode'])')"; $errors++
    }

    foreach ($k in 'Transfers', 'Checkers', 'TpsLimit', 'ParallelJobs', 'MaxDelete', 'MaxAttempts') {
        $n = 0
        if (-not [int]::TryParse([string]$s[$k], [ref]$n) -or $n -lt 1) {
            Write-Host "[FAIL] $k must be a positive integer (got '$($s[$k])')"; $errors++
        }
    }

    if (-not (Test-Path -LiteralPath $s['HomeDir'] -PathType Container)) {
        Write-Host "[FAIL] HomeDir does not exist: $($s['HomeDir'])"; $errors++
    }

    $rclone = Get-Command rclone -ErrorAction SilentlyContinue
    if (-not $rclone) {
        Write-Host '[FAIL] rclone not found in PATH (install: winget install Rclone.Rclone)'; $errors++
    } elseif ($s['Remote'] -eq '') {
        Write-Host '[FAIL] Remote is not set in config\config.psd1'; $errors++
    } else {
        $remotes = @(& rclone listremotes 2>$null)
        if ($remotes -notcontains ($s['Remote'] + ':')) {
            Write-Host "[FAIL] rclone remote '$($s['Remote'])' not found (see: rclone listremotes / rclone config)"; $errors++
        }
    }

    if (Test-Path -LiteralPath $folders) {
        $f = Read-Folders -Path $folders
        foreach ($b in $f.Bad) {
            Write-Host "[FAIL] Invalid line in folders.conf (expected Local:Remote): $b"; $errors++
        }
        if ($f.Entries.Count -eq 0 -and $f.Bad.Count -eq 0) { Write-Host '[WARN] folders.conf has no entries' }
        $deleteOn = [bool]$s['Delete']
        for ($i = 0; $i -lt $f.Entries.Count; $i++) {
            $e = $f.Entries[$i]
            if (-not (Test-SafeSource $e.Src)) {
                Write-Host "[FAIL] Unsafe source '$($e.Src)' (no '..', no bare drives, no leading '/')"; $errors++
                continue
            }
            $lp = Get-LocalPath -HomeDir $s['HomeDir'] -Src $e.Src
            if (-not (Test-Path -LiteralPath $lp -PathType Container)) {
                Write-Host "[WARN] Source folder does not exist (will be skipped): $lp"
            }
            for ($j = $i + 1; $j -lt $f.Entries.Count; $j++) {
                $a = $e.Dest; $b = $f.Entries[$j].Dest
                if ($a -eq $b -or $a.StartsWith($b + '/') -or $b.StartsWith($a + '/')) {
                    if ($deleteOn) {
                        Write-Host "[FAIL] Destinations overlap with mirror delete on: '$a' and '$b'"; $errors++
                    } else {
                        Write-Host "[WARN] Destinations overlap: '$a' and '$b'"
                    }
                }
            }
        }
    }

    if ($errors -gt 0) { Write-Host 'Validation FAILED'; return $false }
    Write-Host '[OK] Configuration OK'
    return $true
}
