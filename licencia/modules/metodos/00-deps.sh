#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
PAQ=(dropbear stunnel4 squid badvpn nginx libnginx-mod-stream certbot python3-certbot-dns-cloudflare
     fail2ban qrencode nftables socat jq curl unzip xray)
apt-get update -qq
for p in "${PAQ[@]}"; do
  dpkg -s "$p" >/dev/null 2>&1 || apt-get install -y -qq "$p" >>"$LOG" 2>&1 || echo "aviso: $p"
done
# acme.sh
[ -x /root/.acme.sh/acme.sh ] || {
  curl -fsS https://get.acme.sh | sh -s email="$(cfg EMAIL)" >>"$LOG" 2>&1 || true
}
id admsh >/dev/null 2>&1 || useradd -r -M -s /usr/sbin/nologin admsh
install -d -m 755 /etc/adm /var/log/adm
estado_set deps ok
echo "listo"
