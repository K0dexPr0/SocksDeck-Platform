#!/bin/sh
# check-ports.sh — preflight de puertos TCP/UDP para SocksDeck.
# Uso: check-ports.sh tcp:PORT [udp:PORT ...]
set -eu
if [ "$#" -lt 1 ]; then echo "error=no_ports_supplied"; echo "usage=check-ports.sh tcp:PORT [udp:PORT ...]"; exit 64; fi

# Determina si un puerto está en LISTEN (tcp) o en uso (udp).
# Devuelve 0 (en uso) o 1 (libre). Si no hay herramienta de inventario, retorna 1.
port_in_use() {
  proto=$1 port=$2
  if command -v ss >/dev/null 2>&1; then
    if [ "$proto" = tcp ]; then out="$(ss -H -ltn 2>/dev/null)" || return 1
    else out="$(ss -H -lun 2>/dev/null)" || return 1; fi
    printf '%s\n' "$out" | awk -v p="$port" '$4 ~ (":" p "$") { found=1 } END { exit !found }'
  elif command -v netstat >/dev/null 2>&1; then
    if [ "$proto" = tcp ]; then out="$(netstat -ltn 2>/dev/null)" || return 1
    else out="$(netstat -lun 2>/dev/null)" || return 1; fi
    printf '%s\n' "$out" | awk -v p="$port" '
      {
        for (i=1; i<=NF; i++) { if ($i ~ ":" p "$") { found=1 } }
      } END { exit !found }'
  elif [ -r "/proc/net/$([ "$proto" = tcp ] && echo tcp || echo udp)" ]; then
    case "$proto" in
      tcp) awk -v p="$port" 'NR>1 { if ($4 ~ (":" p "$") && $4 ~ /:/ ) { for(i=1;i<=NF;i++) if ($i ~ (":" p "$")) found=1 } } END { exit !found }' /proc/net/tcp ;;
      udp) awk -v p="$port" 'NR>1 { if ($2 ~ (":" p "$")) found=1 } END { exit !found }' /proc/net/udp ;;
    esac
  else
    return 1
  fi
}

failed=0
seen=" "
for spec in "$@"; do
  case "$spec" in tcp:*|udp:*) proto=${spec%%:*}; port=${spec#*:} ;; *) echo "error=invalid_port_spec:$spec"; exit 64 ;; esac
  case "$port" in ''|*[!0-9]*) echo "error=invalid_port:$spec"; exit 64 ;; esac
  if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ] || [ "$port" != "$(printf '%s' "$port" | sed 's/^0*//')" ]; then echo "error=invalid_port:$spec"; exit 64; fi
  key="$proto:$port"
  case "$seen" in *" $key "*) echo "error=duplicate_port:$key"; exit 64 ;; esac
  seen="$seen$key "
  if port_in_use "$proto" "$port"; then
    printf 'port=%s status=in_use\n' "$key"
    failed=1
  else
    printf 'port=%s status=available\n' "$key"
  fi
done
if [ "$failed" -ne 0 ]; then echo "status=port_conflict"; exit 2; fi
echo "status=port_preflight_passed"
