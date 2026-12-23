#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
P=$(cfg PUERTO_UDPGW)
cat > /etc/systemd/system/adm-udpgw.service <<S
[Unit]
Description=ADM udpgw
After=network.target
[Service]
ExecStart=/usr/bin/badvpn-udpgw --listen-addr 127.0.0.1:$P --max-clients 1000 --max-connections-for-client 32 --client-socket-sndbuf 100000
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
S
systemctl daemon-reload
systemctl enable --now adm-udpgw >>"$LOG" 2>&1
sleep 1
ss -lunp | grep -q ":$P" || { echo "udpgw no escucha"; exit 30; }
estado_set udpgw ok
echo "udpgw en $P (solo loopback, se publica por stunnel -p)"
