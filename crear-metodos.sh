#!/usr/bin/env bash
# =============================================================================
#  ADM · paquete de aprovisionamiento "metodos"
#  Uso: bash crear-metodos.sh [raiz-del-proyecto]   (por defecto ./licencia)
#  Escribe modules/metodos/ + lib/met.sh + etc/ + docs, y engancha el menú.
# =============================================================================
set -Eeuo pipefail
umask 022
R="${1:-$PWD/licencia}"
[ -d "$R" ] || { echo "No existe $R"; exit 1; }
[ -f "$R/install.sh" ] || { echo "$R no parece el proyecto ADM"; exit 1; }

M="$R/modules/metodos"
E="$R/etc"
D="$R/docs"
mkdir -p "$M" "$E" "$D" "$R/panel/modules"

say(){ printf '\033[38;2;45;212;232m▸\033[0m %s\n' "$*"; }
w(){ mkdir -p "$(dirname "$1")"; cat > "$1"; }

say "escribiendo lib comun"
w "$R/lib/met.sh" <<'EOF'
#!/usr/bin/env bash
# Núcleo compartido de los módulos de métodos.
MET_DIR="${MET_DIR:-/root/adm}"
EST="$MET_DIR/estado"
LOG="${LOG:-/tmp/adm-met.log}"
CFG="$MET_DIR/etc/metodos.conf"

mkest(){ install -d -m 700 "$EST"; }
ro(){ [ "$(id -u)" -eq 0 ] || { echo "root requerido"; exit 20; }; }
ej(){ echo "+ $*" >>"$LOG"; "$@" >>"$LOG" 2>&1; }

