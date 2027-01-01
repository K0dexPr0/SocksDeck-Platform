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

# Clientes SSH moviles (NeoServer/Termius/JuiceSSH) a veces declaran TERM
# dumb/vt100 y Newt entra en modo mono (gris). Forzamos un terminfo a color
# disponible en Debian/Ubuntu.
case "${TERM:-}" in
  ""|dumb|unknown|vt100|vt220|ansi) export TERM=xterm-256color ;;
esac
export COLORTERM="${COLORTERM:-truecolor}"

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
msg() {
  local h="${2:-12}" w="${3:-72}"
  fit_dims "$h" "$w"
  whiptail --backtitle "$BRAND_TOP" --title "SocksDeck" --msgbox "$1" "$FIT_H" "$FIT_W"
}

# ── Marca ─────────────────────────────────────────────────────────────────────
BRAND_TOP="Gestion nativa SocksDeck - Hiddify Panel"
BRAND_SUB="KODEXDEV  ·  JOEL DLC"

# Paleta ANSI 256 (naranja KodexDev ~ #F97316 = 208)
A_RST=$'\e[0m'; A_BOLD=$'\e[1m'; A_DIM=$'\e[2m'
A_OR=$'\e[38;5;208m'; A_OR2=$'\e[38;5;214m'; A_GR=$'\e[38;5;46m'
A_GY=$'\e[38;5;245m'; A_CY=$'\e[38;5;51m'; A_W=$'\e[97m'

# ── Tema visual whiptail (KodexDev: negro + naranja/ambar) ─────────────────────
# Paleta Newt: brown = naranja/ambar (color 3), yellow = amarillo brillante.
# OJO: el cursor de un MENU usa actsellistbox (activo+seleccionado), no
# actlistbox; y el boton compacto <Ok> usa compactbutton. Sin esas claves el
# resaltado cae en el rojo/gris por defecto y el foco apenas se distingue.
setup_theme() {
  command -v whiptail >/dev/null 2>&1 || return 0
  export NEWT_COLORS='root=white,black
window=lightgray,black
border=brown,black
shadow=black,black
title=yellow,black
button=black,lightgray
actbutton=white,brown
checkbox=lightgray,black
actcheckbox=black,yellow
entry=yellow,black
label=white,black
listbox=lightgray,black
actlistbox=black,brown
sellistbox=black,yellow
actsellistbox=white,brown
textbox=white,black
acttextbox=white,brown
helpline=white,black
roottext=yellow,black
emptyscale=,gray
fullscale=,brown
disentry=gray,black
compactbutton=black,yellow'
}
setup_theme

# ── Dimensiones reales de la terminal (PuTTY/xterm) ────────────────────────────
term_dims() { # imprime "cols lines"
  local cols="" lines="" sz
  if command -v stty >/dev/null 2>&1; then
    sz="$(stty size </dev/tty 2>/dev/null || stty size 2>/dev/null)"
    lines="${sz%% *}"; cols="${sz##* }"
  fi
  if ! [[ "$cols" =~ ^[0-9]+$ ]] || ! [[ "$lines" =~ ^[0-9]+$ ]]; then
    cols="$(tput cols 2>/dev/null || echo "")"
    lines="$(tput lines 2>/dev/null || echo "")"
  fi
  [[ "$cols" =~ ^[0-9]+$ ]] || cols="${COLUMNS:-}"
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=40
  [[ "$lines" =~ ^[0-9]+$ ]] || lines=24
  echo "$cols $lines"
}

banner_cols() { local c; read -r c _ <<< "$(term_dims)"; echo "$c"; }

# Ajusta alto/ancho solicitados a la terminal (deja margen para bordes).
fit_dims() { # $1=alto deseado $2=ancho deseado -> FIT_H FIT_W
  local rh="$1" rw="$2" tc tl maxw maxh
  read -r tc tl <<< "$(term_dims)"
  maxw=$(( tc > 4 ? tc - 1 : tc )); maxh=$(( tl > 3 ? tl - 1 : tl ))
  FIT_W=$(( rw < maxw ? rw : maxw )); [ "$FIT_W" -lt 24 ] && FIT_W=$(( maxw > 24 ? 24 : maxw ))
  FIT_H=$(( rh < maxh ? rh : maxh )); [ "$FIT_H" -lt 8 ] && FIT_H=$(( maxh > 8 ? 8 : maxh ))
}

# Envuelve un archivo de texto al ancho interior de una caja para que NUNCA
# exista scroll horizontal ni lineas cortadas (whiptail textbox no hace wrap).
wrap_for_box() { # $1=archivo origen $2=ancho total caja $3=archivo destino
  local src="$1" width="$2" dst="$3" inner=$((width - 4))
  [ "$inner" -lt 20 ] && inner=20
  if command -v fold >/dev/null 2>&1; then
    tr -d '\r' < "$src" | fold -s -w "$inner" > "$dst" 2>/dev/null || cp "$src" "$dst"
  else
    cp "$src" "$dst"
  fi
}

