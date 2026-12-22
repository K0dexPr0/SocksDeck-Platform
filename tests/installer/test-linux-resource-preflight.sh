#!/bin/sh
set -eu
SCRIPT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/deploy/installer/linux/check-resources.sh"
set +e
sh "$SCRIPT" invalid-role > /tmp/socksdeck-resource-invalid.out
status=$?
set -e
[ "$status" -eq 64 ]
grep -qx 'error=invalid_role' /tmp/socksdeck-resource-invalid.out
output="$(sh "$SCRIPT" agent)"
printf '%s\n' "$output" | grep -qx 'role=agent'
printf '%s\n' "$output" | grep -qx 'status=resource_preflight_passed'
echo "Linux installer resource preflight tests passed."
