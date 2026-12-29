#!/usr/bin/env bash
# SocksDeck UI toolkit — HUD de alto contraste estilo "script premium" para instalador y panel.
# Sin emojis ni glifos de ancho ambiguo; respeta NO_COLOR, TERM=dumb y terminales
# de 50/80/120 columnas. Se puede cargar varias veces sin efectos.
[[ -n "${SOCKSDECK_UI_LOADED:-}" ]] && return 0
SOCKSDECK_UI_LOADED=1

SDU_RESET="" SDU_BOLD="" SDU_DIM="" SDU_CYAN="" SDU_EMERALD="" SDU_CRIMSON=""
SDU_AMBER="" SDU_MAGENTA="" SDU_VIOLET="" SDU_WHITE="" SDU_GRAY=""
SDU_NO_COLOR=0 SDU_COLOR_DEPTH=0 SDU_W=80 SDU_INNER=78
SDU_LOG="${SDU_LOG:-/tmp/socksdeck-install.log}"

sdu_has_tty() {
  [[ -t 1 ]] && return 0
  [[ -n "${SOCKSDECK_FORCE_TTY:-}" ]] && return 0
  return 1
}

sdu_color_enabled() {
  [[ -n "${NO_COLOR:-}" ]] && return 1
  [[ "${TERM:-dumb}" == "dumb" ]] && return 1
  sdu_has_tty || return 0
  return 0
}

sdu_init_colors() {
  SDU_RESET="" SDU_BOLD="" SDU_DIM="" SDU_CYAN="" SDU_EMERALD="" SDU_CRIMSON=""
  SDU_AMBER="" SDU_MAGENTA="" SDU_VIOLET="" SDU_WHITE="" SDU_GRAY=""
  SDU_NO_COLOR=1 SDU_COLOR_DEPTH=0
  if ! sdu_color_enabled; then return 0; fi
  SDU_NO_COLOR=0
  SDU_RESET=$'\e[0m'
  SDU_BOLD=$'\e[1m'
  SDU_DIM=$'\e[2m'
  case "${COLORTERM:-}${TERM:-}" in
    *truecolor*|*24bit*|*256color*) SDU_COLOR_DEPTH=2 ;;
    *) SDU_COLOR_DEPTH=1 ;;
  esac
  if (( SDU_COLOR_DEPTH == 2 )); then
    SDU_CYAN=$'\e[38;5;45m'
    SDU_EMERALD=$'\e[38;5;48m'
    SDU_CRIMSON=$'\e[38;5;197m'
    SDU_AMBER=$'\e[38;5;214m'
    SDU_MAGENTA=$'\e[38;5;201m'
    SDU_VIOLET=$'\e[38;5;141m'
    SDU_WHITE=$'\e[38;5;255m'
    SDU_GRAY=$'\e[38;5;244m'
  else
    SDU_CYAN=$'\e[1;36m'
    SDU_EMERALD=$'\e[1;32m'
    SDU_CRIMSON=$'\e[1;31m'
    SDU_AMBER=$'\e[1;33m'
    SDU_MAGENTA=$'\e[1;35m'
    SDU_VIOLET=$'\e[1;35m'
    SDU_WHITE=$'\e[1;97m'
    SDU_GRAY=$'\e[90m'
  fi
}

