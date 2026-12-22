#!/bin/bash
# The last addresses that Safari opened, newest first. Run it over SSH, never in the job log.
set -uo pipefail
H="$HOME/Library/Safari"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
cp "$H"/History.db* "$W/" 2> /dev/null || { echo "no history" >&2; exit 1; }
sqlite3 "$W/History.db" "SELECT i.url FROM history_visits v JOIN history_items i ON i.id = v.history_item ORDER BY v.visit_time DESC LIMIT ${1:-20};"
