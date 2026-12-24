#!/usr/bin/env bash
# sys.sh — System services (systemd) management
set -euo pipefail
IFS=$'\n\t'

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/core.sh"

# Exit codes
EXIT_ARGS=10
EXIT_NO_ROOT=11
EXIT_NOT_SUPPORTED=12
EXIT_EXISTS=13

usage() {
  cat <<'USAGE'
Usage: sys.sh <command> [args...]

Commands:
  enable <service>   Enable and start a systemd service
  disable <service>  Stop and disable a systemd service
  restart <service>  Restart a systemd service
  status <service>   Show systemd service status
USAGE
}

ensure_root() { require_root || return $?; }

sys_enable() {
  local svc="${1:-}"
  if [[ -z "$svc" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Enabling service ${svc}"
}

sys_disable() {
  local svc="${1:-}"
  if [[ -z "$svc" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Disabling service ${svc}"
}

sys_restart() {
  local svc="${1:-}"
  if [[ -z "$svc" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Restarting service ${svc}"
}

sys_status() {
  local svc="${1:-}"
  if [[ -z "$svc" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Showing status for service ${svc}"
}

sys_main() {
  local cmd="${1:-}"
  local svc="${2:-}"
  case "$cmd" in
    enable) sys_enable "$svc" ;;
    disable) sys_disable "$svc" ;;
    restart) sys_restart "$svc" ;;
    status) sys_status "$svc" ;;
    *) usage; return ${EXIT_ARGS};;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  sys_main "$@"
fi
