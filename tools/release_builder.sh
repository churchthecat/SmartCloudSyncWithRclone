#!/usr/bin/env bash
# Kept for backwards compatibility - create_release.sh is the single implementation.
exec bash "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/create_release.sh" "$@"
