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

# Ejecuta el cliente y muestra salida en un textbox. Argumentos: titulo alto ancho args...
run_box() {
  local title="$1" height="$2" width="$3"; shift 3
  local tmp rc
  tmp="$(mktemp)"
  "$PY" "$PANEL_PY" "$@" >"$tmp" 2>&1
  rc=$?
  whiptail --title "$title" --textbox "$tmp" "$height" "$width"
  rm -f "$tmp"
  return $rc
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
  if [ -x /usr/bin/hiddify ]; then
    confirm "Esto ejecutara 'hiddify apply' (regenera y aplica toda la config). ¿Continuar?" 10 70 || return
    clear
    /usr/bin/hiddify apply --no-gui 2>&1 | tail -n 40
    echo
    read -r -p "Pulsa Enter para volver al menu..." _
  else
    msg "No se encontro el CLI hiddify. Los cambios de usuarios ya se aplican solos por la API." 10 70
  fi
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
    clear
    if [ -x /usr/bin/hiddify ]; then
      /usr/bin/hiddify apply --no-gui 2>&1 | tail -n 30
    else
      systemctl restart hiddify-xray hiddify-haproxy 2>&1 | tail -n 10 || true
    fi
    ensure_firewall_port "$port"
    echo
    echo "Proxy disponible en 0.0.0.0:$port  user=$user"
    read -r -p "Pulsa Enter para volver al menu..." _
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

# ── Bucle del menu ────────────────────────────────────────────────────────────
while true; do
  COUNT=$("$PY" "$PANEL_PY" pick 2>/dev/null | wc -l | tr -d ' ')
  CHOICE=$(whiptail --clear --title "SocksDeck · Usuarios SOCKS/Panel" \
    --backtitle "Gestion nativa Hiddify Panel · $HIDDIFY_DIR" \
    --menu "Usuarios en panel: ${COUNT:-0}\nLos cambios se reflejan en la web y en el trafico." 22 86 12 \
    "1" "Ver usuarios, trafico y caducidad" \
    "2" "Agregar usuario" \
    "3" "Generar N usuarios" \
    "4" "Importar desde archivo" \
    "5" "Renovar / extender caducidad" \
    "6" "Exportar CSV y proxies" \
    "7" "Eliminar usuario" \
    "8" "Estado panel / SOCKS / servicios" \
    "9" "Activar SOCKS nativo y aplicar config" \
    "10" "⭐ Instalar KodexDev Proxy (SOCKS directo)" \
    "11" "Administrar proxies KodexDev (ver/eliminar)" \
    "12" "👁 Visibilidad de proxies en la suscripcion" \
    "0" "Salir" \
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
    0|"") break ;;
  esac
done

clear
echo "SocksDeck SOCKS Manager cerrado."
exit 0
