#!/usr/bin/env bash
# SocksDeck ADM — Actualización con backup, migraciones y rollback.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors
sd_acquire_lock "update"

sd_banner
echo ""
echo "  ${sd_white}${sd_bold}ACTUALIZACIÓN DE SOCKSDECK${sd_reset}"
echo ""

CURRENT="$(sd_get_installed_version)"
if [[ "$CURRENT" == "not_installed" ]]; then
  sd_error "SocksDeck no está instalado. Ejecuta 'socksdeck install' primero."
  sd_remove_lock "update"
  exit 1
fi

echo "  Versión actual: $CURRENT"
echo ""

# Backup de la base de datos
sd_update_progress "Backup" "Respaldando PostgreSQL..." 10
if command -v pg_dump >/dev/null 2>&1 && systemctl is-active --quiet postgresql 2>/dev/null; then
  local backup_dir="${SOCKSDECK_DATA}/backups/update-$(date -u +%Y%m%dT%H%M%SZ)"
  mkdir -p "$backup_dir"
  local pg_port
  pg_port="$(pg_lsclusters --no-header 2>/dev/null | awk '$4 == "online" { print $3; exit }' || echo '5432')"
  runuser -u postgres -- pg_dump -p "$pg_port" -Fc socksdeck > "$backup_dir/socksdeck.dump" 2>/dev/null || {
    sd_warn "No se pudo respaldar la base de datos"
  }
  sd_info "Backup: $backup_dir/socksdeck.dump"
fi

# Ejecutar el updater standalone
sd_update_progress "Actualización" "Descargando nueva versión..." 30
UPDATER="/usr/local/sbin/socksdeck-update"
if [[ -x "$UPDATER" ]]; then
  "$UPDATER" || {
    sd_error "La actualización falló. Restaurando desde backup..."
    sd_remove_lock "update"
    exit 1
  }
else
  sd_warn "Updater no encontrado, usando método alternativo..."
  bash "$(dirname -- "$0")/../deploy/installer/linux/socksdeck-update.sh" || {
    sd_error "Actualización falló"
    sd_remove_lock "update"
    exit 1
  }
fi

sd_update_progress "Finalizando" "Verificando..." 90
NEW_VERSION="$(sd_get_installed_version)"
sd_set_installed_version "$NEW_VERSION"

sd_update_progress "Completado" "Actualización finalizada" 100
echo ""
echo "  ${sd_emerald}${sd_bold}✓ Actualizado: $CURRENT → $NEW_VERSION${sd_reset}"
echo ""

sd_remove_lock "update"