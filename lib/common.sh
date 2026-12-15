# shellcheck shell=bash
# Shared helpers for SmartCloudSyncWithRclone.
# Sourced by sync_engine.sh, validator.sh and tools/*.sh - not meant to be run directly.

# Trim leading/trailing whitespace and any CR (Windows line endings).
trim() {
    local s="${1//$'\r'/}"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    printf '%s' "$s"
}

# Single source of truth for every setting and its default.
# config/config.sh overrides these; command-line flags override both.
set_defaults() {
    REMOTE=""                                  # rclone remote name (no trailing colon needed)
    HOME_DIR="$HOME"                           # local root that folders.conf paths are relative to
    MODE="live"                                # live | dry-run
    DELETE=false                               # true = mirror (delete remote files missing locally)
    SIZE_ONLY=true                             # compare by size only (no hash/modtime)
    SKIP_EMPTY=true                            # skip zero-byte files
    TRANSFERS=2
    CHECKERS=1
    TPSLIMIT=5                                 # max API transactions/s (lowered on retry)
    PARALLEL_JOBS=2                            # folders synced at the same time
    BWLIMIT=0                                  # 0 = unlimited, e.g. "5M"
    MAX_DELETE=100                             # abort a folder if it would delete more than this
    MIN_AGE="10s"                              # skip files modified more recently than this
    MAX_ATTEMPTS=3
    RETRY_DELAY=5
    MAX_LOG_BYTES=10485760                     # rotate a folder log above 10 MiB
    EXCLUDE_FILE="$PROJECT_ROOT/config/exclude.conf"
    EXTRA_ARGS=""
}

load_config() {
    local file="$1"
    if [[ -f "$file" ]]; then
        # shellcheck disable=SC1090
        source "$file"
    fi
    REMOTE="${REMOTE%:}"
}

# Parse folders.conf ("Local:Remote" per line, # comments, blank lines allowed).
# Fills FOLDER_SRC[], FOLDER_DEST[] and FOLDER_BAD[] (lines that could not be parsed).
parse_folders() {
    local file="$1" line src dest
    FOLDER_SRC=(); FOLDER_DEST=(); FOLDER_BAD=()
    [[ -f "$file" ]] || return 1
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="$(trim "$line")"
        [[ -z "$line" || "${line:0:1}" == "#" ]] && continue
        if [[ "$line" != *:* ]]; then
            FOLDER_BAD+=("$line")
            continue
        fi
        src="$(trim "${line%%:*}")"
        dest="$(trim "${line#*:}")"
        src="${src%/}"
        dest="${dest%/}"
        if [[ -z "$src" || -z "$dest" ]]; then
            FOLDER_BAD+=("$line")
            continue
        fi
        FOLDER_SRC+=("$src")
        FOLDER_DEST+=("$dest")
    done < "$file"
    return 0
}

# Lowercase true/false normaliser: prints "true" or "false" (anything else -> empty, exit 1).
as_bool() {
    case "${1,,}" in
        true|yes|1|on)  echo true ;;
        false|no|0|off) echo false ;;
        *) return 1 ;;
    esac
}
