#!/usr/bin/env bash
# net.sh — Network / firewall module (ufw)
# Rules: shebang + set -euo pipefail + IFS=$'\n\t', LOG, idempotency, --dry-run.

set -euo pipefail
IFS=$'\n\t'

# Load core helpers from the same directory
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
Usage: net.sh <command> [args...]

Commands:
  enable     Enable UFW
  disable    Disable UFW
  allow <port>   Allow TCP port (default 22)
  status     Show UFW status
  install    Install ufw if missing
USAGE
}

# ---------------------------------------------------------------------------
# ensure root (return 11 if not root)
# ---------------------------------------------------------------------------
ensure_root() {
  require_root || return $?
}

# ---------------------------------------------------------------------------
# ufw_installed
# ---------------------------------------------------------------------------
ufw_installed() {
  command -v ufw >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# net_enable
# ---------------------------------------------------------------------------
net_enable() {
  ensure_root || return $?

  if ! ufw_installed; then
    LOG WARN "ufw is not installed, use 'net.sh install' first"
    return 0
  fi

  if (( DRY_RUN )); then
    dry_run_exec ufw --force enable
  else
    if ! ufw status | grep -q 'Status: active'; then
      dry_run_exec ufw --force enable
    else
      LOG INFO "UFW already active"
    fi
  fi
}

# ---------------------------------------------------------------------------
# net_disable
# ---------------------------------------------------------------------------
net_disable() {
  ensure_root || return $?

  if ! ufw_installed; then
    LOG WARN "ufw is not installed, nothing to disable"
    return 0
  fi

  if (( DRY_RUN )); then
    dry_run_exec ufw --force disable
  else
    if ufw status | grep -q 'Status: active'; then
      dry_run_exec ufw --force disable
    else
      LOG INFO "UFW already inactive"
    fi
  fi
}

# ---------------------------------------------------------------------------
# net_allow <port>
# ---------------------------------------------------------------------------
net_allow() {
  local port="${1:-22}"
  if [[ -z "${port}" ]]; then
    usage
    return ${EXIT_ARGS}
  fi
  ensure_root || return $?

  if ! ufw_installed; then
    LOG WARN "ufw is not installed, cannot allow port ${port}"
    return 0
  fi

  if (( DRY_RUN )); then
    dry_run_exec ufw allow "${port}/tcp"
  else
    if ! ufw status | grep -q "ALLOW ${port}/tcp"; then
      dry_run_exec ufw allow "${port}/tcp"
    else
      LOG INFO "Port ${port}/tcp already allowed"
    fi
  fi
}

# ---------------------------------------------------------------------------
# net_status
# ---------------------------------------------------------------------------
net_status() {
  ensure_root || return $?
  if ! ufw_installed; then
    LOG WARN "ufw is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec ufw status
  else
    ufw status
  fi
}

# ---------------------------------------------------------------------------
# net_install (install ufw via pkg.sh)
# ---------------------------------------------------------------------------
net_install() {
  if ! ufw_installed; then
    LOG INFO "Installing ufw via pkg.sh"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
      dry_run_exec bash -c 'source /dev/stdin <<EOF
source '"${BASH_SOURCE%/*}"'/../pkg.sh
pkg_main install ufw
EOF'
    else
      bash -c 'source /dev/stdin <<EOF
source '"${BASH_SOURCE%/*}"'/../pkg.sh
pkg_main install ufw
EOF'
    fi
  else
    LOG INFO "ufw already installed"
  fi
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
net_main() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    enable)    net_enable "$@" ;;
    disable)  net_disable "$@" ;;
    allow)    net_allow "$@" ;;
    status)   net_status "$@" ;;
    install)  net_install "$@" ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

# Allow direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  net_main "$@"
fi
