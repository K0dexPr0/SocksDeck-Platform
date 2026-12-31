#!/bin/bash
# =============================================================================
# SocksDeck SOCKS5 / Usuarios - Gestor nativo del panel Hiddify
#
# A diferencia de una inyeccion manual en xray.json, este gestor crea y administra
# USUARIOS NATIVOS del Panel mediante su API REST v2. Por eso:
#   - aparecen en la interfaz web (Usuarios),
#   - el panel les mide trafico y caducidad,
#   - se empujan a los nucleos (xray/hiddify-core) con apply de usuarios.
#
# La logica HTTP/JSON vive en scripts/common/socks_panel.py (solo stdlib).
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
SOCKSDECK_RAW="https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main"

# Localizacion del cliente Python (junto al script o en el arbol instalado)
PANEL_PY=""
for cand in \
  "$SCRIPT_DIR/common/socks_panel.py" \
  "$SCRIPT_DIR/../common/socks_panel.py" \
  "$HIDDIFY_DIR/scripts/common/socks_panel.py"; do
  [ -f "$cand" ] && PANEL_PY="$(cd "$(dirname "$cand")" && pwd)/$(basename "$cand")" && break
done

PY=""
for cand in "$HIDDIFY_DIR/.venv313/bin/python" "$HIDDIFY_DIR/.venv/bin/python" "$(command -v python3)"; do
  [ -x "$cand" ] && PY="$cand" && break
done
[ -z "$PY" ] && PY="python3"

if [ "$(id -u)" -ne 0 ]; then
  echo "Ejecuta como root: sudo socks-manager" >&2
  exit 77
fi

if [ -z "$PANEL_PY" ] || [ ! -f "$PANEL_PY" ]; then
  echo "No se encontro socks_panel.py. Reinstala el componente SocksDeck." >&2
  exit 1
fi

# ── Helpers UI ────────────────────────────────────────────────────────────────
msg() { whiptail --title "SocksDeck" --msgbox "$1" "${2:-12}" "${3:-72}"; }

# ── Tema visual whiptail (oscuro + ambar, estilo SocksDeck) ───────────────────
# Newt lee pares nombre=fg,bg. Amarillo sobre negro es el acento mas cercano a
# la barra naranja del panel web y mantiene contraste en PuTTY/xterm.
setup_theme() {
  command -v whiptail >/dev/null 2>&1 || return 0
  export NEWT_COLORS='root=white,black
window=white,black
border=yellow,black
title=yellow,black
button=white,black
actbutton=black,yellow
checkbox=white,black
actcheckbox=black,yellow
entry=white,black
label=white,black
listbox=white,black
actlistbox=black,yellow
textbox=white,black
acttextbox=black,yellow
emptyscale=white,black
fullscale=black,yellow
helpline=white,black
roottext=white,black
shadow=black,black'
}
setup_theme

# Parsea una linea de progreso de Hiddify. El protocolo real es:
#   ####<porcentaje>####<titulo>####<texto>####
# (es exactamente lo que consume el panel web). Tambien acepta "[ 11%] Texto".
# Devuelve en EX_PCT / EX_TITLE / EX_TEXT.
progress_parse() {
  local line="$1" rest rest2 rest3
  EX_PCT=""; EX_TITLE=""; EX_TEXT=""
  if [[ "$line" == *"####"* ]]; then
    rest="${line#*####}"
    EX_PCT="${rest%%####*}"
    rest2="${rest#*####}"
    EX_TITLE="${rest2%%####*}"
    rest3="${rest2#*####}"
    EX_TEXT="${rest3%%####*}"
  elif [[ "$line" == *"%"* ]]; then
    EX_PCT="$(printf '%s' "$line" | sed -n 's/.*\[\s*\([0-9]\{1,3\}\)%.*/\1/p')"
    EX_TEXT="$(printf '%s' "$line" | sed 's/.*\[[ 0-9]*%\][[:space:]]*//')"
  fi
  EX_PCT="$(printf '%s' "$EX_PCT" | tr -dc '0-9')"
  [[ "$EX_PCT" =~ ^[0-9]{1,3}$ ]] || EX_PCT=""
}

