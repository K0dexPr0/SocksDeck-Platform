#!/usr/bin/env bash
# =============================================================================
# SocksDeck · Selector de inicio de sesion (KodexDev / Joel DLC)
#
# Lo instala deploy-socks-manager.sh en:
#   /opt/hiddify-manager/scripts/socksdeck-login.sh
# y lo referencia el bloque "# >>> SocksDeck login chooser >>>" de ~/.bashrc.
#
# Puede ser "sourceado" por .bashrc (usa `return`) o ejecutado directamente.
# Solo actua en shells interactivas con TTY real (no scp/rsync/comandos SSH).
# =============================================================================

# Si ya se mostro en esta sesion, no repetir.
if [ -n "${SOCKSDECK_LOGIN_CHOOSER_DONE:-}" ]; then
  return 0 2>/dev/null || exit 0
fi
# Solo interactivo + TTY.
case $- in *i*) ;; *) return 0 2>/dev/null || exit 0 ;; esac
[ -t 0 ] && [ -t 1 ] || return 0 2>/dev/null || exit 0
export SOCKSDECK_LOGIN_CHOOSER_DONE=1

# Clientes moviles con TERM tonto -> forzar terminfo a color.
case "${TERM:-}" in
  ""|dumb|unknown|vt100|vt220|ansi) export TERM=xterm-256color ;;
esac

# Tema Newt KodexDev (naranja/ambar sobre negro), igual que el gestor.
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

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
BRAND_TOP="Gestion nativa SocksDeck - Hiddify Panel"

# Colores ANSI 256
R=$'\e[0m'; B=$'\e[1m'
OR=$'\e[38;5;208m'; OR2=$'\e[38;5;214m'; GR=$'\e[38;5;46m'
GY=$'\e[38;5;245m'; CY=$'\e[38;5;51m'; W=$'\e[97m'

_login_cols() { local s; s="$(stty size 2>/dev/null)"; echo "${s##* }"; }

_login_banner() {
  local cols; cols="$(_login_cols)"; [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  local pad=$(( (cols - 50) / 2 )); [ "$pad" -lt 1 ] && pad=1
  local sp; sp="$(printf '%*s' "$pad" '')"
  local rulew=$(( cols > 72 ? 68 : cols - 4 )); [ "$rulew" -lt 28 ] && rulew=28
  local rule; rule="$(printf '%*s' "$rulew" '' | tr ' ' '=')"
  clear 2>/dev/null || printf '\e[2J\e[H'
  printf '\n'
  printf '%s%s%s%s\n' "$sp" "$OR" "$rule" "$R"
  while IFS= read -r l; do printf '%s%s%s%s\n' "$sp" "$B$OR2" "$l" "$R"; done <<'KODEX'
  _  _____  ____  _______  ______  _______     __
 | |/ / _ \|  _ \| ____\ \/ /  _ \| ____\ \   / /
 | ' / | | | | | |  _|  \  /| | | |  _|  \ \ / /
 | . \ |_| | |_| | |___ /  \| |_| | |___  \ V /
 |_|\_\___/|____/|_____/_/\_\____/|_____|  \_/
KODEX
  printf '\n'
  while IFS= read -r l; do printf '%s%s%s%s\n' "$sp" "$B$CY" "$l" "$R"; done <<'JOEL'
      _  ___  _____ _       ____  _     ____
     | |/ _ \| ____| |     |  _ \| |   / ___|
  _  | | | | |  _| | |     | | | | |  | |
 | |_| | |_| | |___| |___  | |_| | |__| |___
  \___/ \___/|_____|_____| |____/|_____\____|
JOEL
  printf '\n'
  printf '%s%s%s%s\n' "$sp" "$OR" "$rule" "$R"
  printf '%s %sSocksDeck Manager%s · %sKodexDev Proxy by Joel DLC%s\n' "$sp" "$W" "$R" "$GY" "$R"
  printf '%s %sSOCKS5 · Usuarios · Trafico · Certificados TLS · QR%s\n' "$sp" "$GY" "$R"
  printf '%s%s%s%s\n\n' "$sp" "$OR" "$rule" "$R"
}

_login_choose_whiptail() {
  local cols lines w h lh
  local sz; sz="$(stty size 2>/dev/null)"; lines="${sz%% *}"; cols="${sz##* }"
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  [[ "$lines" =~ ^[0-9]+$ ]] || lines=24
  w=$(( cols > 74 ? 70 : cols - 2 )); [ "$w" -lt 34 ] && w=34
  h=$(( lines > 16 ? 15 : lines - 2 )); [ "$h" -lt 9 ] && h=9
  lh=5
  whiptail --backtitle "$BRAND_TOP" --title " SocksDeck · KodexDev " \
    --menu "  Elige como quieres entrar:" "$h" "$w" "$lh" \
    "socks"   "🧦  SocksDeck Manager  (usuarios SOCKS, QR, certs)" \
    "hiddify" "🛡   Hiddify Manager   (panel original)" \
    "shell"   "🐚  Solo terminal     (shell)" \
    3>&1 1>&2 2>&3
}

_login_choose_bash() {
  echo
  echo "  1) SocksDeck Manager   2) Hiddify Manager   3) Shell"
  local c; read -r -p "  Elige [1]: " c
  case "$c" in 2) echo hiddify ;; 3) echo shell ;; *) echo socks ;; esac
}

_login_banner

choice=""
if command -v whiptail >/dev/null 2>&1; then
  choice="$(_login_choose_whiptail)" || choice="shell"
else
  choice="$(_login_choose_bash)"
fi

case "$choice" in
  socks)
    export SOCKSDECK_FROM_LOGIN=1
    clear 2>/dev/null || printf '\e[2J\e[H'
    if command -v socks-manager >/dev/null 2>&1; then
      socks-manager
    elif [ -x "$HIDDIFY_DIR/scripts/socks-manager.sh" ]; then
      bash "$HIDDIFY_DIR/scripts/socks-manager.sh"
    else
      echo "  socks-manager no instalado. Ejecuta el despliegue de SocksDeck."
      sleep 3
    fi
    ;;
  hiddify)
    clear 2>/dev/null || printf '\e[2J\e[H'
    if command -v hiddify >/dev/null 2>&1; then
      hiddify
    elif [ -x /usr/local/bin/hiddify ]; then
      /usr/local/bin/hiddify
    elif [ -f "$HIDDIFY_DIR/scripts/menu.sh" ]; then
      bash "$HIDDIFY_DIR/scripts/menu.sh"
    else
      echo "  Hiddify Manager no encontrado en $HIDDIFY_DIR"
      sleep 3
    fi
    ;;
  shell|*)
    clear 2>/dev/null || printf '\e[2J\e[H'
    ;;
esac