# Muestra un archivo en un textbox SIEMPRE ajustado a la terminal y envuelto,
# con backtitle de marca. Uso: view_file "Titulo" archivo [alto] [ancho]
view_file() {
  local title="$1" src="$2" rh="${3:-24}" rw="${4:-80}" wrapped
  fit_dims "$rh" "$rw"
  wrapped="$(mktemp)"
  wrap_for_box "$src" "$FIT_W" "$wrapped"
  whiptail --backtitle "$BRAND_TOP" --title "$title" \
    --textbox "$wrapped" "$FIT_H" "$FIT_W"
  rm -f "$wrapped"
}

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

# Ejecuta el cliente Python con gauge (modo creep) y muestra el resultado en un
# textbox AJUSTADO a la terminal y con el texto envuelto (sin cortes).
# Argumentos: titulo alto ancho args...
run_box() {
  local title="$1" height="$2" width="$3"; shift 3
  local tmp wrapped rc bg
  tmp="$(mktemp)"; wrapped="$(mktemp)"
  ( "$PY" "$PANEL_PY" "$@" >"$tmp" 2>&1 ) &
  bg=$!
  gauge_render "$bg" "$title" "Consultando el panel" "$tmp" creep \
    | whiptail --backtitle "$BRAND_TOP" --title "SocksDeck · $title" \
        --gauge "$title" 9 70 0
  wait "$bg"; rc=$?
  fit_dims "$height" "$width"
  wrap_for_box "$tmp" "$FIT_W" "$wrapped"
  whiptail --backtitle "$BRAND_TOP" --title "$title" \
    --textbox "$wrapped" "$FIT_H" "$FIT_W"
  rm -f "$tmp" "$wrapped"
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

# Vista de progreso ANSI a todo color (barra naranja + spinner + check).
# Observa el PID $1; titulo $2; mensaje inicial $3; log $4; modo $5.
ansi_progress() {
  local bg="$1" title="$2" msg0="$3" log="$4" mode="${5:-creep}"
  local tc tl cols W BARW
  read -r cols tl <<< "$(term_dims)"
  W=74; [ "$cols" -lt 78 ] && W=$((cols - 2)); [ "$W" -lt 54 ] && W=54
  BARW=$((W - 26)); [ "$BARW" -gt 38 ] && BARW=38; [ "$BARW" -lt 16 ] && BARW=16
  local rule=""; local i
  for ((i = 0; i < W - 4; i++)); do rule+="─"; done

  local seen=0 total pct=0 creep=3 spin_i=0 start=$SECONDS elapsed mm ss
  local lastmsg="$msg0" line EX_PCT EX_TITLE EX_TEXT
  local ascii_sp='|/-\'
  local use_br=0; locale charmap 2>/dev/null | grep -qi utf-8 && use_br=1
  local br=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  local N=7 first=1 filled empty barf bare spc phase

  printf '\e[?25l'  # ocultar cursor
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
      creep=$((creep + 1)); [ "$creep" -gt 92 ] && creep=92; pct="$creep"
    fi
    elapsed=$((SECONDS - start)); mm=$((elapsed / 60)); ss=$((elapsed % 60))
    if [ "$use_br" = 1 ]; then spc="${br[$((spin_i % 10))]}"; else spc="${ascii_sp:$((spin_i % 4)):1}"; fi
    spin_i=$((spin_i + 1))
    phase="$(printf '%s' "$lastmsg" | tr '\n' ' ' | cut -c1-$((W - 20)))"
    filled=$((pct * BARW / 100)); empty=$((BARW - filled))
    barf=""; bare=""
    for ((i = 0; i < filled; i++)); do barf+="█"; done
    for ((i = 0; i < empty; i++)); do bare+="░"; done

    [ "$first" = 0 ] && printf '\e[%dA' "$N"
    first=0
    printf '\r\e[2K  %s%s%s\n' "$A_OR" "$rule" "$A_RST"
    printf '\r\e[2K  %s%sKODEXDEV%s %s·%s Joel DLC %s·%s SocksDeck%s        %s%3d%%%s\n' \
      "$A_BOLD" "$A_OR2" "$A_RST" "$A_GY" "$A_RST" "$A_GY" "$A_RST" "$A_GY" "$A_RST" "$A_OR2" "$pct" "$A_RST"
    printf '\r\e[2K  %s❯%s %s%s%s\n' "$A_OR" "$A_RST" "$A_CY" "$title" "$A_RST"
    printf '\r\e[2K  %s%s%s%s%s %s%3d%%%s\n' "$A_OR" "$barf" "$A_GY" "$bare" "$A_RST" "$A_OR2" "$pct" "$A_RST"
    printf '\r\e[2K  %s%s%s %s%s%s\n' "$A_OR2" "$spc" "$A_RST" "$A_W" "$phase" "$A_RST"
    printf '\r\e[2K  %sT+%d:%02d   ·   modo %s   ·   no cierres la sesion%s\n' "$A_GY" "$mm" "$ss" "$mode" "$A_RST"
    printf '\r\e[2K  %s%s%s\n' "$A_OR" "$rule" "$A_RST"
    sleep 0.5
  done

  # Drenar lineas finales y pintar estado completado al 100%.
  if [ -f "$log" ]; then
    while IFS= read -r line; do
      case "$line" in *"####"*|*"%"*) progress_parse "$line"
        if [ -n "$EX_PCT" ] && { [ "$EX_PCT" -ge "$pct" ] || [ "$EX_PCT" -eq 100 ]; }; then pct="$EX_PCT"; fi
        [ -n "$EX_TEXT" ] && lastmsg="$EX_TEXT";;
      esac
    done < <(tail -n 8 "$log" 2>/dev/null)
  fi
  pct=100
  phase="$(printf '%s' "$lastmsg" | tr '\n' ' ' | cut -c1-$((W - 24)))"
  filled=$BARW; empty=0; barf=""; bare=""
  for ((i = 0; i < filled; i++)); do barf+="█"; done
  [ "$first" = 0 ] && printf '\e[%dA' "$N"
  printf '\r\e[2K  %s%s%s\n' "$A_GR" "$rule" "$A_RST"
  printf '\r\e[2K  %s%sKODEXDEV%s %s·%s Joel DLC %s·%s SocksDeck%s        %s 100%%%s\n' \
    "$A_BOLD" "$A_OR2" "$A_RST" "$A_GY" "$A_RST" "$A_GY" "$A_RST" "$A_GY" "$A_RST" "$A_GR" "$A_RST"
  printf '\r\e[2K  %s✔%s %s%s%s\n' "$A_GR" "$A_RST" "$A_CY" "$title" "$A_RST"
  printf '\r\e[2K  %s%s%s %s 100%%%s\n' "$A_GR" "$barf" "$A_RST" "$A_GR" "$A_RST"
  printf '\r\e[2K  %s✔ Completado%s %s— %s%s\n' "$A_GR" "$A_RST" "$A_W" "$phase" "$A_RST"
  printf '\r\e[2K  %sT+%d:%02d%s\n' "$A_GY" "$(( (SECONDS - start) / 60 ))" "$(( (SECONDS - start) % 60 ))" "$A_RST"
  printf '\r\e[2K  %s%s%s\n' "$A_GR" "$rule" "$A_RST"
  printf '\e[?25h\n'
}

