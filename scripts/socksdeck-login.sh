#!/usr/bin/env bash
# =============================================================================
# SocksDeck · Selector numerico de inicio de sesion (KodexDev / Joel DLC)
#
# Instalado por deploy-socks-manager.sh en:
#   /opt/hiddify-manager/scripts/socksdeck-login.sh
# y referenciado por el bloque "# >>> SocksDeck login chooser >>>" de ~/.bashrc.
#
# Se sourcea desde .bashrc (usa `return`) o se ejecuta directo. Solo actua en
# shells interactivas con TTY real (no scp/rsync/comandos SSH).
# =============================================================================

if [ -n "${SOCKSDECK_LOGIN_CHOOSER_DONE:-}" ] && [ -z "${SOCKSDECK_FORCE_LOGIN:-}" ]; then
  return 0 2>/dev/null || exit 0
fi
# Solo con TTY real (permite ejecucion directa desde terminal y bloquea
# scp/rsync/comandos SSH no interactivos).
[ -t 0 ] && [ -t 1 ] || { return 0 2>/dev/null || exit 0; }
export SOCKSDECK_LOGIN_CHOOSER_DONE=1

case "${TERM:-}" in
  ""|dumb|unknown|vt100|vt220|ansi) export TERM=xterm-256color ;;
esac

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
BRAND_TOP="Gestion nativa SocksDeck - Hiddify Panel"

R=$'\e[0m'; B=$'\e[1m'
OR=$'\e[38;5;208m'; OR2=$'\e[38;5;214m'; GR=$'\e[38;5;46m'
GY=$'\e[38;5;245m'; CY=$'\e[38;5;51m'; W=$'\e[97m'

# Arte ASCII (mismo banner que el gestor).
_kodex_art() { cat <<'KODEX'
  _  _____  ____  _______  ______  _______     __
 | |/ / _ \|  _ \| ____\ \/ /  _ \| ____\ \   / /
 | ' / | | | | | |  _|  \  /| | | |  _|  \ \ / /
 | . \ |_| | |_| | |___ /  \| |_| | |___  \ V /
 |_|\_\___/|____/|_____/_/\_\____/|_____|  \_/
KODEX
}
_joel_art() { cat <<'JOEL'
      _  ___  _____ _       ____  _     ____
     | |/ _ \| ____| |     |  _ \| |   / ___|
  _  | | | | |  _| | |     | | | | |  | |
 | |_| | |_| | |___| |___  | |_| | |__| |___
  \___/ \___/|_____|_____| |____/|_____\____|
JOEL
}

_cols() {
  local s c
  s="$(stty size </dev/tty 2>/dev/null || stty size 2>/dev/null)"
  c="${s##* }"
  [[ "$c" =~ ^[0-9]+$ ]] || c="${COLUMNS:-}"
  [[ "$c" =~ ^[0-9]+$ ]] || c=40
  echo "$c"
}

# Banner con barrido de brillo (animacion live, ~1.5 s).
_show_banner() {
  local cols; cols="$(_cols)"
  local artw=52
  local pad=$(( (cols - artw) / 2 )); [ "$pad" -lt 0 ] && pad=0
  local rulew=$(( cols - pad - 1 )); [ "$rulew" -gt 66 ] && rulew=66; [ "$rulew" -lt 12 ] && rulew=12
  local sp; sp="$(printf '%*s' "$pad" '')"
  local rule; rule="$(printf '%*s' "$rulew" '' | tr ' ' '=')"

  mapfile -t k < <(_kodex_art)
  mapfile -t j < <(_joel_art)

  clear 2>/dev/null || printf '\e[2J\e[H'
  printf '\n'
  printf '%s%s%s%s\n' "$sp" "$OR" "$rule" "$R"

  local frames=14 f i hot color
  for ((f = 0; f < frames; f++)); do
    hot=$(( f % 11 ))
    for ((i = 0; i < 5; i++)); do
      if [ "$i" -eq "$hot" ]; then color="$B$W"; else color="$B$OR2"; fi
      printf '%s%s%s%s\n' "$sp" "$color" "${k[$i]}" "$R"
    done
    printf '\n'
    for ((i = 0; i < 5; i++)); do
      if [ $((i + 6)) -eq "$hot" ]; then color="$B$W"; else color="$B$CY"; fi
      printf '%s%s%s%s\n' "$sp" "$color" "${j[$i]}" "$R"
    done
    if [ "$f" -lt $((frames - 1)) ]; then printf '\e[11A'; sleep 0.10; fi
  done

  printf '\n'
  printf '%s%s%s%s\n' "$sp" "$OR" "$rule" "$R"
  printf '%s %sSocksDeck Manager%s · %sKodexDev Proxy by Joel DLC%s\n' "$sp" "$W" "$R" "$GY" "$R"
  printf '%s %sSOCKS5 · Usuarios · Trafico · Certificados TLS · QR%s\n' "$sp" "$GY" "$R"
  printf '%s%s%s%s\n\n' "$sp" "$OR" "$rule" "$R"
}

_numeric_menu() {
  local cols; cols="$(_cols)"
  local pad=$(( cols > 56 ? 4 : 1 ))
  local sp; sp="$(printf '%*s' "$pad" '')"
  printf '%s%s══════════════════════════════════════════════%s\n' "$sp" "$OR" "$R"
  printf '%s  %s¿A donde quieres entrar?%s\n' "$sp" "$B$W" "$R"
  printf '%s%s──────────────────────────────────────────────%s\n' "$sp" "$OR" "$R"
  printf '%s   %s[1]%s  🧦  SocksDeck Manager  %s(usuarios SOCKS, QR, certs)%s\n' "$sp" "$GR" "$W" "$GY" "$R"
  printf '%s   %s[2]%s  🛡   Hiddify Manager   %s(panel original)%s\n' "$sp" "$OR2" "$W" "$GY" "$R"
  printf '%s   %s[3]%s  🐚  Solo terminal     %s(shell)%s\n' "$sp" "$CY" "$W" "$GY" "$R"
  printf '%s%s══════════════════════════════════════════════%s\n' "$sp" "$OR" "$R"
  printf '\n'
  local choice
  read -r -p "$(printf '%s  %sElige 1-3 [1]:%s ' "$sp" "$B$OR2" "$R")" choice
  case "${choice:-1}" in
    2) echo "hiddify" ;;
    3) echo "shell" ;;
    *) echo "socks" ;;
  esac
}

_show_banner
sel="$(_numeric_menu)"

case "$sel" in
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