# Renderiza un gauge whiptail con porcentaje REAL (monotono, nunca retrocede),
# spinner ASCII, tiempo transcurrido y la fase actual.
#   gauge_render PID_TAREA TITULO MENSAJE_INICIAL LOG MODO(real|creep)
gauge_render() {
  local bg="$1" _gtitle="$2" msg0="$3" log="$4" mode="${5:-creep}"
  local seen=0 total pct=0 creep=3 spin_i=0 spin chars='|/-\'
  local start=$SECONDS elapsed mm ss frame lastmsg="$msg0" line info
  local EX_PCT EX_TITLE EX_TEXT
  while kill -0 "$bg" 2>/dev/null; do
    if [ -f "$log" ]; then
      total="$(wc -l <"$log" 2>/dev/null | tr -dc '0-9')"; total="${total:-0}"
      if [ "$total" -gt "$seen" ]; then
        while IFS= read -r line; do
          case "$line" in
            *"####"*|*"%"*)
              progress_parse "$line"
              if [ -n "$EX_PCT" ]; then
                [ "$EX_PCT" -gt 100 ] && EX_PCT=100
                # Monotono: ignora retrocesos de sub-fases; salta a 100 al final.
                if [ "$EX_PCT" -ge "$pct" ] || [ "$EX_PCT" -eq 100 ]; then pct="$EX_PCT"; fi
              fi
              [ -n "$EX_TEXT" ] && lastmsg="$EX_TEXT"
              [ -z "$EX_TEXT" ] && [ -n "$EX_TITLE" ] && lastmsg="$EX_TITLE"
              ;;
            *)
              if [ "$mode" = "creep" ]; then
                line="$(printf '%s' "$line" | tr -d '\r' | sed 's/^[[:space:]]*//')"
                [ "${#line}" -gt 3 ] && lastmsg="$line"
              fi
              ;;
          esac
        done < <(tail -n +"$((seen + 1))" "$log" 2>/dev/null)
        seen="$total"
      fi
    fi
    if [ "$mode" = "creep" ]; then
      creep=$((creep + 1)); [ "$creep" -gt 92 ] && creep=92
      pct="$creep"
    fi
    spin="${chars:$spin_i:1}"; spin_i=$(( (spin_i + 1) % 4 ))
    elapsed=$((SECONDS - start)); mm=$((elapsed / 60)); ss=$((elapsed % 60))
    lastmsg="${lastmsg//$'\r'/ }"
    lastmsg="$(printf '%s' "$lastmsg" | tr '\n' ' ' | cut -c1-58)"
    frame=$(printf '%s %3d%%  %s [%d:%02d]' "$spin" "$pct" "$lastmsg" "$mm" "$ss")
    # Protocolo gauge de whiptail: bloque XXX / porcentaje / texto / XXX.
    printf 'XXX\n%s\n%s\nXXX\n' "$pct" "$frame"
    sleep 0.5
  done
  # Drenar ultimas lineas por si el progreso 100 llego al final.
  if [ -f "$log" ]; then
    while IFS= read -r line; do
      case "$line" in *"####"*|*"%"*) progress_parse "$line"
        if [ -n "$EX_PCT" ] && { [ "$EX_PCT" -ge "$pct" ] || [ "$EX_PCT" -eq 100 ]; }; then pct="$EX_PCT"; fi
        [ -n "$EX_TEXT" ] && lastmsg="$EX_TEXT";;
      esac
    done < <(tail -n 8 "$log" 2>/dev/null)
  fi
  printf 'XXX\n100\n[OK] %s - completado\nXXX\n' "${lastmsg:0:52}"
  sleep 0.4
}

# Ejecuta el cliente Python con gauge (modo creep) y muestra la tabla en textbox.
# Argumentos: titulo alto ancho args...
run_box() {
  local title="$1" height="$2" width="$3"; shift 3
  local tmp rc bg
  tmp="$(mktemp)"
  ( "$PY" "$PANEL_PY" "$@" >"$tmp" 2>&1 ) &
  bg=$!
  gauge_render "$bg" "$title" "Consultando el panel" "$tmp" creep \
    | whiptail --title "SocksDeck · $title" --gauge "$title" 10 78 0
  wait "$bg"; rc=$?
  whiptail --title "$title" --textbox "$tmp" "$height" "$width"
  rm -f "$tmp"
  return $rc
}