# Ejecuta un comando largo con la vista ANSI y muestra un RESUMEN whiptail;
# el registro completo queda como opcion secundaria.
# Uso: run_progress_box "Titulo" "Mensaje" comando [args...]
run_progress_box() {
  local title="$1" msg="$2"; shift 2
  local log sum rc bg mode
  log="$(mktemp)"; sum="$(mktemp)"
  mode="creep"
  case " $* " in *" apply "*|*" install "*|*hiddify*) mode="real";; esac
  ( "$@" >"$log" 2>&1; echo $? >"$log.rc" ) &
  bg=$!
  ansi_progress "$bg" "$title" "$msg" "$log" "$mode"
  wait "$bg" 2>/dev/null
  rc="$(cat "$log.rc" 2>/dev/null || echo 1)"; rm -f "$log.rc"
  build_summary "$rc" "$log" "$sum"
  fit_dims 20 80
  whiptail --backtitle "$BRAND_TOP" --title "Resultado · $title" \
    --msgbox "$(cat "$sum")" "$FIT_H" "$FIT_W"
  if whiptail --backtitle "$BRAND_TOP" --title "Registro tecnico" \
       --yesno "Deseas ver el registro completo de esta operacion?" 8 62; then
    fit_dims 24 94
    wrap_for_box "$log" "$FIT_W" "$sum.wrap"
    whiptail --backtitle "$BRAND_TOP" --title "Registro · $title" \
      --textbox "$sum.wrap" "$FIT_H" "$FIT_W"
    rm -f "$sum.wrap"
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
  fit_dims 11 74
  INPUT_VALUE=$(whiptail --backtitle "$BRAND_TOP" --title "$1" \
    --inputbox "$2" "$FIT_H" "$FIT_W" "$3" 3>&1 1>&2 2>&3)
}

