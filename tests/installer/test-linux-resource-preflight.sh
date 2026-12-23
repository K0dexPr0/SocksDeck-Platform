#!/bin/sh
set -eu
SCRIPT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/deploy/installer/linux/check-resources.sh"
set +e
sh "$SCRIPT" invalid-role > /tmp/socksdeck-resource-invalid.out
status=$?
set -e
[ "$status" -eq 64 ]
grep -qx 'error=invalid_role' /tmp/socksdeck-resource-invalid.out
lite="$(sh "$SCRIPT" control-plane-lite)"
printf '%s\n' "$lite" | grep -qx 'profile=lite'
printf '%s\n' "$lite" | grep -qx 'required_total_memory_mb=480'
printf '%s\n' "$lite" | grep -qx 'required_available_memory_mb=256'
printf '%s\n' "$lite" | grep -qx 'required_cpu=1'
printf '%s\n' "$lite" | grep -qx 'required_disk_mb=7168'
full="$(sh "$SCRIPT" control-plane-full)"
printf '%s\n' "$full" | grep -qx 'profile=full'
printf '%s\n' "$full" | grep -qx 'required_total_memory_mb=2048'
printf '%s\n' "$full" | grep -qx 'required_available_memory_mb=2048'
agent="$(sh "$SCRIPT" agent)"
printf '%s\n' "$agent" | grep -qx 'profile=agent'
printf '%s\n' "$agent" | grep -qx 'status=resource_preflight_passed'
echo "Linux installer resource preflight tests passed."