# Construye un resumen LIMPIO (sin el volcado crudo del registro).
build_summary() {
  local rc="$1" log="$2" out="$3" verdict lastphase
  if [ "$rc" -eq 0 ]; then verdict="[OK] OPERACION COMPLETADA"; else verdict="[XX] LA OPERACION TERMINO CON CODIGO $rc"; fi
  lastphase="$(grep -a '####' "$log" 2>/dev/null | tail -n1 \
    | awk -F'####' '{print $3" - "$4}' | cut -c1-70)"
  {
    echo "$verdict"
    [ -n "$lastphase" ] && echo "Fase final: $lastphase"
    echo "------------------------------------------------------------"
    grep -aE 'KODEX_(CREADO|ACTUALIZADO|ELIMINADO)|Resumen emision|AUTOCONF OK|VIS-AUTO resumen|\[OK\]|^    (OK|FALLO|==>)|OK:|FALLO:|Finished!|Installation Failed|These steps reported an error|services/[a-z0-9-]+ failed|Job for .* failed' "$log" 2>/dev/null \
      | grep -av '####' | tail -n 12 | sed 's/^[[:space:]]*//' | cut -c1-72
    if [ "$rc" -ne 0 ]; then
      echo "------------------------------------------------------------"
      echo "Lineas de error recientes:"
      grep -aiE 'error|failed|fallo|no se pudo|unable|cannot|not found' "$log" 2>/dev/null \
        | grep -av '####' | tail -n 5 | sed 's/^[[:space:]]*//' | cut -c1-72
    fi
  } > "$out"
}

# Ejecuta un comando largo con gauge de progreso y muestra un RESUMEN; el
# registro completo queda como opcion secundaria (no como pantalla principal).
# Uso: run_progress_box "Titulo" "Mensaje" comando [args...]
run_progress_box() {
  local title="$1" msg="$2"; shift 2
  local log sum rc bg mode
  log="$(mktemp)"; sum="$(mktemp)"
  mode="creep"
  case " $* " in *" apply "*|*" install "*|*hiddify*) mode="real";; esac
  ( "$@" >"$log" 2>&1; echo $? >"$log.rc" ) &
  bg=$!
  gauge_render "$bg" "$title" "$msg" "$log" "$mode" \
    | whiptail --title "SocksDeck · $title" --gauge "$title" 12 78 0
  wait "$bg" 2>/dev/null
  rc="$(cat "$log.rc" 2>/dev/null || echo 1)"; rm -f "$log.rc"
  build_summary "$rc" "$log" "$sum"
  whiptail --title "Resultado · $title" --msgbox "$(cat "$sum")" 20 80
  if whiptail --title "Registro tecnico" --yesno "Deseas ver el registro completo de esta operacion?" 8 62; then
    whiptail --title "Registro · $title" --textbox "$log" 24 94
  fi
  rm -f "$log" "$sum"
  return "$rc"
}

# Localiza el CLI de Hiddify (hiddify apply).
find_hiddify_bin() {
  if command -v hiddify >/dev/null 2>&1; then echo "hiddify"; return 0; fi
  local c
  for c in /usr/bin/hiddify /usr/local/bin/hiddify \
           "$HIDDIFY_DIR/scripts/hiddify" "$HIDDIFY_DIR/hiddify.sh"; do
    [ -x "$c" ] && { echo "$c"; return 0; }
  done
  return 1
}

# Localiza (o descarga) el reparador de HAProxy/Debian.
find_fix_script() {
  local c tmp
  for c in \
    "$HIDDIFY_DIR/scripts/common/fix-haproxy-debian.sh" \
    "/opt/SocksDeck-Platform/scripts/fixes/fix-haproxy-debian.sh" \
    "$SCRIPT_DIR/../../scripts/fixes/fix-haproxy-debian.sh" \
    "$SCRIPT_DIR/../fixes/fix-haproxy-debian.sh"; do
    [ -f "$c" ] && { echo "$c"; return 0; }
  done
  tmp="$(mktemp 2>/dev/null || echo /tmp/fix-haproxy.sh)"
  if curl -fsSL --retry 2 --connect-timeout 15 \
       "$SOCKSDECK_RAW/scripts/fixes/fix-haproxy-debian.sh" -o "$tmp" 2>/dev/null; then
    echo "$tmp"; return 0
  fi
  rm -f "$tmp"; return 1
}

input() { # titulo prompt default -> INPUT_VALUE
  INPUT_VALUE=$(whiptail --title "$1" --inputbox "$2" 10 72 "$3" 3>&1 1>&2 2>&3)
}

confirm() { whiptail --yesno "$1" 9 64; }