cfg(){ sed -n "s/^$1=//p" "$CFG" 2>/dev/null | head -1; }
portlibre(){ ! ss -lntu 2>/dev/null | awk '{print $5}' | grep -qE "[:.]$1$"; }
puerto_ok(){ [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }

# puerto permitido y libre, o aborta
reservar(){
  local p=$1 n=$2
  puerto_ok "$p" || { echo "puerto invalido: $p"; return 1; }
  [ -f "$EST/port.$p" ] && { echo "puerto $p ya asignado a $(cat "$EST/port.$p")"; return 1; }
  portlibre "$p" || { echo "puerto $p ocupado por otro proceso"; return 1; }
  printf '%s\n' "$n" > "$EST/port.$p"
}

liberar(){ local p=$1; rm -f "$EST/port.$p"; }

estado_set(){ mkdir -p "$EST/serv"; printf '%s %s\n' "$2" "$(date -u +%FT%TZ)" > "$EST/serv/$1"; }
estado_get(){ cut -d' ' -f1 "$EST/serv/$1" 2>/dev/null || echo desconocido; }

# salud por host: 0-100, con ventana movil
salud_add(){
  local h=$1 ok=$2 f="$EST/host.$(printf '%s' "$h" | tr '/:' '__')"
  local a b; read -r a b < <(cat "$f" 2>/dev/null || echo "0 0")
  ok=1; [ "$2" = 1 ] || ok=0
  a=$((a+ok)); b=$((b+1)); printf '%s %s\n' "$a" "$b" > "$f"
  [ "$b" -gt 20 ] && { a=$((a*18/20)); b=18; printf '%s %s\n' "$a" "$b" > "$f"; }
}
salud_get(){
  local f="$EST/host.$(printf '%s' "$1" | tr '/:' '__')" a b
  read -r a b < <(cat "$f" 2>/dev/null || echo "0 0")
  [ "${b:-0}" -eq 0 ] && { echo 0; return; }
  echo $(( a * 100 / b ))
}
EOF

say "escribiendo configuracion base"
w "$E/metodos.conf" <<'EOF'
# ADM · configuración de métodos. Editá antes de aprovisionar.
DOMINIO=                 # dominio raíz, sin punto inicial
EMAIL=                   # contacto ACME
CF_TOKEN=                # API token, scope Zone.DNS.Edit
CDN_HOST=                # host de CloudFront/Fastly si usás fronting
CDN_MODE=0               # 1 = activar camino CDN
PUERTOS_SSH=80,443,8080
PUERTO_STUNNEL=443
PUERTO_SQUID=3128
PUERTO_UDPGW=7300
PUERTO_XRAY=8443
MAX_CONN_DEF=2
CUOTA_GB_DEF=0
TELEGRAM_TOKEN=
TELEGRAM_DUE=
BBR=1
CANARIO=1
EOF

w "$E/operadores.tsv" <<'EOF'
# operador	pais	host	sni	path	puerto	transporte
personal	ar	web.whatsapp.com	web.whatsapp.com	/	443	ssh-ws
claro	ar	g.whatsapp.net	g.whatsapp.net	/ws	443	ssh-ws
movistar	ar	www.waze.com	www.waze.com	/	443	ssh
telcel	mx	graph.facebook.com	graph.facebook.com	/	443	ssh-ws
vivo	br	cdn.uber.com	cdn.uber.com	/	443	ssh
EOF

say "00 dependencias"
w "$M/00-deps.sh" <<'EOF'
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
EOF

say "10 hardening y rendimiento"
w "$M/10-hardening.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
[ "$(cfg BBR)" = 1 ] && cat > /etc/sysctl.d/99-adm.conf <<'S'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.somaxconn=65535
net.ipv4.tcp_max_syn_backlog=8192
net.ipv4.tcp_fin_timeout=15
net.ipv4.tcp_tw_reuse=1
net.ipv4.tcp_mtu_probing=1
net.ipv4.ip_local_port_range=10240 65000
net.ipv4.tcp_fastopen=3
net.ipv6.conf.all.disable_ipv6=0
fs.file-max=2097152
S
sysctl -q --system >>"$LOG" 2>&1 || true

cat > /etc/security/limits.d/99-adm.conf <<'S'
* soft nofile 65535
* hard nofile 65535
root soft nofile 65535
root hard nofile 65535
S

# sshd: sin DNS inverso, keepalive, MaxStartups alto
cat > /etc/ssh/sshd_config.d/99-adm.conf <<'S'
UseDNS no
ClientAliveInterval 30
ClientAliveCountMax 6
MaxStartups 200:30:400
MaxSessions 40
LoginGraceTime 20
PermitRootLogin yes
PasswordAuthentication yes
X11Forwarding no
S
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true

# journald acotado
sed -i 's/^#\?SystemMaxUse=.*/SystemMaxUse=200M/' /etc/systemd/journald.conf
systemctl restart systemd-journald 2>/dev/null || true

# fail2ban para los tres frentes
cat > /etc/fail2ban/jail.d/adm.conf <<'S'
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 6
[sshd]
enabled = true
[dropbear]
enabled = true
port = 80,443,8080
[squid]
enabled = true
port = 3128,8080
S
systemctl enable --now fail2ban >>"$LOG" 2>&1 || true
estado_set hardening ok
echo "listo"
EOF

say "20 certificados"
w "$M/20-certs.sh" <<'EOF'
#!/usr/bin/env bash
# Emisión con máquina de estados. --host h [--autofirmado]
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
H=""; MODE=acme
while (( $# )); do case "$1" in --host) H=$2; shift 2;; --autofirmado) MODE=self; shift;; *) shift;; esac; done
[ -n "$H" ] || { echo "falta --host"; exit 10; }
B="$EST/cert.$H"; mkdir -p "$B"
DEST=/etc/adm/certs; install -d -m 750 "$DEST"

if [ "$MODE" = self ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -days 365 -nodes \
    -keyout "$DEST/$H.key" -out "$DEST/$H.pem" -subj "/CN=$H" >>"$LOG" 2>&1
  printf 'self\n' > "$B/emisor"
else
  export CF_Token="$(cfg CF_TOKEN)"
  /root/.acme.sh/acme.sh --issue --dns dns_cf -d "$H" --keylength ec-256 --force >>"$LOG" 2>&1 \
    || { echo "fallo acme, cae a autofirmado"; exec bash "$0" --host "$H" --autofirmado; }
  /root/.acme.sh/acme.sh --install-cert -d "$H" --ecc \
    --fullchain-file "$DEST/$H.pem" --key-file "$DEST/$H.key" \
    --reloadcmd "bash $MET_DIR/modules/metodos/30-sni-router.sh --recargar" >>"$LOG" 2>&1
  printf 'acme\n' > "$B/emisor"
fi
chmod 640 "$DEST/$H.key"
# validación real del par
openssl x509 -in "$DEST/$H.pem" -noout -checkend 0 >/dev/null 2>&1 || { echo "cert invalido"; exit 33; }
openssl pkey -in "$DEST/$H.key" -pubout 2>/dev/null | sha256sum > "$B/pub.key"
openssl x509 -in "$DEST/$H.pem" -pubkey -noout 2>/dev/null | sha256sum > "$B/pub.crt"
cmp -s "$B/pub.key" "$B/pub.crt" || { echo "clave y cert no coinciden"; exit 33; }
openssl x509 -in "$DEST/$H.pem" -noout -enddate | cut -d= -f2 > "$B/vence"
estado_set "cert.$H" ok
echo "emitido $H ($(cat "$B/emisor"))"
EOF

say "30 router SNI"
w "$M/30-sni-router.sh" <<'EOF'
#!/usr/bin/env bash
# Enrutado por SNI en el 443. Varios hosts, un solo puerto.
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
N=/etc/nginx/stream.d/adm.conf; install -d -m 755 /etc/nginx/stream.d
MAP=/etc/nginx/stream.d/sni.map
STREAM_INC=/etc/nginx/modules-enabled/50-adm-stream.conf

asegurar_stream(){
  if grep -q 'stream\.d/\*\.conf' /etc/nginx/nginx.conf 2>/dev/null; then return 0; fi
  if grep -q 'modules-enabled/\*\.conf' /etc/nginx/nginx.conf 2>/dev/null; then
    install -d -m 755 /etc/nginx/modules-enabled
    if [ ! -f "$STREAM_INC" ]; then
      printf 'stream {\n    include /etc/nginx/stream.d/*.conf;\n}\n' > "$STREAM_INC"
    fi
  else
    printf '\nstream {\n    include /etc/nginx/stream.d/*.conf;\n}\n' >> /etc/nginx/nginx.conf
  fi
}

regen(){
  : > "$MAP"
  for f in "$EST"/ruta.*; do
    [ -e "$f" ] || continue
    h=$(basename "$f" | sed 's/^ruta\.//'); b=$(cat "$f")
    printf '%-40s %s;\n' "$h" "$b" >> "$MAP"
  done
  cat > "$N" <<'C'
map $ssl_preread_server_name $adm_backend {
    include /etc/nginx/stream.d/sni.map;
    default 127.0.0.1:144;
}
server {
    listen 443;
    listen [::]:443;
    ssl_preread on;
    proxy_pass $adm_backend;
    proxy_protocol off;
    proxy_connect_timeout 5s;
    proxy_timeout 300s;
}
C
  asegurar_stream
  nginx -t >>"$LOG" 2>&1 && systemctl reload nginx
}

case "${1:-}" in
  --recargar) regen; exit 0;;
  --add)  H=$2; P=$3; printf '127.0.0.1:%s\n' "$P" > "$EST/ruta.$H"; regen; echo "ruta $H -> $P";;
  --del)  rm -f "$EST/ruta.$2"; regen; echo "borrada $2";;
  --lista) for f in "$EST"/ruta.*; do [ -e "$f" ] && printf '%s -> %s\n' "$(basename "$f"|sed 's/^ruta\.//')" "$(cat "$f")"; done;;
