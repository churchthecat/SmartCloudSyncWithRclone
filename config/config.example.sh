#!/usr/bin/env bash
# SmartCloudSyncWithRclone settings.
# Copy to config/config.sh and edit. Every value here is actually used.
# Command-line flags (e.g. --dry-run, --delete) override these.

# --------------------------
# Remote Settings
# --------------------------

# Name of your rclone remote (see: rclone listremotes). A trailing ":" is optional.
REMOTE="my_remote"

# Local root directory; folders.conf paths are relative to this.
HOME_DIR="$HOME"

# --------------------------
# Sync Settings
# --------------------------

# Sync mode: "live" or "dry-run" (preview only)
MODE="live"

# Mirror delete? false = only copy new/changed files, never delete on the remote.
# true = remote folders are made identical to local (files deleted locally are deleted remotely).
DELETE=false

# Safety net for mirror delete: abort a folder if it would delete more than this many files
MAX_DELETE=100

# Compare files by size only (needed for remotes without usable hashes/modtimes;
# misses edits that keep the exact same size). Set false to use rclone's default checks.
SIZE_ONLY=true

# Skip zero-byte files
SKIP_EMPTY=true

# Skip files modified within this time (avoids half-written files)
MIN_AGE="10s"

# --------------------------
# Performance / rate limiting
# --------------------------

# Simultaneous file transfers and checkers per folder
TRANSFERS=2
CHECKERS=1

# Max API transactions per second (lowered by 1 on every retry)
TPSLIMIT=5

# Number of folders synced at the same time
PARALLEL_JOBS=2

# Bandwidth limit (0 = unlimited, e.g. "5M" = 5 MiB/s). Also settable with: smartcloud-bandwidth
BWLIMIT="0"

# Attempts per folder and pause between them (seconds)
MAX_ATTEMPTS=3
RETRY_DELAY=5

# --------------------------
# Files
# --------------------------

# Exclude patterns file (default: config/exclude.conf in the project folder)
# EXCLUDE_FILE="$PROJECT_ROOT/config/exclude.conf"
