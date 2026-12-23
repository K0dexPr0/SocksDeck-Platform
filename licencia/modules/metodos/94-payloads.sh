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
