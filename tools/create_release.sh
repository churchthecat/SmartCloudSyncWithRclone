#!/usr/bin/env bash
# Builds release/SmartCloudSyncWithRclone-<VERSION>.tar.gz (+ .sha256) from an explicit
# allowlist, so personal files (config.sh, folders.conf, logs, .git) can never end up inside.
set -euo pipefail

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"
cd "$PROJECT_ROOT"

VERSION="$(tr -d '[:space:]' < VERSION)"
NAME="SmartCloudSyncWithRclone-$VERSION"
OUT="$PROJECT_ROOT/release"
STAGE="$OUT/$NAME"

echo "Creating release package for v$VERSION"

mkdir -p "$OUT"
rm -rf "$STAGE" "$OUT/$NAME.tar.gz" "$OUT/$NAME.sha256"
mkdir -p "$STAGE/config"

cp -- sync_engine.sh validator.sh install.sh VERSION README.md CHANGELOG.md "$STAGE/"
cp -r -- lib scripts tools windows "$STAGE/"
cp -- config/*.example.* "$STAGE/config/"
[[ -f .gitattributes ]] && cp .gitattributes "$STAGE/"

tar --owner=0 --group=0 --numeric-owner -C "$OUT" -czf "$OUT/$NAME.tar.gz" "$NAME"
rm -rf "$STAGE"

# Safety check: no personal config may be inside the archive
if tar -tzf "$OUT/$NAME.tar.gz" | grep -E '(^|/)config/(config\.sh|config\.psd1|folders\.conf|exclude\.conf)$|(^|/)logs/|(^|/)\.git/' ; then
    echo "❌ Personal files found in archive - aborting" >&2
    rm -f "$OUT/$NAME.tar.gz"
    exit 1
fi

(cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.sha256")

echo "✔ Release created in $OUT"
echo "  $NAME.tar.gz"
echo "  $NAME.sha256"
