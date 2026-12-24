#!/usr/bin/env bash
# web.sh — Web server / Caddy module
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
Usage: web.sh <command> [args...]

Commands:
  install    Install Caddy if missing (via pkg.sh)
  enable     Enable and start Caddy
  disable    Stop and disable Caddy
  config     Write /etc/caddy/Caddyfile idempotently
  reload     Reload Caddy
  status     Show Caddy status
USAGE
}

# ---------------------------------------------------------------------------
# ensure root (return 11 if not root)
# ---------------------------------------------------------------------------
ensure_root() {
  require_root || return $?
}

# ---------------------------------------------------------------------------
# caddy_installed
# ---------------------------------------------------------------------------
caddy_installed() {
  command -v caddy >/dev/null 2>&1
}

# ---------------------------------------------------------------------------
# web_install (install Caddy via pkg.sh)
# ---------------------------------------------------------------------------
web_install() {
  if ! caddy_installed; then
    LOG INFO "Installing Caddy via pkg.sh"
    if (( DRY_RUN )); then
      dry_run_exec bash -c "source '${BASH_SOURCE%/*}/../pkg.sh'; pkg_main install caddy"
    else
      bash -c "source '${BASH_SOURCE%/*}/../pkg.sh'; pkg_main install caddy"
    fi
  else
    LOG INFO "Caddy already installed"
  fi
}

# ---------------------------------------------------------------------------
# web_enable
# ---------------------------------------------------------------------------
web_enable() {
  ensure_root || return $?
  if ! caddy_installed; then
    LOG WARN "Caddy is not installed, cannot enable"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl enable --now caddy
  else
    if ! systemctl is-active --quiet caddy; then
      dry_run_exec systemctl enable --now caddy
    else
      LOG INFO "Caddy already enabled and running"
    fi
  fi
}

# ---------------------------------------------------------------------------
# web_disable
# ---------------------------------------------------------------------------
web_disable() {
  ensure_root || return $?
  if ! caddy_installed; then
    LOG WARN "Caddy is not installed, nothing to disable"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl disable caddy
  else
    if systemctl is-enabled --quiet caddy; then
      dry_run_exec systemctl disable caddy
    else
      LOG INFO "Caddy already disabled"
    fi
  fi
}

# ---------------------------------------------------------------------------
# web_config — write Caddyfile atomically, inject_once pattern
# Usage: web_config <server_name> <listen_port> <upstream> [tls_email]
# ---------------------------------------------------------------------------
web_config() {
  local server_name="${1:-example.com}"
  local listen_port="${2:-80}"
  local upstream="${3:-127.0.0.1:5080}"
  local tls_email="${4:-}"
  local caddyfile="/etc/caddy/Caddyfile"
  ensure_root || return $?

  local content
  if [[ -n "${tls_email}" ]]; then
    content="""${server_name} {
      ${listen_port} {
        reverse_proxy ${upstream}
        tls ${tls_email}
      }
    }"""
  else
    content="""${server_name} {
      ${listen_port} {
        reverse_proxy ${upstream}
      }
    }"""
  fi

  if (( DRY_RUN )); then
    dry_run_exec atomic_write "${caddyfile}" "${content}"
  else
    atomic_write "${caddyfile}" "${content}"
  fi
}

# ---------------------------------------------------------------------------
# web_reload
# ---------------------------------------------------------------------------
web_reload() {
  ensure_root || return $?
  if ! caddy_installed; then
    LOG WARN "Caddy is not installed, cannot reload"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl reload caddy
  else
    systemctl reload caddy || true
  fi
}

# ---------------------------------------------------------------------------
# web_status
# ---------------------------------------------------------------------------
web_status() {
  ensure_root || return $?
  if ! caddy_installed; then
    LOG WARN "Caddy is not installed"
    return 0
  fi
  if (( DRY_RUN )); then
    dry_run_exec systemctl status caddy --no-pager
  else
    systemctl status caddy --no-pager || true
  fi
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
web_main() {
  local cmd="${1:-}"
  shift || true

  case "${cmd}" in
    install)   web_install "$@" ;;
    enable)   web_enable "$@" ;;
    disable)  web_disable "$@" ;;
    config)   web_config "$@" ;;
    reload)   web_reload "$@" ;;
    status)   web_status "$@" ;;
    "")      usage; return ${EXIT_ARGS} ;;
    *)       LOG ERR "Unknown command: ${cmd}"; usage; return ${EXIT_ARGS} ;;
  esac
}

# Allow direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  web_main "$@"
fi
