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
    0|"") break ;;
  esac
done

clear
echo "SocksDeck SOCKS Manager cerrado."
exit 0
