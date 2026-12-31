#!/usr/bin/env bash
# =============================================================================
# SocksDeck · Pantalla de entrada animada + selector numerico (KodexDev/JoelDLC)
#
# Lo instala deploy-socks-manager.sh en:
#   /opt/hiddify-manager/scripts/socksdeck-login.sh
# y lo referencia el bloque "# >>> SocksDeck login chooser >>>" de ~/.bashrc.
# Tambien existe el comando global: socksdeck-login
#
# Se sourcea desde .bashrc (usa `return`) o se ejecuta directo. Solo TTY
# interactiva (no scp/rsync/comandos SSH).
# =============================================================================

if [ -n "${SOCKSDECK_LOGIN_CHOOSER_DONE:-}" ] && [ -z "${SOCKSDECK_FORCE_LOGIN:-}" ]; then
  return 0 2>/dev/null || exit 0
fi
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

# Bucle de entrada: banner animado continuo + opciones + campo. Devuelve choice.
_entry_loop() {
  printf '\033]0;%s\007' "$BRAND_TOP"
  local cols; cols="$(_cols)"
  local K=() J=() i l bw=0
  mapfile -t K < <(_kodex_art)
  mapfile -t J < <(_joel_art)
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
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$OR" "$rule" "$R"
    for ((n=0; n<5; n++)); do
      hot=$(( frame % 11 ))
      if [ "$n" -eq "$hot" ]; then color="$B$W"; else color="$B$OR2"; fi
      printf '\e[K%*s%s%s%s\n' "$bp" '' "$color" "${K[$n]}" "$R"
    done
    printf '\e[K\n'
    for ((n=0; n<5; n++)); do
      if [ $((n+6)) -eq "$hot" ]; then color="$B$W"; else color="$B$CY"; fi
      printf '\e[K%*s%s%s%s\n' "$bp" '' "$color" "${J[$n]}" "$R"
    done
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$OR" "$rule" "$R"
    printf '\e[K%*s%sSocksDeck Manager%s - %sKodexDev Proxy by Joel DLC%s\n' "$bp" '' "$W" "$R" "$GY" "$R"
    printf '\e[K%*s%sSOCKS5 - Usuarios - Trafico - Certificados - QR%s\n' "$bp" '' "$GY" "$R"
    printf '\e[K%*s%s%s%s\n' "$rp" '' "$OR" "$rule" "$R"
    local optline
    optline="$(printf '%*s' "$op" '')${GR}[1]${W} SocksDeck   ${OR2}[2]${W} Hiddify   ${CY}[3]${W} Shell${R}"
    printf '\e[K%s\n' "$optline"
    local pad_in; pad_in="$(printf '%*s' "$op" '')"
    printf '\e[K%s%sElige 1-3 [1]:%s %s\e[?25h' "$pad_in" "$OR2" "$W" "$buf"
    if read -rsn1 -t 0.10 ch; then
      case "$ch" in
        ""|$'\n'|$'\r') CHOICE="${buf:-1}"; printf '\e[?25h\e[0m\n'; return 0 ;;
        $'\177'|$'\b') buf="${buf%?}" ;;
        1|2|3) CHOICE="$ch"; printf '\e[?25h\e[0m\n'; return 0 ;;
        [0-9]) buf="${buf}${ch}"; [ ${#buf} -gt 2 ] && buf="${buf: -2}" ;;
        *) : ;;
      esac
    fi
    frame=$((frame+1))
  done
}

CHOICE=1
_entry_loop

case "${CHOICE:-1}" in
  2)
    clear 2>/dev/null || printf '\e[2J\e[H'
    if command -v hiddify >/dev/null 2>&1; then hiddify
    elif [ -x /usr/local/bin/hiddify ]; then /usr/local/bin/hiddify
    elif [ -f "$HIDDIFY_DIR/scripts/menu.sh" ]; then bash "$HIDDIFY_DIR/scripts/menu.sh"
    else echo "  Hiddify Manager no encontrado en $HIDDIFY_DIR"; sleep 3; fi
    ;;
  3)
    clear 2>/dev/null || printf '\e[2J\e[H'
    ;;
  *)
    export SOCKSDECK_FROM_LOGIN=1
    clear 2>/dev/null || printf '\e[2J\e[H'
    if command -v socks-manager >/dev/null 2>&1; then socks-manager
    elif [ -x "$HIDDIFY_DIR/scripts/socks-manager.sh" ]; then bash "$HIDDIFY_DIR/scripts/socks-manager.sh"
    else echo "  socks-manager no instalado. Ejecuta el despliegue de SocksDeck."; sleep 3; fi
    ;;
esac
