#!/usr/bin/env bash
# ssh.sh — SSH configuration module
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
Usage: ssh.sh <command> [args...]

Commands:
  enable     Enable and start sshd
  disable    Stop sshd
  port <n>   Set sshd port idempotently (default 22)
  allow      Allow sshd port through UFW
  status     Show sshd service status
USAGE
}

# ---------------------------------------------------------------------------
# ensure root (return 11 if not root)
# ---------------------------------------------------------------------------
ensure_root() {
  require_root || return $?
}

# ---------------------------------------------------------------------------
# ssh_enabled — check if sshd service is active
# ---------------------------------------------------------------------------
ssh_active() {
  systemctl is-active ssh >/dev/null 2>&1 || systemctl is-active sshd >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# net_allow_sh — call net.sh allow if net module exists
# ---------------------------------------------------------------------------
net_allow_sh() {
  local port="$1"
  local net_mod="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/net.sh"
  if [[ -f "${net_mod}" ]]; then
    bash -c "source '${net_mod}'; net_main allow ${port}"
  fi
}

# ---------------------------------------------------------------------------
# ssh_enable
# ---------------------------------------------------------------------------
ssh_enable() {
  ensure_root || return $?
  if ! command -v systemctl >/dev/null 2>&1; then
    LOG WARN "systemctl not available"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl enable --now ssh || dry_run_exec systemctl enable --now sshd
  else
    if ! ssh_active; then
      dry_run_exec systemctl enable --now ssh || dry_run_exec systemctl enable --now sshd
    else
      LOG INFO "SSH service already running"
    fi
  fi
}

# ---------------------------------------------------------------------------
# ssh_disable
# ---------------------------------------------------------------------------
ssh_disable() {
  ensure_root || return $?
  if ! command -v systemctl >/dev/null 2>&1; then
    LOG WARN "systemctl not available"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl stop ssh || dry_run_exec systemctl stop sshd
  else
    if ssh_active; then
      dry_run_exec systemctl stop ssh || dry_run_exec systemctl stop sshd
    else
      LOG INFO "SSH service already stopped"
    fi
  fi
}

# ---------------------------------------------------------------------------
# ssh_port — set Port in /etc/ssh/sshd_config idempotently
# ---------------------------------------------------------------------------
ssh_port() {
  local port="${1:-22}"
  local conf="/etc/ssh/sshd_config"
  ensure_root || return $?
  if [[ ! -f "${conf}" ]]; then
    LOG ERR "sshd config not found: ${conf}"
    return 1
  fi

  if (( DRY_RUN )); then
    dry_run_exec inject_once "${conf}" "SSH_PORT" "Port ${port}"
  else
    inject_once "${conf}" "SSH_PORT" "Port ${port}"
  fi
}

# ---------------------------------------------------------------------------
# ssh_allow — allow sshd port via UFW
# ---------------------------------------------------------------------------
ssh_allow() {
  local port="${1:-22}"
  ensure_root || return $?
  net_allow_sh "${port}"
}

# ---------------------------------------------------------------------------
# ssh_status
# ---------------------------------------------------------------------------
ssh_status() {
  ensure_root || return $?
  if ! command -v systemctl >/dev/null 2>&1; then
    LOG WARN "systemctl not available"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl status ssh --no-pager || dry_run_exec systemctl status sshd --no-pager
  else
    systemctl status ssh --no-pager || systemctl status sshd --no-pager || true
  fi
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
ssh_main() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    enable)   ssh_enable "$@" ;;
    disable)  ssh_disable "$@" ;;
    port)     ssh_port "$@" ;;
    allow)    ssh_allow "$@" ;;
    status)   ssh_status "$@" ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

# Allow direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ssh_main "$@"
fi
