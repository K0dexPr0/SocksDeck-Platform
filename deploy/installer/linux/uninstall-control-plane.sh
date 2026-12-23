#!/usr/bin/env bash
set -Eeuo pipefail
PURGE=0
for arg in "$@"; do
  case "$arg" in
    --purge) PURGE=1 ;;
    --help|-h)
      echo "Usage: sudo uninstall-control-plane.sh [--purge]"
      echo "Default: remove service and binaries while preserving OIDC/database configuration and CA."
      echo "--purge: also permanently delete /etc/socksdeck."
      exit 0 ;;
    *) echo "error=unknown_argument:$arg" >&2; exit 64 ;;
  esac
done
[[ "$EUID" -eq 0 ]] || { echo "error=root_required" >&2; exit 77; }
command -v systemctl >/dev/null 2>&1 || { echo "error=systemctl_missing" >&2; exit 3; }
HOST_SOCKET="/etc/systemd/system/socksdeck-hostctl.socket"
HOST_TEMPLATE="/etc/systemd/system/socksdeck-hostctl@.service"
if [[ -f "$HOST_SOCKET" ]]; then
  systemctl disable --now socksdeck-hostctl.socket || true
  systemctl stop 'socksdeck-hostctl@*.service' 2>/dev/null || true
  rm -f "$HOST_SOCKET"
fi
rm -f "$HOST_TEMPLATE" /usr/local/libexec/socksdeck-hostctl-server.py
UNIT="/etc/systemd/system/socksdeck-api.service"
if [[ -f "$UNIT" ]]; then
  systemctl disable --now socksdeck-api.service
  rm -f "$UNIT"
fi
rm -rf /opt/socksdeck-control-plane
systemctl daemon-reload
systemctl reset-failed socksdeck-api.service 2>/dev/null || true
if [[ "$PURGE" -eq 1 ]]; then
  rm -rf /etc/socksdeck /var/lib/socksdeck-api
  if id socksdeck-api >/dev/null 2>&1; then userdel socksdeck-api; fi
  if getent group socksdeck-api >/dev/null; then groupdel socksdeck-api; fi
  echo "status=uninstalled config=purged"
else
  echo "status=uninstalled config=preserved path=/etc/socksdeck"
fi
