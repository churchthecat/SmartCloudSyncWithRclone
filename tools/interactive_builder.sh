#!/usr/bin/env bash
# Adds one "Local:Remote" entry to config/folders.conf.
set -euo pipefail

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"
FOLDER_FILE="$PROJECT_ROOT/config/folders.conf"

# shellcheck source=lib/common.sh
source "$PROJECT_ROOT/lib/common.sh"
set_defaults
load_config "$PROJECT_ROOT/config/config.sh"

echo "Interactive Folder Builder"
echo "Local folders are relative to: $HOME_DIR"
echo

read -r -p "Source folder (e.g. Documents): " SRC
read -r -p "Cloud destination (e.g. Private/DEVICE/Documents): " DEST
SRC="$(trim "$SRC")"; SRC="${SRC%/}"
DEST="$(trim "$DEST")"; DEST="${DEST%/}"

if [[ -z "$SRC" || -z "$DEST" ]]; then
    echo "❌ Source and destination are both required." >&2; exit 1
fi
if [[ "$SRC" == /* || "$SRC" == ".." || "$SRC" == ../* || "$SRC" == */../* || "$SRC" == */.. || "$SRC" == "." ]]; then
    echo "❌ Source must be a folder inside $HOME_DIR (no absolute paths or '..')." >&2; exit 1
fi
if [[ "$SRC" == *:* ]]; then
    echo "❌ Source cannot contain ':' (it is the separator in folders.conf)." >&2; exit 1
fi
[[ -d "$HOME_DIR/$SRC" ]] || echo "⚠ $HOME_DIR/$SRC does not exist (yet)."

touch "$FOLDER_FILE"
if parse_folders "$FOLDER_FILE"; then
    for existing in ${FOLDER_SRC[@]+"${FOLDER_SRC[@]}"}; do
        if [[ "$existing" == "$SRC" ]]; then
            echo "❌ '$SRC' is already in folders.conf." >&2; exit 1
        fi
    done
fi

# Make sure the file ends with a newline before appending
if [[ -s "$FOLDER_FILE" && -n "$(tail -c1 "$FOLDER_FILE")" ]]; then
    echo >> "$FOLDER_FILE"
fi
echo "$SRC:$DEST" >> "$FOLDER_FILE"

echo "Added: $SRC:$DEST"
