# Installs SmartCloudSyncWithRclone on Windows (current user, no admin rights needed).
#   powershell -ExecutionPolicy Bypass -File windows\Install.ps1
#   ... -Schedule 03:00      also create a daily Task Scheduler job
#   ... -Unschedule          remove that job
#   ... -NoPath              do not add the windows\ folder to your PATH
# NOTE: keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).
param(
    [string]$Schedule = '',
    [switch]$Unschedule,
    [switch]$NoPath
)

$ErrorActionPreference = 'Stop'
$WinDir = $PSScriptRoot
$ProjectRoot = Split-Path -Parent $WinDir
$TaskName = 'SmartCloudSyncWithRclone'

if ($Unschedule) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host "[OK] Scheduled task '$TaskName' removed"
    } else {
        Write-Host "No scheduled task '$TaskName' found"
    }
    exit 0
}

# Files downloaded as a zip are marked as "from the internet"; clear that mark.
Get-ChildItem -LiteralPath $ProjectRoot -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

if (-not (Get-Command rclone -ErrorAction SilentlyContinue)) {
    Write-Host '[WARN] rclone was not found in PATH.'
    Write-Host '       Install it with:  winget install Rclone.Rclone'
    Write-Host '       then open a NEW terminal and run:  rclone config'
}

# Create config files from the examples (never overwrites existing files)
$pairs = @(
    @('config.example.psd1',            'config.psd1'),
    @('folders.windows.example.conf',   'folders.conf'),
    @('exclude.windows.example.conf',   'exclude.conf')
)
foreach ($p in $pairs) {
    $example = Join-Path $ProjectRoot ('config\' + $p[0])
    $target  = Join-Path $ProjectRoot ('config\' + $p[1])
    if (-not (Test-Path -LiteralPath $target)) {
        Copy-Item -LiteralPath $example -Destination $target
        Write-Host "Created config\$($p[1]) - edit it before the first sync"
    }
}

# Put windows\ on the user PATH so `smartcloud` works from any terminal
if (-not $NoPath) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($null -eq $userPath) { $userPath = '' }
    $parts = @($userPath -split ';' | Where-Object { $_ -ne '' })
    $already = $false
    foreach ($part in $parts) { if ($part.TrimEnd('\') -ieq $WinDir.TrimEnd('\')) { $already = $true } }
    if (-not $already) {
        $newPath = (@($parts) + $WinDir) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
        Write-Host "[OK] Added $WinDir to your user PATH (open a new terminal to use it)"
    }
}

if ($Schedule -ne '') {
    if ($Schedule -notmatch '^\d{1,2}:\d{2}$') { throw "Invalid -Schedule '$Schedule' (use HH:mm, e.g. 03:00)" }
    $script = Join-Path $WinDir 'SmartCloudSync.ps1'
    $arg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $script
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
    $trigger = New-ScheduledTaskTrigger -Daily -At $Schedule
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 12)
    [void](Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Description 'Daily rclone sync (SmartCloudSyncWithRclone)' -Force)
    Write-Host "[OK] Scheduled task '$TaskName' created: daily at $Schedule (runs while you are logged on)"
}

Write-Host ''
Write-Host 'SmartCloud installed.'
Write-Host 'Next:'
Write-Host '  1. rclone config                       (if you have not set up your remote yet)'
Write-Host '  2. edit config\config.psd1 and config\folders.conf'
Write-Host '  3. smartcloud --validate'
Write-Host '  4. smartcloud --dry-run'
