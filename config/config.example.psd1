# SmartCloudSyncWithRclone settings (Windows).
# Copy to config\config.psd1 and edit - install does this for you.
# This is a PowerShell data file: only plain values, no code. Command-line options override it.
@{
    # Name of your rclone remote (see: rclone listremotes). A trailing ":" is optional.
    Remote = 'my_remote'

    # Local root; folders.conf paths are relative to it. Empty = your user profile (C:\Users\<you>).
    HomeDir = ''

    # 'live' or 'dry-run' (preview only)
    Mode = 'live'

    # $false = only copy new/changed files, never delete on the remote.
    # $true  = mirror: files deleted locally are deleted remotely too.
    Delete = $false

    # Safety net for mirror delete: abort a folder that would delete more than this many files
    MaxDelete = 100

    # Compare by size only (for remotes without usable hashes/modtimes; misses same-size edits)
    SizeOnly = $true

    # Skip zero-byte files
    SkipEmpty = $true

    # Skip files modified within this time (avoids half-written files)
    MinAge = '10s'

    # Parallelism per folder, and number of folders synced at once
    Transfers = 2
    Checkers = 1
    ParallelJobs = 2

    # Max API transactions per second (lowered by 1 on every retry)
    TpsLimit = 5

    # Bandwidth limit: '0' = unlimited, e.g. '5M'. Also settable with: smartcloud-bandwidth
    BwLimit = '0'

    # Attempts per folder and pause between them (seconds)
    MaxAttempts = 3
    RetryDelay = 5
}
