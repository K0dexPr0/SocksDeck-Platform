#!/bin/bash
# =============================================================================
# SocksDeck SOCKS5 Manager  (multi-usuario + caducidad automatica)
#
# Gestiona usuarios SOCKS5 directos (inbound Xray en 0.0.0.0) para el motor
# Hiddify/SocksDeck. Las cuentas viven en:
#   /opt/hiddify-manager/socks5_users.txt   user:password:YYYY-MM-DD|ilimitado
#   /opt/hiddify-manager/socks5_port.conf   puerto (defecto 10808)
#
# El inbound se inyecta de forma idempotente en generated/xray.json mediante
# scripts/common/socks5_xray_inject.py y el hook de services/xray/pre-start.sh.
#
# Uso interactivo:  sudo socks-manager
# Uso por cron:     socks-manager --cron-expire   (lo gestiona socks5-cron.sh)
# =============================================================================
set -u

# ── Configuracion (GITHUB_REPO configurable; upstream funcional por defecto) ─
: "${GITHUB_REPO:=hiddify/Hiddify-Manager}"
: "${SOCKSDECK_REPO:=K0dexPr0/SocksDeck-Platform}"
: "${SOCKSDECK_INSTALL_URL:=https://raw.githubusercontent.com/${SOCKSDECK_REPO}/main/install.sh}"

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
USERS_FILE="$HIDDIFY_DIR/socks5_users.txt"
PORT_FILE="$HIDDIFY_DIR/socks5_port.conf"
INJECTOR="$HIDDIFY_DIR/scripts/common/socks5_xray_inject.py"
XRAY_JSON="$HIDDIFY_DIR/generated/xray.json"
XRAY_BIN="$HIDDIFY_DIR/services/xray/bin/xray"
EXPORT_FILE="/root/proxies_socks5_export.txt"
DEFAULT_PORT=10808
MIN_PORT=1024
MAX_PORT=65535

# ── Modo no interactivo para cron ─────────────────────────────────────────────
if [ "${1:-}" = "--cron-expire" ]; then
  exec bash "$HIDDIFY_DIR/scripts/common/socks5-cron.sh"
fi

# ── Root ─────────────────────────────────────────────────────────────────────
if [ "$(id -u)" -ne 0 ]; then
  echo "Ejecuta este gestor como root:  sudo socks-manager" >&2
  exit 77
fi

# ── whiptail disponible ───────────────────────────────────────────────────────
if ! command -v whiptail >/dev/null 2>&1; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null 2>&1 || true
  apt-get install -y -qq whiptail >/dev/null 2>&1 || true
fi
command -v whiptail >/dev/null 2>&1 || { echo "whiptail no disponible. Instala 'whiptail' (paquete newt)."; exit 1; }

# ── Python del venv de Hiddify si existe ──────────────────────────────────────
PY=""
for cand in "$HIDDIFY_DIR/.venv313/bin/python" "$HIDDIFY_DIR/.venv/bin/python" "$(command -v python3)"; do
  [ -x "$cand" ] && PY="$cand" && break
done
[ -z "$PY" ] && PY="python3"

mkdir -p "$HIDDIFY_DIR"
touch "$USERS_FILE"
[ -f "$PORT_FILE" ] || echo "$DEFAULT_PORT" > "$PORT_FILE"

# ── Helpers de fecha / puerto ─────────────────────────────────────────────────
today_epoch() { date +%s -d "$(date +%F)" 2>/dev/null || date -j -f %F "$(date +%F)" +%s 2>/dev/null || echo 0; }

valid_date() { [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -d "$1" +%F >/dev/null 2>&1; }

expiry_active() {
  local e="${1,,}"
  case "$e" in ilimitado|limitless|unlimited|never|forever|none|"") return 0 ;; esac
  valid_date "$e" || return 0   # fecha ilegible: no bloquear
  local end now
  end=$(date -d "$e" +%s 2>/dev/null || echo 0)
  now=$(today_epoch)
  [ "$end" -ge "$now" ]
}

