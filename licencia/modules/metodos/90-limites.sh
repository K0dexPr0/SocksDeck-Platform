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
