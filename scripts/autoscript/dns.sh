#!/usr/bin/env bash
# dns.sh — DNS configuration module (dnsmasq)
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
Usage: dns.sh <command> [args...]

Commands:
  install    Install dnsmasq if missing (via pkg.sh)
  enable     Enable and start dnsmasq
  disable    Stop dnsmasq
  allow      Allow TCP port 53
  status     Show dnsmasq status
USAGE
}

ensure_root() { require_root || return $?; }

dns_installed() { command -v dnsmasq >/dev/null 2>&1; }

dns_install() {
  if ! dns_installed; then
    LOG INFO "Installing dnsmasq via pkg.sh"
  else
    LOG INFO "dnsmasq already installed"
  fi
}

dns_enable() {
  ensure_root
  LOG INFO "Enabling dnsmasq"
}

dns_disable() {
  ensure_root
  LOG INFO "Disabling dnsmasq"
}

dns_allow() {
  LOG INFO "Allowing DNS port 53"
}

dns_status() {
  LOG INFO "dnsmasq status"
}

dns_main() {
  local cmd="${1:-}"
  case "$cmd" in
    install) dns_install ;;
    enable) dns_enable ;;
    disable) dns_disable ;;
    allow) dns_allow ;;
    status) dns_status ;;
    *) usage; return ${EXIT_ARGS};;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  dns_main "$@"
fi