confirm() {
  fit_dims 11 70
  whiptail --backtitle "$BRAND_TOP" --yesno "$1" "$FIT_H" "$FIT_W"
}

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
  fit_dims 23 86
  local lh=$((FIT_H - 9)); [ "$lh" -gt 14 ] && lh=14; [ "$lh" -lt 7 ] && lh=7
  PICKED_UUID=$(whiptail --backtitle "$BRAND_TOP" --title "Usuarios del panel" \
    --menu "Selecciona un usuario:" "$FIT_H" "$FIT_W" "$lh" "${items[@]}" 3>&1 1>&2 2>&3) || return 1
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
    echo "===== Panel (API) ====="
    "$PY" "$PANEL_PY" health 2>&1 | cut -c1-64
    echo
    echo "===== Servicios ====="
    for s in hiddify-panel hiddify-haproxy hiddify-xray hiddify-core; do
      printf '  %-16s %s\n' "$s" "$(systemctl is-active "$s" 2>/dev/null)"
    done
    echo
    echo "===== Listeners SOCKS (puerto / proceso) ====="
    ss -tlnp 2>/dev/null | grep -iE 'socks|:10808' \
      | sed -E 's/users:\(\("([^"]+)".*/[\1]/' \
      | awk '{print "  "$4"  "$1}' | cut -c1-60 || echo "  (ninguno)"
    echo
    echo "===== Proxies SOCKS configurados ====="
    "$PY" "$PANEL_PY" kodex-menu 2>/dev/null \
      | awk -F'\t' '{printf "  #%s  %s  %s:%s  cuentas=%s\n",$1,$2,$3,$4,$5}' \
      | cut -c1-62 || echo "  (no se pudieron listar)"
    echo
    echo "===== Firewall 10808 ====="
    if command -v iptables >/dev/null 2>&1 && iptables -C INPUT -p tcp --dport 10808 -j ACCEPT >/dev/null 2>&1; then
      echo "  regla TCP 10808: OK"
    else
      echo "  regla TCP 10808: no (el menu la crea al instalar el proxy)"
    fi
  } > "$tmp" 2>&1
  view_file "Estado del panel y SOCKS" "$tmp" 24 72
  rm -f "$tmp"
}

act_memory() {
  local m="$SCRIPT_DIR/optimize-memory.sh"
  if [ ! -f "$m" ]; then
    m="$(mktemp)"
    if ! curl -fsSL --retry 2 --connect-timeout 15 \
        "$SOCKSDECK_RAW/scripts/optimize-memory.sh" -o "$m" 2>/dev/null; then
      msg "No se pudo obtener optimize-memory.sh" 8 50; rm -f "$m"; return
    fi
  fi
  clear 2>/dev/null || printf '\e[2J\e[H'
  bash "$m" 2>&1
  printf '\n  %s[ Enter ]%s para volver al menu...\n' "$A_GR" "$A_RST"
  local _mk; read -r _mk 2>/dev/null || true
}

act_enable_socks() {
  run_box "Activando SOCKS nativo..." 12 80 socks-enable
  msg "El protocolo SOCKS del panel esta activo.\n\nSi cambiaste protocolos o dominios, aplica la configuracion completa con la opcion 9." 11 70
}

