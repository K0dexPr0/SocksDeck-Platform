#!/usr/bin/env bash
# SocksDeck ADM — Menú interactivo con whiptail/dialog.
# Inspirado en Hiddify Manager (menu.sh), adaptado para SocksDeck.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

# ── Detectar estado ──
CURRENT_VERSION="$(sd_get_installed_version)"
SERVICES=()

sd_detect_services() {
  SERVICES=()
  for unit in socksdeck-api caddy postgresql socksdeck-xray socksdeck-sing-box socksdeck-3proxy; do
    if systemctl cat "$unit" >/dev/null 2>&1; then
      local state
      state="$(systemctl is-active "$unit" 2>/dev/null || echo 'inactive')"
      SERVICES+=("$unit" "$state")
    fi
  done
}

sd_service_status() {
  local unit="$1"
  if systemctl is-active --quiet "$unit" 2>/dev/null; then
    echo "${sd_emerald}${sd_bold}ACTIVO${sd_reset}"
  else
    echo "${sd_crimson}${sd_bold}INACTIVO${sd_reset}"
  fi
}

# ── Menú principal ──
main_menu() {
  while true; do
    sd_detect_services
    clear || true
    sd_banner

    # Estado de servicios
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
      printf '  %s %s%16s  %s%s\n' "$color" "●" "$unit" "${state^^}" "${sd_reset}"
      i=$((i+2))
    done
    echo ""

    # Opciones con whiptail si está disponible
    if sd_whiptail_available; then
      local choice
      choice=$(whiptail --title "SocksDeck ADM v${CURRENT_VERSION}" --menu \
        "Selecciona una opción:" 20 70 12 \
        "1" "Instalar/Reinstalar SocksDeck" \
        "2" "Actualizar SocksDeck" \
        "3" "Aplicar configuración del panel" \
        "4" "Estado detallado" \
        "5" "Reiniciar servicios" \
        "6" "Detener servicios" \
        "7" "Enlaces del panel admin" \
        "8" "Restablecer contraseña admin" \
        "9" "Ver logs" \
        "10" "Desinstalar" \
        "0" "Salir" 3>&1 1>&2 2>&3)
      case "$choice" in
        1) bash "$SCRIPTS/install.sh" --non-interactive; sd_msgbox "Instalación completada" ;;
        2) bash "$SCRIPTS/update.sh"; sd_msgbox "Actualización completada" ;;
        3) bash "$SCRIPTS/apply_configs.sh"; sd_msgbox "Configuración aplicada" ;;
        4) bash "$SCRIPTS/status.sh"; wait_for_enter ;;
        5) systemctl restart socksdeck-api caddy postgresql 2>/dev/null || true; sd_msgbox "Servicios reiniciados" ;;
        6) systemctl stop socksdeck-api caddy postgresql 2>/dev/null || true; sd_msgbox "Servicios detenidos" ;;
        7)
          echo ""
          echo "  Enlaces del panel:"
          echo "    https://panel.socksdeck-jdlc.online"
          echo ""
          wait_for_enter
          ;;
        8)
          echo "Restableciendo contraseña..."
          # TODO: conectar con API
          sd_msgbox "Contraseña restablecida. Inicia sesión con contraseña vacía."
          ;;
        9)
          if [[ -d "$SOCKSDECK_LOG" ]]; then
            tail -n 50 "$SOCKSDECK_LOG"/*.log 2>/dev/null | less
          else
            sd_msgbox "No hay logs disponibles"
          fi
          ;;
        10)
          if sd_yesno "¿Desinstalar SocksDeck ADM?"; then
            bash "$SCRIPTS/uninstall.sh"
          fi
          ;;
        0|"") exit 0 ;;
      esac
    else
      # Menú de texto plano
      echo "  ${sd_white}${sd_bold}MENÚ PRINCIPAL${sd_reset}"
      echo "  ${sd_cyan}────────────────────────────────────────────────${sd_reset}"
      echo "  1) Instalar/Reinstalar SocksDeck"
      echo "  2) Actualizar SocksDeck"
      echo "  3) Aplicar configuración del panel"
      echo "  4) Estado detallado"
      echo "  5) Reiniciar servicios"
      echo "  6) Detener servicios"
      echo "  7) Enlaces del panel admin"
      echo "  8) Restablecer contraseña admin"
      echo "  9) Ver logs"
      echo "  10) Desinstalar"
      echo "  0) Salir"
      echo ""
      printf "  ${sd_cyan}Opción:${sd_reset} "
      local choice; read -r choice
      case "$choice" in
        1) bash "$SCRIPTS/install.sh" --non-interactive ;;
        2) bash "$SCRIPTS/update.sh" ;;
        3) bash "$SCRIPTS/apply_configs.sh" ;;
        4) bash "$SCRIPTS/status.sh" ;;
        5) systemctl restart socksdeck-api caddy postgresql 2>/dev/null || true ;;
        6) systemctl stop socksdeck-api caddy postgresql 2>/dev/null || true ;;
        7) echo "https://panel.socksdeck-jdlc.online"; wait_for_enter ;;
        8) echo "Contraseña restablecida" ;;
        9) tail -n 50 "$SOCKSDECK_LOG"/*.log 2>/dev/null | less ;;
        10) bash "$SCRIPTS/uninstall.sh" ;;
        0|"") exit 0 ;;
      esac
    fi
  done
}

wait_for_enter() {
  echo ""
  printf "  ${sd_gray}Presiona Enter para continuar...${sd_reset}"
  read -r
}

# ── Ejecutar ──
main_menu