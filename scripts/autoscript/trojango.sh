#!/usr/bin/env bash
# trojango.sh — Trojan-Go provisioning module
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

usage() {
  cat <<'USAGE'
Usage: trojango.sh <command> [args...]

Commands:
  install    Install trojan-go (pinned version)
  enable     Enable and start trojan-go
  disable    Stop trojan-go
  config     Write config atomically
  reload     Restart trojan-go
  status     Show status
USAGE
}

ensure_root() {
  require_root || return $?
}

tg_installed() {
  command -v trojan-go >/dev/null 2>&1
}

tg_install() {
  local version="${1:-v0.10.6}"
  local url="https://github.com/p4gefau1t/trojan-go/releases/download/${version}/trojan-go-linux-amd64.zip"
  ensure_root || return $?

  if tg_installed; then
    LOG INFO "trojan-go already installed"
    return 0
  fi

  if (( DRY_RUN )); then
    dry_run_exec wget -q "${url}" -O /tmp/trojan-go.zip
  else
    wget -q "${url}" -O /tmp/trojan-go.zip || {
      LOG ERR "Failed to download trojan-go ${version}"
      return 1
    }
    unzip -o /tmp/trojan-go.zip -d /tmp/trojango/ >/dev/null 2>&1 || true
    if [[ -f /tmp/trojango/trojan-go ]]; then
      mv /tmp/trojango/trojan-go /usr/local/bin/trojan-go
      chmod +x /usr/local/bin/trojan-go
      LOG INFO "Installed trojan-go ${version}"
    else
      LOG ERR "trojan-go binary not found in archive"
      return 1
    fi
  fi
}

tg_enable() {
  ensure_root || return $?
  if ! tg_installed; then
    LOG WARN "trojan-go is not installed"
    return 0
  fi

  local unit="/etc/systemd/system/trojan-go.service"
  local content="""[Unit]
Description=Trojan-Go Service
After=network.target

[Service]
ExecStart=/usr/local/bin/trojan-go -config /etc/trojan-go/config.json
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
      LOG INFO "trojan-go unit already exists"
    fi
  fi

  if (( DRY_RUN )); then
    dry_run_exec systemctl daemon-reload
    dry_run_exec systemctl enable --now trojan-go
  else
    systemctl daemon-reload
    systemctl enable --now trojan-go || true
  fi
}

tg_disable() {
  ensure_root || return $?
  if ! tg_installed; then
    LOG WARN "trojan-go is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl stop trojan-go
    dry_run_exec systemctl disable trojan-go
  else
    systemctl stop trojan-go || true
    systemctl disable trojan-go || true
  fi
}

tg_config() {
  local port="${1:-443}"
  local password="${2:-}"
  local conf="/etc/trojan-go/config.json"
  ensure_root || return $?

  if [[ -z "${password}" ]]; then
    LOG ERR "Password is required for trojan-go config"
    return ${EXIT_ARGS}
  fi

  if [[ ! -d "/etc/trojan-go" ]]; then
    if (( DRY_RUN )); then
      dry_run_exec mkdir -p /etc/trojan-go
    else
      mkdir -p /etc/trojan-go
    fi
  fi

  local content="""{
  \"run_type\": \"server\",
  \"local_addr\": \"0.0.0.0\",
  \"local_port\": ${port},
  \"remote_addr\": \"127.0.0.1\",
  \"remote_port\": 80,
  \"password\": [\"${password}\"],
  \"ssl\": {
    \"cert\": \"/etc/ssl/certs/trojan.crt\",
    \"key\": \"/etc/ssl/private/trojan.key\"
  }
}"""

  if (( DRY_RUN )); then
    dry_run_exec atomic_write "${conf}" "${content}"
  else
    atomic_write "${conf}" "${content}"
  fi
}

tg_reload() {
  ensure_root || return $?
  if ! tg_installed; then
    LOG WARN "trojan-go is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl restart trojan-go
  else
    systemctl restart trojan-go || true
  fi
}

tg_status() {
  ensure_root || return $?
  if ! tg_installed; then
    LOG WARN "trojan-go is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl status trojan-go --no-pager
  else
    systemctl status trojan-go --no-pager || true
  fi
}

trojango_main() {
  local cmd="${1:-}"
  shift || true
  case "${cmd}" in
    install)  tg_install "$@" ;;
    enable)  tg_enable "$@" ;;
    disable) tg_disable "$@" ;;
    config)  tg_config "$@" ;;
    reload)  tg_reload "$@" ;;
    status)  tg_status "$@" ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  trojango_main "$@"
fi
