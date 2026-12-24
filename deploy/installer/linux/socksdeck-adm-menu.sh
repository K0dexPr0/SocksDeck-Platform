#!/usr/bin/env bash
# Panel ADM VPS de SocksDeck — menú interactivo con submenús seguros.
set -Eeuo pipefail
if [[ "$EUID" -ne 0 ]]; then echo "Ejecuta: sudo socksdeck-adm" >&2; exit 77; fi

adm_wait_enter() { read -r -p 'Enter para continuar...' _ || true; }

# ── Opción 7: Optimizar VPS (submenú) ─────────────────────────────
adm_optimize_vps() {
  while true; do
    clear || true
    printf '\n  OPTIMIZAR VPS\n'
    printf '  =============\n'
    printf '  1) Actualizar paquetes del sistema (apt update + upgrade)\n'
    printf '  2) Instalar paquetes esenciales (wget curl unzip git ufw htop jq ca-certificates gnupg apt-transport-https)\n'
    printf '  3) Limpiar caché de apt\n'
    printf '  4) Ver uso de recursos (cpu, memoria, disco)\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1) apt-get update && apt-get upgrade -y || true; adm_wait_enter ;;
      2) apt-get update && apt-get install -y wget curl unzip git ufw htop jq ca-certificates gnupg apt-transport-https || true; adm_wait_enter ;;
      3) apt-get clean && rm -rf /var/lib/apt/lists/* || true; adm_wait_enter ;;
      4) (df -h && free -h && uptime) || true; adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Opción 8: Cambiar clave SSH ───────────────────────────────────
adm_change_ssh_key() {
  clear || true
  printf '\n  CAMBIAR CLAVE SSH DEL HOST\n'
  printf '  ===========================\n'
  read -r -p '¿Regenerar claves de host SSH? (s/N): ' ans
  if [[ "$ans" =~ ^[Ss]$ ]]; then
    ssh-keygen -A || true
    systemctl restart ssh || systemctl restart sshd || true
    echo 'Claves SSH del host regeneradas y servicio reiniciado.'
  else
    echo 'Operación cancelada.'
  fi
  adm_wait_enter
}

# ── Opción 9: Prueba de host / conectividad ───────────────────────
adm_host_test() {
  clear || true
  printf '\n  PRUEBA DE HOST / CONECTIVIDAD\n'
  printf '  =============================\n'
  printf 'Probando ping a 8.8.8.8...\n'
  ping -c 3 8.8.8.8 || true
  printf '\nProbando HTTPS a 1.1.1.1...\n'
  curl -fsS --max-time 10 https://1.1.1.1 || true
  adm_wait_enter
}

# ── Opción 10: Actualizar sistema operativo (submenú seguro) ──────
adm_update_os() {
  while true; do
    clear || true
    printf '\n  ACTUALIZAR SISTEMA OPERATIVO\n'
    printf '  ==============================\n'
    printf '  1) Actualizar paquetes (dist-upgrade)\n'
    printf '  2) Actualización completa (full-upgrade)\n'
    printf '  3) Cambiar a versión previa (downgrade seguro, confirma)\n'
    printf '  4) Reiniciar el sistema\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1)
        echo 'Ejecutando actualización de paquetes...'
        apt-get update && apt-get dist-upgrade -y || true
        adm_wait_enter
        ;;
      2)
        echo 'Ejecutando actualización completa...'
        apt-get update && apt-get full-upgrade -y || true
        adm_wait_enter
        ;;
      3)
        echo '--- Downgrade seguro (requiere intervención manual) ---'
        echo '  1) Respaldar /etc, /var/lib y bases de datos.'
        echo '  2) Desinstalar paquetes específicos si es necesario.'
        echo '  3) Reiniciar y verificar la versión del SO.'
        echo ''
        read -r -p '¿Deseas continuar con el downgrade? (s/N): ' ans
        if [[ "$ans" =~ ^[Ss]$ ]]; then
          echo 'Prepara la copia de seguridad antes de continuar.'
        fi
        adm_wait_enter
        ;;
      4)
        echo 'Reiniciando el sistema...'
        systemctl reboot || reboot || true
        ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Opción 11: Formatear VPS (asistente informativo, no destructivo) ─
adm_format_vps() {
  clear || true
  printf '\n  FORMATEAR VPS / CAMBIAR DE SISTEMA OPERATIVO\n'
  printf '  =============================================\n'
  printf '\n⚠️  ADVERTENCIA: esta operación borrará TODOS los datos del VPS.\n'
  printf '  No es posible formatear el disco desde el sistema en ejecución.\n'
  printf '  Sigue estos pasos desde el panel de tu proveedor de VPS:\n'
  printf '    1) Respaldar /etc, /var/lib, bases de datos y claves SSH.\n'
  printf '    2) Descargar la imagen ISO del nuevo SO (ver enlaces abajo).\n'
  printf '    3) Formatear / reinstalar desde la consola de gestión del proveedor.\n'
  printf '    4) Reinstalar SocksDeck con deploy/installer/linux/install-standalone.sh\n'
  printf '\n--- Enlaces directos oficiales de ISOs ---\n'
  printf '  Ubuntu Server 22.04 LTS:\n'
  printf '    https://ubuntu.com/download/server/thank-you?iso=ubuntu-22.04.5-live-server-amd64.iso\n'
  printf '  Debian 12:\n'
  printf '    https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.x.0-amd64-netinst.iso\n'
  printf '  Windows Server 2022 (evaluación):\n'
  printf '    https://aka.ms/WindowsServer2022Evaluation\n'
  printf '\n'
  read -r -p 'Escribe CONFIRMAR para reconocer que has leído la advertencia: ' confirm
  if [[ "$confirm" == "CONFIRMAR" ]]; then
    echo 'Reconocido. Procede al formateo desde tu proveedor de VPS.'
  else
    echo 'Operación cancelada.'
  fi
  adm_wait_enter
}

# ── Opción 12: Paquetes y herramientas (submenú) ──────────────────
adm_install_packages() {
  while true; do
    clear || true
    printf '\n  PAQUETES Y HERRAMIENTAS PARA LA VPS\n'
    printf '  ====================================\n'
    printf '  1) Instalar paquetes base (curl wget unzip git ufw htop jq ca-certificates gnupg apt-transport-https)\n'
    printf '  2) Instalar paquetes de red (ufw openssh-server)\n'
    printf '  3) Ver enlaces directos de ISOs / instaladores (Ubuntu, Debian, Windows Server)\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1)
        apt-get update && apt-get install -y curl wget unzip git ufw htop jq ca-certificates gnupg apt-transport-https || true
        adm_wait_enter
        ;;
      2)
        apt-get install -y ufw openssh-server || true
        adm_wait_enter
        ;;
      3)
        printf '\n--- Enlaces directos oficiales ---\n'
        printf '  Ubuntu Server 22.04 LTS:\n    https://ubuntu.com/download/server/thank-you?iso=ubuntu-22.04.5-live-server-amd64.iso\n'
        printf '  Debian 12:\n    https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.x.0-amd64-netinst.iso\n'
        printf '  Windows Server 2022 (evaluación):\n    https://aka.ms/WindowsServer2022Evaluation\n'
        adm_wait_enter
        ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Bucle principal ───────────────────────────────────────────────
while true; do
  clear || true
  printf '\n  SOCKSDECK VPS ADM\n'
  printf '  ================================\n'
  printf '  1) Estado del ADM y servicios\n'
  printf '  2) Actualizar ADM (panel + API)\n'
  printf '  3) Ver logs del ADM\n'
  printf '  4) Reiniciar ADM\n'
  printf '  5) Métodos (aprovisionamiento VPS)\n'
  printf '  6) Módulos VIP-Autoscript\n'
  printf '  7) Optimizar VPS\n'
  printf '  8) Cambiar clave SSH\n'
  printf '  9) Prueba de host\n'
  printf ' 10) Actualizar sistema operativo\n'
  printf ' 11) Formatear VPS / cambiar de SO\n'
  printf ' 12) Paquetes y herramientas\n'
  printf '  0) Salir\n\n'
  read -r -p 'Selecciona una opción: ' choice
  case "$choice" in
    1) systemctl --no-pager --full status socksdeck-api.service || true; adm_wait_enter ;;
    2) /usr/local/sbin/socksdeck-update; adm_wait_enter ;;
    3) journalctl -u socksdeck-api.service -n 100 --no-pager || true; adm_wait_enter ;;
    4) systemctl restart socksdeck-api.service && echo 'ADM reiniciado.'; adm_wait_enter ;;
    5)
      if [[ -x /root/adm/panel/modules/metodos.sh || -f /root/adm/panel/modules/metodos.sh ]]; then
        bash /root/adm/panel/modules/metodos.sh
      else
        echo 'Módulo Métodos no instalado. Reinstalá con el instalador actualizado o ejecutá licencia/install.sh.'
        sleep 2
      fi
      ;;
    6) bash /c/Users/premier/Desktop/SocksDeck/SocksDeck-Platform/scripts/autoscript/socksdeck-adm ;;
    7) adm_optimize_vps ;;
    8) adm_change_ssh_key ;;
    9) adm_host_test ;;
    10) adm_update_os ;;
    11) adm_format_vps ;;
    12) adm_install_packages ;;
    0|q|Q) exit 0 ;;
    *) echo 'Opción no válida.'; sleep 1 ;;
  esac
done
