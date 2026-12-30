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
echo "  Carga:    $(awk '{print $1, $2, $3}' /proc/loadavg 2>/dev/null || echo 'N/A')"
echo "  RAM:      $(free -h 2>/dev/null | awk '/^Mem:/ {print $3 "/" $2}' || echo 'N/A')"
echo "  Disco:    $(df -h / 2>/dev/null | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}' || echo 'N/A')"
echo ""

echo "  ${sd_white}${sd_bold}SOCKSDECK ADM${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
echo "  Versión:   $(sd_get_installed_version)"
echo "  Panel:     $(sd_get_panel_url)"
echo "  Directorio: $SOCKSDECK_DIR"
echo "  Logs:      $SOCKSDECK_LOG"
echo ""

echo "  ${sd_white}${sd_bold}SERVICIOS${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
for unit in socksdeck-api caddy postgresql socksdeck-3proxy socksdeck-xray socksdeck-sing-box; do
  if systemctl cat "$unit" >/dev/null 2>&1; then
    state="$(systemctl is-active "$unit" 2>/dev/null || echo 'inactive')"
    load_state="$(systemctl is-enabled "$unit" 2>/dev/null || echo 'disabled')"
    color="${sd_emerald}"
    [[ "$state" != "active" ]] && color="${sd_crimson}"
    printf '  %s %s %-20s %-10s (%s)%s\n' "$color" "●" "$unit" "${state^^}" "$load_state" "${sd_reset}"
  fi
done

# Puertos: base estándar + valores configurados en control-plane.env / panel-url
PORTS=(80 443 1080 3128 5432 5080 8080 8443 8388)
ENV_FILE="/etc/socksdeck/control-plane.env"
if [[ -r "$ENV_FILE" ]]; then
  for key in SocksDeck__Proxy__SocksPort SocksDeck__Proxy__HttpPort SocksDeck__ProtocolEngines__XrayPort SocksDeck__ProtocolEngines__SingBoxPort; do
    value="$(sed -n "s/^${key}=\"\{0,1\}\([0-9][0-9]*\)\"\{0,1\}$/\1/p" "$ENV_FILE" | head -n 1)"
    [[ -n "$value" ]] && PORTS+=("$value")
  done
fi
PANEL_URL="$(sd_get_panel_url)"
if [[ "$PANEL_URL" =~ :([0-9]+)(/|$) ]]; then
  PORTS+=("${BASH_REMATCH[1]}")
fi
if [[ "$PANEL_URL" == https://* && "$PANEL_URL" != *:* ]]; then
  PORTS+=(443)
fi

echo ""
echo "  ${sd_white}${sd_bold}PUERTOS ESCUCHANDO${sd_reset}"
echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
declare -A SEEN_PORTS=()
for port in "${PORTS[@]}"; do
  [[ -n "${SEEN_PORTS[$port]:-}" ]] && continue
  SEEN_PORTS[$port]=1
  if ss -tln "sport = :$port" 2>/dev/null | awk 'NR>1 {found=1} END {exit !found}'; then
    echo "  Puerto $port: EN USO"
  else
    echo "  Puerto $port: libre"
  fi
done

echo ""
echo "  ${sd_gray}Ejecuta 'socksdeck menu' para el menú interactivo${sd_reset}"
echo ""
