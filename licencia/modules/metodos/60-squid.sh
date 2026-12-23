#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
cat > /etc/squid/adm.conf <<S
http_port $(cfg PUERTO_SQUID)
http_port 8080
acl SSL_ports port 443 8443 563
acl Safe_ports port 80 443 8080 3128 8443
acl CONNECT method CONNECT
auth_param basic program /usr/lib/squid/basic_ncsa_auth /etc/squid/passwd
auth_param basic children 10
acl autenticado proxy_auth REQUIRED
http_access deny !Safe_ports
http_access deny CONNECT !SSL_ports
http_access allow autenticado
http_access deny all
via off
forwarded_for delete
dns_v4_first on
cache deny all
max_filedescriptors 65535
S
touch /etc/squid/passwd /etc/squid/squid.conf
grep -qF 'include /etc/squid/adm.conf' /etc/squid/squid.conf || printf '\ninclude /etc/squid/adm.conf\n' >> /etc/squid/squid.conf
systemctl restart squid >>"$LOG" 2>&1
sleep 1
ss -lntp | grep -q ":$(cfg PUERTO_SQUID)" || { echo "squid no escucha"; exit 30; }
estado_set squid ok
echo "squid listo"