# Detecta el ancho real de la terminal y lo ajusta a los anchos soportados
# (50, 80 o 120 columnas). SOCKSDECK_WIDTH permite forzar el ancho.
sdu_set_width() {
  local w="${SOCKSDECK_WIDTH:-}" c=""
  if [[ -z "$w" ]]; then
    if [[ -n "${COLUMNS:-}" && "${COLUMNS}" =~ ^[0-9]+$ ]]; then
      w="$COLUMNS"
    else
      c="$(tput cols 2>/dev/null </dev/tty || printf '80')"
      w="$c"
    fi
  fi
  w="${w//[^0-9]/}"
  (( ${#w} > 0 )) || w=80
  (( w >= 115 )) && w=120
  (( w >= 70 && w < 115 )) && w=80
  (( w < 70 )) && w=50
  SDU_W="$w"
  SDU_INNER=$(( SDU_W - 2 ))
}

sdu_w() {
  local s="${1:-}"
  # strip ANSI CSI sequences (e.g., \e[0;31m)
  s="$(printf '%s' "$s" | sed $'s/\x1b\\[[0-9;]*[A-Za-z]//g')"
  n="${#s}"
  printf '%s' "$n"
}

sdu_pad() {
  local s="$1" width="$2" n pad
  n="$(sdu_w "$s")"
  pad=$(( width - n ))
  (( pad < 0 )) && pad=0
  if (( pad > 0 )); then printf -v pf '%*s' "$pad" ''; printf '%s%s' "$s" "$pf"; else printf '%s' "$s"; fi
}

sdu_center() {
  local s="$1" width="$2" n pad
  n="$(sdu_w "$s")"
  pad=$(( (width - n) / 2 ))
  (( pad < 0 )) && pad=0
  printf -v sp '%*s' "$pad" ''
  printf '%s%s' "$sp" "$s"
}

sdu_hline() {
  local n="${1:-10}" ch="${2:-─}" out=""
  for ((i=0;i<n;i++)); do out+="$ch"; done
  printf '%s' "$out"
}

sdu_box_top() {
  local chips="${1:-╔}" chi="${2:-╗}" chh="${3:-═}"
  printf '%s%s%s\n' "$chips" "$(sdu_hline "$SDU_INNER" "$chh")" "$chi"
}

sdu_box_bottom() {
  local chi="${1:-╚}" chd="${2:-╝}" chh="${3:-═}"
  printf '%s%s%s\n' "$chi" "$(sdu_hline "$SDU_INNER" "$chh")" "$chd"
}

sdu_box_line() {
  local plain="$1" colored="${2:-$1}" inside=$(( SDU_INNER - 2 )) pw pad sp
  pw="$(sdu_w "$plain")"
  pad=$(( inside - pw )); (( pad < 0 )) && pad=0
  printf -v sp '%*s' "$pad" ''
  printf '║ %s%s ║\n' "$colored" "$sp"
}

sdu_box_center() {
  local text="$1" colored="${2:-$1}" inside=$(( SDU_INNER - 2 )) pad sp rpad w
  w="$(sdu_w "$text")"
  pad=$(( (inside - w) / 2 )); (( pad < 0 )) && pad=0
  rpad=$(( inside - pad - w )); (( rpad < 0 )) && rpad=0
  printf -v sp '%*s' "$pad" ''
  printf -v rsp '%*s' "$rpad" ''
  printf '║ %s%s%s ║\n' "$sp" "$colored" "$rsp"
}

sdu_box_sep() { printf '╠%s╣\n' "$(sdu_hline "$SDU_INNER" '═')"; }

sdu_bar() {
  local title="$1" align="${2:-left}" inside=$(( SDU_INNER - 2 )) line colored
  if (( SDU_NO_COLOR )); then
    line="== $title =="
    printf '%s\n' "$line"
    return 0
  fi
  if [[ "$align" == "center" ]]; then
    line="$(sdu_center " $title " "$inside")"
  else
    line="$(sdu_pad " $title " "$inside")"
  fi
  if (( SDU_COLOR_DEPTH == 2 )); then
    colored=$'\e[48;5;197m\e[38;5;255m\e[1m'"$line"$'\e[0m'
  else
    colored=$'\e[41;97;1m'"$line"$'\e[0m'
  fi
  printf '%s\n' "$colored"
}

sdu_banner() {
  local title="${1:-SocksDeck}" sub="${2:-Instalador VPS}" sub2="${3:-Joel DLC / KodexDev}"
  sdu_init_colors
  sdu_set_width
  printf '\n'
  if (( SDU_NO_COLOR )); then
    sdu_box_center "$title"
    sdu_box_center "$sub"
    sdu_box_center "$sub2"
  else
    sdu_box_center "$title" "${SDU_BOLD}${SDU_CYAN}${title}${SDU_RESET}"
    sdu_box_center "$sub" "${SDU_EMERALD}${sub}${SDU_RESET}"
    sdu_box_center "$sub2" "${SDU_AMBER}${sub2}${SDU_RESET}"
  fi
  sdu_box_bottom
}

# Barra de progreso con bloques: sdu_progress <idx> <total> <title> [width]
sdu_progress() {
  local idx="$1" total="$2" title="$3" width="${4:-$(( SDU_INNER - 20 ))}"
  local filled=$(( width * idx / (total > 0 ? total : 1) ))
  local bar="" i
  for ((i=0;i<width;i++)); do
    if (( i < filled )); then bar+="█"; else bar+="░"; fi
  done
  local label
  label="$(printf '%02d/%02d %s [%s]' "$idx" "$total" "$title" "$bar")"
  if (( SDU_NO_COLOR )); then
    printf '%s\n' "$label"
  else
    printf '%s%s%s\n' "${SDU_CYAN}${SDU_BOLD}" "$label" "${SDU_RESET}"
  fi
}

# Barra de pasos (alias mantenido por compatibilidad)
sdu_step_bar() {
  sdu_progress "$1" "$2" "$3" "${4:-$(( SDU_INNER - 14 ))}"
}

# Spinner animado que ejecuta un comando y muestra avance. Ejemplo:
#   sdu_spinner_run "Instalando paquetes" apt-get install -y foo
# Solo anima si hay tty; en scripts/bots imprime una línea estática al terminar.
sdu_spinner_run() {
  local label="$1"; shift
  local log="${SDU_LOG:-/tmp/socksdeck-install.log}"
  local rc=0 frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏') i=0 pid
  if (( SDU_NO_COLOR )) || ! sdu_has_tty; then
    "$@" >>"$log" 2>&1 || rc=$?
    if (( rc == 0 )); then sdu_ok "$label" ; else sdu_err "$label (ver $log)" ; fi
    return "$rc"
  fi
  "$@" >>"$log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s%s%s %s%s' "${SDU_CYAN}${SDU_BOLD}" "${frames[$((i % 10))]}" "${SDU_RESET}" "$label" "   "
    i=$(( i + 1 ))
    sleep 0.1 2>/dev/null || sleep 1
  done
  wait "$pid" || rc=$?
  printf '\r\033[K'
  if (( rc == 0 )); then sdu_ok "$label" ; else sdu_err "$label (ver $log)" ; fi
  return "$rc"
}

sdu_ok() {
  if (( SDU_NO_COLOR )); then printf '[ OK ] %s\n' "$*" ; else printf '%s[ OK ]%s %s\n' "${SDU_EMERALD}${SDU_BOLD}" "${SDU_RESET}" "$*" ; fi
}

sdu_warn() {
  if (( SDU_NO_COLOR )); then printf '[WARN] %s\n' "$*" ; else printf '%s[WARN]%s %s\n' "${SDU_AMBER}${SDU_BOLD}" "${SDU_RESET}" "$*" ; fi
}

sdu_err() {
  if (( SDU_NO_COLOR )); then printf '[FAIL] %s\n' "$*" >&2 ; else printf '%s[FAIL]%s %s\n' "${SDU_CRIMSON}${SDU_BOLD}" "${SDU_RESET}" "$*" >&2 ; fi
}

sdu_note() {
  if (( SDU_NO_COLOR )); then printf '       %s\n' "$*" ; else printf '%s       %s%s\n' "${SDU_GRAY}" "$*" "${SDU_RESET}" ; fi
}

sdu_row() { # sdu_row <label> <value> [state]
  local label="$1" value="$2" state="${3:-}"
  local lpad vcol
  lpad="$(sdu_pad "$label" 24)"
  case "$state" in
    ok) vcol="${SDU_EMERALD}${SDU_BOLD}${value}${SDU_RESET}" ;;
    warn) vcol="${SDU_AMBER}${SDU_BOLD}${value}${SDU_RESET}" ;;
    bad) vcol="${SDU_CRIMSON}${SDU_BOLD}${value}${SDU_RESET}" ;;
    *) vcol="$value" ;;
  esac
  if (( SDU_NO_COLOR )); then
    printf '  %s : %s\n' "$label" "$value"
  else
    printf '  %s%s%s : %s\n' "${SDU_CYAN}${lpad}${SDU_RESET}" "" "$vcol"
  fi
}