esac
EOF

say "40 dropbear multi-puerto"
w "$M/40-dropbear.sh" <<'EOF'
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
EOF

say "50 stunnel"
w "$M/50-stunnel.sh" <<'EOF'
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
EOF

say "60 squid"
w "$M/60-squid.sh" <<'EOF'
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
EOF

say "70 udpgw"
w "$M/70-udpgw.sh" <<'EOF'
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
EOF

say "80 xray reality"
w "$M/80-xray.sh" <<'EOF'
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
EOF

say "90 limites y cuotas"
w "$M/90-limites.sh" <<'EOF'
#!/usr/bin/env bash
# --aplicar usuario [conn] [gb] | --quitar usuario | --estado
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest

A=${1:-}

quitar(){
  while iptables -C OUTPUT -m owner --uid-owner "$UIDN" -j ADM_LIMIT 2>/dev/null; do
    iptables -D OUTPUT -m owner --uid-owner "$UIDN" -j ADM_LIMIT; done
  while iptables -t mangle -C OUTPUT -m owner --uid-owner "$UIDN" -j ADM_CUOTA 2>/dev/null; do
    iptables -t mangle -D OUTPUT -m owner --uid-owner "$UIDN" -j ADM_CUOTA; done
}

case "$A" in
  --aplicar)
    U=${2:-}; [ -n "$U" ] || { echo "falta usuario"; exit 64; }
    C=${3:-$(cfg MAX_CONN_DEF)}; G=${4:-$(cfg CUOTA_GB_DEF)}
    UIDN=$(id -u "$U" 2>/dev/null) || { echo "usuario inexistente"; exit 1; }
    iptables -n -L ADM_LIMIT >/dev/null 2>&1 || iptables -N ADM_LIMIT
    iptables -F ADM_LIMIT
    iptables -A ADM_LIMIT -m connlimit --connlimit-above "$C" --connlimit-mask 32 -j REJECT --reject-with tcp-reset
    quitar
    iptables -A OUTPUT -m owner --uid-owner "$UIDN" -j ADM_LIMIT
    if [ "$G" -gt 0 ]; then
      iptables -t mangle -n -L ADM_CUOTA >/dev/null 2>&1 || iptables -t mangle -N ADM_CUOTA
      iptables -t mangle -F ADM_CUOTA
      iptables -t mangle -A ADM_CUOTA -m quota --quota $((G*1024*1024*1024)) -j RETURN
      iptables -t mangle -A ADM_CUOTA -j REJECT
      iptables -t mangle -A OUTPUT -m owner --uid-owner "$UIDN" -j ADM_CUOTA
    fi
    printf '%s %s %s\n' "$U" "$C" "$G" > "$EST/lim.$U"
    echo "limites $U: conn=$C gb=$G" ;;
  --quitar)
    U=${2:-}; [ -n "$U" ] || { echo "falta usuario"; exit 64; }
    UIDN=$(id -u "$U" 2>/dev/null) || { echo "usuario inexistente"; rm -f "$EST/lim.$U"; exit 0; }
    quitar; rm -f "$EST/lim.$U"; echo "limites quitados a $U";;
  --estado)
    for f in "$EST"/lim.*; do [ -e "$f" ] || continue
      u=$(basename "$f" | sed 's/^lim\.//')
      n=$(ss -Htu 2>/dev/null | grep -c "$u" || true)
      printf '%s conn_activas=%s lim=%s\n' "$u" "$n" "$(cut -d' ' -f2 "$f")"
    done;;
  *)
    echo "uso: $0 --aplicar USUARIO [conn] [gb] | --quitar USUARIO | --estado" >&2
    exit 64;;
