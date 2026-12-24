#!/usr/bin/env bash
# acct.sh — Account & quota management (user accounts + quotas)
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
Usage: acct.sh <command> [args...]

Commands:
  create <uid>       Create a new user account
  update_quotas      Update quotas for a user
  reset_password     Reset password for a user
  list_users         List all users in the current tenant
USAGE
}

ensure_root() { require_root || return $?; }

create_user() {
  local uid="${1:-}"
  if [[ -z "$uid" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Creating user account uid=${uid}"
}

update_quotas() {
  local uid="${1:-}"
  if [[ -z "$uid" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Updating quotas for uid=${uid}"
}

reset_password() {
  local uid="${1:-}"
  if [[ -z "$uid" ]]; then usage; return ${EXIT_ARGS}; fi
  ensure_root
  LOG INFO "Resetting password for uid=${uid}"
}

list_users() {
  ensure_root
  LOG INFO "Listing users"
}

acct_main() {
  local cmd="${1:-}"
  case "$cmd" in
    create) create_user "$2" ;;
    update_quotas) update_quotas "$2" ;;
    reset_password) reset_password "$2" ;;
    list_users) list_users ;;
    *) usage; return ${EXIT_ARGS};;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  acct_main "$@"
fi
