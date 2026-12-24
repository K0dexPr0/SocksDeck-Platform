#!/usr/bin/env bash
# lic.sh — License management module (ADM license API)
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
Usage: lic.sh <command> [args...]

Commands:
  activate <key>    Activate license key against ADM API
  status            Show license status
  validate          Validate current license
USAGE
}

ensure_root() { require_root || return $?; }

lic_activate() {
  local key="${1:-}"
  if [[ -z "$key" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Activating license key"
}

lic_status() {
  ensure_root
  LOG INFO "License status"
}

lic_validate() {
  ensure_root
  LOG INFO "Validating license"
}

lic_main() {
  local cmd="${1:-}"
  case "$cmd" in
    activate) lic_activate "${2:-}" ;;
    status) lic_status ;;
    validate) lic_validate ;;
    *) usage; return ${EXIT_ARGS};;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  lic_main "$@"
fi