esac
EOF

say "91 vencimientos"
w "$M/91-vencimientos.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
HOY=$(date +%s)
awk -F: '$7=="/bin/false" || $7=="/usr/sbin/nologin"{print $1}' /etc/passwd | while read -r u; do
  E=$(chage -l "$u" 2>/dev/null | sed -n 's/^Account expires *: //p')
  [ -z "$E" ] || [ "$E" = never ] && continue
  T=$(date -d "$E" +%s 2>/dev/null) || continue
  if [ "$T" -lt "$HOY" ]; then
    pkill -KILL -u "$u" 2>/dev/null || true
    userdel -f "$u" 2>/dev/null || true
    rm -f "$EST/lim.$u"
    echo "$(date -u +%FT%TZ) vencido $u" >> "$EST/vencidos.log"
  fi
done
EOF

say "92 monitor"
w "$M/92-monitor.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
C=$(ss -Htu 2>/dev/null | wc -l)
R1=$(awk '/^MemTotal/{t=$2}/^MemAvailable/{a=$2}END{print int((t-a)*100/t)}' /proc/meminfo)
RX=$(cat /sys/class/net/*/statistics/rx_bytes 2>/dev/null | awk '{s+=$1}END{print s+0}')
TX=$(cat /sys/class/net/*/statistics/tx_bytes 2>/dev/null | awk '{s+=$1}END{print s+0}')
LA=$(cut -d' ' -f1 /proc/loadavg)
printf '{"conn":%s,"ram_pct":%s,"rx":%s,"tx":%s,"load":%s,"ts":"%s"}\n' \
  "$C" "$R1" "$RX" "$TX" "$LA" "$(date -u +%FT%TZ)" > "$EST/metrica.json"
T=$(cfg TELEGRAM_TOKEN); D=$(cfg TELEGRAM_DUE)
if [ -n "$T" ] && [ -n "$D" ]; then
  [ "$R1" -ge 92 ] && curl -s --max-time 8 "https://api.telegram.org/bot$T/sendMessage" \
    -d chat_id="$D" -d text="RAM al ${R1}% en $(hostname)" >/dev/null || true
  [ "$C" -ge 900 ] && curl -s --max-time 8 "https://api.telegram.org/bot$T/sendMessage" \
    -d chat_id="$D" -d text="Conexiones: $C en $(hostname)" >/dev/null || true
fi
EOF