# Enlace(s) admin del Panel Hiddify: pantalla limpia para copiar y QR.
act_admin_links() {
  local f="/root/panel_admin_links.txt"
  clear 2>/dev/null || printf '\e[2J\e[H'
  "$PY" -u "$PANEL_PY" admin-links 2>&1
  printf '\n'
  if [ -s "$f" ] && command -v qrencode >/dev/null 2>&1; then
    if confirm "¿Mostrar el codigo QR del enlace admin principal?" 9 60; then
      clear 2>/dev/null || printf '\e[2J\e[H'
      local first; first="$(head -n1 "$f")"
      echo "QR del enlace admin:"
      echo "$first"
      echo
      qrencode -t UTF8 -m 2 "$first" 2>/dev/null
      printf '\n  %s[ Enter ]%s para volver...\n' "$A_GR" "$A_RST"
      local _q; read -r _q 2>/dev/null || true
    fi
  else
    printf '  %s[ Enter ]%s para volver...\n' "$A_GR" "$A_RST"
    local _q2; read -r _q2 2>/dev/null || true
  fi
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
  input "KodexDev Proxy" "Contrasena SOCKS para '$user' (vacio = generar una aleatoria):" "" || return
  pass="$INPUT_VALUE"
  if [ -z "$pass" ]; then
    pass="SD$(openssl rand -hex 12 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
  fi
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

# Visor de enlaces a pantalla completa en la terminal real (sin whiptail ni
# fold: cada enlace queda en una sola linea copiable; el cliente movil puede
# copiar con pulsacion larga). El comando Python envia ademas OSC52 al portapapeles.
show_proxy_links() {
  local id="$1"
  clear 2>/dev/null || printf '\e[2J\e[H'
  "$PY" -u "$PANEL_PY" kodex-links --id "$id" 2>&1
  printf '\n  %s[ Enter ]%s para volver al menu...\n' "$A_GR" "$A_RST"
  local _lk; read -r _lk 2>/dev/null || true
}

# Muestra el QR y el enlace en la terminal real (fuera de whiptail, sin wrap).
show_proxy_qr() {
  local id="$1" variant="${2:-b64}" qf
  qf="$(mktemp)"
  clear 2>/dev/null || printf '\e[2J\e[H'
  "$PY" -u "$PANEL_PY" kodex-qr --id "$id" --variant "$variant" >"$qf" 2>&1
  cat "$qf"
  printf '\n  %s[ Enter ]%s para volver al menu...\n' "$A_GR" "$A_RST"
  local _qk; read -r _qk 2>/dev/null || true
  rm -f "$qf"
}

act_kodex_manage() {
  local tmp id choice
  tmp="$(mktemp)"
  "$PY" "$PANEL_PY" kodex-menu >"$tmp" 2>/dev/null
  if ! grep -q $'^[0-9]' "$tmp"; then
    # Puede ser un error de API o que no existan: mostrar lista/diagnostico.
    "$PY" "$PANEL_PY" kodex-list >"$tmp" 2>&1
    fit_dims 16 72
    whiptail --backtitle "$BRAND_TOP" --title "Proxies KodexDev" \
      --textbox "$tmp" "$FIT_H" "$FIT_W"
    rm -f "$tmp"
    return
  fi

  while true; do
    local items=() kid kname khost kport nacc kuser label
    while IFS=$'\t' read -r kid kname khost kport nacc kuser; do
      [ -z "$kid" ] && continue
      label="🧦 ${kname:0:20} · ${khost}:${kport} · 👤${kuser}"
      items+=("$kid" "$label")
    done < "$tmp"
    items+=("__refresh" "🔄  Actualizar lista")
    items+=("__back" "↩   Volver al menu principal")

    fit_dims 22 86
    local lh=$((FIT_H - 8)); [ "$lh" -gt 15 ] && lh=15; [ "$lh" -lt 7 ] && lh=7
    id=$(whiptail --backtitle "$BRAND_TOP" --title "Proxies SOCKS KodexDev" \
      --menu "Selecciona un proxy SOCKS5:" "$FIT_H" "$FIT_W" "$lh" \
      "${items[@]}" 3>&1 1>&2 2>&3) || break

    case "$id" in
      __back|"") break ;;
      __refresh)
        "$PY" "$PANEL_PY" kodex-menu >"$tmp" 2>/dev/null
        continue
        ;;
    esac
    [[ "$id" =~ ^[0-9]+$ ]] || continue

    # Menu de acciones del proxy elegido.
    while true; do
      fit_dims 24 74
      local alh=$((FIT_H - 7)); [ "$alh" -gt 13 ] && alh=13; [ "$alh" -lt 6 ] && alh=6
      choice=$(whiptail --backtitle "$BRAND_TOP" --title "Proxy #$id" \
        --menu "Gestion del proxy SOCKS:" "$FIT_H" "$FIT_W" "$alh" \
        "links"  "🔗  Enlaces, copiar y datos manuales" \
        "qr"     "▦   QR para importar (socks://)" \
        "qr5"    "▦   QR formato SOCKS5 crudo" \
        "stats"  "📈  Estado, conexiones y caducidad" \
        "port"   "🔌  Cambiar puerto" \
        "off"    "⏸   Desactivar proxy" \
        "on"     "▶   Activar proxy" \
        "cred"   "🔑  Cambiar usuario / contrasena" \
        "exp"    "⏳  Caducidad (dias)" \
        "del"    "🗑   Eliminar proxy" \
        "apply"  "♻   Aplicar cambios (hiddify apply)" \
        "back"   "↩   Volver a la lista" \
        3>&1 1>&2 2>&3) || break

      # Ejecuta una edicion rapida y muestra la salida en un visor ajustado.
      quick_view() {
        local title="$1"; shift
        local et; et="$(mktemp)"
        "$@" >"$et" 2>&1
        view_file "$title" "$et" 12 66
        rm -f "$et"
      }

      case "$choice" in
        links) show_proxy_links "$id" ;;
        qr)    show_proxy_qr "$id" b64 ;;
        qr5)   show_proxy_qr "$id" raw5 ;;
        stats) run_box "Estado proxy #$id" 20 70 kodex-stats --id "$id" ;;
        port)
          local np
          np=$(whiptail --backtitle "$BRAND_TOP" --inputbox "Nuevo puerto SOCKS (1024-65535):" 9 60 "10808" 3>&1 1>&2 2>&3) || continue
          if [[ "$np" =~ ^[0-9]+$ ]] && [ "$np" -ge 1024 ] && [ "$np" -le 65535 ]; then
            quick_view "Cambiar puerto #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --port "$np"
            ensure_firewall_port "$np"
            "$PY" "$PANEL_PY" kodex-menu >"$tmp" 2>/dev/null
            msg "Puerto actualizado a $np.\n\nEjecuta 'Aplicar cambios' (o la opcion 9/16) para abrir el listener en Xray." 11 64
          else
            msg "Puerto invalido." 7 40
          fi
          ;;
        off)
          quick_view "Desactivar #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --disable
          ;;
        on)
          quick_view "Activar #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --enable
          ;;
        cred)
          local nu npw
          nu=$(whiptail --backtitle "$BRAND_TOP" --inputbox "Nuevo usuario SOCKS (deja igual el actual si no cambia):" 9 64 "JoelDLC" 3>&1 1>&2 2>&3) || continue
          npw=$(whiptail --backtitle "$BRAND_TOP" --inputbox "Nueva contrasena SOCKS (vacio = generar):" 9 64 "" 3>&1 1>&2 2>&3) || continue
          if [ -z "$npw" ]; then
            npw="SD$(openssl rand -hex 12 2>/dev/null || head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
          fi
          quick_view "Credenciales #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --user "$nu" --password "$npw"
          ;;
        exp)
          local days
          days=$(whiptail --backtitle "$BRAND_TOP" --inputbox "Dias de caducidad del proxy (0 = quitar caducidad):" 9 60 "30" 3>&1 1>&2 2>&3) || continue
          if [[ "$days" =~ ^[0-9]+$ ]]; then
            if [ "$days" -eq 0 ]; then
              quick_view "Caducidad #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --expiry-clear
            else
              quick_view "Caducidad #$id" "$PY" "$PANEL_PY" kodex-edit --id "$id" --expiry-days "$days"
            fi
          else
            msg "Numero de dias invalido." 7 40
          fi
          ;;
        del)
          if confirm "¿Eliminar el proxy SOCKS #$id del Panel?\n\nEsto no borra usuarios del panel, solo el proxy." 11 66; then
            run_progress_box "Eliminar proxy #$id" "Eliminando..." \
              "$PY" "$PANEL_PY" kodex-delete --id "$id" --yes
            "$PY" "$PANEL_PY" kodex-menu >"$tmp" 2>/dev/null
            break
          fi
          ;;
        apply)
          if hb="$(find_hiddify_bin)"; then
            run_progress_box "Aplicar configuracion" "hiddify apply --no-gui" "$hb" apply --no-gui
          else
            msg "No se encontro el CLI hiddify." 8 50
          fi
          ;;
        back|"") break ;;
      esac
    done
  done
  rm -f "$tmp"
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
  fit_dims 20 86
  local lh=$((FIT_H - 8)); [ "$lh" -gt 10 ] && lh=10; [ "$lh" -lt 5 ] && lh=5
  PICKED_DOMAIN=$(whiptail --backtitle "$BRAND_TOP" --title "Dominio de la suscripcion" --menu \
    "Elige el dominio cuyo enlace importaste en Hiddify:" "$FIT_H" "$FIT_W" "$lh" "${items[@]}" 3>&1 1>&2 2>&3) || return 1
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
        view_file "Resultado (dominio $d)" "$tmp" 16 72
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
act_domains_check() { run_box "Verificar dominios y DNS" 24 78 domains-check; }
act_certs_list()    { run_box "Certificados TLS" 24 78 certs-list; }