# Abre un puerto en el firewall del SO (Hiddify gestiona iptables; regla idempotente).
ensure_firewall_port() {
  local port="$1" proto
  command -v iptables >/dev/null 2>&1 || return 0
  [[ "$port" =~ ^[0-9]+$ ]] || return 0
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

# Selector de usuario nativo -> PICKED_UUID
pick_user() {
  local tmp
  tmp="$(mktemp)"
  "$PY" "$PANEL_PY" pick >"$tmp" 2>/dev/null
  local items=() uuid label
  while IFS=$'\t' read -r uuid label; do
    [ -z "$uuid" ] && continue
    items+=("$uuid" "$label")
  done < "$tmp"
  rm -f "$tmp"
  if [ "${#items[@]}" -eq 0 ]; then msg "No hay usuarios en el panel." 8 50; return 1; fi
  PICKED_UUID=$(whiptail --title "Usuarios del panel" --menu "Selecciona un usuario:" 22 84 12 "${items[@]}" 3>&1 1>&2 2>&3) || return 1
}

# ── Acciones ──────────────────────────────────────────────────────────────────
act_list() { run_box "Usuarios, trafico y caducidad" 24 96 list; }

act_add() {
  local name days gb
  input "Nuevo usuario" "Nombre de usuario (ej. cliente01):" "" || return
  name="$INPUT_VALUE"; [ -z "$name" ] && { msg "Nombre vacio." 8 45; return; }
  input "Vigencia" "Dias de paquete:" "30" || return
  days=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$days" ] && days=30
  input "Limite de datos" "GB del paquete (0 o grande = casi ilimitado):" "100000" || return
  gb=$(echo "$INPUT_VALUE" | tr -dc '0-9.'); [ -z "$gb" ] && gb=100000
  run_box "Creando usuario..." 14 80 create --name "$name" --days "$days" --gb "$gb"
}

act_bulk() {
  local prefix count days gb
  input "Generar N" "Prefijo (ej. cli):" "user" || return
  prefix=$(echo "$INPUT_VALUE" | tr -dc 'A-Za-z0-9._-' | head -c 20); [ -z "$prefix" ] && prefix="user"
  input "Generar N" "Cantidad de usuarios:" "10" || return
  count=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$count" ] || [ "$count" -le 0 ] && { msg "Cantidad invalida." 8 45; return; }
  [ "$count" -gt 500 ] && count=500
  input "Vigencia" "Dias para cada usuario:" "30" || return
  days=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$days" ] && days=30
  input "Datos" "GB por usuario:" "100000" || return
  gb=$(echo "$INPUT_VALUE" | tr -dc '0-9.'); [ -z "$gb" ] && gb=100000
  run_box "Generando $count usuarios..." 24 90 bulk --prefix "$prefix" --count "$count" --days "$days" --gb "$gb"
}

act_import() {
  local file days gb
  input "Importar" "Ruta del archivo (name | name:dias | name:dias:gb | user:pass:AAAA-MM-DD):" "/root/usuarios.txt" || return
  file="$INPUT_VALUE"; [ -f "$file" ] || { msg "No existe: $file" 9 60; return; }
  input "Vigencia por defecto" "Dias si una linea no trae fecha:" "30" || return
  days=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$days" ] && days=30
  input "Datos por defecto" "GB si una linea no trae:" "100000" || return
  gb=$(echo "$INPUT_VALUE" | tr -dc '0-9.'); [ -z "$gb" ] && gb=100000
  run_box "Importando..." 24 90 import --file "$file" --days "$days" --gb "$gb"
}

act_renew() {
  pick_user || return
  local days
  input "Renovar" "Dias a extender desde el vencimiento actual:" "30" || return
  days=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$days" ] && { msg "Dias invalidos." 8 45; return; }
  run_box "Renovando..." 12 80 renew --uuid "$PICKED_UUID" --days "$days"
}

act_delete() {
  pick_user || return
  confirm "¿Eliminar el usuario seleccionado?\n($PICKED_UUID)\n\nSe dara de baja en el panel y en los nucleos." || return
  run_box "Eliminando..." 10 70 delete --uuid "$PICKED_UUID" --yes
}

act_export() {
  run_box "Exportando..." 16 90 export
  msg "CSV: /root/socks_panel_users.csv\nProxies SOCKS (si el panel expone un inbound): /root/proxies_socks5_export.txt\n\nEl CSV incluye UUID, vencimiento y consumo." 13 72
}

act_status() {
  local tmp; tmp=$(mktemp)
  {
    echo "===== Panel ====="
    "$PY" "$PANEL_PY" health 2>&1
    echo
    echo "===== Inbound SOCKS del panel (generated/) ====="
    "$PY" "$PANEL_PY" socks-endpoint 2>&1
    echo
    echo "===== Servicios ====="
    systemctl is-active hiddify-panel hiddify-haproxy hiddify-xray hiddify-core 2>&1 | paste -d' ' <(printf 'panel\nhaproxy\nxray\ncore\n') - 2>/dev/null || true
    echo
    echo "===== Puerto SOCKS / conexiones ====="
    ss -tlnp 2>/dev/null | grep -i socks || true
  } > "$tmp" 2>&1
  whiptail --title "Estado del panel y SOCKS" --textbox "$tmp" 24 92
  rm -f "$tmp"
}

act_enable_socks() {
  run_box "Activando SOCKS nativo..." 12 80 socks-enable
  msg "El protocolo SOCKS del panel esta activo.\n\nSi cambiaste protocolos o dominios, aplica la configuracion completa con la opcion 9." 11 70
}

act_apply() {
  local hb
  if ! hb="$(find_hiddify_bin)"; then
    msg "No se encontro el CLI hiddify. Los cambios de usuarios se aplican por API; para proxies usa la opcion 16 (reparar/aplicar)." 11 72
    return
  fi
  confirm "Esto ejecutara 'hiddify apply' (regenera y aplica toda la config).\nPuede tardar varios minutos; veras una barra de progreso animada." 12 74 || return
  run_progress_box "Aplicar configuracion Hiddify" "hiddify apply --no-gui (puede tardar)" "$hb" apply --no-gui
  msg "Aplicacion finalizada. Si el registro muestra avisos, usa la opcion 16 (Reparar certificados/HAProxy)." 10 72
}

# ── KodexDev Proxy SOCKS directo (Custom Proxy del Panel) ─────────────────────
act_kodex_install() {
  local port user pass name out rc
  input "KodexDev Proxy" "Puerto SOCKS directo (0.0.0.0):" "10808" || return
  port=$(echo "$INPUT_VALUE" | tr -dc '0-9'); [ -z "$port" ] && port=10808
  input "KodexDev Proxy" "Usuario SOCKS:" "JoelDLC" || return
  user="$INPUT_VALUE"; [ -z "$user" ] && user="JoelDLC"
  input "KodexDev Proxy" "Contrasena SOCKS para '$user':" "KodexDevProxy123" || return
  pass="$INPUT_VALUE"; [ -z "$pass" ] && pass="KodexDevProxy123"
  input "KodexDev Proxy" "Nombre visible en el Panel (Enter = KodexDev SOCKS <puerto>):" "KodexDev SOCKS $port" || return
  name="$INPUT_VALUE"

  local tmp; tmp=$(mktemp)
  "$PY" "$PANEL_PY" kodex-install --port "$port" --user "$user" --password "$pass" --name "$name" >"$tmp" 2>&1
  rc=$?
  whiptail --title "Instalar KodexDev Proxy" --textbox "$tmp" 14 82
  rm -f "$tmp"
  [ $rc -ne 0 ] && return

  ensure_firewall_port "$port"
  if confirm "Proxy guardado en el Panel (puerto $port, usuario $user).\n\n¿Aplicar configuracion ahora para abrir el listener y regenerar Xray?"; then
    local hb
    if hb="$(find_hiddify_bin)"; then
      run_progress_box "Aplicar configuracion" "hiddify apply --no-gui" "$hb" apply --no-gui
    else
      run_progress_box "Reiniciando servicios" "hiddify-xray + hiddify-haproxy" \
        bash -c "systemctl restart hiddify-xray hiddify-haproxy"
    fi
    ensure_firewall_port "$port"
    msg "Listo. Proxy en 0.0.0.0:$port  user=$user\n\nPrueba en el VPS:\ncurl --socks5-hostname '$user:$pass@127.0.0.1:$port' https://api.ipify.org" 12 74
  fi
}

act_kodex_manage() {
  local tmp choice id
  tmp=$(mktemp)
  "$PY" "$PANEL_PY" kodex-list >"$tmp" 2>&1
  if ! grep -q "^[0-9]" "$tmp"; then
    whiptail --title "Proxies KodexDev" --textbox "$tmp" 12 78
    rm -f "$tmp"; return
  fi
  # Menu simple: listar o eliminar por id
  if whiptail --title "Proxies SOCKS del Panel" --menu "$(cat "$tmp")" 20 84 8 \
      "list" "Ver lista" "del" "Eliminar por ID" 3>&1 1>&2 2>&3 >/tmp/kodex-choice; then
    choice=$(cat /tmp/kodex-choice)
    if [ "$choice" = "list" ]; then
      whiptail --title "Proxies SOCKS" --textbox "$tmp" 20 84
    elif [ "$choice" = "del" ]; then
      id=$(whiptail --inputbox "ID del proxy a eliminar (columna ID):" 9 60 3>&1 1>&2 2>&3) || { rm -f "$tmp" /tmp/kodex-choice; return; }
      if [[ "$id" =~ ^[0-9]+$ ]] && confirm "¿Eliminar el proxy ID $id del Panel?"; then
        local out; out=$("$PY" "$PANEL_PY" kodex-delete --id "$id" --yes 2>&1)
        whiptail --msgbox "$out" 10 70
      fi
    fi
  fi
  rm -f "$tmp" /tmp/kodex-choice
}

# ── Visibilidad de proxies en la suscripcion (por Dominio) ────────────────────
pick_domain() {
  local tmp; tmp=$(mktemp)
  "$PY" "$PANEL_PY" vis-domains --tsv >"$tmp" 2>/dev/null
  local items=() id label
  while IFS=$'\t' read -r id label; do
    [ -z "$id" ] && continue
    items+=("$id" "$label")
  done < "$tmp"
  rm -f "$tmp"
  [ "${#items[@]}" -eq 0 ] && { msg "No se pudieron listar dominios." 8 50; return 1; }
  PICKED_DOMAIN=$(whiptail --title "Dominio de la suscripcion" --menu \
    "Elige el dominio cuyo enlace importaste en Hiddify:" 20 84 8 "${items[@]}" 3>&1 1>&2 2>&3) || return 1
}

act_visibility() {
  while true; do
    local sub
    sub=$(whiptail --title "Visibilidad de proxies en la suscripcion" --menu \
      "Hiddify filtra por Dominio (lista custom_proxy_ids).\nLista vacia = TODOS los builtin (300+)." 20 86 7 \
      "dom"    "Ver dominios y #proxies actuales" \
      "px"     "Ver proxies personalizados / SOCKS" \
      "custom" "Curar: solo MIS proxies personalizados" \
      "kodex"  "Curar: solo proxies SOCKS/KodexDev" \
      "ids"    "Curar: lista manual de IDs" \
      "all"    "Restaurar: mostrar TODOS (lista vacia)" \
      "back"   "Volver" \
      3>&1 1>&2 2>&3) || break
    case "$sub" in
      dom)  run_box "Dominios" 20 90 vis-domains ;;
      px)   run_box "Proxies personalizados/SOCKS" 22 90 vis-proxies ;;
      custom|kodex|ids|all)
        pick_domain || continue
        local d="$PICKED_DOMAIN" out rc
        local tmp; tmp=$(mktemp)
        if [ "$sub" = "custom" ]; then
          "$PY" "$PANEL_PY" vis-preset --domain "$d" --preset custom >"$tmp" 2>&1; rc=$?
        elif [ "$sub" = "kodex" ]; then
          "$PY" "$PANEL_PY" vis-preset --domain "$d" --preset kodex >"$tmp" 2>&1; rc=$?
        elif [ "$sub" = "all" ]; then
          "$PY" "$PANEL_PY" vis-preset --domain "$d" --preset all >"$tmp" 2>&1; rc=$?
        else
          local ids
          ids=$(whiptail --inputbox "IDs de proxy separados por coma (ej: 119,120):" 9 70 "119" 3>&1 1>&2 2>&3) || { rm -f "$tmp"; continue; }
          "$PY" "$PANEL_PY" vis-set --domain "$d" --ids "$ids" >"$tmp" 2>&1; rc=$?
        fi
        whiptail --title "Resultado (dominio $d)" --textbox "$tmp" 14 84
        rm -f "$tmp"
        if [ "${rc:-0}" -eq 0 ]; then
          msg "Listo. Reinicia/actualiza la suscripcion en la app Hiddify (y espera ~1 min por la cache)." 10 72
        fi
        ;;
      back|"") break ;;
    esac
  done
}

