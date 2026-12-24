#!/usr/bin/env bash
# Panel ADM VPS de SocksDeck — menú interactivo con submenús seguros.
set -Eeuo pipefail
if [[ "$EUID" -ne 0 ]]; then echo "Ejecuta: sudo socksdeck-adm" >&2; exit 77; fi

adm_wait_enter() { read -r -p 'Enter para continuar...' _ || true; }

# ── Apariencia del menú principal: cajas, colores y datos reales ──
# Sin NO_COLOR, sin TERM=dumb y solo en terminal real; si no, todo vacío.
ADM_C_RESET="" ADM_C_BORDER="" ADM_C_LABEL="" ADM_C_VALUE="" ADM_C_MENU=""
ADM_C_NUM="" ADM_C_ON="" ADM_C_OFF="" ADM_C_UNK="" ADM_C_UNDER="" ADM_C_PROMPT=""
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
  ADM_C_RESET=$'\e[0m'
  ADM_C_BORDER=$'\e[1;34m'
  ADM_C_LABEL=$'\e[1;94m'
  ADM_C_VALUE=$'\e[38;5;215m'
  ADM_C_MENU=$'\e[94m'
  ADM_C_NUM=$'\e[38;5;215m'
  ADM_C_ON=$'\e[1;32m'
  ADM_C_OFF=$'\e[1;31m'
  ADM_C_UNK=$'\e[33m'
  ADM_C_UNDER=$'\e[4m'
  ADM_C_PROMPT=$'\e[1;32m'
fi
ADM_BOX_W=80
ADM_BOX_INNER=78
ADM_SVC_PLAIN=""
ADM_SVC_COLORED=""

adm_box_width() {
  local cols=80
  if command -v tput >/dev/null 2>&1; then
    cols="$(tput cols 2>/dev/null || echo 80)"
  fi
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  if (( cols > 88 )); then cols=88; elif (( cols < 76 )); then cols=76; fi
  printf '%s' "$cols"
}

adm_box_top() { # $1=esquina izquierda $2=esquina derecha
  local s="$1" i
  for ((i = 0; i < ADM_BOX_INNER; i++)); do s+="─"; done
  s+="$2"
  printf '%s%s%s\n' "$ADM_C_BORDER" "$s" "$ADM_C_RESET"
}

adm_box_line() { # $1=texto plano visible $2=mismo texto ya coloreado
  local plain="$1" colored="$2" pad sp=""
  pad=$((ADM_BOX_INNER - ${#plain}))
  if (( pad < 1 )); then pad=1; fi
  printf -v sp '%*s' "$pad" ''
  printf '%s│%s%s%s%s│%s\n' "$ADM_C_BORDER" "$ADM_C_RESET" "$colored" "$sp" "$ADM_C_BORDER" "$ADM_C_RESET"
}

adm_box_row() { # $1=etiqueta $2=valor
  local label="$1" value="$2" lpad plain colored
  printf -v lpad '%-15s' "$label"
  plain="  ${lpad} : ${value}"
  colored="  ${ADM_C_LABEL}${lpad}${ADM_C_RESET} : ${ADM_C_VALUE}${value}${ADM_C_RESET}"
  adm_box_line "$plain" "$colored"
}

adm_cpu_percent() {
  [[ -r /proc/stat ]] || { printf 'N/D'; return; }
  local a="" b="" t1="" i1="" t2="" i2="" dt=0 di=0 pct=""
  a="$(awk '/^cpu / {t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5}' /proc/stat 2>/dev/null)" || true
  read -r t1 i1 <<<"$a"
  sleep 0.3 2>/dev/null || sleep 1
  b="$(awk '/^cpu / {t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5}' /proc/stat 2>/dev/null)" || true
  read -r t2 i2 <<<"$b"
  dt=$((t2 - t1)); di=$((i2 - i1))
  if (( dt <= 0 )); then printf 'N/D'; return; fi
  pct="$(awk -v dt="$dt" -v di="$di" 'BEGIN {printf "%.0f", 100*(1-di/dt)}')"
  printf '%s %%' "$pct"
}

adm_systemctl() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 2 systemctl "$@"
  else
    systemctl "$@"
  fi
}

adm_service_state() { # primeras unidades existentes; ON/OFF real o — si no instalada
  local unit st="—"
  command -v systemctl >/dev/null 2>&1 || { printf '%s' "$st"; return; }
  for unit in "$@"; do
    if adm_systemctl cat "$unit" >/dev/null 2>&1; then
      if adm_systemctl is-active --quiet "$unit"; then st="ON"; else st="OFF"; fi
      break
    fi
  done
  printf '%s' "$st"
}

adm_svc_segment() { # $1=etiqueta $2=estado $3=ancho de columna; deja ADM_SVC_PLAIN/COLORED
  local label="$1" state="$2" width="$3" plain_seg colored_seg pad sp=""
  plain_seg="${label} : ${state}"
  pad=$((width - ${#plain_seg}))
  if (( pad < 0 )); then pad=0; fi
  printf -v sp '%*s' "$pad" ''
  case "$state" in
    ON)  colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_ON}${state}${ADM_C_RESET}" ;;
    OFF) colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_OFF}${state}${ADM_C_RESET}" ;;
    *)   colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_UNK}${state}${ADM_C_RESET}" ;;
  esac
  ADM_SVC_PLAIN="${plain_seg}${sp}"
  ADM_SVC_COLORED="${colored_seg}${sp}"
}

