#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/provision-local-postgres.sh"
bash -n "$SCRIPT"
HELP_OUTPUT="$(bash "$SCRIPT" --help)"
grep -q 'does not start the SocksDeck API' <<<"$HELP_OUTPUT"
if bash "$SCRIPT" --invalid >/dev/null 2>&1; then
  echo "Unknown argument was accepted." >&2
  exit 1
fi
echo "Standalone PostgreSQL provisioner syntax and argument tests passed."
