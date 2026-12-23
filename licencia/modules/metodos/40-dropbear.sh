#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
install -d -m 755 /etc/dropbear
[ -f /etc/dropbear/dropbear_ed25519_host_key ] || dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >>"$LOG" 2>&1
[ -f /etc/dropbear/dropbear_rsa_host_key ]    || dropbearkey -t rsa -s 3072 -f /etc/dropbear/dropbear_rsa_host_key >>"$LOG" 2>&1
cat > /etc/systemd/system/adm-dropbear.service <<S
[Unit]
Description=ADM dropbear multi puerto
After=network.target
[Service]
ExecStart=/usr/sbin/dropbear -F -E -p 80 -p 8080 -p 127.0.0.1:144 -W 65536 -K 60 -I 300 -j -k -r /etc/dropbear/dropbear_ed25519_host_key -r /etc/dropbear/dropbear_rsa_host_key
Restart=always
RestartSec=3
LimitNOFILE=65535
[Install]
WantedBy=multi-user.target
S
systemctl daemon-reload
systemctl enable --now adm-dropbear >>"$LOG" 2>&1
sleep 1
ss -lntp | grep -q '127.0.0.1:144' || { echo "dropbear no escucha en 127.0.0.1:144"; exit 30; }
estado_set dropbear ok
echo "dropbear en 80/8080 (TLS en 127.0.0.1:144)"
