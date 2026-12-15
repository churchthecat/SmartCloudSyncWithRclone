#!/usr/bin/env bash
# SmartCloudSyncWithRclone - sync engine
#
# Deliberately NOT using `set -e`: errors are handled explicitly so that the
# retry logic and the per-folder summary keep working when rclone fails.
set -uo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$SCRIPT_PATH")"

# shellcheck source=lib/common.sh
source "$PROJECT_ROOT/lib/common.sh"

VERSION="$(tr -d '[:space:]' < "$PROJECT_ROOT/VERSION" 2>/dev/null || true)"
VERSION="${VERSION:-unknown}"

CONFIG_FILE="$PROJECT_ROOT/config/config.sh"
FOLDERS_FILE="$PROJECT_ROOT/config/folders.conf"
VALIDATOR="$PROJECT_ROOT/validator.sh"
LOG_DIR="$PROJECT_ROOT/logs"

die() { echo "❌ $*" >&2; exit 2; }

usage() {
    cat <<USAGE
SmartCloudSyncWithRclone v$VERSION

Usage: smartcloud [options]

  --mode live|dry-run   live (default) or preview only
  --dry-run             same as --mode dry-run
  --delete              mirror: delete remote files that no longer exist locally
  --no-delete           never delete on the remote (default)
  --parallel N          folders to sync at the same time
  --extra "ARGS"        extra rclone flags (split on spaces, no quoting)
  -V, --version         print version
  -h, --help            this help

Settings live in config/config.sh; command-line flags override them.
USAGE
}

# --- settings: defaults < config/config.sh < command line --------------------
set_defaults
load_config "$CONFIG_FILE"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)     [[ $# -ge 2 ]] || die "--mode needs a value"; MODE="$2"; shift 2 ;;
        --dry-run)  MODE="dry-run"; shift ;;
        --live)     MODE="live"; shift ;;
        --delete)   DELETE=true; shift ;;
        --no-delete) DELETE=false; shift ;;
        --extra)    [[ $# -ge 2 ]] || die "--extra needs a value"; EXTRA_ARGS="$2"; shift 2 ;;
        --parallel) [[ $# -ge 2 ]] || die "--parallel needs a value"; PARALLEL_JOBS="$2"; shift 2 ;;
        -V|--version) echo "SmartCloudSyncWithRclone $VERSION"; exit 0 ;;
        -h|--help)  usage; exit 0 ;;
        *)          usage >&2; die "Unknown option: $1" ;;
    esac
done

[[ "$MODE" == "live" || "$MODE" == "dry-run" ]] || die "Invalid mode '$MODE' (use live or dry-run)"
[[ "$PARALLEL_JOBS" =~ ^[1-9][0-9]*$ ]] || die "--parallel / PARALLEL_JOBS must be a positive integer"
DELETE="$(as_bool "$DELETE")"         || die "DELETE must be true or false"
SIZE_ONLY="$(as_bool "$SIZE_ONLY")"   || die "SIZE_ONLY must be true or false"
SKIP_EMPTY="$(as_bool "$SKIP_EMPTY")" || die "SKIP_EMPTY must be true or false"

# wait -n needs bash 4.3+
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
    die "bash 4.3 or newer is required (found $BASH_VERSION)"
fi
command -v flock >/dev/null 2>&1 || die "flock not found (install util-linux)"

echo
echo "================================"
echo "SmartCloudSyncWithRclone v$VERSION"
echo "Started: $(date)"
echo "================================"
if [[ "$MODE" == "dry-run" ]]; then
    echo "Mode: DRY RUN (nothing will be changed)"
else
    echo "Mode: live"
fi
if [[ "$DELETE" == true ]]; then
    echo "Mirror delete: ON (max $MAX_DELETE deletions per folder)"
else
    echo "Mirror delete: off (copy only)"
fi
echo "Parallel folders: $PARALLEL_JOBS"
echo

# --- lock: flock is released automatically on exit, even after kill -9 -------
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/smartcloud-$(id -u).lock"
exec 9>"$LOCK_FILE" || die "Cannot open lock file $LOCK_FILE"
if ! flock -n 9; then
    echo "⚠ Another sync is already running."
    exit 1
fi

# --- validation ---------------------------------------------------------------
[[ -f "$VALIDATOR" ]] || { echo "❌ validator.sh missing"; exit 1; }
bash "$VALIDATOR" --delete "$DELETE" || exit 1
echo

parse_folders "$FOLDERS_FILE" || { echo "❌ Missing folders.conf"; exit 1; }

mkdir -p "$LOG_DIR"
STATUS_DIR="$(mktemp -d)"
cleanup() { rm -rf "$STATUS_DIR"; }
trap cleanup EXIT
trap 'echo; echo "⚠ Interrupted - stopping running syncs"; kill $(jobs -p) 2>/dev/null; wait 2>/dev/null; exit 130' INT TERM

