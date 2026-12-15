#!/usr/bin/env bash
# Shows your configured rclone remotes and whether config.sh points at one of them.

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"

if ! command -v rclone >/dev/null 2>&1; then
    echo "rclone is not installed - see https://rclone.org/install/"
    exit 1
fi

echo "Configured rclone remotes:"
rclone listremotes
echo

# shellcheck source=lib/common.sh
source "$PROJECT_ROOT/lib/common.sh"
set_defaults
load_config "$PROJECT_ROOT/config/config.sh"

if [[ -z "$REMOTE" ]]; then
    echo "REMOTE is not set in config/config.sh"
elif rclone listremotes | grep -qxF "$REMOTE:"; then
    echo "✅ config.sh REMOTE '$REMOTE' exists"
else
    echo "❌ config.sh REMOTE '$REMOTE' is not configured - run: rclone config"
fi
