# Changelog

## 2.6.0

### Added
- **Native Windows version** (`windows\`, PowerShell 5.1+, no WSL needed): `SmartCloudSync.ps1` engine with the same features as the Linux one (dry-run, optional mirror delete with `MaxDelete`, retries with lower TPS, parallel folders, per-folder logs with rotation, single-instance lock, validation, honest exit codes), `Install.ps1` (config files, PATH, optional daily Task Scheduler job), `Set-Bandwidth.ps1`, and `smartcloud.cmd` / `smartcloud-bandwidth.cmd` shims.
- Windows config examples: `config/config.example.psd1`, `folders.windows.example.conf`, `exclude.windows.example.conf` (settings live in a PowerShell data file, which cannot execute code).
- `.gitattributes` rules for `.ps1`, `.psd1`, `.cmd`; `.gitignore` covers `config/config.psd1`.
- `tools/create_release.sh` now includes `windows\`.

## 2.5.0

### Fixed
- **Dry-run actually works.** `smartcloud --dry-run` / `--mode dry-run` used to be ignored and ran a live sync. `main.sh` now forwards all arguments to the engine, and the engine no longer overwrites the mode.
- **`config/config.sh` is now used.** `REMOTE`, `HOME_DIR`, `TRANSFERS`, `CHECKERS`, `BWLIMIT`, `DELETE`, `MODE` and `EXCLUDE_FILE` were previously ignored (the engine hardcoded `REMOTE="internxt"`).
- **Mirror delete is opt-in.** With `DELETE=false` (default) the engine uses `rclone copy`; with `DELETE=true` it uses `rclone sync --delete-during --max-delete`. Previously it always deleted.
- **Retries work.** `set -e` made the retry/TPS-reduction code unreachable. Errors are handled explicitly now, failures are reported per folder, and the exit code is non-zero if any folder fails.
- **Lock is robust.** Uses `flock` instead of a stale-prone `/tmp` file.
- Arguments are passed to rclone as arrays (paths with spaces work).
- Skipping empty files (documented in the README) is now implemented (`SKIP_EMPTY`).
- Logs are rotated at 10 MiB.
- `validator.sh` no longer needs the executable bit; it also checks the remote exists, numeric settings, unsafe source paths and overlapping destinations.
- `version_bump.sh` only writes `VERSION` (it used to `sed` every file containing `VERSION=`, including `.git`). `VERSION` is the single source of truth.
- Release scripts use an allowlist (they previously omitted the engine and could include personal config); `release_builder.sh` now just calls `create_release.sh`.
- `interactive_builder.sh` writes the correct `Local:Remote` format.
- `bandwidth.sh` now persists `BWLIMIT` in `config.sh`; `install.sh` installs it as `smartcloud-bandwidth`.

### Added
- `lib/common.sh` (shared defaults/parsing), `.gitattributes`, `CHANGELOG.md`.
- `--delete`, `--no-delete`, `--live`, `--version`, `--help`; unknown options are now an error.
