#!/usr/bin/env bash
# SocksDeck ADM — Menú interactivo con whiptail/dialog.
set -Euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
cd "$SCRIPT_DIR"
source ./common/utils.sh

SCRIPTS="${SOCKSDECK_SCRIPTS:-$SCRIPT_DIR}"
sd_init_colors

CURRENT_VERSION="$(sd_get_installed_version)"
SERVICES=()

sd_detect_services() {
  SERVICES=()
  for unit in socksdeck-api caddy postgresql socksdeck-3proxy socksdeck-xray socksdeck-sing-box; do
    if systemctl cat "$unit" >/dev/null 2>&1; then
      local state
      state="$(systemctl is-active "$unit" 2>/dev/null || echo 'inactive')"
      SERVICES+=("$unit" "$state")
    fi
  done
}

wait_for_enter() {
  echo ""
  printf '  %sPresiona Enter para continuar...%s' "${sd_gray}" "${sd_reset}"
  read -r || true
}

service_action() {
  local action="$1"
  if SOCKSDECK_SYSTEMCTL_ACTION="$action" bash "$SCRIPTS/restart.sh"; then
    sd_msgbox "Servicios: $action completado"
  else
    sd_msgbox "No se pudo completar la acción sobre los servicios"
  fi
  wait_for_enter
}

show_panel_links() {
  local panel_url
  panel_url="$(sd_get_panel_url)"
  clear || true
  sd_banner
  echo ""
  echo "  Enlaces del panel:"
  echo "    ${panel_url}"
  echo ""
  echo "  Si el panel aún no tiene administrador, ábrelo en el navegador"
  echo "  y crea el primer usuario propietario."
  echo ""
  wait_for_enter
}

show_logs() {
  if [[ -d "$SOCKSDECK_LOG" ]] && compgen -G "$SOCKSDECK_LOG/*.log" >/dev/null; then
    tail -n 80 "$SOCKSDECK_LOG"/*.log 2>/dev/null | less -R || true
  else
    sd_msgbox "No hay logs disponibles en $SOCKSDECK_LOG"
  fi
}

reset_admin_password() {
  if [[ ! -x /usr/bin/socksdeck ]]; then
    sd_msgbox "CLI socksdeck no encontrada en /usr/bin/socksdeck"
    wait_for_enter
    return
  fi
  clear || true
  /usr/bin/socksdeck reset-password || true
  wait_for_enter
}

main_menu() {
  while true; do
    sd_detect_services
    clear || true
    sd_banner
    echo ""
    printf '  %s────────────────────────────────────────────────%s\n' "${sd_cyan}" "${sd_reset}"
    printf '  %sESTADO DE SERVICIOS%s\n' "${sd_bold}${sd_white}" "${sd_reset}"
    printf '  %s────────────────────────────────────────────────%s\n' "${sd_cyan}" "${sd_reset}"
    local i=0
    while (( i < ${#SERVICES[@]} )); do
      local unit="${SERVICES[$i]}"
      local state="${SERVICES[$((i+1))]}"
      local color="${sd_emerald}"
      [[ "$state" != "active" ]] && color="${sd_crimson}"
      printf '  %s ● %-20s %s%s\n' "$color" "$unit" "${state^^}" "${sd_reset}"
      i=$((i+2))
    done
    echo ""

    if sd_whiptail_available; then
      local choice
      choice=$(whiptail --title "SocksDeck ADM v${CURRENT_VERSION}" --menu \
        "Selecciona una opción:" 22 72 13 \
        "1" "Instalar/Reinstalar SocksDeck" \
        "2" "Actualizar SocksDeck" \
        "3" "Aplicar configuración" \
        "4" "Estado detallado" \
        "5" "Reiniciar servicios" \
        "6" "Detener servicios" \
        "7" "Enlaces del panel admin" \
        "8" "Restablecer contraseña admin" \
        "9" "Ver logs" \
        "10" "Desinstalar" \
        "0" "Salir" 3>&1 1>&2 2>&3) || exit 0
      case "$choice" in
        1) bash "$SCRIPTS/install.sh" --non-interactive; wait_for_enter ;;
        2) bash "$SCRIPTS/update.sh"; wait_for_enter ;;
        3) bash "$SCRIPTS/apply_configs.sh"; wait_for_enter ;;
        4) bash "$SCRIPTS/status.sh" > /tmp/socksdeck-status.txt 2>&1 || true; less -R /tmp/socksdeck-status.txt || cat /tmp/socksdeck-status.txt; rm -f /tmp/socksdeck-status.txt ;;
        5) service_action restart ;;
        6) service_action stop ;;
        7) show_panel_links ;;
        8) reset_admin_password ;;
        9) show_logs ;;
        10)
          if sd_yesno "¿Desinstalar SocksDeck ADM?"; then
            bash "$SCRIPTS/uninstall.sh"
          fi
          ;;
        0|"") exit 0 ;;
      esac
    else
      echo "  ${sd_white}${sd_bold}MENÚ PRINCIPAL${sd_reset}"
      echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
      echo "  1) Instalar/Reinstalar SocksDeck"
      echo "  2) Actualizar SocksDeck"
      echo "  3) Aplicar configuración"
      echo "  4) Estado detallado"
      echo "  5) Reiniciar servicios"
      echo "  6) Detener servicios"
      echo "  7) Enlaces del panel admin"
      echo "  8) Restablecer contraseña admin"
      echo "  9) Ver logs"
      echo "  10) Desinstalar"
      echo "  0) Salir"
      echo ""
      printf '  %sOpción: %s' "${sd_cyan}" "${sd_reset}"
      local choice=""
      read -r choice || exit 0
      case "$choice" in
        1) bash "$SCRIPTS/install.sh" --non-interactive ;;
        2) bash "$SCRIPTS/update.sh" ;;
        3) bash "$SCRIPTS/apply_configs.sh" ;;
        4) bash "$SCRIPTS/status.sh" ;;
        5) SOCKSDECK_SYSTEMCTL_ACTION=restart bash "$SCRIPTS/restart.sh" ;;
        6) SOCKSDECK_SYSTEMCTL_ACTION=stop bash "$SCRIPTS/restart.sh" ;;
        7) show_panel_links ;;
        8) reset_admin_password ;;
        9) show_logs ;;
        10) bash "$SCRIPTS/uninstall.sh" ;;
        0|"") exit 0 ;;
      esac
    fi
  done
}

main_menu