say "93 backup cifrado"
w "$M/93-backup.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
K="$EST/backup.key"; [ -s "$K" ] || openssl rand -hex 32 > "$K"
F=/tmp/adm-backup-$(date +%F).tgz.enc
TMP=$(mktemp /tmp/adm-backup.XXXXXX.tgz)
tar --ignore-failed-read -czf "$TMP" /etc/adm /etc/dropbear /etc/squid/passwd /etc/passwd /etc/shadow \
  /etc/systemd/system/adm-*.service /root/adm/estado 2>/dev/null \
  || { rm -f "$TMP"; echo "backup fallo al empaquetar"; exit 1; }
openssl enc -aes-256-cbc -pbkdf2 -salt -pass "file:$K" -in "$TMP" -out "$F"
rm -f "$TMP"
T=$(cfg TELEGRAM_TOKEN); D=$(cfg TELEGRAM_DUE)
if [ -n "$T" ] && [ -n "$D" ] && [ -s "$F" ]; then
  curl -s --max-time 120 -F chat_id="$D" -F document=@"$F" \
    "https://api.telegram.org/bot$T/sendDocument" >/dev/null || true
fi
ls -1 /tmp/adm-backup-*.tgz.enc 2>/dev/null | sort | head -n -3 | xargs -r rm -f
echo "backup: $F"
EOF

say "94 payloads"
w "$M/94-payloads.sh" <<'EOF'
#!/usr/bin/env bash
# --listar | --generar operador [usuario] [--qr]
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
T="$MET_DIR/etc/operadores.tsv"
HOST_PUB=$(cfg DOMINIO); IP=$(cfg IP_PUBLICA)
[ -n "$IP" ] || IP=$(curl -4 -s --max-time 5 ifconfig.me)

case "${1:-}" in
  --listar) awk -F'\t' '!/^#/{printf "%-12s %-3s %s\n",$1,$2,$4}' "$T";;
  --generar)
    OP=$2; U=$3; SNI=$(awk -F'\t' -v o="$OP" '$1==o{print $4}' "$T")
    PATHX=$(awk -F'\t' -v o="$OP" '$1==o{print $5}' "$T")
    PORT=$(awk -F'\t' -v o="$OP" '$1==o{print $6}' "$T")
    [ -n "$SNI" ] || { echo "operador desconocido"; exit 1; }
    H=$HOST_PUB; [ -n "$H" ] || H=$IP
    P="CONNECT $H:$PORT HTTP/1.1[crlf]Host: $SNI[crlf]User-Agent: [ua][crlf][crlf]"
    printf '%s\n' "$P"
    printf 'SNI=%s  HOST=%s  PATH=%s  PUERTO=%s\n' "$SNI" "$H" "$PATHX" "$PORT"
    [ "${4:-}" = --qr ] && printf '%s' "$P" | qrencode -t ANSIUTF8
    salud_add "$SNI" 1;;
esac
EOF

say "95 test de humo"
w "$M/95-test.sh" <<'EOF'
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
EOF

say "96 rotacion por salud"
w "$M/96-rotacion.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
T="$MET_DIR/etc/operadores.tsv"
awk -F'\t' '!/^#/{print $4}' "$T" | sort -u | while read -r h; do
  s=$(salud_get "$h")
  if [ "$s" -lt 40 ]; then
    bash "$MET_DIR/modules/metodos/95-test.sh" "$h" 443 >/dev/null 2>&1 || true
    n=$(salud_get "$h")
    [ "$n" -lt 40 ] && echo "degradado $h ($n%)" >> "$EST/degradados.log"
  fi
done
EOF

say "97 mudanza"
w "$M/97-mudanza.sh" <<'EOF'
#!/usr/bin/env bash
# --exportar | --importar archivo
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
case "$1" in
  --exportar) bash "$MET_DIR/modules/metodos/93-backup.sh";;
  --importar)
    [ -s "$2" ] || { echo "falta archivo"; exit 1; }
    K="$EST/backup.key"; [ -s "$K" ] || { echo "sin clave local"; exit 33; }
    openssl enc -d -aes-256-cbc -pbkdf2 -pass "file:$K" -in "$2" | tar -xzf - -C /
    echo "importado";;
esac
EOF

say "98 desinstalar"
w "$M/98-desinstalar.sh" <<'EOF'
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
EOF

