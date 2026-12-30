#!/bin/bash
# =============================================================================
# SocksDeck SOCKS5 expiration reconciler (invoked by /etc/cron.d/socks5-expiration)
#
# Re-runs the idempotent injector. If accounts expired, the managed inbound
# changes (exit code 2): validate xray.json and restart hiddify-xray so the
# expired users stop working immediately.
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
INJECTOR="$HIDDIFY_DIR/scripts/common/socks5_xray_inject.py"
XRAY_JSON="$HIDDIFY_DIR/generated/xray.json"
XRAY_BIN="$HIDDIFY_DIR/services/xray/bin/xray"
LOG="$HIDDIFY_DIR/data/log/socks5-cron.log"

mkdir -p "$(dirname "$LOG")" 2>/dev/null || true

PY=""
for cand in "$HIDDIFY_DIR/.venv313/bin/python" "$HIDDIFY_DIR/.venv/bin/python" "$(command -v python3)"; do
  [ -x "$cand" ] && PY="$cand" && break
done
[ -z "$PY" ] && PY="python3"

[ -f "$INJECTOR" ] || exit 0

ts() { date '+%Y-%m-%d %H:%M:%S'; }

# Injector exit codes: 0=no change, 2=changed, 1=error
"$PY" "$INJECTOR" >>"$LOG" 2>&1
rc=$?

if [ "$rc" -eq 2 ]; then
  echo "[$(ts)] expiration/change detected; validating xray.json" >>"$LOG"
  if [ -x "$XRAY_BIN" ]; then
    if ! "$XRAY_BIN" run -test -c "$XRAY_JSON" >>"$LOG" 2>&1; then
      echo "[$(ts)] xray config test FAILED; keeping previous process (config on disk may be invalid)" >>"$LOG"
      exit 0
    fi
  fi
  if command -v systemctl >/dev/null 2>&1; then
    systemctl restart hiddify-xray >>"$LOG" 2>&1 \
      && echo "[$(ts)] hiddify-xray restarted after SOCKS5 account change" >>"$LOG" \
      || echo "[$(ts)] failed to restart hiddify-xray" >>"$LOG"
  fi
fi

# Re-afirmar la regla de firewall del puerto SOCKS (Hiddify puede regenerar iptables).
SPORT="$(head -n1 "$HIDDIFY_DIR/socks5_port.conf" 2>/dev/null | tr -dc '0-9')"
if [[ "$SPORT" =~ ^[0-9]+$ ]] && command -v iptables >/dev/null 2>&1; then
  for proto in tcp udp; do
    if ! iptables -C INPUT -p "$proto" --dport "$SPORT" -j ACCEPT >/dev/null 2>&1; then
      iptables -I INPUT 1 -p "$proto" --dport "$SPORT" -j ACCEPT >/dev/null 2>&1 || true
    fi
  done
fi

exit 0
