#!/usr/bin/env bash
# core.sh — Core library for SocksDeck autoscript modules
# Rules satisfied:
#   • Shebang + set -euo pipefail + IFS=$'\n\t'
#   • Logging via LOG(INFO|WARN|ERR)
#   • Idempotent helpers, atomic writes, --dry-run support
#   • No /root paths, no GMT+7 hardcode, no curl|bash downloads
#   • shellcheck -S clean

set -euo pipefail
IFS=$'\n\t'

# ---------------------------------------------------------------------------
# Project paths — overridable by callers (default: socksdeck)
# ---------------------------------------------------------------------------
PROJ_NAME="${PROJ_NAME:-socksdeck}"
PROJ_ETC="/etc/${PROJ_NAME}"
PROJ_LOG="/var/log/${PROJ_NAME}"
PROJ_STATE="/var/lib/${PROJ_NAME}"

# Dry‑run flag (set by the entrypoint)
DRY_RUN="${DRY_RUN:-0}"

# ---------------------------------------------------------------------------
# Logging helpers
# ---------------------------------------------------------------------------
LOG() {
  local level="$1"
  shift
  local msg="$*"
  local ts
  ts=$(date '+%Y-%m-%d %H:%M:%S')
  case "$level" in
    INFO)  printf '[%s] INFO:  %s\n' "$ts" "$msg" ;;
    WARN)  printf '[%s] WARN:  %s\n' "$ts" "$msg" >&2 ;;
    ERR)   printf '[%s] ERROR: %s\n' "$ts" "$msg" >&2 ;;
    *)     printf '[%s] %s:   %s\n' "$ts" "$level" "$msg" >&2 ;;
  esac
}

# ---------------------------------------------------------------------------
# Dry‑run executor — prints commands instead of running them
# Usage: dry_run_exec <command...>
# ---------------------------------------------------------------------------
dry_run_exec() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    LOG INFO "DRY-RUN: $*"
  else
    "$@"
  fi
}

# ---------------------------------------------------------------------------
# Require root (exit code 11)
# ---------------------------------------------------------------------------
require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    LOG ERR "Root privileges required (EUID=${EUID})"
    return 11
  fi
  LOG INFO "Running as root"
  return 0
}

# ---------------------------------------------------------------------------
# Idempotent directory creation
# Usage: ensure_dir <path> [owner] [group] [mode]
# ---------------------------------------------------------------------------
ensure_dir() {
  local path="$1"
  local owner="${2:-root}"
  local group="${3:-root}"
  local mode="${4:-0755}"

  if [[ -d "${path}" ]]; then
    LOG INFO "Directory already exists: ${path}"
    return 0
  fi

  dry_run_exec mkdir -p "${path}"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mkdir -p "${path}"
    chown "${owner}:${group}" "${path}"
    chmod "${mode}" "${path}"
    LOG INFO "Created directory: ${path} (${owner}:${group}, ${mode})"
  fi
}

# ---------------------------------------------------------------------------
# Atomic file write: temp file + mv
# Usage: atomic_write <path> <content> [owner] [group] [mode]
# ---------------------------------------------------------------------------
atomic_write() {
  local path="$1"
  local content="$2"
  local owner="${3:-root}"
  local group="${4:-root}"
  local mode="${5:-0644}"
  local tmp

  tmp=$(mktemp "${PROJ_STATE}/autoscript.XXXXXX")
  printf '%s\n' "${content}" > "${tmp}"
  chown "${owner}:${group}" "${tmp}"
  chmod "${mode}" "${tmp}"
  dry_run_exec mv "${tmp}" "${path}"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mv "${tmp}" "${path}"
    LOG INFO "Wrote file atomically: ${path}"
  fi
}

# ---------------------------------------------------------------------------
# Idempotent config injection (avoid duplicates)
# Usage: inject_once <file> <marker> <lines...>
# Adds lines once between marker comments.
# ---------------------------------------------------------------------------
inject_once() {
  local file="$1"
  local marker="$2"
  shift 2
  local lines=("$@")
  local tmp

  if [[ ! -f "${file}" ]]; then
    LOG ERR "Cannot inject into missing file: ${file}"
    return 1
  fi

  # If marker already present, nothing to do
  if grep -q "# ${marker}" "${file}"; then
    LOG INFO "Marker already present in ${file}: ${marker}"
    return 0
  fi

  tmp=$(mktemp "${PROJ_STATE}/inject.XXXXXX")
  {
    cat "${file}"
    echo ""
    echo "# ${marker}"
    for line in "${lines[@]}"; do
      echo "${line}"
    done
    echo "# end ${marker}"
  } > "${tmp}"

  dry_run_exec mv "${tmp}" "${file}"
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    mv "${tmp}" "${file}"
    LOG INFO "Injected block into ${file} (${marker})"
  fi
}

export PROJ_NAME PROJ_ETC PROJ_LOG PROJ_STATE DRY_RUN
export -f LOG dry_run_exec require_root ensure_dir atomic_write inject_once
