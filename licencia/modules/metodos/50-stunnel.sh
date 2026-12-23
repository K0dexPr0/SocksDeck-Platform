#!/usr/bin/env bash
# stunnel delante del 443 cuando NO se usa el router SNI.
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
H=${1:-}
[ -n "$H" ] || { echo "falta host"; exit 64; }
C=/etc/adm/certs/$H
[ -f "$C.pem" ] || { echo "sin certificado para $H"; exit 33; }
[ -f "$C.key" ] || { echo "sin clave para $H"; exit 33; }
portlibre 443 || { echo "puerto 443 ocupado (por ejemplo, por el router SNI)"; exit 31; }
cat > /etc/stunnel/adm.conf <<S
pid = /run/stunnel-adm.pid
foreground = no
[tun-$H]
accept = 0.0.0.0:443
connect = 127.0.0.1:144
cert = $C.pem
key = $C.key
sslVersionMin = TLSv1.2
ciphers = ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256
S
sed -i 's/^ENABLED=.*/ENABLED=1/' /etc/default/stunnel4
systemctl restart stunnel4 >>"$LOG" 2>&1
sleep 1
timeout 5 openssl s_client -servername "$H" -connect 127.0.0.1:443 </dev/null 2>/dev/null | grep -q 'BEGIN CERTIFICATE' \
  || { echo "handshake TLS falló"; exit 33; }
estado_set stunnel ok
echo "stunnel $H en 443 -> 144"