days_left() {
  local e="$1"
  if [ "${e,,}" = "ilimitado" ]; then echo "∞"; return; fi
  valid_date "$e" || { echo "?"; return; }
  local end now d
  end=$(date -d "$e" +%s); now=$(today_epoch)
  d=$(( (end - now) / 86400 ))
  echo "$d"
}

get_port() {
  local p
  p=$(head -n1 "$PORT_FILE" 2>/dev/null | tr -dc '0-9')
  if [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -ge "$MIN_PORT" ] && [ "$p" -le "$MAX_PORT" ]; then
    echo "$p"
  else
    echo "$DEFAULT_PORT"
  fi
}

gen_pass() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20
  else
    tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 20
  fi
}

server_ip() {
  local ip=""
  for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com; do
    ip=$(curl -4 -fsS --max-time 8 "$u" 2>/dev/null | tr -d '[:space:]')
    [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && { echo "$ip"; return; }
  done
  ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}')
  echo "${ip:-127.0.0.1}"
}

# Abre el puerto SOCKS en el firewall del SO (Hiddify gestiona iptables y podria
# dejarlo fuera). Inserta ACCEPT al principio de INPUT y persiste si existe
# netfilter-persistent. Idempotente; no toca SSH (22).
ensure_firewall_port() {
  local port="$1"
  command -v iptables >/dev/null 2>&1 || return 0
  [[ "$port" =~ ^[0-9]+$ ]] || return 0
  local proto
  for proto in tcp udp; do
    if ! iptables -C INPUT -p "$proto" --dport "$port" -j ACCEPT >/dev/null 2>&1; then
      iptables -I INPUT 1 -p "$proto" --dport "$port" -j ACCEPT >/dev/null 2>&1 || true
    fi
  done
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  elif command -v iptables-save >/dev/null 2>&1 && [ -d /etc/iptables ]; then
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  fi
}