# Navegador: lista TODOS los dominios del panel (aunque sean muchos) y abre
# detalle/envio de certificado. Evita el textbox largo que en movil ocultaba
# entradas bajo el scroll.
act_domains_browser() {
  local tmp did label
  tmp="$(mktemp)"
  "$PY" "$PANEL_PY" vis-domains --tsv >"$tmp" 2>/dev/null
  while true; do
    local items=()
    while IFS=$'\t' read -r did label; do
      [ -z "$did" ] && continue
      items+=("$did" "🌐 ${label:0:62}")
    done < "$tmp"
    if [ "${#items[@]}" -eq 0 ]; then
      msg "No se pudieron listar dominios. Revisa la opcion 8 (estado/API)." 10 64
      break
    fi
    items+=("__all"  "📋  Ver reporte completo (todos)")
    items+=("__certs" "🔒  Ver certificados TLS")
    items+=("__back" "↩   Volver")
    fit_dims 23 84
    local lh=$((FIT_H - 8)); [ "$lh" -gt 16 ] && lh=16; [ "$lh" -lt 7 ] && lh=7
    local pick
    pick=$(whiptail --backtitle "$BRAND_TOP" --title "Dominios del panel" \
      --menu "Todos los dominios registrados:" \
      "$FIT_H" "$FIT_W" "$lh" "${items[@]}" 3>&1 1>&2 2>&3) || break
    case "$pick" in
      __back|"") break ;;
      __all)   act_domains_check ;;
      __certs) act_certs_list ;;
      *)
        [[ "$pick" =~ ^[0-9]+$ ]] || continue
        run_box "Dominio #$pick" 22 76 domain-detail --id "$pick"
        if confirm "¿Emitir/renovar AHORA el certificado TLS de este dominio?\n\n(Let's Encrypt/ZeroSSL via HTTP-01; tarda ~1-2 min)" 11 68; then
          run_progress_box "Certificado dominio #$pick" "ACME en curso" \
            "$PY" -u "$PANEL_PY" cert-issue --domain "$pick" --wait --timeout 150
          "$PY" "$PANEL_PY" vis-domains --tsv >"$tmp" 2>/dev/null
        fi
        ;;
    esac
  done
  rm -f "$tmp"
}

act_cert_issue() {
  confirm "Solicitar/renovar AHORA los certificados reales (Let's Encrypt/ZeroSSL)\npara los dominios que apuntan a este servidor.\n\nEl proceso puede tardar 1-3 min por dominio y muestra una barra de progreso." 13 76 || return
  run_progress_box "Emitir certificados TLS" "ACME en curso (HTTP-01 por HAProxy)" \
    "$PY" -u "$PANEL_PY" cert-issue --domain all --wait --timeout 170
  run_box "Estado de dominios tras la emision" 24 78 domains-check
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
  run_box "Verificacion final de dominios" 24 78 domains-check
}

