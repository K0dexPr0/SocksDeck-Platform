#!/usr/bin/env bash
# SocksDeck — Automatic ADM menu on interactive SSH login.
# Source this from a user's .bashrc, .profile or /etc/profile.d/.
# Detects interactive SSH sessions and shows the ADM menu automatically
# if SOCKSDECK_ADM_AUTO=1 (set in /etc/socksdeck/ssh-adm-auto).
# Exits cleanly on non-interactive sessions (SCP, SFTP, RSYNC, Git, etc.).
set -Euo pipefail

SD_ADM_GUARD_LOCK="${XDG_RUNTIME_DIR:-/tmp}/.socksdeck-adm-guard.${UID}"
SD_ADM_MENU="${SOCKSDECK_ADM_MENU:-/usr/local/sbin/socksdeck-adm}"
SD_ADM_PROFILE="${SOCKSDECK_ADM_PROFILE:-/etc/socksdeck/ssh-adm-auto}"
SD_ADM_GLOBAL="${SOCKSDECK_ADM_GLOBAL:-/etc/socksdeck}"
SD_SKIP_VAR="SOCKSDECK_SKIP_ADM"

# ---- Only in interactive SSH sessions ----
_sd_is_ssh_interactive() {
  # Must be an SSH session (SSH_CONNECTION or SSH_CLIENT set)
  [[ -n "${SSH_CONNECTION:-}" || -n "${SSH_CLIENT:-}" ]] || return 1
  # Must be interactive (-i flag or stdin is a terminal)
  [[ -t 0 && -t 1 ]] || return 1
  # Must not be a known non-interactive tool
  local _sd_parent=""
  _sd_parent="$(ps -o comm= $(ps -o ppid= $PPID) 2>/dev/null || true)"
  case "${_sd_parent,,}" in
    sftp-server|scp|rsync|git*|rclone|borg*) return 1 ;;
  esac
  # User must not have set the skip flag
  [[ -z "${!SD_SKIP_VAR:-}" ]] || return 1
  return 0
}

# ---- Check if ADM auto-show is enabled ----
_sd_adm_auto_enabled() {
  local _sd_val=""
  # Per-user override file wins
  if [[ -r "${HOME}/.socksdeck-adm-auto" ]]; then
    _sd_val="$(head -n 1 "${HOME}/.socksdeck-adm-auto" 2>/dev/null || true)"
  # Global config
  elif [[ -r "$SD_ADM_PROFILE" ]]; then
    _sd_val="$(head -n 1 "$SD_ADM_PROFILE" 2>/dev/null || true)"
  # Legacy file
  elif [[ -r "$SD_ADM_GLOBAL/ssh-adm-auto" ]]; then
    _sd_val="$(head -n 1 "$SD_ADM_GLOBAL/ssh-adm-auto" 2>/dev/null || true)"
  fi
  case "$(printf '%s' "${_sd_val:-}" | tr '[:upper:]' '[:lower:]')" in
    1|yes|true|on|enabled) return 0 ;;
    *) return 1 ;;
  esac
}

# ---- Guard lock to show menu only once per session ----
_sd_adm_guard_acquire() {
  local _sd_lock_dir
  _sd_lock_dir="$(dirname "$SD_ADM_GUARD_LOCK")"
  mkdir -p "$_sd_lock_dir" 2>/dev/null || true
  if [[ -f "$SD_ADM_GUARD_LOCK" ]]; then
    # Lock exists: if it's stale (older than 24h) or ours, refresh it
    local _sd_age=0
    _sd_age=$(($(date +%s) - $(date -r "$SD_ADM_GUARD_LOCK" +%s 2>/dev/null || echo 0)))
    if (( _sd_age > 86400 )); then
      touch "$SD_ADM_GUARD_LOCK" 2>/dev/null || true
      return 0
    fi
    return 1
  fi
  touch "$SD_ADM_GUARD_LOCK" 2>/dev/null || true
  return 0
}

# ---- Main entry point ----
_sd_adm_main() {
  _sd_is_ssh_interactive || return 0
  _sd_adm_auto_enabled || return 0
  _sd_adm_guard_acquire || return 0
  # Validate the menu script exists
  if [[ ! -x "$SD_ADM_MENU" ]]; then
    printf '\033[1;33m[SocksDeck ADM]\033[0m Menú no disponible en %s\n' "$SD_ADM_MENU" >&2
    return 0
  fi
  # Run the menu with the --lang flag if SOCKSDECK_LANG is set
  if [[ -n "${SOCKSDECK_LANG:-}" ]]; then
    exec "$SD_ADM_MENU" --lang "$SOCKSDECK_LANG"
  else
    exec "$SD_ADM_MENU"
  fi
}

_sd_adm_main
unset -f _sd_is_ssh_interactive _sd_adm_auto_enabled _sd_adm_guard_acquire _sd_adm_main
unset SD_ADM_GUARD_LOCK SD_ADM_MENU SD_ADM_PROFILE SD_ADM_GLOBAL SD_SKIP_VAR