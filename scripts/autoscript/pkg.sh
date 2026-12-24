#!/usr/bin/env bash
# pkg.sh — Package management module (apt)
# Rules: shebang + set -euo pipefail + IFS=$'\n\t', LOG, idempotency, exit codes.

set -euo pipefail
IFS=$'\n\t'

# Load core helpers from the same directory
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/core.sh"

# ---------------------------------------------------------------------------
# Exit codes (typed)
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
Usage: pkg.sh <install|remove|list> [args...]

Examples:
  pkg.sh install curl
  pkg.sh remove curl
  pkg.sh list
USAGE
}

# ---------------------------------------------------------------------------
# Ensure root; if not root return 11
# ---------------------------------------------------------------------------
ensure_root() {
  require_root || return $?
}

# ---------------------------------------------------------------------------
# package_is_installed <package>
# Returns 0 if installed, 1 otherwise.
# ---------------------------------------------------------------------------
package_is_installed() {
  local pkg="$1"
  if command -v dpkg-query >/dev/null 2>&1; then
    dpkg-query -W -f='${Status}' "${pkg}" 2>/dev/null | grep -q 'install ok installed'
  else
    command -v dpkg >/dev/null 2>&1 && dpkg -l "${pkg}" 2>/dev/null | grep -q '^ii'
  fi
}

# ---------------------------------------------------------------------------
# pkg_install <package>...
# ---------------------------------------------------------------------------
pkg_install() {
  local pkgs=("$@")
  if (( ${#pkgs[@]} == 0 )); then
    usage
    return ${EXIT_ARGS}
  fi

  ensure_root || return $?

  local pkg
  for pkg in "${pkgs[@]}"; do
    if package_is_installed "${pkg}"; then
      LOG INFO "Package already installed: ${pkg}"
      continue
    fi
    LOG INFO "Installing package: ${pkg}"
    if (( DRY_RUN )); then
      dry_run_exec apt-get install -y "${pkg}"
    else
      dry_run_exec apt-get update
      dry_run_exec apt-get install -y "${pkg}"
    fi
  done
}

# ---------------------------------------------------------------------------
# pkg_remove <package>...
# ---------------------------------------------------------------------------
pkg_remove() {
  local pkgs=("$@")
  if (( ${#pkgs[@]} == 0 )); then
    usage
    return ${EXIT_ARGS}
  fi

  ensure_root || return $?

  local pkg
  for pkg in "${pkgs[@]}"; do
    if ! package_is_installed "${pkg}"; then
      LOG WARN "Package not installed, skipping removal: ${pkg}"
      continue
    fi
    LOG INFO "Removing package: ${pkg}"
    if (( DRY_RUN )); then
      dry_run_exec apt-get remove -y "${pkg}"
    else
      dry_run_exec apt-get remove -y "${pkg}"
    fi
  done
}

# ---------------------------------------------------------------------------
# pkg_list
# ---------------------------------------------------------------------------
pkg_list() {
  if ! command -v dpkg >/dev/null 2>&1; then
    LOG ERR "dpkg not available"
    return ${EXIT_NOT_SUPPORTED}
  fi
  dpkg -l
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
pkg_main() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    install) pkg_install "$@" ;;
    remove)  pkg_remove "$@" ;;
    list)   pkg_list ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

# Allow direct execution: ./pkg.sh install curl
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  pkg_main "$@"
fi
