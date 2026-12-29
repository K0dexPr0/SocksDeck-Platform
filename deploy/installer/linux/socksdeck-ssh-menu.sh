#!/usr/bin/env bash
set -Eeuo pipefail

STATE_FILE="/etc/socksdeck/ssh-menu.enabled"

usage() {
  cat <<'EOF'
SocksDeck automatic SSH ADM menu

Usage:
  socksdeck-ssh-menu status
  socksdeck-ssh-menu enable
  socksdeck-ssh-menu disable

The menu is shown only for interactive root SSH login shells.
Non-interactive SSH commands, SCP, SFTP, RSYNC and local consoles are
not affected. Disabling this feature restores the normal SSH shell.
EOF
}

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  printf '%s\n' "Run this command as root (sudo socksdeck-ssh-menu ...)." >&2
  exit 77
fi

case "${1:-status}" in
  status)
    if [[ -f "$STATE_FILE" ]]; then
      printf '%s\n' "enabled"
    else
      printf '%s\n' "disabled"
    fi
    ;;
  enable)
    install -d -o root -g root -m 0755 /etc/socksdeck
    install -o root -g root -m 0600 /dev/null "$STATE_FILE"
    printf '%s\n' "SocksDeck ADM will open automatically on the next interactive root SSH login."
    ;;
  disable)
    rm -f -- "$STATE_FILE"
    printf '%s\n' "Automatic SocksDeck ADM menu disabled. Normal SSH shell restored on the next login."
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage >&2
    exit 64
    ;;
esac
