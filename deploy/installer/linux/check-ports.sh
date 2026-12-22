#!/bin/sh
set -eu
if [ "$#" -lt 1 ]; then echo "error=no_ports_supplied"; echo "usage=check-ports.sh tcp:PORT [udp:PORT ...]"; exit 64; fi
if ! command -v ss >/dev/null 2>&1; then echo "error=ss_unavailable"; exit 3; fi
failed=0
seen=" "
for spec in "$@"; do
  case "$spec" in tcp:*|udp:*) proto=${spec%%:*}; port=${spec#*:} ;; *) echo "error=invalid_port_spec:$spec"; exit 64 ;; esac
  case "$port" in ''|*[!0-9]*) echo "error=invalid_port:$spec"; exit 64 ;; esac
  if [ "$port" -lt 1 ] || [ "$port" -gt 65535 ] || [ "$port" != "$(printf '%s' "$port" | sed 's/^0*//')" ]; then echo "error=invalid_port:$spec"; exit 64; fi
  key="$proto:$port"
  case "$seen" in *" $key "*) echo "error=duplicate_port:$key"; exit 64 ;; esac
  seen="$seen$key "
  if [ "$proto" = tcp ]; then output="$(ss -H -ltn 2>/dev/null)" || { echo "error=tcp_inventory_unavailable"; exit 3; }
  else output="$(ss -H -lun 2>/dev/null)" || { echo "error=udp_inventory_unavailable"; exit 3; }; fi
  if printf '%s\n' "$output" | awk -v p="$port" '$4 ~ (":" p "$") { found=1 } END { exit !found }'; then printf 'port=%s status=in_use\n' "$key"; failed=1
  else printf 'port=%s status=available\n' "$key"; fi
done
if [ "$failed" -ne 0 ]; then echo "status=port_conflict"; exit 2; fi
echo "status=port_preflight_passed"
