#!/usr/bin/env bash
set -Eeuo pipefail
PURGE=0
for arg in "$@"; do
  case "$arg" in
    --purge) PURGE=1 ;;
    --help|-h)
      echo "Usage: sudo uninstall-agent.sh [--purge]"
      echo "Default: remove service and binaries while preserving enrollment keys/state."
      echo "--purge: also permanently delete /var/lib/socksdeck-agent."
      exit 0 ;;
    *) echo "error=unknown_argument:$arg" >&2; exit 64 ;;
  esac
done
[[ "$EUID" -eq 0 ]] || { echo "error=root_required" >&2; exit 77; }
command -v systemctl >/dev/null 2>&1 || { echo "error=systemctl_missing" >&2; exit 3; }
UNIT="/etc/systemd/system/socksdeck-agent.service"
if [[ -f "$UNIT" ]]; then
  systemctl disable --now socksdeck-agent.service
  rm -f "$UNIT"
fi
rm -rf /opt/socksdeck-agent
systemctl daemon-reload
systemctl reset-failed socksdeck-agent.service 2>/dev/null || true
if [[ "$PURGE" -eq 1 ]]; then
  rm -rf /var/lib/socksdeck-agent
  if id socksdeck-agent >/dev/null 2>&1; then userdel socksdeck-agent; fi
  if getent group socksdeck-agent >/dev/null; then groupdel socksdeck-agent; fi
  echo "status=uninstalled data=purged"
else
  echo "status=uninstalled data=preserved path=/var/lib/socksdeck-agent"
fi