# ── Almacen de lineas (user:pass:expiry) ─────────────────────────────────────
load_lines() {
  LINES=()
  while IFS= read -r l || [ -n "$l" ]; do
    l="${l%$'\r'}"
    [[ -z "${l// }" || "$l" == \#* ]] && continue
    LINES+=("$l")
  done < "$USERS_FILE"
}

save_lines() {
  {
    echo "# SocksDeck SOCKS5 users - formato: usuario:contrasena:AAAA-MM-DD|ilimitado"
    printf '%s\n' "${LINES[@]}"
  } > "$USERS_FILE"
  chmod 600 "$USERS_FILE"
}

# Campos tolerantes a ':' en la contrasena
field_user() { local l="$1"; echo "${l%%:*}"; }
field_pass() { local l="$1" r; r="${l#*:}"; echo "${r%:*}"; }
field_exp()  { local l="$1" r; r="${l#*:}"; echo "${r##*:}"; }

# ── Aplicar a Xray (inyectar + validar + reiniciar) ───────────────────────────
apply_xray() {
  if [ ! -f "$INJECTOR" ]; then
    whiptail --msgbox "Falta el inyector:\n$INJECTOR\n\nReinstala el componente socks-manager." 10 70
    return 1
  fi
  local ts bak rc
  ts=$(date +%Y%m%d-%H%M%S)
  if [ -f "$XRAY_JSON" ]; then
    cp -a "$XRAY_JSON" "${XRAY_JSON}.bak-${ts}" 2>/dev/null || true
  fi
  "$PY" "$INJECTOR"
  rc=$?
  if [ "$rc" -eq 1 ]; then
    whiptail --msgbox "El inyector reporto un error. Revisa $XRAY_JSON." 10 70
    return 1
  fi
  if [ -x "$XRAY_BIN" ] && [ -f "$XRAY_JSON" ]; then
    local testerr
    testerr=$("$XRAY_BIN" run -test -c "$XRAY_JSON" 2>&1)
    if [ $? -ne 0 ]; then
      local lastbak
      lastbak=$(ls -t "${XRAY_JSON}.bak-"* 2>/dev/null | head -n1)
      [ -n "$lastbak" ] && cp -a "$lastbak" "$XRAY_JSON"
      whiptail --msgbox "Configuracion Xray INVALIDA. Se restauro el backup.\n\n$(echo "$testerr" | tail -n 18)" 22 78
      return 1
    fi
  fi
  if command -v systemctl >/dev/null 2>&1; then
    systemctl restart hiddify-xray 2>/dev/null \
      && whiptail --msgbox "Configuracion aplicada y hiddify-xray reiniciado correctamente." 8 60 \
      || whiptail --msgbox "Configuracion valida, pero no se pudo reiniciar hiddify-xray.\nRevisa: systemctl status hiddify-xray" 10 70
  else
    whiptail --msgbox "Configuracion escrita. Reinicia Xray manualmente." 8 60
  fi
  # Garantiza acceso directo al puerto SOCKS aunque el firewall de Hiddify
  # regenere sus cadenas. La regla queda arriba en INPUT.
  ensure_firewall_port "$(get_port)"
}

maybe_apply() {
  if whiptail --yesno "¿Aplicar cambios a Xray y reiniciar el servicio ahora?" 8 60; then
    apply_xray
  fi
}

# ── Selector de vigencia -> variable EXPIRY ───────────────────────────────────
choose_expiry() {
  local choice custom
  choice=$(whiptail --title "Vigencia" --menu "Selecciona la caducidad:" 14 60 5 \
    "7" "7 dias" "15" "15 dias" "30" "30 dias" "custom" "Fecha personalizada" "unlimited" "Ilimitado" \
    3>&1 1>&2 2>&3) || return 1
  case "$choice" in
    7|15|30) EXPIRY=$(date -d "+$choice days" +%F) ;;
    unlimited) EXPIRY="ilimitado" ;;
    custom)
      while true; do
        custom=$(whiptail --inputbox "Fecha de caducidad (AAAA-MM-DD):" 9 60 "$(date -d '+30 days' +%F)" 3>&1 1>&2 2>&3) || return 1
        if valid_date "$custom"; then EXPIRY="$custom"; break; fi
        whiptail --msgbox "Fecha invalida. Usa AAAA-MM-DD." 8 50
      done
      ;;
  esac
}

# ── Accion 1: puerto ──────────────────────────────────────────────────────────
action_port() {
  local p
  p=$(whiptail --inputbox "Puerto SOCKS5 directo (1024-65535):" 9 60 "$(get_port)" 3>&1 1>&2 2>&3) || return
  p=$(echo "$p" | tr -dc '0-9')
  if ! [[ "$p" =~ ^[0-9]+$ ]] || [ "$p" -lt "$MIN_PORT" ] || [ "$p" -gt "$MAX_PORT" ]; then
    whiptail --msgbox "Puerto invalido." 8 50; return
  fi
  echo "$p" > "$PORT_FILE"
  whiptail --msgbox "Puerto guardado: $p" 8 50
  maybe_apply
}

# ── Accion 2: agregar manual ──────────────────────────────────────────────────
action_add_manual() {
  local user pass
  user=$(whiptail --inputbox "Nombre de usuario:" 9 60 3>&1 1>&2 2>&3) || return
  user=$(echo "$user" | tr -d ' :')
  [ -z "$user" ] && { whiptail --msgbox "Usuario vacio." 8 40; return; }
  load_lines
  local l u
  for l in "${LINES[@]:-}"; do u=$(field_user "$l"); [ "$u" = "$user" ] && { whiptail --msgbox "El usuario '$user' ya existe." 8 55; return; }; done
  if whiptail --yesno "¿Generar contrasena aleatoria?" 8 55; then
    pass=$(gen_pass)
  else
    pass=$(whiptail --inputbox "Contrasena para '$user':" 9 60 3>&1 1>&2 2>&3) || return
  fi
  [ -z "$pass" ] && { whiptail --msgbox "Contrasena vacia." 8 45; return; }
  choose_expiry || return
  LINES+=("$user:$pass:$EXPIRY")
  save_lines
  whiptail --msgbox "Usuario creado:\n\n  $user : $pass\n  Caduca: $EXPIRY" 12 60
  maybe_apply
}

