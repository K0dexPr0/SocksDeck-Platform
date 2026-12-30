#!/usr/bin/env bash
# SocksDeck ADM — Actualización con backup y updater verificado de GitHub Releases.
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

sd_update_progress "Backup" "Respaldando PostgreSQL..." 10
BACKUP_DIR=""
if command -v pg_dump >/dev/null 2>&1 && systemctl is-active --quiet postgresql 2>/dev/null; then
  BACKUP_DIR="${SOCKSDECK_DATA}/backups/update-$(date -u +%Y%m%dT%H%M%SZ)"
  mkdir -p "$BACKUP_DIR"
  PG_PORT="$(pg_lsclusters --no-header 2>/dev/null | awk '$4 == "online" { print $3; exit }' || true)"
  PG_PORT="${PG_PORT:-5432}"
  if runuser -u postgres -- pg_dump -p "$PG_PORT" -Fc socksdeck > "$BACKUP_DIR/socksdeck.dump" 2>/dev/null; then
    sd_info "Backup: $BACKUP_DIR/socksdeck.dump"
  else
    rm -f "$BACKUP_DIR/socksdeck.dump"
    sd_warn "No se pudo respaldar la base de datos; continuando con el updater verificado"
  fi
fi

sd_update_progress "Actualización" "Descargando nueva versión desde GitHub Releases..." 30
UPDATER="/usr/local/sbin/socksdeck-update"
if [[ ! -x "$UPDATER" ]]; then
  UPDATER="$(dirname -- "$0")/../deploy/installer/linux/socksdeck-update.sh"
fi
if [[ ! -f "$UPDATER" ]]; then
  sd_error "Updater no encontrado (/usr/local/sbin/socksdeck-update). Reinstala con el instalador oficial de GitHub."
  sd_remove_lock "update"
  exit 1
fi

if ! bash "$UPDATER"; then
  sd_error "La actualización falló. Backup disponible en: ${BACKUP_DIR:-no se creó backup}"
  sd_remove_lock "update"
  exit 1
fi

sd_update_progress "Finalizando" "Verificando..." 90
NEW_VERSION="$(sd_get_installed_version)"
echo ""
echo "  ${sd_emerald}${sd_bold}✓ Actualizado: $CURRENT → $NEW_VERSION${sd_reset}"
echo ""

sd_remove_lock "update"