# ── Dominios y certificados TLS (verificar / emitir / reparar) ───────────────
act_domains_check() { run_box "Verificar dominios y DNS" 24 100 domains-check; }
act_certs_list()    { run_box "Certificados TLS" 24 100 certs-list; }

act_cert_issue() {
  confirm "Solicitar/renovar AHORA los certificados reales (Let's Encrypt/ZeroSSL)\npara los dominios que apuntan a este servidor.\n\nEl proceso puede tardar 1-3 min por dominio y muestra una barra de progreso." 13 76 || return
  run_progress_box "Emitir certificados TLS" "ACME en curso (HTTP-01 por HAProxy)" \
    "$PY" -u "$PANEL_PY" cert-issue --domain all --wait --timeout 170
  run_box "Estado de dominios tras la emision" 24 100 domains-check
}

act_cert_repair() {
  confirm "Reparacion completa de certificados:\n\n 1) HAProxy: repo Debian, paquete haproxy-awslc y servicio\n 2) hiddify apply (regenera config y el mapa de retos ACME)\n 3) Emision forzada de certificados pendientes\n 4) Verificacion final de DNS/TLS\n\n¿Continuar?" 16 78 || return
  local fix hb
  if fix="$(find_fix_script)"; then
    run_progress_box "Reparar HAProxy" "Instalando/validando HAProxy (puede tardar)" bash "$fix" \
      || msg "El reparador HAProxy reporto errores; continuo con apply y ACME." 10 72
  else
    msg "No se encontro el reparador HAProxy y no se pudo descargar.\nActualiza el despliegue (bootstrap) y reintenta." 11 72
  fi
  if hb="$(find_hiddify_bin)"; then
    run_progress_box "Aplicar configuracion" "hiddify apply --no-gui" "$hb" apply --no-gui
  else
    run_progress_box "Reiniciando HAProxy/panel" "systemctl restart" \
      bash -c "systemctl restart hiddify-haproxy hiddify-panel hiddify-xray || true"
  fi
  run_progress_box "Emitir certificados" "ACME forzado para dominios del servidor" \
    "$PY" -u "$PANEL_PY" cert-issue --domain all --wait --timeout 170
  run_box "Verificacion final de dominios" 24 100 domains-check
}

