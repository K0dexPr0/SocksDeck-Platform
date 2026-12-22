#!/bin/sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/check-dependencies.sh"
OUT="$(sh "$SCRIPT")"
printf '%s\n' "$OUT" | grep -q '^distribution=.'
printf '%s\n' "$OUT" | grep -q '^architecture=.'
printf '%s\n' "$OUT" | grep -q '^package_manager=.'
printf '%s\n' "$OUT" | grep -q '^systemd=.'
printf '%s\n' "$OUT" | grep -q '^socksdeck_agent_unit=.'
printf '%s\n' "$OUT" | grep -q '^status=inspection_complete$'
echo 'Linux installer dependency preflight tests passed.'
