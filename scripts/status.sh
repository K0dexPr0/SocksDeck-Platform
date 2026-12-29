#!/usr/bin/env bash
# SocksDeck ADM — Estado detallado de servicios y sistema.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

sd_banner
echo ""

source /etc/os-release 2>/dev/null || true
echo "  ${sd_white}${sd_bold}INFORMACIÓN DEL SISTEMA${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
echo "  SO:       ${PRETTY_NAME:-$(uname -s)} ($(uname -m))"
echo "  Hostname: $(hostname 2>/dev/null || echo 'N/A')"
echo "  Kernel:   $(uname -r 2>/dev/null || echo 'N/A')"
echo "  Uptime:   $(uptime -p 2>/dev/null | sed 's/^up //' || echo 'N/A')"
echo "  Carga:    $(cat /proc/loadavg 2>/dev/null | awk '{print $1, $2, $3}' || echo 'N/A')"
echo "  RAM:      $(free -h 2>/dev/null | awk '/^Mem:/ {print $3 "/" $2}' || echo 'N/A')"
echo "  Disco:    $(df -h / 2>/dev/null | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}' || echo 'N/A')"
echo ""

# Versión instalada
echo "  ${sd_white}${sd_bold}SOCKSDECK ADM${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
echo "  Versión:  $(sd_get_installed_version)"
echo "  Directorio: $SOCKSDECK_DIR"
echo "  Logs:     $SOCKSDECK_LOG"
echo ""

# Servicios
echo "  ${sd_white}${sd_bold}SERVICIOS${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
for unit in socksdeck-api caddy postgresql socksdeck-3proxy socksdeck-xray socksdeck-sing-box; do
  if systemctl cat "$unit" >/dev/null 2>&1; then
    local state load_state
    state="$(systemctl is-active "$unit" 2>/dev/null || echo 'inactive')"
    load_state="$(systemctl is-enabled "$unit" 2>/dev/null || echo 'disabled')"
    local color="${sd_emerald}"
    [[ "$state" != "active" ]] && color="${sd_crimson}"
    printf '  %s %s %-20s %s %s\n' "$color" "●" "$unit" "${state^^}" "${sd_reset}"
  fi
done

# Puertos
echo ""
echo "  ${sd_white}${sd_bold}PUERTOS ESCUCHANDO${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
for port in 80 443 1080 3128 5432 5080 8443 8388; do
  local svc
  svc="$(ss -tlnp "sport = :$port" 2>/dev/null | awk 'NR>1 {print $1, $4}')"
  if [[ -n "$svc" ]]; then
    echo "  Puerto $port: EN USO"
  else
    echo "  Puerto $port: libre"
  fi
done

echo ""
echo "  ${sd_gray}Ejecuta 'socksdeck menu' para el menú interactivo${sd_reset}"
echo ""