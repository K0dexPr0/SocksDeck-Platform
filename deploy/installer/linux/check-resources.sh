#!/bin/sh
set -eu
role="${1:-}"
case "$role" in
  control-plane|control-plane-full)
    min_total_memory_mb=2048
    min_available_memory_mb=2048
    min_cpu=2
    min_disk_mb=10240
    profile=full-recommended
    ;;
  control-plane-lite)
    min_total_memory_mb=480
    min_available_memory_mb=256
    min_cpu=1
    min_disk_mb=7168
    profile=lite-recommended
    ;;
  agent)
    min_total_memory_mb=512
    min_available_memory_mb=512
    min_cpu=1
    min_disk_mb=2048
    profile=agent
    ;;
  *)
    echo "error=invalid_role"
    echo "usage=check-resources.sh control-plane-lite|control-plane-full|agent"
    exit 64
    ;;
esac
if [ ! -r /proc/meminfo ]; then echo "error=memory_inventory_unavailable"; exit 3; fi
total_kb="$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo)"
available_kb="$(awk '/^MemAvailable:/ { print $2; exit }' /proc/meminfo)"
case "$total_kb:$available_kb" in
  *[!0-9:]*|:*) echo "error=memory_inventory_invalid"; exit 3 ;;
esac
total_mb=$((total_kb / 1024))
available_mb=$((available_kb / 1024))
cpu_count="$(getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
case "$cpu_count" in ''|*[!0-9]*) echo "error=cpu_inventory_unavailable"; exit 3 ;; esac
disk_kb="$(df -Pk / | awk 'NR==2 { print $4 }')"
case "$disk_kb" in ''|*[!0-9]*) echo "error=disk_inventory_unavailable"; exit 3 ;; esac
disk_mb=$((disk_kb / 1024))
total_ok=false; available_ok=false; cpu_ok=false; disk_ok=false
[ "$total_mb" -ge "$min_total_memory_mb" ] && total_ok=true
[ "$available_mb" -ge "$min_available_memory_mb" ] && available_ok=true
[ "$cpu_count" -ge "$min_cpu" ] && cpu_ok=true
[ "$disk_mb" -ge "$min_disk_mb" ] && disk_ok=true
printf 'profile=%s\n' "$profile"
printf 'role=%s\n' "$role"
printf 'total_memory_mb=%s\n' "$total_mb"
printf 'required_total_memory_mb=%s\n' "$min_total_memory_mb"
printf 'total_memory_ok=%s\n' "$total_ok"
printf 'available_memory_mb=%s\n' "$available_mb"
printf 'required_available_memory_mb=%s\n' "$min_available_memory_mb"
printf 'available_memory_ok=%s\n' "$available_ok"
printf 'cpu_count=%s\n' "$cpu_count"
printf 'required_cpu=%s\n' "$min_cpu"
printf 'cpu_ok=%s\n' "$cpu_ok"
printf 'root_available_disk_mb=%s\n' "$disk_mb"
printf 'required_disk_mb=%s\n' "$min_disk_mb"
printf 'disk_ok=%s\n' "$disk_ok"
if [ "$total_ok" = true ] && [ "$available_ok" = true ] && [ "$cpu_ok" = true ] && [ "$disk_ok" = true ]; then
  echo "status=resource_recommendations_met"
else
  echo "status=resource_recommendations_not_met"
  echo "warning=continuing_without_hardware_minimums_per_user_request"
  echo "warning=low_resources_may_cause_oom_slow_startup_or_insufficient_disk"
fi
# Resource figures are recommendations only. The installer must not reject a
# host solely for RAM, CPU or free-space figures; package/service failures remain fatal.
exit 0
