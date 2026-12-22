#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE_NAME="socksdeck-agent"
SERVICE_USER="socksdeck-agent"
SERVICE_GROUP="socksdeck-agent"
INSTALL_DIR="/opt/socksdeck-agent"
DATA_DIR="/var/lib/socksdeck-agent"
UNIT_PATH="/etc/systemd/system/socksdeck-agent.service"
PURGE_DATA=0

usage() {
  cat <<'EOF'
Usage:
  sudo bash uninstall.sh [--purge-data]

Removes the SocksDeck Agent service unit and binaries.
By default, the node identity and private key under /var/lib/socksdeck-agent
are preserved for a future reinstall. --purge-data permanently deletes them.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --purge-data) PURGE_DATA=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage; exit 64 ;;
  esac
done

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this uninstaller as root (sudo)." >&2
  exit 1
fi

if [[ -L "$DATA_DIR" ]]; then
  echo "Refusing to operate on a symbolic-link data directory." >&2
  exit 1
fi

SYSTEMD_STATE=""
if command -v systemctl >/dev/null 2>&1; then
  SYSTEMD_STATE="$(systemctl is-system-running 2>/dev/null || true)"
fi
case "$SYSTEMD_STATE" in
  running|degraded|starting|maintenance)
    systemctl stop "$SERVICE_NAME" >/dev/null 2>&1 || true
    if systemctl is-active --quiet "$SERVICE_NAME"; then
      echo "Service is still active; refusing to remove its executable." >&2
      exit 1
    fi
    systemctl disable "$SERVICE_NAME" >/dev/null 2>&1 || true
    ;;
esac

rm -f -- "$UNIT_PATH"
rm -rf -- "$INSTALL_DIR"

if [[ "$PURGE_DATA" -eq 1 ]]; then
  rm -rf -- "$DATA_DIR"
  if getent passwd "$SERVICE_USER" >/dev/null 2>&1; then
    userdel "$SERVICE_USER"
  fi
  if getent group "$SERVICE_GROUP" >/dev/null 2>&1; then
    groupdel "$SERVICE_GROUP" >/dev/null 2>&1 || true
  fi
  echo "SocksDeck Agent binaries, service and local node identity were removed."
else
  echo "SocksDeck Agent binaries and service were removed. Node identity and private key were preserved at $DATA_DIR."
  echo "Use --purge-data only when you intend to permanently revoke/remove this local agent identity."
fi

case "$SYSTEMD_STATE" in
  running|degraded|starting|maintenance) systemctl daemon-reload ;;
  *) echo "systemd is not running here; daemon-reload will occur when systemd starts." ;;
esac
