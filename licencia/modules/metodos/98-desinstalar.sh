#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
for s in adm-dropbear adm-udpgw xray squid stunnel4 nginx; do
  systemctl disable --now "$s" >>"$LOG" 2>&1 || true
done
iptables -F ADM_LIMIT 2>/dev/null || true
iptables -t mangle -F ADM_CUOTA 2>/dev/null || true
iptables -X ADM_LIMIT 2>/dev/null || true
iptables -t mangle -X ADM_CUOTA 2>/dev/null || true
rm -f /etc/systemd/system/adm-*.service /etc/nginx/stream.d/adm.conf \
  /etc/nginx/modules-enabled/50-adm-stream.conf /etc/stunnel/adm.conf \
  /etc/cron.d/adm-met /usr/local/bin/adm
rm -rf /etc/adm "$EST"
systemctl daemon-reload
echo "desinstalado"
