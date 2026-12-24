#!/usr/bin/env bash
# xray.sh — Xray (VLESS) provisioning module
# Rules: shebang + set -euo pipefail + IFS=$'\n\t', LOG, idempotency, --dry-run.

set -euo pipefail
IFS=$'\n\t'

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/core.sh"

# ---------------------------------------------------------------------------
# Exit codes
# ---------------------------------------------------------------------------
EXIT_ARGS=10
EXIT_NO_ROOT=11
EXIT_NOT_SUPPORTED=12
EXIT_EXISTS=13

# ---------------------------------------------------------------------------
# usage
# ---------------------------------------------------------------------------
usage() {
  cat <<'USAGE'
Usage: xray.sh <command> [args...]

Commands:
  install    Install xray from pinned version (no curl|bash)
  enable     Enable and start xray service
  disable    Stop xray service
  config     Write minimal xray config atomically
  reload     Restart xray
  status     Show xray service status
USAGE
}

# ---------------------------------------------------------------------------
# ensure root (return 11 if not root)
# ---------------------------------------------------------------------------
ensure_root() {
  require_root || return $?
}

# ---------------------------------------------------------------------------
# xray_installed
# ---------------------------------------------------------------------------
xray_installed() {
  command -v xray >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# xray_install — download pinned version from GitHub releases (no curl|bash)
# ---------------------------------------------------------------------------
xray_install() {
  local version="${1:-v1.8.24}"
  local arch="linux-64"
  local url="https://github.com/XTLS/Xray-core/releases/download/${version}/Xray-${arch}.zip"
  local dest="/usr/local/bin/xray"
  ensure_root || return $?

  if xray_installed; then
    LOG INFO "Xray already installed at ${dest}"
    return 0
  fi

  if (( DRY_RUN )); then
    dry_run_exec wget -q "${url}" -O /tmp/xray.zip
    dry_run_exec unzip -o /tmp/xray.zip -d /tmp/xray/
    dry_run_exec mv /tmp/xray/xray "${dest}"
    dry_run_exec chmod +x "${dest}"
  else
    mkdir -p /tmp/xray
    if ! wget -q "${url}" -O /tmp/xray.zip; then
      LOG ERR "Failed to download Xray ${version}"
      return 1
    fi
    if ! unzip -o /tmp/xray.zip -d /tmp/xray/ >/dev/null 2>&1; then
      LOG ERR "Failed to extract Xray archive"
      return 1
    fi
    if [[ -f /tmp/xray/xray ]]; then
      mv /tmp/xray/xray "${dest}"
      chmod +x "${dest}"
    else
      LOG ERR "Xray binary not found in archive"
      return 1
    fi
    LOG INFO "Installed Xray ${version} to ${dest}"
  fi
}

# ---------------------------------------------------------------------------
# xray_enable — create systemd unit and enable
# ---------------------------------------------------------------------------
xray_enable() {
  ensure_root || return $?
  if ! xray_installed; then
    LOG WARN "Xray is not installed, cannot enable"
    return 0
  fi

  local unit="/etc/systemd/system/xray.service"
  local content="""[Unit]
Description=Xray Service
After=network.target

[Service]
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
User=root

[Install]
WantedBy=multi-user.target"""

  if (( DRY_RUN )); then
    dry_run_exec atomic_write "${unit}" "${content}"
  else
    if [[ ! -f "${unit}" ]]; then
      atomic_write "${unit}" "${content}"
    else
      LOG INFO "Systemd unit already exists: ${unit}"
    fi
  fi

  if (( DRY_RUN )); then
    dry_run_exec systemctl daemon-reload
    dry_run_exec systemctl enable --now xray
  else
    systemctl daemon-reload
    systemctl enable --now xray || true
  fi
}

# ---------------------------------------------------------------------------
# xray_disable
# ---------------------------------------------------------------------------
xray_disable() {
  ensure_root || return $?
  if ! xray_installed; then
    LOG WARN "Xray is not installed, nothing to disable"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl stop xray
    dry_run_exec systemctl disable xray
  else
    systemctl stop xray || true
    systemctl disable xray || true
  fi
}

# ---------------------------------------------------------------------------
# xray_config — write minimal VLESS config atomically
# Usage: xray_config <port> <uuid>
# ---------------------------------------------------------------------------
xray_config() {
  local port="${1:-10000}"
  local uuid="${2:-}"
  local conf="/etc/xray/config.json"
  ensure_root || return $?

  if [[ -z "${uuid}" ]]; then
    LOG ERR "UUID is required for xray_config"
    return ${EXIT_ARGS}
  fi

  if [[ ! -d "/etc/xray" ]]; then
    if (( DRY_RUN )); then
      dry_run_exec mkdir -p /etc/xray
    else
      mkdir -p /etc/xray
    fi
  fi

  local content="""{
  \"inbounds\": [{
    \"port\": ${port},
    \"protocol\": \"vless\",
    \"settings\": {
      \"clients\": [{ \"id\": \"${uuid}\" }],
      \"decryption\": \"none\"
    },
    \"streamSettings\": {
      \"network\": \"tcp\"
    }
  }],
  \"outbounds\": [{ \"protocol\": \"freedom\" }]
}"""

  if (( DRY_RUN )); then
    dry_run_exec atomic_write "${conf}" "${content}"
  else
    atomic_write "${conf}" "${content}"
  fi
}

# ---------------------------------------------------------------------------
# xray_reload
# ---------------------------------------------------------------------------
xray_reload() {
  ensure_root || return $?
  if ! xray_installed; then
    LOG WARN "Xray is not installed, cannot reload"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl restart xray
  else
    systemctl restart xray || true
  fi
}

# ---------------------------------------------------------------------------
# xray_status
# ---------------------------------------------------------------------------
xray_status() {
  ensure_root || return $?
  if ! xray_installed; then
    LOG WARN "Xray is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl status xray --no-pager
  else
    systemctl status xray --no-pager || true
  fi
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
xray_main() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    install)  xray_install "$@" ;;
    enable)  xray_enable "$@" ;;
    disable) xray_disable "$@" ;;
    config)  xray_config "$@" ;;
    reload)  xray_reload "$@" ;;
    status)  xray_status "$@" ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

# Allow direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  xray_main "$@"
fi