# ── Splash ASCII KodexDev · Joel DLC ──────────────────────────────────────────
_splash_kodex() { cat <<'KODEX_ASCII'
  _  _____  ____  _______  ______  _______     __
 | |/ / _ \|  _ \| ____\ \/ /  _ \| ____\ \   / /
 | ' / | | | | | |  _|  \  /| | | |  _|  \ \ / /
 | . \ |_| | |_| | |___ /  \| |_| | |___  \ V /
 |_|\_\___/|____/|_____/_/\_\____/|_____|  \_/
KODEX_ASCII
}
_splash_joel() { cat <<'JOEL_ASCII'
      _  ___  _____ _       ____  _     ____
     | |/ _ \| ____| |     |  _ \| |   / ___|
  _  | | | | |  _| | |     | | | | |  | |
 | |_| | |_| | |___| |___  | |_| | |__| |___
  \___/ \___/|_____|_____| |____/|_____\____|
JOEL_ASCII
}

# Animacion live del banner: barrido de brillo sobre las 11 lineas ASCII.
# Reimprime el bloque en su sitio (cursor-up); el arte es de ancho fijo.
play_banner_art() {
  local sp="$1" k=() j=() f i hot color
  mapfile -t k < <(_splash_kodex)
  mapfile -t j < <(_splash_joel)
  local frames=15
  for ((f = 0; f < frames; f++)); do
    hot=$(( f % 11 ))
    for ((i = 0; i < 5; i++)); do
      if [ "$i" -eq "$hot" ]; then color="$A_BOLD$A_W"; else color="$A_BOLD$A_OR2"; fi
      printf '%s%s%s%s\n' "$sp" "$color" "${k[$i]}" "$A_RST"
    done
    printf '\n'
    for ((i = 0; i < 5; i++)); do
      if [ $((i + 6)) -eq "$hot" ]; then color="$A_BOLD$A_W"; else color="$A_BOLD$A_CY"; fi
      printf '%s%s%s%s\n' "$sp" "$color" "${j[$i]}" "$A_RST"
    done
    if [ "$f" -lt $((frames - 1)) ]; then printf '\e[11A'; sleep 0.10; fi
  done
}

# Pantalla de entrada ANIMADA y PERSISTENTE. Redibuja el banner en bucle
# mientras espera una tecla (1/2/3 o Enter). El resultado queda en ENTRY_CHOICE.
run_entry_screen() {
  printf '\033]0;%s\007' "$BRAND_TOP"
  local cols rows; read -r cols rows <<< "$(term_dims)"
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=40
  local K=() J=() i l bw=0
  mapfile -t K < <(_splash_kodex)
  mapfile -t J < <(_splash_joel)
  for i in "${!K[@]}"; do K[$i]="${K[$i]%"${K[$i]##*[! ]}"}"; l=${#K[$i]}; (( l > bw )) && bw=$l; done
  for i in "${!J[@]}"; do J[$i]="${J[$i]%"${J[$i]##*[! ]}"}"; l=${#J[$i]}; (( l > bw )) && bw=$l; done
  local bp=$(( (cols - bw) / 2 )); (( bp < 0 )) && bp=0
  local rw=$(( cols - 2 )); (( rw > 64 )) && rw=64; (( rw < 14 )) && rw=14
  local rp=$(( (cols - rw) / 2 )); (( rp < 0 )) && rp=0
  local rule; rule="$(printf '%*s' "$rw" '' | tr ' ' '=')"
  local opt_plain="[1] SocksDeck   [2] Hiddify   [3] Shell"
  local op=$(( (cols - ${#opt_plain}) / 2 )); (( op < 1 )) && op=1

  local frame=0 buf="" ch color n hot
  printf '\e[2J\e[?25l'
  while true; do
    printf '\e[H'
    # Regla superior
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$A_OR" "$rule" "$A_RST"
    # Arte KODEX (5 lineas) con barrido de brillo
    for ((n=0; n<5; n++)); do
      hot=$(( frame % 11 ))
      if [ "$n" -eq "$hot" ]; then color="$A_BOLD$A_W"; else color="$A_BOLD$A_OR2"; fi
      printf '\e[K%*s%s%s%s\n' "$bp" '' "$color" "${K[$n]}" "$A_RST"
    done
    printf '\e[K\n'
    # Arte JOEL (5 lineas)
    for ((n=0; n<5; n++)); do
      if [ $((n+6)) -eq "$hot" ]; then color="$A_BOLD$A_W"; else color="$A_BOLD$A_CY"; fi
      printf '\e[K%*s%s%s%s\n' "$bp" '' "$color" "${J[$n]}" "$A_RST"
    done
    # Regla + subtitulos
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$A_OR" "$rule" "$A_RST"
    printf '\e[K%*s%sSocksDeck Manager%s - %sPanel Hiddify%s\n' "$bp" '' "$A_W" "$A_RST" "$A_GY" "$A_RST"
    printf '\e[K%*s%sSOCKS5 - Usuarios - Trafico - Certificados - QR%s\n' "$bp" '' "$A_GY" "$A_RST"
    printf '\e[K%*s%sKodexDev Proxy%s by %sJoel DLC%s\n' "$bp" '' "$A_OR2" "$A_RST" "$A_OR2" "$A_RST"
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$A_OR" "$rule" "$A_RST"
    # Opciones (una linea, colores embebidos)
    local optline
    optline="$(printf '%*s' "$op" '')${A_GR}[1]${A_W} SocksDeck   ${A_OR2}[2]${A_W} Hiddify   ${A_CY}[3]${A_W} Shell${A_RST}"
    printf '\e[K%s\n' "$optline"
    # Campo de entrada con cursor visible
    local pad_in; pad_in="$(printf '%*s' "$op" '')"
    printf '\e[K%s%sElige 1-3 [1]:%s %s\e[?25h' "$pad_in" "$A_OR2" "$A_W" "$buf"
    # Lectura de una tecla con timeout para mantener la animacion viva
    if read -rsn1 -t 0.10 ch; then
      case "$ch" in
        ""|$'\n'|$'\r')
          ENTRY_CHOICE="${buf:-1}"; printf '\e[?25h\e[0m\n'; return 0 ;;
        $'\177'|$'\b')
          buf="${buf%?}" ;;
        1|2|3)
          ENTRY_CHOICE="$ch"; printf '\e[?25h\e[0m\n'; return 0 ;;
        [0-9])
          buf="${buf}${ch}"; [ ${#buf} -gt 2 ] && buf="${buf: -2}" ;;
        *) : ;;
      esac
    fi
    frame=$((frame+1))
  done
}

show_splash() {
  run_entry_screen
  case "${ENTRY_CHOICE:-1}" in
    2)
      command -v tput >/dev/null 2>&1 && tput clear 2>/dev/null || printf '\e[2J\e[H'
      if hb="$(find_hiddify_bin 2>/dev/null)"; then "$hb" 2>/dev/null || true; fi
      exit 0 ;;
    3)
      command -v tput >/dev/null 2>&1 && tput clear 2>/dev/null || printf '\e[2J\e[H'
      exit 0 ;;
    *)
      command -v tput >/dev/null 2>&1 && tput clear 2>/dev/null || printf '\e[2J\e[H'
      return 0 ;;
  esac
}

