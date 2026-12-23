#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
SNI=${1:-www.microsoft.com}
P=$(cfg PUERTO_XRAY)
K=$(xray x25519)
PRIV=$(printf '%s' "$K" | sed -n 's/.*[Pp]rivate.*: *//p')
PUB=$(printf '%s' "$K" | sed -n 's/.*[Pp]ublic.*: *//p')
SID=$(head -c 8 /dev/urandom | od -An -tx1 | tr -d ' \n')
install -d -m 755 /usr/local/etc/xray
cat > /usr/local/etc/xray/config.json <<J
{
  "log": {"loglevel": "warning"},
  "inbounds": [{
    "port": $P, "protocol": "vless",
    "settings": {"clients": [{"id": "GENERAR", "flow": "xtls-rprx-vision"}], "decryption": "none"},
    "streamSettings": {
      "network": "tcp", "security": "reality",
      "realitySettings": {
        "dest": "$SNI:443", "serverNames": ["$SNI"], "privateKey": "$PRIV", "shortIds": ["$SID"]
      }
    }
  }],
  "outbounds": [{"protocol": "freedom"}]
}
J
systemctl enable --now xray >>"$LOG" 2>&1 || true
systemctl restart xray >>"$LOG" 2>&1
sleep 1
systemctl is-active --quiet xray || { echo "xray no arrancó"; exit 30; }
printf '%s\n' "$PUB" > "$EST/xray.pub"
printf '%s\n' "$SID" > "$EST/xray.sid"
estado_set xray ok
echo "xray reality en $P con SNI $SNI"
