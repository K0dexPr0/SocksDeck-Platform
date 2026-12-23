#!/usr/bin/env bash
# Valida el método end-to-end antes de entregar acceso.
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
H=$1; P=${2:-443}
falla=0
chk(){ if eval "$2" >/dev/null 2>&1; then echo "ok   $1"; else echo "FALLA $1"; falla=1; salud_add "$H" 0; fi; }
chk "dns resuelve"        "getent hosts $H"
chk "puerto $P escucha"   "ss -lnt | grep -q ':$P '"
chk "tls con sni $H"      "timeout 6 openssl s_client -servername $H -connect 127.0.0.1:$P </dev/null | grep -q 'BEGIN CERTIFICATE'"
chk "cert vigente"        "openssl x509 -in /etc/adm/certs/$H.pem -noout -checkend 604800"
chk "udpgw responde"      "timeout 3 bash -c 'echo > /dev/tcp/127.0.0.1/$(cfg PUERTO_UDPGW)'"
chk "egress real"         "curl -4 -fsS --max-time 8 -o /dev/null https://api.ipify.org"
[ "$falla" -eq 0 ] && { echo "METODO OK"; salud_add "$H" 1; estado_set "test.$H" ok; } \
                   || { echo "METODO ROTO"; estado_set "test.$H" falla; exit 1; }