# ── Bucle del menu ────────────────────────────────────────────────────────────
# Si el selector de login ya mostro el banner, no repetir el splash.
[ -z "${SOCKSDECK_FROM_LOGIN:-}" ] && show_splash
while true; do
  COUNT=$("$PY" "$PANEL_PY" pick 2>/dev/null | wc -l | tr -d ' ')
  read -r MC ML <<< "$(term_dims)"
  # Clamp estricto al tamano real de la terminal (nunca forzar un ancho mayor:
  # en clientes moviles estrechos eso dejaba la pantalla negra/colgada).
  MH=$(( ML - 1 )); [ "$MH" -gt 28 ] && MH=28; [ "$MH" -lt 12 ] && MH=12
  MW=$(( MC - 1 )); [ "$MW" -gt 88 ] && MW=88; [ "$MW" -lt 30 ] && MW=30
  LH=$(( MH - 9 )); [ "$LH" -gt 17 ] && LH=17; [ "$LH" -lt 6 ] && LH=6
  MENU_MSG="   ★ KODEXDEV · JOEL DLC ★
   Usuarios en panel: ${COUNT:-0}   ·   Los cambios se reflejan en la web y en el tráfico."
  CHOICE=$(whiptail --clear --backtitle "$BRAND_TOP" --title " SocksDeck Manager " \
    --menu "$MENU_MSG" "$MH" "$MW" "$LH" \
    "1"  "👥  Ver usuarios, tráfico y caducidad" \
    "2"  "➕  Agregar usuario" \
    "3"  "🔢  Generar N usuarios" \
    "4"  "📥  Importar desde archivo" \
    "5"  "🔄  Renovar / extender caducidad" \
    "6"  "📤  Exportar CSV y proxies" \
    "7"  "🗑   Eliminar usuario" \
    "8"  "📊  Estado panel / SOCKS / servicios" \
    "9"  "🔌  Activar SOCKS nativo y aplicar config" \
    "10" "⭐  Instalar KodexDev Proxy (SOCKS directo)" \
    "11" "📋  Administrar proxies KodexDev (ver/eliminar)" \
    "12" "👁   Visibilidad de proxies en la suscripción" \
    "13" "🌐  Verificar dominios (DNS y estado)" \
    "14" "🔒  Verificar certificados TLS" \
    "15" "📜  Emitir / Renovar certificados (ACME)" \
    "16" "🛠   Reparar certificados / HAProxy / ACME" \
    "17" "🔑  Enlace admin del Panel (IP/dominios + QR)" \
    "18" "🧠  Optimizar memoria / swap (VPS de 0.4-1 GB)" \
    "0"  "🚪  Salir" \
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
    13) act_domains_browser ;;
    14) act_certs_list ;;
    15) act_cert_issue ;;
    16) act_cert_repair ;;
    17) act_admin_links ;;
    18) act_memory ;;
    0|"") break ;;
  esac
done

clear
echo "SocksDeck SOCKS Manager cerrado."
exit 0