# ── Bucle del menu ────────────────────────────────────────────────────────────
while true; do
  COUNT=$("$PY" "$PANEL_PY" pick 2>/dev/null | wc -l | tr -d ' ')
  CHOICE=$(whiptail --clear --title "SocksDeck · Usuarios SOCKS/Panel" \
    --backtitle "Gestion nativa Hiddify Panel · $HIDDIFY_DIR" \
    --menu "Usuarios en panel: ${COUNT:-0}   -   Los cambios se reflejan en la web y en el trafico." 23 80 16 \
    "1"  "Ver usuarios, trafico y caducidad" \
    "2"  "Agregar usuario" \
    "3"  "Generar N usuarios" \
    "4"  "Importar desde archivo" \
    "5"  "Renovar / extender caducidad" \
    "6"  "Exportar CSV y proxies" \
    "7"  "Eliminar usuario" \
    "8"  "Estado panel / SOCKS / servicios" \
    "9"  "Activar SOCKS nativo y aplicar config" \
    "10" "[*] Instalar KodexDev Proxy (SOCKS directo)" \
    "11" "Administrar proxies KodexDev (ver/eliminar)" \
    "12" "Visibilidad de proxies en la suscripcion" \
    "13" "Verificar dominios (DNS y estado)" \
    "14" "Verificar certificados TLS" \
    "15" "Emitir / Renovar certificados (ACME)" \
    "16" "Reparar certificados / HAProxy / ACME" \
    "0"  "Salir" \
    3>&1 1>&2 2>&3) || break

  case "$CHOICE" in
    1) act_list ;;
    2) act_add ;;
    3) act_bulk ;;
    4) act_import ;;
    5) act_renew ;;
    6) act_export ;;
    7) act_delete ;;
    8) act_status ;;
    9) act_enable_socks; act_apply ;;
    10) act_kodex_install ;;
    11) act_kodex_manage ;;
    12) act_visibility ;;
    13) act_domains_check ;;
    14) act_certs_list ;;
    15) act_cert_issue ;;
    16) act_cert_repair ;;
    0|"") break ;;
  esac
done

clear
echo "SocksDeck SOCKS Manager cerrado."
exit 0
