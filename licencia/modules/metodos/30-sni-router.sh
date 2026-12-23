#!/usr/bin/env bash
# Enrutado por SNI en el 443. Varios hosts, un solo puerto.
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
N=/etc/nginx/stream.d/adm.conf; install -d -m 755 /etc/nginx/stream.d
MAP=/etc/nginx/stream.d/sni.map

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
  nginx -t >>"$LOG" 2>&1 && systemctl reload nginx
}

case "${1:-}" in
  --recargar) regen; exit 0;;
  --add)  H=$2; P=$3; printf '127.0.0.1:%s\n' "$P" > "$EST/ruta.$H"; regen; echo "ruta $H -> $P";;
  --del)  rm -f "$EST/ruta.$2"; regen; echo "borrada $2";;
  --lista) for f in "$EST"/ruta.*; do [ -e "$f" ] && printf '%s -> %s\n' "$(basename "$f"|sed 's/^ruta\.//')" "$(cat "$f")"; done;;
esac