adm_services_box() {
  local plain="  " colored="  " st=""
  adm_box_top "┌" "┐"
  st="$(adm_service_state socksdeck-api.service)"; adm_svc_segment "API" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state ssh.service sshd.service)"; adm_svc_segment "SSH" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state caddy.service)"; adm_svc_segment "CADDY" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state socksdeck-xray.service)"; adm_svc_segment "XRAY" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  adm_box_line "$plain" "$colored"
  plain="  "; colored="  "
  st="$(adm_service_state socksdeck-3proxy.service)"; adm_svc_segment "SOCKS5" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state socksdeck-sing-box.service)"; adm_svc_segment "SING-BOX" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state stunnel4.service stunnel.service)"; adm_svc_segment "STUNNEL" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state dropbear.service)"; adm_svc_segment "DROPBEAR" "$st" 18; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  adm_box_line "$plain" "$colored"
  adm_box_top "└" "┘"
}

adm_main_header() {
  ADM_BOX_W="$(adm_box_width)"
  ADM_BOX_INNER=$((ADM_BOX_W - 2))
  local os="N/D" cpu="N/D" domain="N/D" host_s="N/D" ram="N/D" swap="N/D"
  local disk="N/D" ip="N/D" up="N/D" load="N/D" title="SOCKSDECK VPS ADM"
  local left_pad=0 spaces="" title_plain="" title_colored=""
  if [[ -r /etc/os-release ]]; then
    os="$( ( . /etc/os-release; printf '%s' "${PRETTY_NAME:-}" ) 2>/dev/null )" || true
  fi
  if [[ -z "$os" ]]; then os="$(uname -s 2>/dev/null || printf 'N/D')"; fi
  os="${os} ( $(uname -m 2>/dev/null || printf '?') )"
  cpu="$(adm_cpu_percent)"
  if [[ -r /etc/socksdeck/domain ]]; then
    domain="$(head -n 1 /etc/socksdeck/domain 2>/dev/null)" || true
  fi
  if [[ -z "$domain" ]]; then
    domain="$(hostname -f 2>/dev/null || hostname 2>/dev/null || printf 'N/D')"
  fi
  host_s="$(hostname 2>/dev/null || printf 'N/D')"
  if command -v free >/dev/null 2>&1; then
    ram="$(free -m 2>/dev/null | awk '/^Mem:/ {printf "%s MB / %s MB", $3, $2}')" || true
    swap="$(free -m 2>/dev/null | awk '/^Swap:/ {printf "%s MB / %s MB", $3, $2}')" || true
    if [[ -z "$ram" ]]; then ram="N/D"; fi
    if [[ -z "$swap" ]]; then swap="N/D"; fi
  fi
  if command -v df >/dev/null 2>&1; then
    disk="$(df -hP / 2>/dev/null | awk 'NR==2 {printf "%s / %s (%s)", $3, $2, $5}')" || true
    if [[ -z "$disk" ]]; then disk="N/D"; fi
  fi
  if command -v hostname >/dev/null 2>&1; then
    ip="$(hostname -I 2>/dev/null | awk '{print $1}')" || true
    if [[ -z "$ip" ]]; then ip="N/D"; fi
  fi
  if command -v uptime >/dev/null 2>&1; then
    up="$(uptime -p 2>/dev/null | sed 's/^up //')" || true
    if [[ -z "$up" ]]; then up="N/D"; fi
  fi
  if [[ -r /proc/loadavg ]]; then
    load="$(awk '{printf "%s %s %s", $1, $2, $3}' /proc/loadavg 2>/dev/null)" || true
    if [[ -z "$load" ]]; then load="N/D"; fi
  fi
  left_pad=$(( (ADM_BOX_INNER - ${#title}) / 2 ))
  if (( left_pad < 0 )); then left_pad=0; fi
  printf -v spaces '%*s' "$left_pad" ''
  title_plain="${spaces}${title}"
  title_colored="${spaces}${ADM_C_UNDER}${ADM_C_LABEL}${title}${ADM_C_RESET}"
  printf '\n'
  adm_box_top "┌" "┐"
  adm_box_line "$title_plain" "$title_colored"
  adm_box_row "OS" "$os"
  adm_box_row "CPU" "$cpu"
  adm_box_row "DOMAIN" "$domain"
  adm_box_row "HOST" "$host_s"
  adm_box_row "RAM" "$ram"
  adm_box_row "SWAP" "$swap"
  adm_box_row "DISK" "$disk"
  adm_box_row "IP VPS" "$ip"
  adm_box_row "UPTIME" "$up"
  adm_box_row "LOAD AVG" "$load"
  adm_box_top "└" "┘"
  printf '\n'
  adm_services_box
}

adm_menu_pair() { # $1="1) texto izquierdo" $2="7) texto derecho" (vacío = sin columna derecha)
  local left_plain="$1" right_plain="${2:-}"
  local left_num="" left_label="" right_num="" right_label=""
  local left_colored="" right_colored="" plain="" colored="" pad=0 sp=""
  left_num="${left_plain%%)*})"
  left_label="${left_plain#*)}"; left_label="${left_label# }"
  left_colored="${ADM_C_NUM}${left_num}${ADM_C_RESET} ${ADM_C_MENU}${left_label}${ADM_C_RESET}"
  if [[ -n "$right_plain" ]]; then
    right_num="${right_plain%%)*})"
    right_label="${right_plain#*)}"; right_label="${right_label# }"
    right_colored="${ADM_C_NUM}${right_num}${ADM_C_RESET} ${ADM_C_MENU}${right_label}${ADM_C_RESET}"
  fi
  pad=$((38 - ${#left_plain}))
  if (( pad < 2 )); then pad=2; fi
  printf -v sp '%*s' "$pad" ''
  plain="  ${left_plain}${sp}${right_plain}"
  colored="  ${left_colored}${sp}${right_colored}"
  adm_box_line "$plain" "$colored"
}

adm_main_menu_box() {
  adm_box_top "┌" "┐"
  adm_menu_pair "1) Estado del ADM y servicios" "7) Optimizar VPS"
  adm_menu_pair "2) Actualizar ADM (panel + API)" "8) Cambiar clave SSH"
  adm_menu_pair "3) Ver logs del ADM" "9) Prueba de host"
  adm_menu_pair "4) Reiniciar ADM" "10) Actualizar sistema operativo"
  adm_menu_pair "5) Métodos (aprovisionamiento VPS)" "11) Formatear VPS / cambiar de SO"
  adm_menu_pair "6) Módulos VIP-Autoscript" "12) Paquetes y herramientas"
  adm_menu_pair "0) Salir" ""
  adm_box_top "└" "┘"
}

adm_main_footer() {
  local version="dev" licencia="N/D" user_host="" f=""
  for f in /etc/socksdeck/version /usr/local/share/socksdeck-autoscript/VERSION /var/lib/socksdeck/version; do
    if [[ -r "$f" ]]; then
      version="$(head -n 1 "$f" 2>/dev/null)" || true
      if [[ -n "$version" ]]; then break; fi
      version="dev"
    fi
  done
  user_host="${SUDO_USER:-${USER:-$(id -un 2>/dev/null || printf 'N/D')}}@$(hostname 2>/dev/null || printf 'N/D')"
  for f in /etc/socksdeck/license-expiry /etc/socksdeck/expiry; do
    if [[ -r "$f" ]]; then
      licencia="$(head -n 1 "$f" 2>/dev/null)" || true
      if [[ -n "$licencia" ]]; then break; fi
      licencia="N/D"
    fi
  done
  printf '\n'
  adm_box_top "┌" "┐"
  adm_box_row "VERSION" "$version"
  adm_box_row "USUARIO" "$user_host"
  adm_box_row "LICENCIA" "$licencia"
  adm_box_top "└" "┘"
}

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
  adm_main_header
  printf '\n'
  adm_main_menu_box
  adm_main_footer
  printf '\n'
  read -r -p "${ADM_C_PROMPT}Selecciona una opción: ${ADM_C_RESET}" choice || exit 0
  case "$choice" in
    01|1) systemctl --no-pager --full status socksdeck-api.service || true; adm_wait_enter ;;
    02|2) /usr/local/sbin/socksdeck-update || true; adm_wait_enter ;;
    03|3) journalctl -u socksdeck-api.service -n 100 --no-pager || true; adm_wait_enter ;;
    04|4) systemctl restart socksdeck-api.service && echo 'ADM reiniciado.'; adm_wait_enter ;;
    05|5)
      if [[ -x /root/adm/panel/modules/metodos.sh || -f /root/adm/panel/modules/metodos.sh ]]; then
        bash /root/adm/panel/modules/metodos.sh || true
      else
        echo 'Módulo Métodos no instalado. Reinstalá con el instalador actualizado o ejecutá licencia/install.sh.'
        sleep 2
      fi
      ;;
    06|6) bash /usr/local/share/socksdeck-autoscript/socksdeck-adm || true ;;
    07|7) adm_optimize_vps ;;
    08|8) adm_change_ssh_key ;;
    09|9) adm_host_test ;;
    10) adm_update_os ;;
    11) adm_format_vps ;;
    12) adm_install_packages ;;
    0|q|Q) exit 0 ;;
    *) echo 'Opción no válida.'; sleep 1 ;;
  esac
done
