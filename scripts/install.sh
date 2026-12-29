#!/usr/bin/env bash
# SocksDeck ADM — Instalador orquestador con tareas paralelas y progreso.
# Inspirado en el task-runner de Hiddify Manager, adaptado para SocksDeck.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors
sd_acquire_lock "install"

# ── Configuración ──
DOMAIN="${1:-}"
PROFILE="${2:-full}"
FORCE=0
NON_INTERACTIVE=0

while (($#)); do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --profile) PROFILE="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --help|-h) echo "Uso: install.sh --domain FQDN [--profile full|lite] [--force]"; exit 0 ;;
    *) shift ;;
  esac
done

# ── Preflight ──
sd_update_progress "Preflight" "Verificando sistema..." 0

sd_check_os || exit 1
sd_ensure_libs || exit 1
sd_ensure_dirs

REPO_ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
INSTALLER="$REPO_ROOT/deploy/installer/linux/install-standalone.sh"

if [[ ! -f "$INSTALLER" ]]; then
  sd_error "Instalador no encontrado: $INSTALLER"
  exit 1
fi

# ── Bienvenida ──
sd_banner
echo ""
echo "  SocksDeck ADM v$(sd_get_installed_version)"
echo "  Perfil: $PROFILE"
echo "  Dominio: ${DOMAIN:-"(se solicitará)"}"
echo ""

if [[ "$NON_INTERACTIVE" -eq 0 ]] && ! sd_yesno "¿Deseas continuar con la instalación?"; then
  sd_info "Instalación cancelada"
  exit 0
fi

# ── Tareas paralelas de preparación ──
sd_update_progress "Preparación" "Cola de tareas..." 5

sd_add_task "Detectar plataforma" "bash '$REPO_ROOT/deploy/installer/linux/detect-platform.sh'"
sd_add_task "Verificar recursos" "bash '$REPO_ROOT/deploy/installer/linux/check-resources.sh'"
sd_add_task "Verificar puertos" "bash '$REPO_ROOT/deploy/installer/linux/check-ports.sh'"
sd_add_task "Verificar dependencias" "bash '$REPO_ROOT/deploy/installer/linux/check-dependencies.sh'"
sd_add_task "Cargar UI toolkit" "source '$REPO_ROOT/deploy/installer/linux/lib/socksdeck-ui.sh' 2>/dev/null || true"

sd_info "Ejecutando tareas de preflight..."
sd_run_tasks 3 || {
  sd_error "Preflight falló. Revisa los logs."
  exit 1
}

sd_update_progress "Preflight" "Completado" 10

# ── Instalación principal (delega al installer standalone) ──
sd_update_progress "Instalación" "Ejecutando instalador principal..." 15

# Construir argumentos
INSTALL_ARGS=()
[[ -n "$DOMAIN" ]] && INSTALL_ARGS+=(--domain "$DOMAIN")
[[ "$PROFILE" == "lite" ]] && INSTALL_ARGS+=(--profile lite)
[[ "$FORCE" -eq 1 ]] && INSTALL_ARGS+=(--force)
[[ "$NON_INTERACTIVE" -eq 1 ]] && INSTALL_ARGS+=(--non-interactive)

LOG_FILE="$(sd_log_file "install-standalone")"
sd_info "Instalando... log: $LOG_FILE"

# Ejecutar con gauge de progreso
{
  bash "$INSTALLER" "${INSTALL_ARGS[@]}" 2>&1
  echo "EXIT_CODE=$?"
} | tee -a "$LOG_FILE" | while IFS= read -r line; do
  if [[ "$line" =~ ^ui_step\ (.*) ]]; then
    sd_update_progress "Instalación" "${BASH_REMATCH[1]}" ""
  elif [[ "$line" =~ ^error= ]]; then
    sd_error "${line#error=}"
  fi
done

# ── Servicios ──
sd_update_progress "Servicios" "Configurando servicios systemd..." 70

sd_add_task "Instalar panel" "bash '$REPO_ROOT/deploy/installer/linux/install-control-plane.sh' --domain '$DOMAIN'"
sd_add_task "Configurar 3proxy" "bash '$REPO_ROOT/deploy/installer/linux/install-protocol-engines.sh' --proxy-only"
if [[ "$PROFILE" == "full" ]]; then
  sd_add_task "Configurar Xray" "bash '$REPO_ROOT/deploy/installer/linux/install-protocol-engines.sh' --xray-only"
  sd_add_task "Configurar sing-box" "bash '$REPO_ROOT/deploy/installer/linux/install-protocol-engines.sh' --sing-box-only"
fi
sd_add_task "Instalar menú SSH" "bash '$REPO_ROOT/deploy/installer/linux/install-ssh-menu.sh'"
sd_add_task "Instalar script backup" "bash '$REPO_ROOT/deploy/installer/linux/socksdeck-backup.sh' 2>/dev/null || true"

sd_run_tasks 4 || sd_warn "Algunos servicios tienen errores, revisa los logs"

# ── Post-instalación ──
sd_update_progress "Finalizando" "Verificando servicios..." 90

systemctl daemon-reload
systemctl enable --now socksdeck-api caddy 2>/dev/null || true

sd_update_progress "Finalizando" "Completado" 100

# ── Resumen ──
sd_banner
echo ""
echo "  ${sd_emerald}${sd_bold}✓ Instalación completada${sd_reset}"
echo ""
echo "  Panel admin: https://${DOMAIN:-panel.socksdeck-jdlc.online}"
echo "  CLI:         sudo socksdeck"
echo "  Menú:        sudo socksdeck menu"
echo "  Logs:        $SOCKSDECK_LOG"
echo ""
echo "  ${sd_dim}SocksDeck ADM · Joel DLC/KodexDev${sd_reset}"
echo ""

sd_remove_lock "install"