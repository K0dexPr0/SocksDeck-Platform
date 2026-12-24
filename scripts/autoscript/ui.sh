#!/usr/bin/env bash
# ui.sh — UI helpers module (non-interactive helpers for menus/prompts)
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
Usage: ui.sh <command> [args...]

Commands:
  info <msg>    Print info line
  warn <msg>    Print warning line
  err <msg>     Print error line
  menu           Display main ADM menu
USAGE
}

ui_info() { LOG INFO "$1"; }
ui_warn() { LOG WARN "$1"; }
ui_err()  { LOG ERR "$1"; }

ui_menu() {
  printf '\n  SOCKSDECK VPS ADM\n'
  printf '  ================================\n'
  printf '  1) Estado del ADM y servicios\n'
  printf '  2) Actualizar ADM (panel + API)\n'
  printf '  3) Ver logs del ADM\n'
  printf '  4) Reiniciar ADM\n'
  printf '  5) Métodos (aprovisionamiento VPS)\n'
  printf '  0) Salir\n\n'
}

ui_main() {
  local cmd="${1:-}"
  shift || true
  case "$cmd" in
    info) ui_info "$*";;
    warn) ui_warn "$*";;
    err)  ui_err "$*";;
    menu) ui_menu;;
    *)    usage; return ${EXIT_ARGS};;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ui_main "$@"
fi
