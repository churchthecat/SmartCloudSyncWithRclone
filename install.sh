#!/usr/bin/env bash
# Installs the `smartcloud` and `smartcloud-bandwidth` commands (symlinks) and prepares config files.
set -euo pipefail

PROJECT_ROOT="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
BIN_DIR="${BIN_DIR:-/usr/local/bin}"

[[ -d "$BIN_DIR" ]] || { echo "❌ $BIN_DIR does not exist (set BIN_DIR=... to install elsewhere)" >&2; exit 1; }

# Make sure everything is executable (git checkouts from Windows often lose the bit)
chmod +x "$PROJECT_ROOT"/install.sh "$PROJECT_ROOT"/sync_engine.sh "$PROJECT_ROOT"/validator.sh \
         "$PROJECT_ROOT"/scripts/*.sh "$PROJECT_ROOT"/tools/*.sh

# Create config files from the examples if they do not exist yet (never overwrites)
for pair in config.example.sh:config.sh folders.example.conf:folders.conf exclude.example.conf:exclude.conf; do
    example="$PROJECT_ROOT/config/${pair%%:*}"
    target="$PROJECT_ROOT/config/${pair##*:}"
    if [[ ! -f "$target" ]]; then
        cp "$example" "$target"
        echo "Created config/${pair##*:} - edit it before the first sync"
    fi
done

link() {
    local target="$1" name="$2"
    if [[ -w "$BIN_DIR" ]]; then
        ln -sf "$target" "$BIN_DIR/$name"
    else
        sudo ln -sf "$target" "$BIN_DIR/$name"
    fi
}

link "$PROJECT_ROOT/scripts/main.sh" smartcloud
link "$PROJECT_ROOT/scripts/bandwidth.sh" smartcloud-bandwidth

echo "SmartCloud installed"
echo "Commands available: smartcloud, smartcloud-bandwidth"
echo "Next: edit config/config.sh and config/folders.conf, then run: smartcloud --dry-run"
