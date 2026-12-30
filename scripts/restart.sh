#!/usr/bin/env bash
# SocksDeck ADM — Iniciar, detener o reiniciar servicios.
set -Euo pipefail
IFS=$'\n\t'

ACTION="${SOCKSDECK_SYSTEMCTL_ACTION:-${HIDDIFY_SYSTEMCTL_ACTION:-restart}}"
SERVICES=(socksdeck-api caddy postgresql socksdeck-3proxy socksdeck-xray socksdeck-sing-box)

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

case "$ACTION" in
  start)   echo "  Iniciando servicios SocksDeck..." ;;
  stop)    echo "  Deteniendo servicios SocksDeck..." ;;
  restart) echo "  Reiniciando servicios SocksDeck..." ;;
  *) echo "Acción no válida: $ACTION" >&2; exit 2 ;;
esac
echo ""

for unit in "${SERVICES[@]}"; do
  if systemctl cat "$unit" >/dev/null 2>&1; then
    case "$ACTION" in
      start)   systemctl start "$unit" 2>/dev/null || true ;;
      stop)    systemctl stop "$unit" 2>/dev/null || true ;;
      restart) systemctl restart "$unit" 2>/dev/null || true ;;
    esac
    state="$(systemctl is-active "$unit" 2>/dev/null || echo 'inactive')"
    color="${sd_emerald}"
    [[ "$state" != "active" ]] && color="${sd_crimson}"
    printf '  %s %s %-20s %s%s\n' "$color" "●" "$unit" "${state^^}" "${sd_reset}"
  fi
done

echo ""
echo "  ${sd_gray}Usa 'socksdeck status' para ver el estado detallado.${sd_reset}"
echo ""
