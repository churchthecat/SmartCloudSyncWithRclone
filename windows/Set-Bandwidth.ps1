# Persistently set the bandwidth limit (BwLimit in config\config.psd1).
#   smartcloud-bandwidth limit [RATE]   (default 5M, e.g. 500k, 2M)
#   smartcloud-bandwidth unlimited
#   smartcloud-bandwidth status
# NOTE: keep this file ASCII-only.
$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$cfg = Join-Path $ProjectRoot 'config\config.psd1'

function Show-Usage {
    Write-Host 'Usage:'
    Write-Host '  smartcloud-bandwidth limit [RATE]   limit bandwidth (default 5M, e.g. 500k, 2M)'
    Write-Host '  smartcloud-bandwidth unlimited      remove the limit'
    Write-Host '  smartcloud-bandwidth status         show the current setting'
}

if (-not (Test-Path -LiteralPath $cfg)) {
    Write-Host 'config\config.psd1 not found - run windows\Install.ps1 first'
    exit 1
}

function Set-BwLimit {
    param([string]$Value)
    $text = [System.IO.File]::ReadAllText($cfg)
    $line = "    BwLimit = '$Value'"
    if ($text -match '(?m)^[ \t]*BwLimit[ \t]*=[^\r\n]*') {
        $text = [regex]::Replace($text, '(?m)^[ \t]*BwLimit[ \t]*=[^\r\n]*', $line)
    } else {
        $idx = $text.LastIndexOf('}')
        if ($idx -lt 0) { throw 'config.psd1 looks malformed (no closing brace)' }
        $text = $text.Substring(0, $idx) + $line + "`r`n" + $text.Substring($idx)
    }
    [System.IO.File]::WriteAllText($cfg, $text)
}

$cmd = ''
if ($args.Count -gt 0) { $cmd = ([string]$args[0]).ToLower() }

switch ($cmd) {
    'limit' {
        $rate = '5M'
        if ($args.Count -gt 1) { $rate = [string]$args[1] }
        if ($rate -notmatch '^[0-9]+(\.[0-9]+)?[bBkKMGTP]?$') {
            Write-Host "Invalid rate: $rate (examples: 500k, 5M)"
            exit 1
        }
        Set-BwLimit $rate
        Write-Host "Bandwidth limited to $rate (per second)"
    }
    'unlimited' {
        Set-BwLimit '0'
        Write-Host 'Bandwidth unlimited'
    }
    'status' {
        $m = Select-String -LiteralPath $cfg -Pattern '^\s*BwLimit\s*=' | Select-Object -First 1
        if ($m) { Write-Host $m.Line.Trim() } else { Write-Host 'BwLimit not set (unlimited)' }
    }
    default {
        Show-Usage
        exit 1
    }
}
