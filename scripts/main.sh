#!/usr/bin/env bash
# Entry point installed as `smartcloud`. Passes every argument to the engine.

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"

exec bash "$PROJECT_ROOT/sync_engine.sh" "$@"
