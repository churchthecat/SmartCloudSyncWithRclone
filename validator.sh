#!/usr/bin/env bash
# Validates config/config.sh and config/folders.conf before a sync.
# Usage: validator.sh [--delete true|false]   (override DELETE from the command line)
set -uo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$SCRIPT_PATH")"
CONFIG_FILE="$PROJECT_ROOT/config/config.sh"
FOLDERS_FILE="$PROJECT_ROOT/config/folders.conf"

# shellcheck source=lib/common.sh
source "$PROJECT_ROOT/lib/common.sh"

DELETE_OVERRIDE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --delete) DELETE_OVERRIDE="${2:-}"; shift 2 ;;
        *) shift ;;
    esac
done

FAIL=0
fail() { echo "❌ $*"; FAIL=1; }
warn() { echo "⚠ $*"; }

echo "🔍 Validating configuration..."

# --- required files -------------------------------------------------------------
[[ -f "$CONFIG_FILE" ]]  || fail "Missing required file: $CONFIG_FILE (copy config/config.example.sh)"
[[ -f "$FOLDERS_FILE" ]] || fail "Missing required file: $FOLDERS_FILE (copy config/folders.example.conf)"

set_defaults
load_config "$CONFIG_FILE"
[[ -n "$DELETE_OVERRIDE" ]] && DELETE="$DELETE_OVERRIDE"
DELETE="$(as_bool "$DELETE")" || { fail "DELETE must be true or false"; DELETE=false; }

# --- settings -------------------------------------------------------------------
for var in TRANSFERS CHECKERS TPSLIMIT PARALLEL_JOBS MAX_DELETE MAX_ATTEMPTS; do
    [[ "${!var}" =~ ^[1-9][0-9]*$ ]] || fail "$var must be a positive integer (got '${!var}')"
done

if [[ -z "$REMOTE" ]]; then
    fail "REMOTE is not set in config.sh"
fi

[[ -d "$HOME_DIR" ]] || fail "HOME_DIR does not exist: $HOME_DIR"

if ! command -v rclone >/dev/null 2>&1; then
    fail "rclone is not installed or not in PATH"
elif [[ -n "$REMOTE" ]]; then
    if ! rclone listremotes 2>/dev/null | grep -qxF "$REMOTE:"; then
        fail "rclone remote '$REMOTE' not found (see: rclone listremotes / rclone config)"
    fi
fi

# --- folders.conf ---------------------------------------------------------------
if [[ -f "$FOLDERS_FILE" ]]; then
    parse_folders "$FOLDERS_FILE"

    for ((i = 0; i < ${#FOLDER_BAD[@]}; i++)); do
        fail "Invalid line in folders.conf (expected Local:Remote): ${FOLDER_BAD[$i]}"
    done

    n="${#FOLDER_SRC[@]}"
    (( n == 0 && ${#FOLDER_BAD[@]} == 0 )) && warn "folders.conf has no entries"

    for ((i = 0; i < n; i++)); do
        src="${FOLDER_SRC[$i]}"
        dest="${FOLDER_DEST[$i]}"

        if [[ "$src" == /* || "$src" == "." || "$src" == ".." || "$src" == ../* || "$src" == */../* || "$src" == */.. ]]; then
            fail "Unsafe source '$src' - must be a folder inside HOME_DIR (no absolute paths or '..')"
            continue
        fi
        [[ -d "$HOME_DIR/$src" ]] || warn "Source folder does not exist (will be skipped): $HOME_DIR/$src"

        # Two entries writing to the same / nested remote path would delete each other's files in mirror mode.
        for ((j = i + 1; j < n; j++)); do
            other="${FOLDER_DEST[$j]}"
            if [[ "$dest" == "$other" || "$dest" == "$other"/* || "$other" == "$dest"/* ]]; then
                if [[ "$DELETE" == true ]]; then
                    fail "Destinations overlap with mirror delete on: '$dest' and '$other'"
                else
                    warn "Destinations overlap: '$dest' and '$other'"
                fi
            fi
        done
    done
fi

if (( FAIL == 1 )); then
    echo "🚫 Validation failed"
    exit 1
fi

echo "✅ Configuration OK"
exit 0