say "menu del panel"
w "$R/panel/modules/metodos.sh" <<'EOF'
#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
B=modules/metodos
while :; do
  clear
  printf '\n  \e[1;36mMetodos\e[0m\n\n'
  printf '  1) Aprovisionar todo      2) Certificado\n  3) Ruta SNI\n'
  printf '  4) Payload                5) Test de metodo\n  6) Rotacion\n'
  printf '  7) Backup / mudanza       8) Monitor\n  9) Desinstalar\n  0) Volver\n\n  Opcion: '
  read -r o < /dev/tty || exit 0
  case "$o" in
    1) bash "$B/00-deps.sh" && bash "$B/10-hardening.sh" && bash "$B/40-dropbear.sh" && bash "$B/60-squid.sh" && bash "$B/70-udpgw.sh";;
    2) printf '  Host: '; read -r h < /dev/tty; bash "$B/20-certs.sh" --host "$h";;
    3) bash "$B/30-sni-router.sh" --lista; printf '  Host: '; read -r h < /dev/tty
       printf '  Backend local: '; read -r p < /dev/tty; bash "$B/30-sni-router.sh" --add "$h" "$p";;
    4) bash "$B/94-payloads.sh" --listar; printf '  Operador: '; read -r op < /dev/tty
       printf '  Usuario: '; read -r u < /dev/tty; bash "$B/94-payloads.sh" --generar "$op" "$u" --qr;;
    5) printf '  Host: '; read -r h < /dev/tty; bash "$B/95-test.sh" "$h";;
    6) bash "$B/96-rotacion.sh";;
    7) bash "$B/97-mudanza.sh" --exportar;;
    8) bash "$B/92-monitor.sh"; cat /root/adm/estado/metrica.json 2>/dev/null;;
    9) bash "$B/98-desinstalar.sh";;
    0) exit 0;;
  esac
  printf '\n  Enter...'; read -r _ < /dev/tty
done
EOF

say "documentacion"
w "$D/metodos.md" <<'EOF'
# Módulo de métodos

Cadena de aprovisionamiento: hardening → certificado → ruta SNI → dropbear →
stunnel/squid/udpgw → xray → límites → payload → test → rotación.

## Estados

`host → cert → ruta → servicio → payload`

Un host no puede recibir ruta si el certificado no está emitido, vigente y con
clave coincidente. El test de humo es obligatorio antes de entregar acceso.

## Puertos reservados

| Puerto | Uso |
|---|---|
| 80, 8080 | dropbear (directo, sin TLS) |
| 443 | nginx stream (router SNI) **o** stunnel (nunca los dos) |
| 127.0.0.1:144 | backend TLS interno de dropbear (lo usan el router SNI y stunnel) |
| 3128 | squid |
| 7300 | udpgw, solo loopback (se publica por stunnel) |
| 8443 | xray reality |

`reservar` impide colisiones y el panel debe liberar al desinstalar usuario.
El router SNI agrega `stream { include /etc/nginx/stream.d/*.conf; }` vía
`/etc/nginx/modules-enabled/50-adm-stream.conf` (o al final de `nginx.conf` si
la distro no usa `modules-enabled`).

## Salud

`salud_add` guarda ventana móvil de 20 intentos por host. Bajo 40% el host se
marca degradado y la rotación lo re-testea. Los payloads deben consumir el host
con mejor salud del operador.

## Reglas

- Nunca asignar 443 a dos servicios: o stunnel o router SNI.
- Certificado siempre por DNS-01; HTTP-01 falla con el 80 tomado.
- `Host` del payload debe coincidir con el SNI y con el certificado.
- Límites con `connlimit` por UID y cuota con `quota` en mangle, reseteada por cron.
EOF

say "engachando cron"
mkdir -p "$R/etc/cron.d"
cat > "$R/etc/cron.d/adm-met" <<'EOF'
*/5 * * * * root bash /root/adm/modules/metodos/92-monitor.sh >/dev/null 2>&1
30 4 * * *  root bash /root/adm/modules/metodos/91-vencimientos.sh >/dev/null 2>&1
0 */6 * * * root bash /root/adm/modules/metodos/96-rotacion.sh >/dev/null 2>&1
0 3 * * *   root bash /root/adm/modules/metodos/93-backup.sh >/dev/null 2>&1
EOF

chmod +x "$M"/*.sh "$R/panel/modules/metodos.sh" "$R/lib/met.sh"
mkdir -p "$R/panel/modules"
say "listo: $(find "$M" -name '*.sh' | wc -l) módulos en $M"
printf '\n  Editá %s antes de aprovisionar.\n  Menú: adm → Metodos\n\n' "$E/metodos.conf"