sdu_mask_key() {
  local k="${1:-}"
  if [[ "$k" =~ ^ADM-([A-Z0-9]{4})-([A-Z0-9]{4})-([A-Z0-9]{4})$ ]]; then
    printf 'ADM-****-****-%s' "${BASH_REMATCH[3]}"
  else
    printf '%s' "****"
  fi
}

sdu_fetch() {
  local out="$1"; shift
  local url rc
  for url in "$@"; do
    [[ -n "$url" ]] || continue
    if command -v curl >/dev/null 2>&1; then
      if curl -4 -fsSL --retry 2 --retry-delay 1 --connect-timeout 10 --max-time 600 "$url" -o "$out" 2>/dev/null; then return 0; fi
    fi
    if command -v wget >/dev/null 2>&1; then
      if wget -4 -q --tries=2 --timeout=10 -O "$out" "$url" 2>/dev/null; then return 0; fi
    fi
  done
  return 1
}

sdu_read_tty() {
  local prompt="$1" line=""
  REPLY=""
  if [[ -r /dev/tty ]]; then
    printf '%s' "$prompt" >&2
    IFS= read -r line < /dev/tty || true
  else
    printf '%s' "$prompt" >&2
    IFS= read -r line || true
  fi
  REPLY="${line//$'\r'/}"
}