# --- rclone arguments shared by every folder ----------------------------------
COMMON_ARGS=(
    --fast-list
    --check-first
    --min-age "$MIN_AGE"
    --transfers "$TRANSFERS"
    --checkers "$CHECKERS"
    --retries 3
    --low-level-retries 5
    --stats 10s
    --log-level INFO
)
[[ "$SIZE_ONLY"  == true ]] && COMMON_ARGS+=(--size-only)
[[ "$SKIP_EMPTY" == true ]] && COMMON_ARGS+=(--min-size 1B)
if [[ -n "$BWLIMIT" && "$BWLIMIT" != "0" ]]; then
    COMMON_ARGS+=(--bwlimit "$BWLIMIT")
fi
if [[ -f "$EXCLUDE_FILE" ]]; then
    COMMON_ARGS+=(--exclude-from "$EXCLUDE_FILE")
else
    echo "⚠ Exclude file not found ($EXCLUDE_FILE) - continuing without excludes"
fi
EXTRA_ARR=()
if [[ -n "$EXTRA_ARGS" ]]; then
    read -r -a EXTRA_ARR <<< "$EXTRA_ARGS"
fi

if [[ "$DELETE" == true ]]; then
    SUBCMD="sync"
    MODE_ARGS=(--delete-during --max-delete "$MAX_DELETE")
else
    SUBCMD="copy"
    MODE_ARGS=()
fi
[[ "$MODE" == "dry-run" ]] && MODE_ARGS+=(--dry-run)

rotate_log() {
    local f="$1" size
    [[ -f "$f" ]] || return 0
    size="$(stat -c %s "$f" 2>/dev/null || echo 0)"
    if (( size > MAX_LOG_BYTES )); then
        mv -f "$f" "$f.1"
    fi
}

# --- one folder, with retries (runs as a background job) ----------------------
run_sync() {
    local idx="$1" src="$2" dest="$3"
    local local_src="$HOME_DIR/$src"
    local log_file="$LOG_DIR/${src//\//_}.log"
    local status_file="$STATUS_DIR/$idx"
    local tps="$TPSLIMIT" attempt=1 rc=0

    echo "▶ [$src] $local_src -> $REMOTE:$dest"
    echo "  [$src] log: $log_file"

    if [[ ! -d "$local_src" ]]; then
        echo "⚠ [$src] local folder missing - skipped"
        echo "skipped|$src" > "$status_file"
        return 0
    fi

    rotate_log "$log_file"
    printf '\n=== %s | %s | %s ===\n' "$(date '+%F %T')" "$SUBCMD" "$MODE" >> "$log_file"

    while (( attempt <= MAX_ATTEMPTS )); do
        echo "  [$src] attempt $attempt/$MAX_ATTEMPTS (tpslimit $tps)"

        rclone "$SUBCMD" "$local_src" "$REMOTE:$dest" \
            "${COMMON_ARGS[@]}" \
            "${MODE_ARGS[@]+"${MODE_ARGS[@]}"}" \
            --tpslimit "$tps" \
            --log-file "$log_file" \
            "${EXTRA_ARR[@]+"${EXTRA_ARR[@]}"}"
        rc=$?

        if (( rc == 0 )); then
            echo "✅ [$src] done"
            echo "ok|$src" > "$status_file"
            return 0
        fi

        echo "⚠ [$src] rclone exited with code $rc"
        (( tps > 1 )) && tps=$((tps - 1))
        attempt=$((attempt + 1))
        if (( attempt <= MAX_ATTEMPTS )); then
            echo "  [$src] lowering tpslimit to $tps and retrying in ${RETRY_DELAY}s"
            sleep "$RETRY_DELAY"
        fi
    done

    echo "❌ [$src] failed after $MAX_ATTEMPTS attempts (last exit code $rc)"
    echo "failed|$src" > "$status_file"
    return 1
}

# --- run all folders, at most PARALLEL_JOBS at once ---------------------------
TOTAL="${#FOLDER_SRC[@]}"
if (( TOTAL == 0 )); then
    echo "⚠ No folders configured in folders.conf"
    exit 0
fi

for (( i = 0; i < TOTAL; i++ )); do
    while (( $(jobs -rp | wc -l) >= PARALLEL_JOBS )); do
        wait -n 2>/dev/null || true
    done
    run_sync "$i" "${FOLDER_SRC[$i]}" "${FOLDER_DEST[$i]}" < /dev/null &
done
wait

# --- summary ------------------------------------------------------------------
OK=0; SKIPPED=0; FAILED=0; FAILED_LIST=()
for (( i = 0; i < TOTAL; i++ )); do
    line="$(cat "$STATUS_DIR/$i" 2>/dev/null || echo "failed|${FOLDER_SRC[$i]}")"
    case "${line%%|*}" in
        ok)      OK=$((OK + 1)) ;;
        skipped) SKIPPED=$((SKIPPED + 1)) ;;
        *)       FAILED=$((FAILED + 1)); FAILED_LIST+=("${line#*|}") ;;
    esac
done

echo
echo "================================"
if (( FAILED == 0 )); then
    echo "✅ SYNC COMPLETE - ok: $OK, skipped: $SKIPPED, failed: 0"
else
    echo "❌ SYNC FINISHED WITH ERRORS - ok: $OK, skipped: $SKIPPED, failed: $FAILED"
    for f in "${FAILED_LIST[@]}"; do echo "   - $f"; done
fi
echo "Logs: $LOG_DIR"
echo "================================"

(( FAILED == 0 ))