# ── Accion 3: generar N aleatorios ────────────────────────────────────────────
action_generate() {
  local prefix n i user pass
  prefix=$(whiptail --inputbox "Prefijo de usuario (ej. cli):" 9 60 "user" 3>&1 1>&2 2>&3) || return
  prefix=$(echo "$prefix" | tr -dc 'A-Za-z0-9._-' | head -c 20); [ -z "$prefix" ] && prefix="user"
  n=$(whiptail --inputbox "Cantidad de usuarios a generar:" 9 60 "10" 3>&1 1>&2 2>&3) || return
  n=$(echo "$n" | tr -dc '0-9'); [ -z "$n" ] || [ "$n" -le 0 ] && { whiptail --msgbox "Cantidad invalida." 8 45; return; }
  [ "$n" -gt 500 ] && n=500
  choose_expiry || return
  load_lines
  local start=${#LINES[@]}
  for ((i=1; i<=n; i++)); do
    user=$(printf '%s%03d' "$prefix" $((start+i)))
    pass=$(gen_pass)
    LINES+=("$user:$pass:$EXPIRY")
  done
  save_lines
  whiptail --msgbox "Se generaron $n usuarios con prefijo '$prefix'.\nCaducidad: $EXPIRY\n\nArchivo: $USERS_FILE" 12 65
  maybe_apply
}

# ── Accion 4: importar ────────────────────────────────────────────────────────
action_import() {
  local file
  file=$(whiptail --inputbox "Ruta del archivo a importar (user:pass o user:pass:FECHA):" 10 70 "/root/usuarios.txt" 3>&1 1>&2 2>&3) || return
  [ -f "$file" ] || { whiptail --msgbox "No existe: $file" 8 55; return; }
  local default_exp=""
  if whiptail --yesno "Algunas lineas no traen fecha.\n¿Aplicar una vigencia por defecto a esas lineas?" 10 60; then
    choose_expiry || return
    default_exp="$EXPIRY"
  else
    default_exp="ilimitado"
  fi
  load_lines
  local added=0 skipped=0 line user rest pass exp
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"; [[ -z "${line// }" || "$line" == \#* ]] && continue
    user=${line%%:*}; rest=${line#*:}
    if [[ "$rest" == *:* ]]; then pass=${rest%:*}; exp=${rest##*:}; else pass="$rest"; exp="$default_exp"; fi
    [ -z "$user" ] || [ -z "$pass" ] && { skipped=$((skipped+1)); continue; }
    local exists=0 l
    for l in "${LINES[@]:-}"; do [ "$(field_user "$l")" = "$user" ] && exists=1 && break; done
    if [ "$exists" -eq 1 ]; then skipped=$((skipped+1)); continue; fi
    LINES+=("$user:$pass:$exp"); added=$((added+1))
  done < "$file"
  save_lines
  whiptail --msgbox "Importados: $added\nOmitidos (duplicados/invalidos): $skipped" 10 55
  maybe_apply
}

# ── Selector de usuario -> eco en PICKED_USER ─────────────────────────────────
pick_user() {
  load_lines
  if [ "${#LINES[@]}" -eq 0 ]; then whiptail --msgbox "No hay usuarios." 8 45; return 1; fi
  local items=() l u e d
  for l in "${LINES[@]}"; do
    u=$(field_user "$l"); e=$(field_exp "$l"); d=$(days_left "$e")
    items+=("$u" "exp=$e (${d}d)")
  done
  PICKED_USER=$(whiptail --title "Usuarios" --menu "Selecciona un usuario:" 20 72 12 "${items[@]}" 3>&1 1>&2 2>&3) || return 1
}

# ── Accion 5: renovar ─────────────────────────────────────────────────────────
action_renew() {
  pick_user || return
  choose_expiry || return
  load_lines
  local i
  for i in "${!LINES[@]}"; do
    if [ "$(field_user "${LINES[$i]}")" = "$PICKED_USER" ]; then
      local u p; u=$(field_user "${LINES[$i]}"); p=$(field_pass "${LINES[$i]}")
      LINES[$i]="$u:$p:$EXPIRY"
      break
    fi
  done
  save_lines
  whiptail --msgbox "Usuario $PICKED_USER renovado hasta: $EXPIRY" 9 55
  maybe_apply
}

# ── Accion 7a: eliminar ───────────────────────────────────────────────────────
action_delete() {
  pick_user || return
  whiptail --yesno "¿Eliminar al usuario '$PICKED_USER'?" 8 55 || return
  load_lines
  local i
  for i in "${!LINES[@]}"; do
    if [ "$(field_user "${LINES[$i]}")" = "$PICKED_USER" ]; then unset 'LINES[$i]'; break; fi
  done
  LINES=("${LINES[@]}")
  save_lines
  whiptail --msgbox "Usuario eliminado: $PICKED_USER" 8 50
  maybe_apply
}

action_purge() {
  whiptail --yesno "¿Eliminar TODOS los usuarios expirados?" 8 55 || return
  load_lines
  local before=${#LINES[@]} kept=() l
  for l in "${LINES[@]}"; do
    if expiry_active "$(field_exp "$l")"; then kept+=("$l"); fi
  done
  LINES=("${kept[@]}")
  save_lines
  whiptail --msgbox "Expirados purgados: $((before - ${#LINES[@]}))" 8 50
  maybe_apply
}

# ── Accion 6: exportar activos ────────────────────────────────────────────────
action_export() {
  load_lines
  local ip port out=() l u p e
  ip=$(server_ip); port=$(get_port)
  for l in "${LINES[@]}"; do
    e=$(field_exp "$l")
    expiry_active "$e" || continue
    u=$(field_user "$l"); p=$(field_pass "$l")
    out+=("$ip:$port:$u:$p")
  done
  if [ "${#out[@]}" -eq 0 ]; then whiptail --msgbox "No hay usuarios activos que exportar." 8 55; return; fi
  printf '%s\n' "${out[@]}" > "$EXPORT_FILE"
  chmod 600 "$EXPORT_FILE"
  whiptail --title "Proxies exportados" --textbox "$EXPORT_FILE" 20 78
  whiptail --msgbox "Guardado en:\n$EXPORT_FILE\n\nFormato: IP:PUERTO:USER:PASS" 10 60
}

# ── Accion 7: estado de cuentas ───────────────────────────────────────────────
action_status_accounts() {
  load_lines
  local tmp; tmp=$(mktemp)
  {
    echo "Puerto SOCKS5: $(get_port)   Archivo: $USERS_FILE"
    echo "======================================================================"
    printf '%-22s %-12s %-14s %s\n' "USUARIO" "ESTADO" "CADUCA" "DIAS"
    echo "----------------------------------------------------------------------"
    local l u e d st
    for l in "${LINES[@]}"; do
      u=$(field_user "$l"); e=$(field_exp "$l"); d=$(days_left "$e")
      if expiry_active "$e"; then
        if [ "${e,,}" = "ilimitado" ]; then st="ACTIVO"; else st="ACTIVO"; fi
      else st="EXPIRADO"; fi
      printf '%-22s %-12s %-14s %s\n' "${u:0:22}" "$st" "$e" "$d"
    done
    echo "----------------------------------------------------------------------"
    echo "Total: ${#LINES[@]}"
  } > "$tmp"
  whiptail --title "Estado de cuentas SOCKS5" --textbox "$tmp" 22 80
  rm -f "$tmp"
}

# ── Accion 8: estado Xray + conexiones ────────────────────────────────────────
action_xray_live() {
  local tmp; tmp=$(mktemp)
  {
    echo "### systemctl status hiddify-xray (resumen)"
    systemctl status hiddify-xray --no-pager -n 12 2>&1 || true
    echo
    echo "### Conexiones al puerto SOCKS5 ($(get_port))"
    ss -tnp 2>/dev/null | grep -E ":$(get_port)\b" || echo "(sin conexiones establecidas)"
    echo
    echo "### Escucha 0.0.0.0:$(get_port)"
    ss -tlnp 2>/dev/null | grep -E ":$(get_port)\b" || echo "(Xray no esta escuchando en ese puerto)"
  } > "$tmp"
  whiptail --title "Xray en tiempo real" --textbox "$tmp" 22 82
  rm -f "$tmp"
}

# ── Instalacion automatica del fork si no existe ──────────────────────────────
ensure_installed() {
  if [ -d "$HIDDIFY_DIR" ]; then return 0; fi
  if whiptail --yesno "No se detecto Hiddify/SocksDeck en $HIDDIFY_DIR.\n\n¿Configurar DNS rapidos e instalar el fork ahora?\n(Despues ejecuta de nuevo el despliegue de socks-manager)" 12 70; then
    cp -a /etc/resolv.conf "/etc/resolv.conf.bak-socksdeck-$(date +%s)" 2>/dev/null || true
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
    local tmp; tmp=$(mktemp /tmp/socksdeck-install.XXXXXX.sh)
    if curl -fsSL "$SOCKSDECK_INSTALL_URL" -o "$tmp"; then
      bash "$tmp"
    else
      whiptail --msgbox "No se pudo descargar el instalador:\n$SOCKSDECK_INSTALL_URL" 10 70
    fi
    rm -f "$tmp"
  fi
}

# ── Bucle principal ──────────────────────────────────────────────────────────
ensure_installed

while true; do
  PORT_NOW=$(get_port)
  COUNT=$(load_lines; echo "${#LINES[@]}")
  CHOICE=$(whiptail --clear --title "SocksDeck SOCKS5 Manager" \
    --backtitle "SocksDeck · Hiddify Manager fork · $HIDDIFY_DIR" \
    --menu "Puerto: $PORT_NOW   Usuarios: $COUNT\nElige una opcion:" 22 76 12 \
    "1" "Configurar/cambiar puerto SOCKS5" \
    "2" "Agregar usuario manual (con vigencia)" \
    "3" "Generar N usuarios aleatorios" \
    "4" "Importar usuarios desde archivo" \
    "5" "Renovar/extender caducidad" \
    "6" "Exportar proxies ACTIVOS (IP:P:U:P)" \
    "7" "Estado de cuentas / eliminar / purgar" \
    "8" "Estado en vivo de Xray y conexiones" \
    "9" "Guardar, validar xray.json y reiniciar" \
    "0" "Salir" \
    3>&1 1>&2 2>&3) || break

  case "$CHOICE" in
    1) action_port ;;
    2) action_add_manual ;;
    3) action_generate ;;
    4) action_import ;;
    5) action_renew ;;
    6) action_export ;;
    7)
      SUB=$(whiptail --title "Cuentas" --menu "Gestion de cuentas:" 12 60 3 \
        "status" "Ver estado de cuentas" "delete" "Eliminar un usuario" "purge" "Purgar expirados" \
        3>&1 1>&2 2>&3) || continue
      case "$SUB" in
        status) action_status_accounts ;;
        delete) action_delete ;;
        purge) action_purge ;;
      esac
      ;;
    8) action_xray_live ;;
    9) apply_xray; read -r -p "Pulsa Enter para volver al menu..." _ ;;
    0|"") break ;;
  esac
done

clear
echo "SocksDeck SOCKS5 Manager cerrado."
exit 0
