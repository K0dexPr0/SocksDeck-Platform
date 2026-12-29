#!/usr/bin/env bash
# SocksDeck — Install the automatic SSH ADM menu login script.
# Sources socksdeck-ssh-login.sh from /etc/profile.d/ so interactive SSH
# sessions see the ADM menu automatically when SOCKSDECK_ADM_AUTO=1.
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"
SSH_LOGIN_SRC="$LIB_DIR/socksdeck-ssh-login.sh"
PROFILE_D="/etc/profile.d"
TARGET="$PROFILE_D/socksdeck-adm.sh"
ADM_MENU="/usr/local/sbin/socksdeck-adm"
ADM_AUTO_FILE="/etc/socksdeck/ssh-adm-auto"
STATE_DIR="/etc/socksdeck"

log() { printf '[SocksDeck SSH menu] %s\n' "$*"; }
fail() { log "ERROR: $*"; exit 1; }

[[ "$EUID" -eq 0 ]] || fail "must run as root"
[[ -d "$PROFILE_D" ]] || install -d -m 0755 -o root -g root "$PROFILE_D"
[[ -r "$SSH_LOGIN_SRC" ]] || fail "missing: $SSH_LOGIN_SRC"
install -d -m 0755 -o root -g root "$STATE_DIR" 2>/dev/null || true

install -o root -g root -m 0644 "$SSH_LOGIN_SRC" "$TARGET"
log "installed $TARGET"

# Enable auto-login by default for root; leave it off for non-root users.
if [[ ! -f "$ADM_AUTO_FILE" ]]; then
  printf '1\n' > "$ADM_AUTO_FILE"
  chmod 0644 "$ADM_AUTO_FILE"
  log "SSH ADM auto-login enabled for root (see $ADM_AUTO_FILE)"
fi

# Verify the profile.d hook sources correctly
if bash -n "$TARGET" 2>/dev/null; then
  log "syntax check passed: $TARGET"
else
  fail "syntax check failed: $TARGET"
fi

log "ADM SSH login menu setup complete."
log "Non-root users can enable auto-login with: echo 1 > ~/.socksdeck-adm-auto"
log "Skip auto-login per session with: export SOCKSDECK_SKIP_ADM=1"