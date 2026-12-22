#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALLER="$ROOT/deploy/installer/linux/install-agent.sh"
UNINSTALLER="$ROOT/deploy/installer/linux/uninstall-agent.sh"
bash -n "$INSTALLER"
bash -n "$UNINSTALLER"
bash "$INSTALLER" --help >/dev/null
bash "$UNINSTALLER" --help >/dev/null
if bash "$INSTALLER" --unknown >/dev/null 2>&1; then
  echo 'Unknown installer argument was unexpectedly accepted.' >&2
  exit 1
fi
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
printf '#!/bin/sh\nexit 0\n' > "$TEMP_DIR/SocksDeck.Agent"
chmod 0755 "$TEMP_DIR/SocksDeck.Agent"
PLAN="$(bash "$INSTALLER" --payload "$TEMP_DIR" --dry-run)"
printf '%s\n' "$PLAN" | grep -q '^plan=create_user=socksdeck-agent$'
printf '%s\n' "$PLAN" | grep -q '^plan=start_service=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=preserve_data=/var/lib/socksdeck-agent$'
echo 'Linux agent installer contract tests passed.'