sdu_prompt() { # sdu_prompt <prompt> [default] -> REPLY
  local prompt="$1" def="${2:-}" line=""
  if (( SDU_NO_COLOR )); then
    printf '%s [%s]: ' "$prompt" "$def" >&2
  else
    printf '%s%s%s [%s]%s: ' "${SDU_BOLD}${SDU_CYAN}" "$prompt" "${SDU_RESET}" "$def" "${SDU_RESET}" >&2
  fi
  if [[ -r /dev/tty ]]; then
    IFS= read -r line < /dev/tty || true
  else
    IFS= read -r line || true
  fi
  line="${line//$'\r'/}"
  [[ -z "${line//[[:space:]]/}" ]] && line="$def"
  REPLY="$line"
}

sdu_confirm() { # sdu_confirm <prompt> [default yes|no] -> 0=yes 1=no
  local prompt="$1" def="${2:-yes}" d_up="Y" d_txt="Y/n"
  [[ "${def,,}" == "no" ]] && { d_up="N"; d_txt="y/N"; }
  local ans=""
  sdu_prompt "$prompt [$d_txt]" ""
  ans="${REPLY,,}"
  if [[ -z "$ans" ]]; then
    [[ "$def" == "yes" ]] && return 0 || return 1
  fi
  case "$ans" in
    y|yes|s|si|sí) return 0 ;;
    *) return 1 ;;
  esac
}

sdu_summary_box() {
  local title="$1"; shift
  sdu_init_colors; sdu_set_width
  local inner_box_width="$SDU_INNER"
  sdu_box_top "╔" "╗"
  if (( SDU_NO_COLOR )); then sdu_box_center "$title" ; else sdu_box_center "$title" "${SDU_BOLD}${SDU_MAGENTA}${title}${SDU_RESET}" ; fi
  sdu_box_sep
  local k v state plain pad sp vcol
  while (( $# >= 2 )); do
    k="$1"; v="$2"; state="${3:-}"; shift "$(( state ? 3 : 2 ))"
    plain="  $(sdu_pad "$k" 24) : $v"
    pad=$(( inner_box_width - 2 - $(sdu_w "$plain") ))
    (( pad < 0 )) && pad=0
    printf -v sp '%*s' "$pad" ''
    if (( SDU_NO_COLOR )); then
      printf '║ %s%s ║\n' "$plain" "$sp"
    else
      case "$state" in
        ok)   vcol="${SDU_EMERALD}${SDU_BOLD}${v}${SDU_RESET}" ;;
        warn) vcol="${SDU_AMBER}${SDU_BOLD}${v}${SDU_RESET}" ;;
        bad)  vcol="${SDU_CRIMSON}${SDU_BOLD}${v}${SDU_RESET}" ;;
        *)    vcol="${SDU_WHITE}${v}${SDU_RESET}" ;;
      esac
      printf '║ %s : %s%s ║\n' "  ${SDU_CYAN}$(sdu_pad "$k" 24)${SDU_RESET}" "$vcol" "$sp"
    fi
  done
  sdu_box_bottom "╚" "╝"
}
