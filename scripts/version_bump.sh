#!/usr/bin/env bash
# Sets the project version. VERSION is the single source of truth: the engine and
# the release scripts read it, so nothing else needs rewriting.
set -euo pipefail

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"
FILE="$PROJECT_ROOT/VERSION"

NEW_VERSION="${1:-}"
NEW_VERSION="${NEW_VERSION#v}"

if [[ -z "$NEW_VERSION" ]]; then
    echo "Usage: $0 <new-version>   (e.g. 2.6.0)" >&2
    exit 1
fi

version_re='^[0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z.]+)?$'
if ! [[ "$NEW_VERSION" =~ $version_re ]]; then
    echo "Invalid version '$NEW_VERSION' (expected something like 2.6.0)" >&2
    exit 1
fi

OLD_VERSION="$(tr -d '[:space:]' < "$FILE" 2>/dev/null || echo none)"
printf '%s\n' "$NEW_VERSION" > "$FILE"

echo "Version bumped: $OLD_VERSION -> $NEW_VERSION"
echo "Next: update CHANGELOG.md, commit, then: git tag v$NEW_VERSION"
