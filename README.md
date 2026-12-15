# SmartCloudSyncWithRclone

**SmartCloudSyncWithRclone** is a tool for **Linux (Bash)** and **Windows (PowerShell)**, built on [rclone](https://rclone.org/), that syncs selected local folders to a cloud remote. It supports dry-run previews, optional mirror delete, skipping empty files, parallel folders and gentle retries for rate-limited remotes. It works with most cloud services, provided rclone access is included in your plan. rclone can also encrypt before upload (see the rclone `crypt` remote).

---

## Features

- Sync multiple local folders to cloud remotes (several at once, configurable)
- Dry-run mode to preview changes
- Optional mirror delete (off by default, with a deletion safety cap)
- Skips empty files (configurable)
- Retries with a lower API rate on failure; clear per-folder summary and exit code
- Single-instance lock, per-folder logs with rotation

---

## Requirements

- **Linux:** Bash 4.3+ and `flock` (util-linux)
- **Windows:** Windows PowerShell 5.1 (built in) or PowerShell 7+. WSL is *not* needed; see [Windows](#windows)
- [rclone](https://rclone.org/) installed and a remote configured (`rclone config`)

---

## Setup (Linux)

```bash
git clone https://github.com/churchthecat/SmartCloudSyncWithRclone.git
cd SmartCloudSyncWithRclone
./install.sh
```

`install.sh` makes the scripts executable, creates `config/config.sh`, `config/folders.conf` and `config/exclude.conf` from the examples (it never overwrites existing files) and installs two commands: `smartcloud` and `smartcloud-bandwidth`. Set `BIN_DIR=~/.local/bin` to install without sudo.

Then edit:

1. `config/config.sh`: at least `REMOTE` (your rclone remote name, see `rclone listremotes`).
2. `config/folders.conf`: which folders to sync.
3. `config/exclude.conf`: patterns to skip.

> Cloning/editing on Windows? `.gitattributes` keeps shell scripts on LF line endings. If a script lost its executable bit, run `git update-index --chmod=+x <file>` and commit, or just run `./install.sh`.

### Folder mapping (`config/folders.conf`)

One `LocalFolder:RemotePath` per line. Local folders are relative to `HOME_DIR`. Lines starting with `#` are comments.

```
Music:Music
Torrents:Torrents
Documents:Private/DEVICE/Documents
Pictures:Private/DEVICE/Pictures
```

Absolute paths and `..` are rejected. With mirror delete on, overlapping remote paths (e.g. `Private` and `Private/Docs`) are rejected too, because they would delete each other's files.

### Excluding files (`config/exclude.conf`)

rclone filter patterns, one per line:

```
*.part
*.torrent
.cache/**
.local/**
.snap/**
```

---

## Windows

The `windows\` folder is a native PowerShell port with the same behaviour as the Linux version (dry-run, optional mirror delete, retries, parallel folders, logs, lock, validation, exit codes).

### Setup

1. Install rclone and configure a remote (the remote name goes into the config below):

   ```powershell
   winget install Rclone.Rclone
   rclone config
   ```

2. Get the repo (`git clone` or download the zip), then in PowerShell or cmd:

   ```powershell
   powershell -ExecutionPolicy Bypass -File windows\Install.ps1
   ```

   (or double-click `windows\install.cmd`). This unblocks the downloaded files, creates `config\config.psd1`, `config\folders.conf` and `config\exclude.conf` from the Windows examples (never overwriting), and adds `windows\` to your user PATH so `smartcloud` works from any **new** terminal. No admin rights and no ExecutionPolicy change are needed, because the `.cmd` shims start PowerShell with `-ExecutionPolicy Bypass` for this script only.

3. Edit `config\config.psd1` (at least `Remote`) and `config\folders.conf`, then check and preview:

   ```powershell
   smartcloud --validate
   smartcloud --dry-run
   smartcloud
   ```

Options are the same as on Linux and work with one or two dashes (`--dry-run` or `-DryRun`): `--mode`, `--dry-run`, `--delete`, `--no-delete`, `--parallel N`, `--extra "..."`, `--validate`, `--version`, `--help`. The exit code is `0` only if every folder succeeded.

### Windows settings

Settings are in `config\config.psd1` (a PowerShell data file; plain values only). Keys match the Linux `config.sh` table above: `Remote`, `HomeDir` (empty = `C:\Users\<you>`), `Mode`, `Delete`, `MaxDelete`, `SizeOnly`, `SkipEmpty`, `MinAge`, `Transfers`, `Checkers`, `TpsLimit`, `ParallelJobs`, `BwLimit`, `MaxAttempts`, `RetryDelay`.

`folders.conf` uses the same `Local:Remote` format. Local folders are relative to `HomeDir`, or absolute like `D:\Photos`. Forward or back slashes both work. If OneDrive redirects Documents/Pictures/Desktop, use the real path, e.g. `OneDrive\Documents`. UNC paths (`\\server\share`) are not supported.

### Daily schedule and bandwidth

```powershell
powershell -ExecutionPolicy Bypass -File windows\Install.ps1 -Schedule 03:00     # daily 03:00 via Task Scheduler
powershell -ExecutionPolicy Bypass -File windows\Install.ps1 -Unschedule         # remove it

smartcloud-bandwidth limit 5M
smartcloud-bandwidth unlimited
smartcloud-bandwidth status
```

The scheduled task runs while you are logged on and catches up after a missed run. Logs are in `logs\<folder>.log`.

---

## Usage (Linux)

```bash
smartcloud --dry-run          # preview only, changes nothing
smartcloud                    # live sync
smartcloud --delete           # live sync with mirror delete
smartcloud --parallel 3       # 3 folders at a time
smartcloud --extra "--bwlimit 1M"
smartcloud --help
```

Command-line flags override `config/config.sh`. `--extra` takes rclone flags split on spaces (no quoting inside).

Exit code is `0` if every folder succeeded (missing local folders are skipped with a warning) and `1` if any folder failed, so it works in cron or systemd timers.

### Bandwidth

```bash
smartcloud-bandwidth limit 5M
smartcloud-bandwidth unlimited
smartcloud-bandwidth status
```

This edits `BWLIMIT` in `config/config.sh`.

---

## Settings (`config/config.sh`)

| Setting | Default | Meaning |
|---|---|---|
| `REMOTE` | (required) | rclone remote name |
| `HOME_DIR` | `$HOME` | local root for `folders.conf` |
| `MODE` | `live` | `live` or `dry-run` |
| `DELETE` | `false` | `false` = `rclone copy` (never deletes). `true` = `rclone sync` (mirror) |
| `MAX_DELETE` | `100` | abort a folder that would delete more files than this (mirror only) |
| `SIZE_ONLY` | `true` | compare by size only |
| `SKIP_EMPTY` | `true` | skip zero-byte files |
| `MIN_AGE` | `10s` | skip files modified more recently than this |
| `TRANSFERS` / `CHECKERS` | `2` / `1` | rclone parallelism per folder |
| `TPSLIMIT` | `5` | API transactions/s; lowered by 1 on each retry |
| `PARALLEL_JOBS` | `2` | folders synced simultaneously |
| `BWLIMIT` | `0` | bandwidth limit (`0` = unlimited) |
| `MAX_ATTEMPTS` / `RETRY_DELAY` | `3` / `5` | retries per folder, seconds between them |
| `EXCLUDE_FILE` | `config/exclude.conf` | exclude patterns |

---

## Notes and caveats

- **`SIZE_ONLY=true`** is useful for remotes without reliable hashes or modification times, but a file edited without changing size is not re-uploaded (SQLite databases, small text edits). Set it to `false` if your remote supports hashes.
- **Mirror delete** removes remote files that no longer exist locally. Run `smartcloud --dry-run --delete` first.
- **Skipping empty files** also skips placeholders like `.gitkeep`; set `SKIP_EMPTY=false` if you need them.
- Logs: `logs/<folder>.log` (Windows: `logs\<folder>.log`), rotated at 10 MiB (one old copy kept).
- Only one sync runs at a time (`flock` on Linux, an exclusive lock file on Windows); a crashed run never leaves a stuck lock.

## Development

```bash
scripts/version_bump.sh 2.6.0   # writes VERSION (single source of truth)
tools/create_release.sh         # builds release/SmartCloudSyncWithRclone-<version>.tar.gz + .sha256
tools/interactive_builder.sh    # add a folders.conf entry interactively
scripts/remote_setup.sh         # check rclone remotes
```

See [CHANGELOG.md](CHANGELOG.md).
