#!/usr/bin/env bash
# Persistently set the bandwidth limit used by smartcloud (writes BWLIMIT in config/config.sh).
set -euo pipefail

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT")")"
CONFIG="$PROJECT_ROOT/config/config.sh"

usage() {
    cat <<USAGE
Usage:
  smartcloud-bandwidth limit [RATE]   limit bandwidth (default 5M, e.g. 500k, 2M)
  smartcloud-bandwidth unlimited      remove the limit
  smartcloud-bandwidth status         show the current setting
USAGE
}

[[ -f "$CONFIG" ]] || { echo "config/config.sh not found - copy config/config.example.sh first" >&2; exit 1; }

set_limit() {
    local value="$1"
    if grep -q '^BWLIMIT=' "$CONFIG"; then
        sed -i "s|^BWLIMIT=.*|BWLIMIT=\"$value\"|" "$CONFIG"
    else
        printf '\nBWLIMIT="%s"\n' "$value" >> "$CONFIG"
    fi
}

case "${1:-}" in
    limit)
        rate="${2:-5M}"
        rate_re='^[0-9]+(\.[0-9]+)?[bBkKMGTP]?$'
        [[ "$rate" =~ $rate_re ]] || { echo "Invalid rate: $rate (examples: 500k, 5M)" >&2; exit 1; }
        set_limit "$rate"
        echo "Bandwidth limited to $rate (per second)"
        ;;
    unlimited)
        set_limit "0"
        echo "Bandwidth unlimited"
        ;;
    status)
        grep '^BWLIMIT=' "$CONFIG" || echo "BWLIMIT not set (unlimited)"
        ;;
    *)
        usage
        exit 1
        ;;
esac
