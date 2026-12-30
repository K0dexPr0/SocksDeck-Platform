#!/usr/bin/env bash
# SocksDeck ADM — Desinstalador completo.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

sd_banner
echo ""
echo "  ${sd_crimson}${sd_bold}⚠ DESINSTALACIÓN DE SOCKSDECK ADM${sd_reset}"
echo ""
echo "  Esto eliminará todos los componentes de SocksDeck:"
echo "    - Servicios systemd (socksdeck-api, proxies, etc.)"
echo "    - Base de datos PostgreSQL"
echo "    - Caddy y configuraciones HTTPS"
echo "    - Scripts y binarios ADM"
echo "    - Reglas de firewall"
echo ""

if ! sd_yesno "¿Estás seguro de que deseas desinstalar SocksDeck?"; then
  sd_info "Desinstalación cancelada"
  exit 0
fi

if ! sd_yesno "¿Eliminar también la base de datos PostgreSQL? (TODOS LOS DATOS SE PERDERÁN)"; then
  PRESERVE_DB=1
else
  PRESERVE_DB=0
fi

# 1. Detener servicios
sd_update_progress "Desinstalando" "Deteniendo servicios..." 10
for unit in socksdeck-api socksdeck-3proxy socksdeck-xray socksdeck-sing-box caddy postgresql; do
  systemctl disable --now "$unit" 2>/dev/null || true
done

# 2. Eliminar unidades systemd
sd_update_progress "Desinstalando" "Eliminando unidades systemd..." 30
rm -f /etc/systemd/system/socksdeck-*.service /etc/systemd/system/socksdeck-*.socket
rm -f /etc/systemd/system/socksdeck-*.service.example
systemctl daemon-reload

# 3. Eliminar binarios y scripts
sd_update_progress "Desinstalando" "Eliminando binarios..." 50
rm -f /usr/local/sbin/socksdeck-adm /usr/local/sbin/socksdeck-update /usr/local/sbin/socksdeck-backup
rm -f /usr/local/sbin/socksdeck
rm -f /usr/bin/socksdeck
rm -rf /usr/local/share/socksdeck-menu /usr/local/share/socksdeck-autoscript
rm -rf /opt/socksdeck
rm -f /etc/profile.d/socksdeck-adm.sh

# 4. Eliminar configuraciones
sd_update_progress "Desinstalando" "Eliminando configuraciones..." 70
rm -rf /etc/socksdeck /etc/socksdeck-proxy /etc/socksdeck-xray /etc/socksdeck-sing-box
rm -f /etc/caddy/socksdeck.Caddyfile
rm -f /etc/cron.d/socksdeck-maintenance
rm -rf /var/lib/socksdeck-updater /var/backups/socksdeck

# 5. Base de datos
if [[ "$PRESERVE_DB" -eq 0 ]]; then
  sd_update_progress "Desinstalando" "Eliminando base de datos..." 85
  if command -v pg_lsclusters >/dev/null 2>&1; then
    pg_port="$(pg_lsclusters --no-header 2>/dev/null | awk '$4 == "online" { print $3; exit }' || true)"
    if [[ -n "$pg_port" ]]; then
      runuser -u postgres -- psql -p "$pg_port" -c "DROP DATABASE IF EXISTS socksdeck;" 2>/dev/null || true
      runuser -u postgres -- psql -p "$pg_port" -c "DROP ROLE IF EXISTS socksdeck_runtime;" 2>/dev/null || true
      runuser -u postgres -- psql -p "$pg_port" -c "DROP ROLE IF EXISTS socksdeck_migrator;" 2>/dev/null || true
    fi
  fi
fi

# 6. Limpiar logs
rm -rf /var/log/socksdeck

sd_update_progress "Completado" "Desinstalación finalizada" 100
echo ""
echo "  ${sd_emerald}${sd_bold}✓ SocksDeck ADM ha sido desinstalado${sd_reset}"
echo ""
echo "  Para reinstalar, ejecuta el instalador oficial de GitHub:"
echo "    curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash"
echo ""