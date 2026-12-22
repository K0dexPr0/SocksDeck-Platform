#!/bin/sh
set -eu
role="\${1:-}"
case "$role" in
  control-plane) min_memory_mb=2048; min_cpu=2; min_disk_mb=10240 ;;
  agent) min_memory_mb=512; min_cpu=1; min_disk_mb=2048 ;;
  *) echo "error=invalid_role"; echo "usage=check-resources.sh control-plane|agent"; exit 64 ;;
esac
if [ ! -r /proc/meminfo ]; then echo "error=memory_inventory_unavailable"; exit 3; fi
memory_kb="$(awk '/^MemAvailable:/ { print $2; exit }' /proc/meminfo)"
case "$memory_kb" in ''|*[!0-9]*) echo "error=memory_inventory_invalid"; exit 3 ;; esac
memory_mb=$((memory_kb / 1024))
cpu_count="$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
case "$cpu_count" in ''|*[!0-9]*) echo "error=cpu_inventory_unavailable"; exit 3 ;; esac
disk_kb="$(df -Pk / | awk 'NR==2 { print $4 }')"
case "$disk_kb" in ''|*[!0-9]*) echo "error=disk_inventory_unavailable"; exit 3 ;; esac
disk_mb=$((disk_kb / 1024))
memory_ok=false; cpu_ok=false; disk_ok=false
[ "$memory_mb" -ge "$min_memory_mb" ] && memory_ok=true
[ "$cpu_count" -ge "$min_cpu" ] && cpu_ok=true
[ "$disk_mb" -ge "$min_disk_mb" ] && disk_ok=true
printf 'role=%s\n' "$role"
printf 'available_memory_mb=%s\n' "$memory_mb"
printf 'required_memory_mb=%s\n' "$min_memory_mb"
printf 'memory_ok=%s\n' "$memory_ok"
printf 'cpu_count=%s\n' "$cpu_count"
printf 'required_cpu=%s\n' "$min_cpu"
printf 'cpu_ok=%s\n' "$cpu_ok"
printf 'root_available_disk_mb=%s\n' "$disk_mb"
printf 'required_disk_mb=%s\n' "$min_disk_mb"
printf 'disk_ok=%s\n' "$disk_ok"
if [ "$memory_ok" = true ] && [ "$cpu_ok" = true ] && [ "$disk_ok" = true ]; then
  echo "status=resource_preflight_passed"; exit 0
fi
echo "status=resource_preflight_failed"; exit 2
