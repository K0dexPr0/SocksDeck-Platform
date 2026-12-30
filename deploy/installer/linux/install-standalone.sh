#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
SD_LANG_ARG=""
PREVIEW=0
UNINSTALL=0
SD_LOG_FILE=""
SD_PHASE_TOTAL=11
SD_I18N_FILE="$SCRIPT_DIR/lib/socksdeck-i18n.sh"
if [[ -r "$SD_I18N_FILE" ]]; then source "$SD_I18N_FILE"; fi
SD_UI_FILE="$SCRIPT_DIR/lib/socksdeck-ui.sh"
if [[ -r "$SD_UI_FILE" ]]; then source "$SD_UI_FILE"; fi
if ! declare -F sd_t >/dev/null 2>&1; then
  SD_LANG="es"; SD_LANG_SOURCE="fallback"
  sd_t() { printf '%s' "${1:-}"; }
  sd_set_lang() { SD_LANG="es"; return 0; }
  sd_lang_init() { SD_LANG="es"; SD_LANG_SOURCE="fallback"; return 0; }
  sd_prompt_lang() { return 0; }
  sd_progress_bar() { printf ''; }
  sd_run_timed() { local _label="${1:-}"; shift; "$@"; }
  sd_step_translate() { printf '%s' "${1:-}"; }
fi
DOMAIN=""
PROFILE=""
DRY_RUN=0
TEMP_DIR=""
PG_VERSION=""
PG_CLUSTER=""
PG_PORT="5432"
DB_PASSWORD=""
ADM_KEY=""
ADM_IP=""
ADM_API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"
SOCKS_PORT=""
HTTP_PORT=""
PANEL_PORT=""
XRAY_PORT=""
SHADOWSOCKS_PORT=""
NON_INTERACTIVE="${NON_INTERACTIVE:-0}"
FORCE=0
LICENSE_READY=0
UI_MODE="${ADM_MODE:-auto}"
UI_W=80
UI_N=0
UI_COLOR=0

usage() {
  cat <<'EOF'
SocksDeck standalone VPS ADM installer

Usage:
  sudo bash install-standalone.sh [--profile full|lite] [--domain panel.example.com | --ip 203.0.113.10]
                                  [--adm-key KEY] [--no-key] [--api URL]
                                  [--socks-port PORT] [--http-port PORT] [--panel-port PORT]
                                  [--xray-port PORT] [--shadowsocks-port PORT]

Options:
  --domain FQDN       Public DNS name for the HTTPS panel (Caddy automatic TLS).
  --ip IPV4           Public IPv4 for the HTTP panel at http://IP:PORT.
                      If neither --domain nor --ip is given, the public IPv4 is auto-detected.
  --profile NAME      full (default, installs all engines) or lite (defers Xray/sing-box).
                      Resource figures are advisory warnings, not install blockers.
  --dry-run           Validate platform, resources and ports without changing the VPS.
  --preview           Temporary test mode (implies --dry-run): HUD marks simulation, no permanent files.
  --ephemeral         Alias of --preview.
  --lang es|en|pt     UI language (or SOCKSDECK_LANG env); persisted to /etc/socksdeck/lang on install.
  --uninstall         Cleanly remove everything SocksDeck installed (asks for explicit confirmation).
  --adm-key KEY       Optional ADM license key (format ADM-XXXX-XXXX-XXXX, each X is A-Z or 0-9).
                      When supplied, validated and activated before APT changes. Omitting it or
                      passing --no-key installs in free mode with no license server dependency.
  --no-key            Force free mode (ignore any key).
  --key-file PATH     Read the optional ADM key from a root-readable file (safe for cloud-init).
  --api URL           License office API base URL (only used when an ADM key is supplied).
  --socks-port PORT   SOCKS5 listener port (default 1080).
  --http-port PORT    HTTP CONNECT proxy listener port (default 3128).
  --panel-port PORT   Panel HTTP port when serving by IP (default 8080).
  --xray-port PORT    Xray VLESS/REALITY listener port (default 8443).
  --shadowsocks-port PORT  Shadowsocks 2022 listener port (default 8388).
  --non-interactive   Never prompt; use defaults for omitted values.
  --force             Continue past advisory resource warnings without prompting.
  --help              Show this help.

Supported platform candidates:
  Debian 12/13 and Ubuntu 20.04/22.04/24.04/26.04, x86_64 or aarch64, systemd.

The installer provisions PostgreSQL, standalone local authentication, the
SocksDeck API/panel, Caddy HTTPS, and the 3proxy SOCKS5/HTTP CONNECT engine.
It does not change firewall rules or terminate unrelated processes.
EOF
}

fail() { printf 'error=%s\n' "$1" >&2; exit "${2:-1}"; }
cleanup() {
  if [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then rm -rf "$TEMP_DIR"; fi
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

# ── UI multi‑modo (frame/line/plain/json) ──────────────────────────────────────
# Detecta capacidades del terminal; nunca asume 78 columnas ni color.
# ADM_MODE=json|plain|line|frame fuerza un modo (útil para bots/Telegram).
ui_detect() {
  local tty=0 c
  [ -t 1 ] && tty=1
  case "$UI_MODE" in json|plain|line|frame) return 0 ;; esac
  if [ "$tty" -eq 0 ] || [ "${TERM:-dumb}" = dumb ] || [ -n "${ADM_PLAIN:-}" ]; then
    UI_MODE=plain
    return 0
  fi
  c="$(tput cols 2>/dev/null </dev/tty || printf '80')"
  [[ "$c" =~ ^[0-9]+$ ]] && UI_W="$c"
  if (( UI_W >= 76 )); then UI_MODE=frame; else UI_MODE=line; fi
}

ui_init() {
  local ncol=0 access="" title=""
  ui_detect
  if [[ -z "${NO_COLOR:-}" && "$UI_MODE" == "frame" && -t 1 ]]; then
    if [[ "${COLORTERM:-}" == *truecolor* || "${COLORTERM:-}" == *24bit* || "${TERM:-}" == *256color* ]]; then
      UI_COLOR=2
    else
      ncol="$(tput colors 2>/dev/null </dev/tty || printf '0')"
      if [[ "$ncol" =~ ^[0-9]+$ ]] && (( ncol >= 16 )); then UI_COLOR=1; fi
    fi
  fi
  access="$(sd_t access_terminal)"
  title="$(sd_t installer_title)"
  case "$UI_MODE" in
    json) printf '{"ev":"init","mode":"json"}\n' ;;
    frame)
      if declare -F sdu_banner >/dev/null 2>&1; then
        sdu_init_colors
        sdu_set_width
        sdu_banner "$title" "$access" "Joel DLC / KodexDev"
      elif (( UI_COLOR == 2 )); then
        printf '\n\033[38;5;45m╔══════════════════════════════════════════════════════════════════════════════╗\033[0m\n'
        printf '\033[38;5;45m║\033[0m  \033[1m%s\033[0m\n\033[38;5;45m║\033[0m  \033[38;5;48m%s\033[0m\n\033[38;5;45m╚══════════════════════════════════════════════════════════════════════════════╝\033[0m\n' "$title" "$access"
      else
        printf '\n>> %s\n%s\n' "$access" "$title"
      fi
      if [[ "$PREVIEW" -eq 1 ]]; then printf '%s\n' "$(sd_t preview_mode)"; fi
      printf '\n' ;;
    *)
      printf '%s\n' "$title"
      if [[ "$PREVIEW" -eq 1 ]]; then printf '%s\n' "$(sd_t preview_mode)"; fi ;;
  esac
}

ui_step() {
  local msg="" bar=""
  UI_N=$((UI_N+1))
  msg="$(sd_step_translate "$1")"
  bar="$(sd_progress_bar "$UI_N" "${SD_PHASE_TOTAL:-11}" 20)"
  case "$UI_MODE" in
    json) printf '{"ev":"step","i":%d,"s":"%s"}\n' "$UI_N" "${msg//\"/\\\"}" ;;
    frame)
      if declare -F sdu_step_bar >/dev/null 2>&1; then
        sdu_step_bar "$UI_N" "${SD_PHASE_TOTAL:-11}" "$msg"
      elif (( UI_COLOR == 2 )); then printf '\033[38;5;48m>> %s [%s] (%d/%d)\033[0m\n' "$msg" "$bar" "$UI_N" "${SD_PHASE_TOTAL:-11}"
      elif (( UI_COLOR == 1 )); then printf '\033[1;32m>> %s [%s] (%d/%d)\033[0m\n' "$msg" "$bar" "$UI_N" "${SD_PHASE_TOTAL:-11}"
      else printf '>> %s [%s] (%d/%d)\n' "$msg" "$bar" "$UI_N" "${SD_PHASE_TOTAL:-11}"; fi ;;
    line) printf '>> %s [%s] (%d/%d)\n' "$msg" "$bar" "$UI_N" "${SD_PHASE_TOTAL:-11}" ;;
    *) printf '==> %s\n' "$msg" ;;
  esac
  if [[ -n "${SD_LOG_FILE:-}" && "$UI_MODE" != "json" ]]; then
    printf '[%d/%d] %s\n' "$UI_N" "${SD_PHASE_TOTAL:-11}" "$msg" >>"$SD_LOG_FILE" 2>/dev/null || true
  fi
}

ui_ok() {
  local msg=""
  msg="$(sd_step_translate "$1")"
  case "$UI_MODE" in
    json) printf '{"ev":"ok","i":%d,"s":"%s"}\n' "$UI_N" "${msg//\"/\\\"}" ;;
    frame)
      if declare -F sdu_ok >/dev/null 2>&1; then
        sdu_ok "$msg"
      elif (( UI_COLOR == 2 )); then printf '\033[38;2;63;224;168m✔ %s\033[0m\n' "$msg"
      elif (( UI_COLOR == 1 )); then printf '\033[1;32m✔ %s\033[0m\n' "$msg"
      else printf 'OK  %s\n' "$msg"; fi ;;
    line) printf 'OK  %s\n' "$msg" ;;
    *) printf 'OK  %s\n' "$msg" ;;
  esac
}

ui_warn() {
  case "$UI_MODE" in
    json) printf '{"ev":"warn","i":%d,"s":"%s"}\n' "$UI_N" "${1//\"/\\\"}" ;;
    frame)
      if declare -F sdu_warn >/dev/null 2>&1; then
        sdu_warn "$1"
      elif (( UI_COLOR == 2 )); then printf '\033[38;2;255;194;71m! %s\033[0m\n' "$1"
      elif (( UI_COLOR == 1 )); then printf '\033[1;33m! %s\033[0m\n' "$1"
      else printf '!!  %s\n' "$1"; fi ;;
    line) printf '!!  %s\n' "$1" ;;
    *) printf 'WARN %s\n' "$1" ;;
  esac
}

ui_note() {
  case "$UI_MODE" in
    json) printf '{"ev":"note","s":"%s"}\n' "${1//\"/\\\"}" ;;
    frame)
      if declare -F sdu_note >/dev/null 2>&1; then
        sdu_note "$1"
      elif (( UI_COLOR == 2 )); then printf '\033[38;2;111;125;156m· %s\033[0m\n' "$1"
      elif (( UI_COLOR == 1 )); then printf '\033[90m· %s\033[0m\n' "$1"
      else printf '    %s\n' "$1"; fi ;;
    *) printf '  %s\n' "$1" ;;
  esac
}

# Confirmación opcional antes de continuar (preflight de recursos, conflictos de puertos)
ui_confirm() {
  local prompt="$1" def="${2:-no}" d_txt="[y/N]" ans=""
  [[ "${def,,}" == "yes" ]] && d_txt="[Y/n]"
  if declare -F sdu_prompt >/dev/null 2>&1; then
    sdu_prompt "$prompt $d_txt" ""
    ans="${REPLY,,}"
  else
    read -r -p "$prompt $d_txt " ans
    ans="${ans,,}"
  fi
  if [[ -z "$ans" ]]; then
    [[ "${def,,}" == "yes" ]] && return 0
    return 1
  fi
  case "$ans" in
    y|yes|s|si|sí) return 0 ;;
    *) return 1 ;;
  esac
}

# ── Desinstalación limpia (--uninstall): solo lo creado por SocksDeck ─────────
sd_uninstall() {
  local confirm="" ts="" unit="" f="" u="" rc=0
  local -a units=("socksdeck-api.service" "socksdeck-xray.service" "socksdeck-sing-box.service" "socksdeck-3proxy.service" "socksdeck-protocolctl.socket" "socksdeck-proxyctl.socket" "socksdeck-hostctl.socket" "socksdeck-bot.service")
  local -a paths=("/usr/local/sbin/socksdeck-adm" "/usr/local/sbin/socksdeck-update" "/usr/local/sbin/socksdeck-backup" "/usr/local/sbin/socksdeck-bot" "/usr/bin/socksdeck" "/usr/local/bin/adm" "/usr/local/share/socksdeck-autoscript" "/usr/local/share/socksdeck-menu" "/usr/local/share/xray" "/usr/local/bin/xray" "/usr/local/bin/sing-box" "/usr/local/libexec/socksdeck-hostctl-server.py" "/usr/local/libexec/socksdeck-proxyctl-server.py" "/usr/local/libexec/socksdeck-protocolctl-server.py" "/etc/socksdeck" "/etc/socksdeck-xray" "/etc/socksdeck-sing-box" "/etc/socksdeck-proxy" "/etc/adm" "/opt/socksdeck" "/opt/socksdeck-control-plane" "/var/lib/socksdeck-api" "/var/lib/socksdeck-updater" "/var/log/socksdeck" "/var/log/socksdeck-xray" "/var/log/socksdeck-sing-box" "/var/log/adm" "/var/backups/socksdeck" "/root/.adm" "/root/adm" "/etc/profile.d/socksdeck.sh" "/etc/profile.d/socksdeck-adm.sh" "/etc/cron.d/socksdeck-reboot" "/etc/cron.d/socksdeck-maintenance" "/etc/cron.d/adm-met" "/etc/caddy/socksdeck.Caddyfile")
  local -a removed=() failed=() present_units=()
  printf '\n>> %s\n' "$(sd_t uninstall_title)"
  printf '%s\n' "$(sd_t uninstall_summary)"
  printf '\n%s\n' "$(sd_t uninstall_services)"
  for unit in "${units[@]}"; do
    if command -v systemctl >/dev/null 2>&1 && systemctl cat "$unit" >/dev/null 2>&1; then
      present_units+=("$unit")
      printf '  - %s\n' "$unit"
    fi
  done
  if (( ${#present_units[@]} == 0 )); then printf '  %s\n' "$(sd_t uninstall_none)"; fi
  printf '\n%s\n' "$(sd_t uninstall_files)"
  for f in "${paths[@]}"; do
    if [[ -e "$f" ]]; then printf '  - %s\n' "$f"; fi
  done
  for f in /etc/systemd/system/socksdeck-*.service /etc/systemd/system/socksdeck-*.socket; do
    if [[ -e "$f" ]]; then printf '  - %s\n' "$f"; fi
  done
  printf '  - %s\n' "$(sd_t uninstall_db)"
  if [[ "$PREVIEW" -eq 1 || "$DRY_RUN" -eq 1 ]]; then
    printf '\n%s\n' "$(sd_t uninstall_preview_note)"
    return 0
  fi
  if [[ -r /dev/tty ]]; then
    read -r -p "$(sd_t uninstall_confirm_prompt) ($(sd_t uninstall_confirm_word)): " confirm < /dev/tty || confirm=""
  else
    read -r -p "$(sd_t uninstall_confirm_prompt) ($(sd_t uninstall_confirm_word)): " confirm || confirm=""
  fi
  if [[ "$confirm" != "$(sd_t uninstall_confirm_word)" ]]; then
    printf '%s\n' "$(sd_t uninstall_cancelled)"
    return 0
  fi
  if command -v systemctl >/dev/null 2>&1; then
    for unit in "${units[@]}"; do
      if systemctl cat "$unit" >/dev/null 2>&1; then
        systemctl stop "$unit" >/dev/null 2>&1 || true
        if systemctl disable "$unit" >/dev/null 2>&1; then removed+=("$unit"); else failed+=("$unit"); fi
      fi
    done
  fi
  for f in /etc/systemd/system/socksdeck-*.service /etc/systemd/system/socksdeck-*.socket /etc/systemd/system/socksdeck-*@.service /etc/systemd/system/socksdeck-*@.socket; do
    if [[ -e "$f" ]]; then
      if rm -f "$f"; then removed+=("$f"); else failed+=("$f"); fi
    fi
  done
  if [[ -r /etc/caddy/Caddyfile && -r /etc/caddy/socksdeck.Caddyfile ]]; then
    ts="$(date +%Y%m%d%H%M%S 2>/dev/null || printf '%s' "$$")"
    if cp -a /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.bak-uninstall-${ts}" 2>/dev/null; then
      sed -i '/socksdeck\.Caddyfile/d' /etc/caddy/Caddyfile || true
      if command -v caddy >/dev/null 2>&1 && ! caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
        cp -a "/etc/caddy/Caddyfile.bak-uninstall-${ts}" /etc/caddy/Caddyfile || true
        failed+=("/etc/caddy/Caddyfile (import socksdeck.Caddyfile)")
      else
        rm -f "/etc/caddy/Caddyfile.bak-uninstall-${ts}"
        removed+=("/etc/caddy/Caddyfile (import socksdeck.Caddyfile)")
        systemctl reload caddy >/dev/null 2>&1 || true
      fi
    fi
  fi
  for f in "${paths[@]}"; do
    if [[ -e "$f" ]]; then
      if rm -rf "$f"; then removed+=("$f"); else failed+=("$f"); fi
    fi
  done
  for u in socksdeck-xray socksdeck-sing-box socksdeck-proxy; do
    if id "$u" >/dev/null 2>&1; then
      if userdel "$u" >/dev/null 2>&1; then removed+=("user:${u}"); else failed+=("user:${u}"); fi
    fi
  done
  if command -v psql >/dev/null 2>&1 && command -v su >/dev/null 2>&1; then
    if su postgres -c "psql -tAc \"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='socksdeck';\" >/dev/null 2>&1; psql -c 'DROP DATABASE IF EXISTS socksdeck;' >/dev/null 2>&1; psql -c 'DROP ROLE IF EXISTS socksdeck_api;' >/dev/null 2>&1"; then
      removed+=("$(sd_t uninstall_db)")
    else
      failed+=("$(sd_t uninstall_db)")
    fi
  fi
  if command -v systemctl >/dev/null 2>&1; then systemctl daemon-reload >/dev/null 2>&1 || true; fi
  printf '\n%s\n' "$(sd_t uninstall_removed)"
  for f in "${removed[@]}"; do printf '  - %s\n' "$f"; done
  if (( ${#failed[@]} > 0 )); then
    printf '\n%s\n' "$(sd_t uninstall_failed)"
    for f in "${failed[@]}"; do printf '  - %s\n' "$f"; done
    rc=1
  fi
  printf '\n>> %s\n' "$(sd_t uninstall_done)"
  printf '%s\n' "$(sd_t uninstall_done)" >>/var/log/socksdeck-uninstall.log 2>/dev/null || true
  return "$rc"
}

# ── ADM: helpers de licencia (HMAC‑SHA256 sobre v1|accion|ip|ts|nonce) ─────────
adm_hmac() {  # adm_hmac <accion> <ip> <ts> <nonce>  ->  firma en stdout
  printf 'v1|%s|%s|%s|%s' "$1" "$2" "$3" "$4" \
    | openssl dgst -sha256 -hmac "$ADM_KEY" | awk '{print $NF}'
}

valid_ipv4() {
  local ip="$1" o
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local IFS='.'
  local -a octets=($ip)
  for o in "${octets[@]}"; do
    [[ "$o" =~ ^[0-9]{1,3}$ ]] || return 1
    (( 10#$o >= 0 && 10#$o <= 255 )) || return 1
  done
  return 0
}

adm_net_ip() {  # IP pública por votación mayoritaria (ipify · ifconfig.me · icanhazip)
  local -a hits=()
  local u candidate best="" best_count=0 count hit
  for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com https://ipv4.icanhazip.com; do
    candidate="$(curl -4 -fsS --max-time 8 --no-progress-meter "$u" 2>/dev/null | tr -d '[:space:]' || true)"
    if valid_ipv4 "$candidate"; then
      hits+=("$candidate")
    fi
  done
  (( ${#hits[@]} > 0 )) || return 1
  for hit in "${hits[@]}"; do
    count=0
    for candidate in "${hits[@]}"; do
      if [[ "$candidate" == "$hit" ]]; then count=$((count + 1)); fi
    done
    if (( count > best_count )); then best="$hit"; best_count="$count"; fi
  done
  [[ -n "$best" ]] || return 1
  printf '%s' "$best"
}

adm_license_call() {  # adm_license_call <accion> <salida.json>
  local act="$1" out="$2" ts nonce
  if ! valid_ipv4 "${ADM_IP:-}"; then
    ADM_IP="$(adm_net_ip)" || fail adm_public_ip_detection_failed 3
  fi
  ts="$(date +%s)"
  nonce="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
  ADM_SIG="$(adm_hmac "$act" "$ADM_IP" "$ts" "$nonce")"
  curl -4 -fsS --max-time 30 -o "$out" \
    --data-urlencode "key=$ADM_KEY" \
    --data-urlencode "ip=$ADM_IP" \
    --data-urlencode "ts=$ts" \
    --data-urlencode "nonce=$nonce" \
    --data-urlencode "sig=$ADM_SIG" \
    "$ADM_API/$act" || fail "adm_license_api_unreachable:$act" 3
  grep -Eq '"ok"[[:space:]]*:[[:space:]]*true' "$out" || fail "adm_license_rejected:$act" 3
}

while (($#)); do
  case "$1" in
    --domain) [[ $# -ge 2 ]] || fail domain_required 64; DOMAIN="$2"; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; shift ;;
    --ip) [[ $# -ge 2 ]] || fail ip_required 64; DOMAIN="$2"; shift 2 ;;
    --ip=*) DOMAIN="${1#*=}"; shift ;;
    --profile) [[ $# -ge 2 ]] || fail profile_required 64; PROFILE="$2"; shift 2 ;;
    --profile=*) PROFILE="${1#*=}"; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --preview|--ephemeral) PREVIEW=1; DRY_RUN=1; shift ;;
    --lang) [[ $# -ge 2 ]] || fail lang_required_use_es_en_pt 64; SD_LANG_ARG="$2"; shift 2 ;;
    --lang=*) SD_LANG_ARG="${1#*=}"; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --help|-h) usage; exit 0 ;;
    --adm-key|--key) [[ $# -ge 2 ]] || fail adm_key_required 64; ADM_KEY="$2"; shift 2 ;;
    --adm-key=*|--key=*) ADM_KEY="${1#*=}"; shift ;;
    --no-key) ADM_KEY=""; shift ;;
    --key-file)
      [[ $# -ge 2 ]] || fail key_file_required 64
      [[ -r "$2" && -f "$2" ]] || fail "key_file_not_readable:$2" 64
      ADM_KEY="$(head -n 1 "$2" | tr -d '[:space:]')"
      shift 2 ;;
    --key-file=*)
      key_file="${1#*=}"
      [[ -r "$key_file" && -f "$key_file" ]] || fail "key_file_not_readable:$key_file" 64
      ADM_KEY="$(head -n 1 "$key_file" | tr -d '[:space:]')"
      shift ;;
    --api)
      [[ $# -ge 2 ]] || fail api_required 64
      ADM_API="${2%/}"
      while [[ "$ADM_API" == */ ]]; do ADM_API="${ADM_API%/}"; done
      case "$ADM_API" in
        */v1) ;;
        *) ADM_API="${ADM_API}/v1" ;;
      esac
      shift 2 ;;
    --api=*)
      ADM_API="${1#*=}"
      while [[ "$ADM_API" == */ ]]; do ADM_API="${ADM_API%/}"; done
      case "$ADM_API" in
        */v1) ;;
        *) ADM_API="${ADM_API}/v1" ;;
      esac
      shift ;;
    --socks-port) [[ $# -ge 2 ]] || fail socks_port_required 64; SOCKS_PORT="$2"; shift 2 ;;
    --socks-port=*) SOCKS_PORT="${1#*=}"; shift ;;
    --http-port) [[ $# -ge 2 ]] || fail http_port_required 64; HTTP_PORT="$2"; shift 2 ;;
    --http-port=*) HTTP_PORT="${1#*=}"; shift ;;
    --panel-port) [[ $# -ge 2 ]] || fail panel_port_required 64; PANEL_PORT="$2"; shift 2 ;;
    --panel-port=*) PANEL_PORT="${1#*=}"; shift ;;
    --xray-port) [[ $# -ge 2 ]] || fail xray_port_required 64; XRAY_PORT="$2"; shift 2 ;;
    --xray-port=*) XRAY_PORT="${1#*=}"; shift ;;
    --shadowsocks-port|--ss-port) [[ $# -ge 2 ]] || fail shadowsocks_port_required 64; SHADOWSOCKS_PORT="$2"; shift 2 ;;
    --shadowsocks-port=*|--ss-port=*) SHADOWSOCKS_PORT="${1#*=}"; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --force) FORCE=1; shift ;;
    *) fail "unknown_argument:$1" 64 ;;
  esac
done

# Idioma (primer paso): --lang / SOCKSDECK_LANG / /etc/socksdeck/lang / prompt / LANG.
sd_lang_init "$SD_LANG_ARG" || fail "invalid_lang_use_es_en_pt" 64
sd_prompt_lang
if [[ "$DRY_RUN" -eq 1 ]]; then PREVIEW=1; fi
if [[ "$PREVIEW" -eq 1 ]]; then
  DRY_RUN=1
  SD_LOG_FILE="/tmp/socksdeck-install.log"
  if [[ -z "$TEMP_DIR" ]]; then
    TEMP_DIR="$(mktemp -d /tmp/socksdeck-preview.XXXXXX)" || fail "mktemp_preview_failed" 3
  fi
else
  SD_LOG_FILE="/var/log/socksdeck-install.log"
fi
if [[ "$UNINSTALL" -eq 1 ]]; then
  ui_init
  sd_uninstall
  exit $?
fi

INTERACTIVE=0
if [[ "$NON_INTERACTIVE" -eq 0 && -t 0 ]]; then INTERACTIVE=1; fi

port_valid() {
  local p="$1"
  [[ "$p" =~ ^[1-9][0-9]{3,4}$ ]] || return 1
  (( p >= 1024 && p <= 65535 )) || return 1
  case "$p" in
    80|443|5080|5432) return 1 ;;
  esac
  return 0
}

prompt_port() { # prompt_port <i18n-key> <default> -> stdout
  local key="$1" def="$2" val="" prompt=""
  if [[ "$INTERACTIVE" -eq 1 ]]; then
    prompt="$(sd_t "$key")"
    while true; do
      read -r -p "$(printf "$prompt" "$def")" val || val=""
      val="$(printf '%s' "$val" | tr -d '[:space:]')"
      [[ -n "$val" ]] || val="$def"
      if port_valid "$val"; then printf '%s' "$val"; return 0; fi
      printf '%s\n' "$(sd_t port_invalid)" >&2
    done
  fi
  printf '%s' "$def"
}

# Licencia ADM: opcional. Si no hay clave, se instala en modo gratuito.
if [[ "$DRY_RUN" -eq 0 ]]; then
  if [[ -z "$ADM_KEY" && "$INTERACTIVE" -eq 1 ]]; then
    read -r -p "$(sd_t adm_key_prompt)" ADM_KEY || ADM_KEY=""
    ADM_KEY="$(printf '%s' "$ADM_KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
  fi
  if [[ -n "$ADM_KEY" ]]; then
    ADM_KEY="$(printf '%s' "$ADM_KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
    [[ "$ADM_KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]] || fail adm_key_format_invalid 64
  fi
else
  if [[ -n "$ADM_KEY" ]]; then
    ADM_KEY="$(printf '%s' "$ADM_KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
    [[ "$ADM_KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]] || fail adm_key_format_invalid 64
  fi
fi

if [[ -z "$DOMAIN" && "$INTERACTIVE" -eq 1 ]]; then
  read -r -p "$(sd_t domain_prompt)" DOMAIN || DOMAIN=""
fi
if [[ -z "$PROFILE" ]]; then
  if [[ "$INTERACTIVE" -eq 1 ]]; then
    read -r -p "$(sd_t profile_prompt)" PROFILE || PROFILE=""
    PROFILE="$(printf '%s' "$PROFILE" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
    case "$PROFILE" in
      ""|1|full) PROFILE="full" ;;
      2|lite) PROFILE="lite" ;;
    esac
  else
    PROFILE="full"
  fi
fi
[[ "$PROFILE" == "lite" || "$PROFILE" == "full" ]] || fail "profile_must_be_lite_or_full" 64
# Si no hay dominio, detectar la IP pública real (no la privada de hostname -I)
if [[ -z "$DOMAIN" ]]; then
  DOMAIN="${SOCKSDECK_IP:-}"
  if [[ -z "$DOMAIN" ]]; then
    if command -v curl >/dev/null 2>&1; then
      DOMAIN="$(adm_net_ip || true)"
    fi
  fi
  [[ -n "$DOMAIN" ]] || fail "public_ip_detection_failed_specify_--ip" 64
fi
DOMAIN="$(printf '%s' "$DOMAIN" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
if valid_ipv4 "$DOMAIN"; then
  : # IP directa válida para panel por IP:puerto
elif [[ "$DOMAIN" =~ ^[0-9.]+$ ]]; then
  fail "invalid_ipv4_address" 64
elif [[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ && ${#DOMAIN} -le 253 ]]; then
  : # Dominio FQDN válido
else
  fail "invalid_domain_or_ip" 64
fi

if [[ -z "$SOCKS_PORT" ]]; then
  if [[ "$INTERACTIVE" -eq 1 ]]; then SOCKS_PORT="$(prompt_port socks_port_prompt 1080)"; else SOCKS_PORT=1080; fi
fi
if [[ -z "$HTTP_PORT" ]]; then
  if [[ "$INTERACTIVE" -eq 1 ]]; then HTTP_PORT="$(prompt_port http_port_prompt 3128)"; else HTTP_PORT=3128; fi
fi
if [[ -z "$PANEL_PORT" ]]; then
  if [[ "$INTERACTIVE" -eq 1 ]] && [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    PANEL_PORT="$(prompt_port panel_port_prompt 8080)"
  else
    PANEL_PORT=8080
  fi
fi
if [[ "$PROFILE" == "full" ]]; then
  if [[ -z "$XRAY_PORT" ]]; then
    if [[ "$INTERACTIVE" -eq 1 ]]; then XRAY_PORT="$(prompt_port xray_port_prompt 8443)"; else XRAY_PORT=8443; fi
  fi
  if [[ -z "$SHADOWSOCKS_PORT" ]]; then
    if [[ "$INTERACTIVE" -eq 1 ]]; then SHADOWSOCKS_PORT="$(prompt_port ss_port_prompt 8388)"; else SHADOWSOCKS_PORT=8388; fi
  fi
else
  [[ -n "$XRAY_PORT" ]] || XRAY_PORT=8443
  [[ -n "$SHADOWSOCKS_PORT" ]] || SHADOWSOCKS_PORT=8388
fi
for p in "$SOCKS_PORT" "$HTTP_PORT" "$XRAY_PORT" "$SHADOWSOCKS_PORT"; do
  port_valid "$p" || fail invalid_proxy_or_protocol_port 64
done
if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  port_valid "$PANEL_PORT" || fail invalid_panel_port 64
fi
# Only active listener sockets participate in the duplicate-port check:
# in lite mode Xray/sing-box are not installed, and in domain mode the panel
# is published by Caddy on HTTPS 443 rather than on PANEL_PORT.
ACTIVE_PORTS=("$SOCKS_PORT" "$HTTP_PORT")
if [[ "$PROFILE" == "full" ]]; then
  ACTIVE_PORTS+=("$XRAY_PORT" "$SHADOWSOCKS_PORT")
fi
if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  ACTIVE_PORTS+=("$PANEL_PORT")
fi
seen_ports=" "
for p in "${ACTIVE_PORTS[@]}"; do
  case "$seen_ports" in
    *" $p "*) fail duplicate_listener_ports 64 ;;
  esac
  seen_ports="${seen_ports}${p} "
done

ui_init

for required in   "$ROOT_DIR/database/provisioning/001_create_roles.example.sql"   "$ROOT_DIR/database/migrations/001_stage_1d_operation_security.sql" \
  "$ROOT_DIR/database/migrations/002_runtime_role_grants.sql" \
  "$ROOT_DIR/database/migrations/003_stage_1e_tenant_identity_isolation.sql" \
  "$ROOT_DIR/database/migrations/004_stage_1g_membership_resolution.sql" \
  "$ROOT_DIR/database/migrations/005_stage_1i_node_registry.sql" \
  "$ROOT_DIR/database/migrations/006_stage_1j_enrollment_audit.sql" \
  "$ROOT_DIR/database/migrations/007_stage_1k_agent_enrollment.sql" \
  "$ROOT_DIR/database/migrations/008_stage_1l_signed_agent_heartbeat.sql" \
  "$ROOT_DIR/database/migrations/009_stage_1w_node_telemetry.sql"   "$ROOT_DIR/database/migrations/010_stage_2a_local_auth_bootstrap.sql"   "$ROOT_DIR/database/migrations/011_stage_2b_host_service_management.sql" "$ROOT_DIR/database/migrations/012_stage_2c_3proxy_socks_http.sql" "$ROOT_DIR/database/migrations/013_stage_2d_protocol_clients.sql" "$ROOT_DIR/database/migrations/014_stage_2e_agent_commands.sql" "$ROOT_DIR/database/migrations/015_stage_2e_security_definer_search_path.sql" \
   "$ROOT_DIR/database/migrations/016_stage_3_unified_dashboard.sql" "$ROOT_DIR/deploy/privileged/socksdeck-protocolctl-server.py" "$ROOT_DIR/deploy/systemd/socksdeck-protocolctl.socket" "$ROOT_DIR/deploy/systemd/socksdeck-protocolctl@.service.example" "$ROOT_DIR/deploy/installer/linux/install-protocol-engines.sh" "$ROOT_DIR/deploy/systemd/socksdeck-xray.service.example" "$ROOT_DIR/deploy/systemd/socksdeck-sing-box.service.example" "$ROOT_DIR/deploy/privileged/socksdeck-proxyctl-server.py" "$ROOT_DIR/deploy/systemd/socksdeck-proxyctl.socket" "$ROOT_DIR/deploy/systemd/socksdeck-proxyctl@.service.example" "$ROOT_DIR/deploy/systemd/socksdeck-3proxy.service.example"   "$ROOT_DIR/deploy/privileged/socksdeck-hostctl-server.py"   "$ROOT_DIR/deploy/privileged/managed-services.allowlist.example"   "$ROOT_DIR/deploy/systemd/socksdeck-hostctl.socket"   "$ROOT_DIR/deploy/systemd/socksdeck-hostctl@.service.example"   "$ROOT_DIR/deploy/installer/linux/install-control-plane.sh" "$ROOT_DIR/deploy/installer/linux/socksdeck-update.sh" "$ROOT_DIR/deploy/installer/linux/socksdeck-adm-menu.sh" "$ROOT_DIR/deploy/systemd/socksdeck-api.service.example" "$ROOT_DIR/deploy/installer/linux/lib/socksdeck-i18n.sh" "$ROOT_DIR/deploy/installer/linux/lib/socksdeck-ui.sh"; do
  [[ -f "$required" ]] || fail "release_bundle_incomplete:$required" 2
done

# Autoload: los módulos del autoscript VIP-Autoscript deben estar en el bundle.
for f in "$ROOT_DIR"/scripts/autoscript/*.sh "$ROOT_DIR"/scripts/autoscript/socksdeck-adm; do
  [[ -f "$f" ]] || fail "release_bundle_incomplete:$f" 2
done

ui_step "Detectando plataforma y arquitectura"
PLATFORM_OUTPUT="$(sh "$SCRIPT_DIR/detect-platform.sh")" || fail "unsupported_linux_platform_or_architecture" 2
printf '%s\n' "$PLATFORM_OUTPUT"
printf '%s\n' "$PLATFORM_OUTPUT" | grep -Eq '^validation_candidate=true$' || fail "platform_not_validated_for_install" 2
DISTRO="$(printf '%s\n' "$PLATFORM_OUTPUT" | sed -n 's/^distro_id=//p')"
case "$DISTRO" in ubuntu|debian) ;; *) fail "standalone_installer_supports_debian_and_ubuntu_only" 2 ;; esac
ui_ok "Plataforma validada: $DISTRO"

ui_step "Verificando recursos del host"
RESOURCE_OUTPUT="$(sh "$SCRIPT_DIR/check-resources.sh" "control-plane-$PROFILE")" || fail "host_resource_preflight_failed" 2
# Parsear salida de check-resources.sh y mostrarla como tabla visual con estados.
eval "$(printf '%s\n' "$RESOURCE_OUTPUT" | while IFS='=' read -r k v; do
  case "$k" in
    total_memory_mb|required_total_memory_mb|total_memory_ok|available_memory_mb|required_available_memory_mb|available_memory_ok|cpu_count|required_cpu|cpu_ok|root_available_disk_mb|required_disk_mb|disk_ok|status)
      printf '%s=%q\n' "$k" "$v" ;;
  esac
done)"
ui_res_row() {
  if declare -F sdu_row >/dev/null 2>&1; then
    sdu_row "$@"
  else
    printf '  %-24s : %s\n' "$1" "$2"
  fi
}
printf '  %s\n' "$(sd_t step_resources)"
printf '  %s%s%s\n' "${SDU_CYAN:-}" "========================================  ${SDU_RESET:-}" 2>/dev/null || true
ui_res_row "CPU" "$cpu_count / $required_cpu requerido" "$cpu_ok"
ui_res_row "RAM total" "$total_memory_mb MB / $required_total_memory_mb MB" "$total_memory_ok"
ui_res_row "RAM disponible" "$available_memory_mb MB / $required_available_memory_mb MB" "$available_memory_ok"
ui_res_row "Discos raíz" "$root_available_disk_mb MB / $required_disk_mb MB" "$disk_ok"
if [[ "${status:-}" != "resource_recommendations_met" ]]; then
  ui_warn "$(sd_t resource_warning)"
  if [[ "$INTERACTIVE" -eq 1 && "$FORCE" -eq 0 ]]; then
    if ! ui_confirm "$(sd_t resource_continue_prompt)" "no"; then
      fail "host_resource_preflight_failed_low" 5
    fi
  else
    ui_note "Continuando: los mínimos de recursos son recomendaciones, no bloqueos."
  fi
fi
ui_ok "Recursos del host verificados"
ui_step "Verificando disponibilidad de puertos"
PORTS=("tcp:$SOCKS_PORT" "tcp:$HTTP_PORT")
if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then PORTS+=("tcp:$PANEL_PORT"); fi
if [[ "$PROFILE" == "full" ]]; then PORTS+=("tcp:$XRAY_PORT" "tcp:$SHADOWSOCKS_PORT" "udp:$SHADOWSOCKS_PORT"); fi

# check-ports.sh devuelve status=port_conflict y lista los puertos ocupados;
# si hay conflicto, pedimos al usuario qué hacer (auto-puerto / aceptar / abortar).
PORT_OUTPUT="$(sh "$SCRIPT_DIR/check-ports.sh" "${PORTS[@]}")" || {
  if [[ "$NON_INTERACTIVE" -eq 1 && "$FORCE" -eq 0 ]]; then
    fail "required_port_conflict_or_inventory_error" 2
  fi
  printf '%s\n' "$PORT_OUTPUT"
  ui_warn "$(sd_t port_conflict_detected)"
  if [[ "$NON_INTERACTIVE" -eq 0 ]]; then
    if ui_confirm "$(sd_t port_conflict_continue)" "no"; then
      ui_note "$(sd_t port_will_continue)"
    else
      fail "required_port_conflict_or_inventory_error" 2
    fi
  fi
}
printf '%s\n' "$PORT_OUTPUT"
ui_ok "Puertos disponibles"

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'plan=profile=%s\nplan=install_postgresql=yes\nplan=install_caddy=yes\nplan=apply_migrations=001-016\n' "$PROFILE"
  if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    PANEL_URL="http://${DOMAIN}:${PANEL_PORT}"
  else
    PANEL_URL="https://${DOMAIN}"
  fi
  printf 'plan=configure_local_auth=yes\nplan=authentication=local_cookie_session\nplan=host_service_executor=yes\nplan=proxy_executor=yes\nplan=install_3proxy=yes\nplan=install_api_panel=yes\nplan=panel_port=%s\nplan=https=%s\n' "$PANEL_PORT" "$PANEL_URL"
  if [[ "$PROFILE" == "full" ]]; then
    printf 'plan=install_xray_core=yes\nplan=install_sing_box=yes\nplan=protocol_config_manager=yes\nplan=xray_vless_port=%s\nplan=sing_box_shadowsocks_port=%s\n' "$XRAY_PORT" "$SHADOWSOCKS_PORT"
  else
    printf 'plan=install_xray_core=no\nplan=install_sing_box=no\nplan=protocol_config_manager=no\n'
  fi
  printf 'plan=start_api=yes\nplan=start_socks5_port=%s\nplan=start_http_connect_port=%s\nplan=change_firewall=no\nplan=deploy_to_external_vps=no\n' "$SOCKS_PORT" "$HTTP_PORT"
  if [[ "$PREVIEW" -eq 1 ]]; then ui_note "$(sd_t preview_menu_hint)"; fi
  exit 0
fi

[[ -x "$ROOT_DIR/SocksDeck.Api" && -d "$ROOT_DIR/wwwroot" ]] || \
  fail "run_install_sh_from_the_published_SocksDeck_ControlPlane_release_bundle" 2

[[ "$EUID" -eq 0 ]] || fail root_required 77
command -v systemctl >/dev/null 2>&1 || fail systemctl_missing 3
[[ -d /run/systemd/system ]] || fail systemd_not_active 3
systemctl is-system-running >/dev/null 2>&1 || {
  state="$(systemctl is-system-running 2>/dev/null || true)"
  [[ "$state" == degraded ]] || fail systemd_not_running 3
}
systemctl is-active --quiet postgresql && fail "existing_postgresql_service_active_refusing_to_modify_it" 4
if dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' 2>/dev/null | awk '$1 ~ /^ii/ && ($2 == "postgresql" || $2 == "postgresql-common" || $2 ~ /^postgresql-[0-9]+(:.*)?$/) { found=1 } END { exit !found }'; then
  fail "existing_postgresql_packages_detected_refusing_to_reconfigure_them" 4
fi
if command -v pg_lsclusters >/dev/null 2>&1; then
  EXISTING_CLUSTERS="$(pg_lsclusters --no-header)"
  [[ -z "$EXISTING_CLUSTERS" ]] || fail "existing_postgresql_cluster_detected_refusing_to_modify_it" 4
fi

for package in caddy 3proxy; do
  if dpkg-query -W -f='${Status}' "$package" 2>/dev/null | grep -q 'install ok installed'; then
    fail "preexisting_package_refusing_to_reconfigure:$package" 4
  fi
done
for path in /etc/apt/sources.list.d/caddy-stable.list \
            /usr/share/keyrings/caddy-stable-archive-keyring.gpg \
            /etc/apt/sources.list.d/3proxy.sources \
            /usr/share/keyrings/3proxy.asc; do
  [[ ! -e "$path" ]] || fail "preexisting_repository_configuration_refusing_to_overwrite:$path" 4
done
for binary in caddy 3proxy 3proxy_crypt; do
  if command -v "$binary" >/dev/null 2>&1; then
    fail "preexisting_binary_refusing_to_overwrite:$binary" 4
  fi
done
[[ ! -e /etc/socksdeck && ! -e /etc/systemd/system/socksdeck-api.service ]] ||   fail "socksdeck_installation_already_exists_refusing_to_overwrite_manual_recovery_required" 4
[[ ! -e /etc/socksdeck-proxy ]] || fail "preexisting_socksdeck_proxy_configuration_refusing_to_modify_it" 4
ACCOUNTS=(socksdeck-proxy)
if [[ "$PROFILE" == "full" ]]; then ACCOUNTS+=(socksdeck-xray socksdeck-sing-box); fi
for account in "${ACCOUNTS[@]}"; do
  if getent passwd "$account" >/dev/null 2>&1; then
    fail "preexisting_service_account_refusing_to_reuse_it:$account" 4
  fi
  if getent group "$account" >/dev/null 2>&1; then
    fail "preexisting_service_group_refusing_to_reuse_it:$account" 4
  fi
done
for path in /etc/socksdeck-proxy /etc/socksdeck-xray /etc/socksdeck-sing-box \
            /etc/systemd/system/socksdeck-api.service \
            /etc/systemd/system/socksdeck-hostctl.socket \
            /etc/systemd/system/socksdeck-hostctl@.service \
            /etc/systemd/system/socksdeck-proxyctl.socket \
            /etc/systemd/system/socksdeck-proxyctl@.service \
            /etc/systemd/system/socksdeck-protocolctl.socket \
            /etc/systemd/system/socksdeck-protocolctl@.service \
            /etc/systemd/system/socksdeck-3proxy.service \
            /etc/systemd/system/socksdeck-xray.service \
            /etc/systemd/system/socksdeck-sing-box.service \
            /usr/local/libexec/socksdeck-hostctl-server.py \
            /usr/local/libexec/socksdeck-proxyctl-server.py \
            /usr/local/libexec/socksdeck-protocolctl-server.py \
            /usr/local/sbin/socksdeck-update \
            /usr/local/sbin/socksdeck-adm; do
  [[ ! -e "$path" ]] || fail "preexisting_proxy_engine_path_refusing_to_modify_it:$path" 4
done

TEMP_DIR="$(mktemp -d /root/socksdeck-install.XXXXXX)"
chmod 0700 "$TEMP_DIR"

export DEBIAN_FRONTEND=noninteractive
for unit in 3proxy.service socksdeck-3proxy.service; do
  if systemctl is-active --quiet "$unit"; then
    fail "existing_proxy_service_active_refusing_to_modify_it:$unit" 4
  fi
  if [[ "$unit" == "3proxy.service" ]] && systemctl is-enabled --quiet "$unit"; then
    fail "existing_vendor_3proxy_service_enabled_refusing_to_modify_it" 4
  fi
done
# ── ADM: puerta de licencia firmada (activación contra la oficina) ──────────
# Se ejecuta ANTES de tocar APT: una clave ausente, inválida, vencida o sin
# cupo detiene la instalación sin modificar paquetes ni servicios del host.
if [[ -n "$ADM_KEY" ]]; then
  for dep in curl openssl od date awk; do
    command -v "$dep" >/dev/null 2>&1 || fail "missing_license_dependency:$dep" 3
  done
  ui_step "Validando licencia ADM contra la oficina de licencias"
  install -d -o root -g root -m 0700 /root/.adm
  ADM_ACTIVATE_OUT="$TEMP_DIR/adm-activate.json"
  if valid_ipv4 "$DOMAIN"; then ADM_IP="$DOMAIN"; fi
  adm_license_call activate "$ADM_ACTIVATE_OUT"
  umask 077
  printf '%s\n' "$ADM_KEY" > /root/.adm/key
  printf '{"api":"%s","key":"%s","ip":"%s","activada":"%s"}\n' \
    "$ADM_API" "$ADM_KEY" "$ADM_IP" "$(date -u +%FT%TZ)" > /root/.adm/estado.json
  date -u +%FT%TZ > /root/.adm/ultimo-hb
  umask 022
  LICENSE_READY=1
  ui_ok "Licencia ADM activada para $ADM_IP"
else
  ui_note "Modo gratuito activado: sin clave de licencia ADM."
fi

ui_step "Actualizando repositorios APT"
sd_run_timed "$(sd_t step_apt_update)" apt-get update
# Toolchain completo: utilidades de red/diagnóstico, compilación y base de datos.
# No se instalan ni caddy ni 3proxy aquí: el preflight rechaza paquetes preexistentes.
sd_run_timed "$(sd_t step_deps_core)" apt-get install -y \
  ca-certificates curl wget gnupg openssl jq unzip qrencode dnsutils iproute2 lsof cron bash-completion sudo
sd_run_timed "$(sd_t step_deps_build)" apt-get install -y \
  build-essential pkg-config libssl-dev zlib1g-dev libpcre2-dev python3 python3-venv
sd_run_timed "$(sd_t step_deps_db)" apt-get install -y postgresql postgresql-client
ui_step "Instalando dependencias base (PostgreSQL, curl, openssl)"
ui_ok "Dependencias base instaladas"
DB_PASSWORD="$(openssl rand -hex 32)"
[[ "$DB_PASSWORD" =~ ^[a-f0-9]{64}$ ]] || fail database_secret_generation_failed 3

# Install Caddy from its maintained upstream Debian repository.
ui_step "Instalando Caddy (HTTPS)"
apt-get install -y debian-keyring debian-archive-keyring apt-transport-https
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' |
  gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' |
  tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
sd_run_timed "$(sd_t step_apt_update)" apt-get update
sd_run_timed "$(sd_t step_caddy)" apt-get install -y caddy
ui_ok "Caddy instalado"

ui_step "Instalando 3proxy (BLAKE2b-crypt)"
# 3proxy >= 1.0.6 is required for the BLAKE2b-crypt ($3$) password format.
# The signed upstream APT "current" channel links glibc >= 2.34 and libssl3;
# older LTS hosts (e.g. Ubuntu 20.04 with glibc 2.31 / OpenSSL 1.1.1) build
# the signed 1.0.6 source release instead.
curl -fsSL https://3proxy.org/repo/3proxy-release-key.asc \
  -o /usr/share/keyrings/3proxy.asc
GLIBC_VERSION="$(ldd --version 2>/dev/null | awk 'NR==1 {print $NF}')"
THREEPROXY_APT_COMPAT=1
if ! dpkg --compare-versions "${GLIBC_VERSION:-0}" ge "2.34" ||
   ! ldconfig -p 2>/dev/null | grep -q 'libssl\.so\.3'; then
  THREEPROXY_APT_COMPAT=0
fi
if (( THREEPROXY_APT_COMPAT )); then
  cat > /etc/apt/sources.list.d/3proxy.sources <<'EOF'
Types: deb
URIs: https://3proxy.org/repo/deb
Suites: current
Components: main
Signed-By: /usr/share/keyrings/3proxy.asc
EOF
  apt-get update
  apt-get install -y 3proxy
  THREEPROXY_VERSION="$(dpkg-query -W -f='${Version}' 3proxy 2>/dev/null || true)"
else
  ui_note "3proxy APT requiere glibc>=2.34/libssl3; compilando 3proxy 1.0.6 desde fuente firmada"
  rm -f /etc/apt/sources.list.d/3proxy.sources
  apt-get install -y build-essential libssl-dev libpcre2-dev zlib1g-dev pkg-config
  SD_3PROXY_VERSION="1.0.6"
  SD_3PROXY_TARBALL="$TEMP_DIR/3proxy-$SD_3PROXY_VERSION.tar.gz"
  SD_3PROXY_SIG="$SD_3PROXY_TARBALL.asc"
  SD_3PROXY_SUMS="$TEMP_DIR/3proxy-SHA256SUMS-src"
  SD_3PROXY_BASE="https://github.com/3proxy/3proxy/releases/download/$SD_3PROXY_VERSION"
  curl --fail --location --retry 3 --retry-all-errors "$SD_3PROXY_BASE/3proxy-$SD_3PROXY_VERSION.tar.gz" -o "$SD_3PROXY_TARBALL"
  curl --fail --location --retry 3 --retry-all-errors "$SD_3PROXY_BASE/3proxy-$SD_3PROXY_VERSION.tar.gz.asc" -o "$SD_3PROXY_SIG"
  curl --fail --location --retry 3 --retry-all-errors "$SD_3PROXY_BASE/SHA256SUMS-src" -o "$SD_3PROXY_SUMS"
  SD_3PROXY_GPGHOME="$TEMP_DIR/3proxy-gpg"
  install -d -m 0700 "$SD_3PROXY_GPGHOME"
  gpg --homedir "$SD_3PROXY_GPGHOME" --batch --import /usr/share/keyrings/3proxy.asc >/dev/null 2>&1
  gpg --homedir "$SD_3PROXY_GPGHOME" --batch --verify "$SD_3PROXY_SIG" "$SD_3PROXY_TARBALL" >/dev/null 2>&1 || \
    fail "3proxy_source_signature_verification_failed" 3
  (cd "$TEMP_DIR" && sha256sum -c --ignore-missing "$(basename "$SD_3PROXY_SUMS")") >/dev/null || \
    fail "3proxy_source_checksum_mismatch" 3
  tar -xzf "$SD_3PROXY_TARBALL" -C "$TEMP_DIR"
  (
    cd "$TEMP_DIR/3proxy-$SD_3PROXY_VERSION"
    make -f Makefile.Linux >/dev/null
    make -f Makefile.Linux install-bin prefix=/usr exec_prefix=/usr >/dev/null
  ) || fail "3proxy_source_build_failed" 3
  THREEPROXY_VERSION="$SD_3PROXY_VERSION"
fi
dpkg --compare-versions "$THREEPROXY_VERSION" ge "1.0.6" || \
  fail "3proxy_1.0.6_or_newer_required_for_BLAKE2b_password_hashes" 3
ARCH="$(printf '%s\n' "$PLATFORM_OUTPUT" | sed -n 's/^architecture=//p')"
if [[ "$PROFILE" == "full" ]]; then
  bash "$SCRIPT_DIR/install-protocol-engines.sh" "$ARCH"
fi
ui_ok "3proxy instalado"

THREEPROXY_BIN="$(command -v 3proxy || true)"
THREEPROXY_CRYPT="$(command -v 3proxy_crypt || true)"
[[ -x "$THREEPROXY_BIN" && -x "$THREEPROXY_CRYPT" ]] || fail "3proxy_tools_missing" 3
if systemctl list-unit-files --no-legend 2>/dev/null | awk '{print $1}' | grep -Fxq '3proxy.service'; then
  if systemctl is-active --quiet 3proxy.service; then
    fail "vendor_3proxy_service_started_during_package_install_refusing_to_stop_it" 4
  fi
  if systemctl is-enabled --quiet 3proxy.service; then
    fail "vendor_3proxy_service_enabled_during_package_install_refusing_to_disable_it" 4
  fi
fi

# Locate the package-created PostgreSQL cluster. Existing active clusters are refused above.
ui_step "Configurando PostgreSQL local con TLS"
systemctl enable --now postgresql
command -v pg_lsclusters >/dev/null 2>&1 || fail pg_lsclusters_missing 3
read -r PG_VERSION PG_CLUSTER PG_PORT PG_DATA < <(pg_lsclusters --no-header | awk '$4 == "online" { print $1, $2, $3, $6; exit }')
[[ -n "$PG_VERSION" && -n "$PG_CLUSTER" && -n "$PG_PORT" && -n "$PG_DATA" && -d "$PG_DATA" ]] || fail "no_online_postgresql_cluster" 3
PG_CONF="/etc/postgresql/$PG_VERSION/$PG_CLUSTER/postgresql.conf"
PG_HBA="/etc/postgresql/$PG_VERSION/$PG_CLUSTER/pg_hba.conf"
[[ -f "$PG_CONF" && -f "$PG_HBA" ]] || fail postgresql_cluster_configuration_missing 3

# Generate a private local CA and a TLS server certificate with localhost SANs.
openssl req -x509 -newkey rsa:4096 -nodes -sha256 -days 3650 \
  -subj "/CN=SocksDeck Local PostgreSQL CA" \
  -keyout "$TEMP_DIR/postgres-ca.key" -out "$TEMP_DIR/postgres-ca.crt" >/dev/null 2>&1
cat > "$TEMP_DIR/postgres-server.cnf" <<'EOF'
[req]
prompt = no
distinguished_name = dn
req_extensions = v3_req
[dn]
CN = localhost
[v3_req]
subjectAltName = @alt_names
extendedKeyUsage = serverAuth
keyUsage = critical, digitalSignature, keyEncipherment
[alt_names]
DNS.1 = localhost
IP.1 = 127.0.0.1
IP.2 = ::1
EOF
openssl req -new -newkey rsa:3072 -nodes -sha256 \
  -keyout "$TEMP_DIR/postgres-server.key" \
  -out "$TEMP_DIR/postgres-server.csr" \
  -config "$TEMP_DIR/postgres-server.cnf" >/dev/null 2>&1
openssl x509 -req -in "$TEMP_DIR/postgres-server.csr" \
  -CA "$TEMP_DIR/postgres-ca.crt" -CAkey "$TEMP_DIR/postgres-ca.key" -CAcreateserial \
  -out "$TEMP_DIR/postgres-server.crt" -days 825 -sha256 \
  -extfile "$TEMP_DIR/postgres-server.cnf" -extensions v3_req >/dev/null 2>&1

install -o root -g root -m 0600 "$TEMP_DIR/postgres-ca.key" /etc/ssl/private/socksdeck-postgres-ca.key
install -o root -g root -m 0644 "$TEMP_DIR/postgres-ca.crt" /etc/ssl/certs/socksdeck-postgres-ca.crt
install -o postgres -g postgres -m 0600 "$TEMP_DIR/postgres-server.key" "$PG_DATA/socksdeck-server.key"
install -o postgres -g postgres -m 0644 "$TEMP_DIR/postgres-server.crt" "$PG_DATA/socksdeck-server.crt"

set_pg_setting() {
  local key="$1" value="$2" file="$3"
  if grep -Eq "^[#[:space:]]*${key}[[:space:]]*=" "$file"; then
    sed -i -E "s|^[#[:space:]]*${key}[[:space:]]*=.*|${key} = ${value}|" "$file"
  else
    printf '\n%s = %s\n' "$key" "$value" >> "$file"
  fi
}
cp -a "$PG_CONF" "$PG_CONF.socksdeck-backup"
cp -a "$PG_HBA" "$PG_HBA.socksdeck-backup"
set_pg_setting ssl on "$PG_CONF"
set_pg_setting ssl_cert_file "'$PG_DATA/socksdeck-server.crt'" "$PG_CONF"
set_pg_setting ssl_key_file "'$PG_DATA/socksdeck-server.key'" "$PG_CONF"
set_pg_setting ssl_min_protocol_version "'TLSv1.2'" "$PG_CONF"
set_pg_setting password_encryption "'scram-sha-256'" "$PG_CONF"
set_pg_setting listen_addresses "'127.0.0.1,::1'" "$PG_CONF"
if [[ "$PROFILE" == "lite" ]]; then
  set_pg_setting shared_buffers "64MB" "$PG_CONF"
  set_pg_setting effective_cache_size "192MB" "$PG_CONF"
  set_pg_setting work_mem "2MB" "$PG_CONF"
  set_pg_setting maintenance_work_mem "16MB" "$PG_CONF"
  set_pg_setting autovacuum_work_mem "16MB" "$PG_CONF"
  set_pg_setting max_connections "10" "$PG_CONF"
  set_pg_setting autovacuum_max_workers "1" "$PG_CONF"
  set_pg_setting autovacuum_naptime "60s" "$PG_CONF"
  set_pg_setting temp_file_limit "128MB" "$PG_CONF"
  set_pg_setting max_worker_processes "2" "$PG_CONF"
  set_pg_setting max_parallel_workers "0" "$PG_CONF"
  set_pg_setting max_parallel_workers_per_gather "0" "$PG_CONF"
  set_pg_setting max_parallel_maintenance_workers "0" "$PG_CONF"
  set_pg_setting wal_buffers "4MB" "$PG_CONF"
  set_pg_setting min_wal_size "80MB" "$PG_CONF"
  set_pg_setting max_wal_size "256MB" "$PG_CONF"
  set_pg_setting jit "off" "$PG_CONF"
  set_pg_setting huge_pages "off" "$PG_CONF"
fi

if ! grep -q '^# SOCKSDECK LOCAL DATABASE BEGIN$' "$PG_HBA"; then
  {
    printf '%s\n' '# SOCKSDECK LOCAL DATABASE BEGIN'
    printf 'hostssl socksdeck socksdeck_api 127.0.0.1/32 scram-sha-256\n'
    printf 'hostnossl socksdeck socksdeck_api 127.0.0.1/32 reject\n'
    printf 'hostssl socksdeck socksdeck_api ::1/128 scram-sha-256\n'
    printf 'hostnossl socksdeck socksdeck_api ::1/128 reject\n'
    printf '%s\n' '# SOCKSDECK LOCAL DATABASE END'
    cat "$PG_HBA"
  } > "$TEMP_DIR/pg_hba.conf"
  install -o postgres -g postgres -m 0640 "$TEMP_DIR/pg_hba.conf" "$PG_HBA"
fi

systemctl restart postgresql
for attempt in {1..30}; do
  if pg_isready -h 127.0.0.1 -p "$PG_PORT" >/dev/null 2>&1; then break; fi
  sleep 2
done
pg_isready -h 127.0.0.1 -p "$PG_PORT" >/dev/null 2>&1 || fail postgresql_not_ready 3

# Create an isolated database and narrowly separated runtime/migration roles.
DB_EXISTS="$(runuser -u postgres -- psql -p "$PG_PORT" -d postgres -Atqc "SELECT 1 FROM pg_database WHERE datname='socksdeck';")"
[[ -z "$DB_EXISTS" ]] || fail "database_socksdeck_already_exists_refusing_to_overwrite" 4
runuser -u postgres -- createdb -p "$PG_PORT" --owner=postgres socksdeck
runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
  -f "$ROOT_DIR/database/provisioning/001_create_roles.example.sql"
runuser -u postgres -- psql -p "$PG_PORT" -d postgres -v ON_ERROR_STOP=1 \
  -c "ALTER DATABASE socksdeck OWNER TO socksdeck_migrator;" \
  -c "REVOKE CONNECT ON DATABASE socksdeck FROM PUBLIC;" \
  -c "GRANT CONNECT ON DATABASE socksdeck TO socksdeck_runtime, socksdeck_migrator;"
# psql does not interpolate variables in -c SQL strings. Write the generated
# hexadecimal secret to a root-only SQL file and apply it through -f instead;
# this avoids both a broken password assignment and exposing it in argv.
DB_PASSWORD_SQL="$TEMP_DIR/set-api-password.sql"
printf "ALTER ROLE socksdeck_api WITH LOGIN PASSWORD '%s';\\n" "$DB_PASSWORD" > "$DB_PASSWORD_SQL"
chmod 0600 "$DB_PASSWORD_SQL"
runuser -u postgres -- psql -p "$PG_PORT" -d postgres -v ON_ERROR_STOP=1 \
  -f "$DB_PASSWORD_SQL"
rm -f "$DB_PASSWORD_SQL"

MIGRATIONS=(
  001_stage_1d_operation_security.sql
  002_runtime_role_grants.sql
  003_stage_1e_tenant_identity_isolation.sql
  004_stage_1g_membership_resolution.sql
  005_stage_1i_node_registry.sql
  006_stage_1j_enrollment_audit.sql
  007_stage_1k_agent_enrollment.sql
  008_stage_1l_signed_agent_heartbeat.sql
  009_stage_1w_node_telemetry.sql
  010_stage_2a_local_auth_bootstrap.sql
  011_stage_2b_host_service_management.sql
  012_stage_2c_3proxy_socks_http.sql
  013_stage_2d_protocol_clients.sql
  014_stage_2e_agent_commands.sql
  015_stage_2e_security_definer_search_path.sql
  016_stage_3_unified_dashboard.sql
)
ui_step "Aplicando migraciones 001-016"
for migration in "${MIGRATIONS[@]}"; do
  migration_path="$ROOT_DIR/database/migrations/$migration"
  [[ -f "$migration_path" ]] || fail "missing_migration:$migration" 2
  printf 'Applying migration %s\n' "$migration"
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 -1 \
    -c 'SET ROLE socksdeck_migrator' -f "$migration_path"
done
ui_ok "Migraciones aplicadas"
install -d -o root -g root -m 0700 /var/lib/socksdeck-updater
printf '016\n' > /var/lib/socksdeck-updater/schema-version
chmod 0644 /var/lib/socksdeck-updater/schema-version

CONNECTION_STRING="Host=127.0.0.1;Port=$PG_PORT;Database=socksdeck;Username=socksdeck_api;Password=$DB_PASSWORD;Ssl Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt;Timeout=15;Command Timeout=30"
ALLOW_HTTP_ENV=""
if valid_ipv4 "$DOMAIN"; then
  # Direct HTTP panel at http://PUBLIC_IP:PANEL_PORT: browsers reject Secure
  # __Host- cookies on plain HTTP, so switch to host-agnostic SameAsRequest cookies.
  ALLOW_HTTP_ENV='SocksDeck__Security__AllowHttp="true"'
fi
cat > "$TEMP_DIR/control-plane.env" <<EOF
SocksDeck__Database__ConnectionString="$CONNECTION_STRING"
SocksDeck__DataProtection__KeysDirectory=/var/lib/socksdeck-api/keys
SocksDeck__PublicHost="$DOMAIN"
${ALLOW_HTTP_ENV}
SocksDeck__Proxy__SocksPort="$SOCKS_PORT"
SocksDeck__Proxy__HttpPort="$HTTP_PORT"
SocksDeck__ProtocolEngines__XrayPort="$XRAY_PORT"
SocksDeck__ProtocolEngines__SingBoxPort="$SHADOWSOCKS_PORT"
EOF
chmod 0600 "$TEMP_DIR/control-plane.env"

ui_step "Desplegando API/panel (despliegue atómico)"
bash "$SCRIPT_DIR/install-control-plane.sh" \
  --payload "$ROOT_DIR" \
  --env-file "$TEMP_DIR/control-plane.env" \
  --postgres-root-cert "$TEMP_DIR/postgres-ca.crt"
ui_ok "API/panel desplegado"
if [[ "$PROFILE" == "lite" ]]; then
  install -d -o root -g root -m 0755 /etc/systemd/system/socksdeck-api.service.d
  cat > /etc/systemd/system/socksdeck-api.service.d/10-lite-memory.conf <<'EOF'
[Service]
Environment=DOTNET_gcServer=0
Environment=DOTNET_GCConserveMemory=9
EOF
  chmod 0644 /etc/systemd/system/socksdeck-api.service.d/10-lite-memory.conf
fi

# Install the root-owned, per-request executor. It accepts only JSON operations
# for the root-owned allowlist and invokes fixed systemctl argument vectors.
install -d -o root -g root -m 0755 /usr/local/libexec
install -o root -g root -m 0755 "$ROOT_DIR/deploy/privileged/socksdeck-hostctl-server.py" \
  /usr/local/libexec/socksdeck-hostctl-server.py
install -d -o root -g root -m 0755 /etc/socksdeck
printf '%s\n' "${SD_LANG:-es}" > /etc/socksdeck/lang
chmod 0644 /etc/socksdeck/lang
install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-hostctl.socket" \
  /etc/systemd/system/socksdeck-hostctl.socket
install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-hostctl@.service.example" \
  /etc/systemd/system/socksdeck-hostctl@.service

# Install the 3proxy engine under a dedicated unprivileged account. Its
# credential file is root-owned and readable only by that service account.
useradd --system --user-group --no-create-home --home-dir /nonexistent \
  --shell /usr/sbin/nologin socksdeck-proxy
install -d -o root -g socksdeck-proxy -m 0750 /etc/socksdeck-proxy
install -d -o socksdeck-proxy -g socksdeck-proxy -m 0750 /var/log/socksdeck
sed "s|/usr/bin/3proxy|$THREEPROXY_BIN|" \
  "$ROOT_DIR/deploy/systemd/socksdeck-3proxy.service.example" \
  > /etc/systemd/system/socksdeck-3proxy.service
chown root:root /etc/systemd/system/socksdeck-3proxy.service
chmod 0644 /etc/systemd/system/socksdeck-3proxy.service
if [[ "$PROFILE" == "full" ]]; then
  install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-xray.service.example" /etc/systemd/system/socksdeck-xray.service
  install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-sing-box.service.example" /etc/systemd/system/socksdeck-sing-box.service
  install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-protocolctl.socket" /etc/systemd/system/socksdeck-protocolctl.socket
  install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-protocolctl@.service.example" /etc/systemd/system/socksdeck-protocolctl@.service
fi

install -o root -g root -m 0755 "$ROOT_DIR/deploy/privileged/socksdeck-proxyctl-server.py" \
  /usr/local/libexec/socksdeck-proxyctl-server.py
install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-proxyctl.socket" \
  /etc/systemd/system/socksdeck-proxyctl.socket
install -o root -g root -m 0644 "$ROOT_DIR/deploy/systemd/socksdeck-proxyctl@.service.example" \
  /etc/systemd/system/socksdeck-proxyctl@.service
if [[ "$PROFILE" == "full" ]]; then
  install -o root -g root -m 0755 "$ROOT_DIR/deploy/privileged/socksdeck-protocolctl-server.py" /usr/local/libexec/socksdeck-protocolctl-server.py
fi

# Add a separate Caddy site file and preserve the existing main configuration.
install -d -o root -g caddy -m 0750 /etc/caddy
CADDY_MAIN="/etc/caddy/Caddyfile"
[[ -f "$CADDY_MAIN" ]] || install -o root -g caddy -m 0644 /dev/null "$CADDY_MAIN"
cp -a "$CADDY_MAIN" "$CADDY_MAIN.socksdeck-backup"
if valid_ipv4 "$DOMAIN"; then
  # IP mode: listen on all interfaces so NAT/public-IP cloud VPS work.
  CADDY_ADDR=":${PANEL_PORT}"
else
  CADDY_ADDR="${DOMAIN}"
fi
cat > /etc/caddy/socksdeck.Caddyfile <<EOF
${CADDY_ADDR} {
    encode zstd gzip
    reverse_proxy 127.0.0.1:5080
}
EOF
chown root:caddy /etc/caddy/socksdeck.Caddyfile
chmod 0644 /etc/caddy/socksdeck.Caddyfile
if ! grep -Fq 'import /etc/caddy/socksdeck.Caddyfile' "$CADDY_MAIN"; then
  printf '\nimport /etc/caddy/socksdeck.Caddyfile\n' >> "$CADDY_MAIN"
fi
if ! caddy validate --config "$CADDY_MAIN" --adapter caddyfile; then
  cp -a "$CADDY_MAIN.socksdeck-backup" "$CADDY_MAIN"
  fail caddy_configuration_validation_failed 3
fi

systemctl daemon-reload

# Materialize only candidate service units that actually exist on this OS.
ALLOWLIST_TMP="$TEMP_DIR/managed-services.allowlist"
while IFS= read -r unit; do
  [[ -z "$unit" || "$unit" == \#* ]] && continue
  if systemctl show --no-pager --property=LoadState "$unit" 2>/dev/null |
      grep -qx 'LoadState=loaded'; then
    printf '%s\n' "$unit" >> "$ALLOWLIST_TMP"
  fi
done < "$ROOT_DIR/deploy/privileged/managed-services.allowlist.example"
REQUIRED_UNITS=(socksdeck-api.service socksdeck-3proxy.service caddy.service postgresql.service)
if [[ "$PROFILE" == "full" ]]; then REQUIRED_UNITS+=(socksdeck-xray.service socksdeck-sing-box.service); fi
for required_unit in "${REQUIRED_UNITS[@]}"; do
  grep -qx "$required_unit" "$ALLOWLIST_TMP" ||
    fail "required_managed_service_unit_missing:$required_unit" 3
done
install -o root -g root -m 0644 "$ALLOWLIST_TMP" /etc/socksdeck/managed-services.allowlist
rm -f "$ALLOWLIST_TMP"

systemctl enable --now socksdeck-hostctl.socket
systemctl enable --now socksdeck-proxyctl.socket
if [[ "$PROFILE" == "full" ]]; then systemctl enable --now socksdeck-protocolctl.socket; fi

if [[ "$PROFILE" == "full" ]]; then
# Create initial protocol configurations with no tenant credentials.
XRAY_PORT="$XRAY_PORT" SHADOWSOCKS_PORT="$SHADOWSOCKS_PORT" python3 - <<'PY'
import json
import os
import socket

def invoke(payload):
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    client.settimeout(120)
    client.connect("/run/socksdeck-protocolctl.sock")
    client.sendall(json.dumps(payload, separators=(",", ":")).encode("utf-8") + b"\n")
    response = b""
    while not response.endswith(b"\n"):
        chunk = client.recv(4096)
        if not chunk:
            break
        response += chunk
    client.close()
    result = json.loads(response.decode("utf-8"))
    if not result.get("ok"):
        raise SystemExit("SocksDeck protocol engine initialization failed: " + str(result.get("error")))

invoke({"operation": "apply-xray-vless", "port": int(os.environ["XRAY_PORT"]), "clients": []})
invoke({"operation": "apply-singbox-shadowsocks", "port": int(os.environ["SHADOWSOCKS_PORT"]), "users": []})
PY
systemctl enable socksdeck-xray.service socksdeck-sing-box.service

fi

# Create an initial locked-down configuration with no usable tenant credentials.
SOCKS_PORT="$SOCKS_PORT" HTTP_PORT="$HTTP_PORT" python3 - <<'PY'
import json
import os
import socket
client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
client.settimeout(30)
client.connect("/run/socksdeck-proxyctl.sock")
client.sendall(json.dumps({
    "operation": "apply-config",
    "socksPort": int(os.environ["SOCKS_PORT"]),
    "httpPort": int(os.environ["HTTP_PORT"]),
    "users": []
}, separators=(",", ":")).encode("utf-8") + b"\n")
response = b""
while not response.endswith(b"\n"):
    chunk = client.recv(4096)
    if not chunk:
        break
    response += chunk
client.close()
result = json.loads(response.decode("utf-8"))
if not result.get("ok"):
    raise SystemExit("SocksDeck 3proxy initial configuration failed: " + str(result.get("error")))
PY
systemctl enable socksdeck-3proxy.service
systemctl enable --now socksdeck-api.service
for attempt in {1..30}; do
  if curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then break; fi
  sleep 2
done
curl --fail --silent --max-time 5 http://127.0.0.1:5080/health/ready >/dev/null || {
  systemctl status socksdeck-api.service --no-pager >&2 || true
  fail socksdeck_api_not_ready 3
}
systemctl enable --now caddy
systemctl reload caddy
apt-get clean
rm -rf /var/lib/apt/lists/*

# Install the root-owned ADM menu and verified release updater.
install -o root -g root -m 0755 "$SCRIPT_DIR/socksdeck-update.sh" /usr/local/sbin/socksdeck-update
install -o root -g root -m 0755 "$SCRIPT_DIR/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm
install -o root -g root -m 0755 "$SCRIPT_DIR/socksdeck-backup.sh" /usr/local/sbin/socksdeck-backup
cat > /etc/cron.d/socksdeck-maintenance <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
# Daily local backup of PostgreSQL + SocksDeck configuration (7-day retention).
10 3 * * * root /usr/local/sbin/socksdeck-backup >>/var/log/socksdeck-backup.log 2>&1
EOF
chmod 0644 /etc/cron.d/socksdeck-maintenance
/usr/local/sbin/socksdeck-backup >/dev/null

# Install the shared i18n/HUD library used by installer and ADM menu.
install -d -o root -g root -m 0755 /usr/local/share/socksdeck-menu
install -o root -g root -m 0644 "$SCRIPT_DIR/lib/socksdeck-i18n.sh" /usr/local/share/socksdeck-menu/socksdeck-i18n.sh
install -o root -g root -m 0644 "$SCRIPT_DIR/lib/socksdeck-ui.sh" /usr/local/share/socksdeck-menu/socksdeck-ui.sh

# Install the SocksDeck CLI, scripts directory, and profile hooks.
install -d -o root -g root -m 0755 /opt/socksdeck/scripts /opt/socksdeck/services /opt/socksdeck/data
SD_VERSION=""
if [[ -f "$ROOT_DIR/BUILD-INFO.txt" ]]; then
  SD_VERSION="$(sed -n 's/^Version=//p' "$ROOT_DIR/BUILD-INFO.txt" | head -n 1)"
fi
[[ -n "$SD_VERSION" ]] || SD_VERSION="unknown"
printf '%s\n' "$SD_VERSION" > /opt/socksdeck/data/version
chmod 0644 /opt/socksdeck/data/version
for sd_script in "$ROOT_DIR/scripts/common/utils.sh" "$ROOT_DIR/scripts/install.sh" "$ROOT_DIR/scripts/menu.sh" \
                 "$ROOT_DIR/scripts/status.sh" "$ROOT_DIR/scripts/update.sh" "$ROOT_DIR/scripts/uninstall.sh" \
                 "$ROOT_DIR/scripts/restart.sh" "$ROOT_DIR/scripts/apply_configs.sh" \
                 "$ROOT_DIR/scripts/socksdeck-completion.bash" "$ROOT_DIR/scripts/socksdeck-profile.sh"; do
  [[ -f "$sd_script" ]] && install -o root -g root -m 0755 "$sd_script" /opt/socksdeck/scripts/
done
install -o root -g root -m 0755 "$ROOT_DIR/scripts/socksdeck" /usr/bin/socksdeck
install -o root -g root -m 0644 /opt/socksdeck/scripts/socksdeck-profile.sh /etc/profile.d/socksdeck.sh

# Enable SSH auto-login for root
printf '1\n' > /etc/socksdeck/ssh-adm-auto 2>/dev/null || true

# Install the automatic SSH ADM login hook (/etc/profile.d/socksdeck-adm.sh).
if [[ -f "$SCRIPT_DIR/install-ssh-menu.sh" ]]; then
  bash "$SCRIPT_DIR/install-ssh-menu.sh" || ui_step_skip "SSH auto-login menu (install-ssh-menu.sh no disponible o falló)"
fi

# Install the VIP-Autoscript modules under /usr/local/share/socksdeck-autoscript
# so the ADM menu option 6 can invoke them without hardcoded development paths.
install -d -o root -g root -m 0755 /usr/local/share/socksdeck-autoscript
for f in "$ROOT_DIR"/scripts/autoscript/*.sh "$ROOT_DIR"/scripts/autoscript/socksdeck-adm; do
  install -o root -g root -m 0755 "$f" /usr/local/share/socksdeck-autoscript/
done

install -d -o root -g root -m 0700 /var/lib/socksdeck-updater /var/backups/socksdeck

# Install the ADM methods (metodos) provisioning package when bundled with the release.
ADM_METODOS_INSTALLED=no
if [[ -f "$ROOT_DIR/licencia/install.sh" ]]; then
  ui_step "Instalando panel ADM y módulo de métodos"
  if [[ -n "$ADM_KEY" ]]; then
    bash "$ROOT_DIR/licencia/install.sh" --key "$ADM_KEY" --api "$ADM_API" >/dev/null
  else
    bash "$ROOT_DIR/licencia/install.sh" --api "$ADM_API" >/dev/null
  fi
  ADM_METODOS_INSTALLED=yes
  ui_ok "Panel ADM y módulo de métodos instalados"
fi

if [[ "$PROFILE" == "full" ]]; then OPTIONAL_PROTOCOLS=enabled; else OPTIONAL_PROTOCOLS=deferred; fi
printf 'status=installed\nprofile=%s\noptional_protocol_engines=%s\n' "$PROFILE" "$OPTIONAL_PROTOCOLS"
if valid_ipv4 "$DOMAIN"; then
  PANEL_URL="http://${DOMAIN}:${PANEL_PORT}"
else
  PANEL_URL="https://${DOMAIN}"
fi
printf 'panel_url=%s\n' "$PANEL_URL"
printf '%s\n' "$PANEL_URL" > /etc/socksdeck/panel-url 2>/dev/null || true
printf 'first_run=Open the panel URL and create the first local administrator.\n'
printf 'database=local_postgresql_tls_verify_full\n'
printf 'authentication=local_cookie_session\n'
printf 'service=socksdeck-api.service\n'
printf 'host_executor=socksdeck-hostctl.socket\n'
printf 'proxy_engine=3proxy\n'
printf 'proxy_socks5_port=%s\n' "$SOCKS_PORT"
printf 'proxy_http_connect_port=%s\n' "$HTTP_PORT"
if [[ "$PROFILE" == "full" ]]; then
  printf 'xray_vless_port=%s\n' "$XRAY_PORT"
  printf 'sing_box_shadowsocks_port=%s\n' "$SHADOWSOCKS_PORT"
fi
printf 'proxy_executor=socksdeck-proxyctl.socket\n'
printf 'firewall=unchanged\n'
printf 'adm_menu=socksdeck-adm\n'
printf 'adm_update=socksdeck-update\n'
printf 'adm_panel=adm\n'
printf 'autoscript=/usr/local/share/socksdeck-autoscript/socksdeck-adm\n'
if [[ "$ADM_METODOS_INSTALLED" == "yes" ]]; then
  printf 'adm_metodos=installed\n'
fi

if [[ -n "$ADM_KEY" ]]; then
  printf 'adm_license=activated\n'
  printf 'adm_license_state=/root/.adm/estado.json\n'
fi
printf 'backup=/usr/local/sbin/socksdeck-backup (cron diario, retención 7 días)\n'
printf 'next_step=Open %s and create the first local administrator.\n' "${PANEL_URL:-https://$DOMAIN}"

ui_step "$(sd_t post_install_checks)"
SERVICE_CHECK_FAILED=0
for service in postgresql caddy socksdeck-api.service socksdeck-3proxy.service; do
  if systemctl is-active --quiet "$service"; then
    printf 'service=%s status=active\n' "$service"
  else
    printf 'service=%s status=inactive\n' "$service"
    SERVICE_CHECK_FAILED=1
  fi
done
if (( SERVICE_CHECK_FAILED )); then
  ui_warn "Algunos servicios no están activos; revisa 'systemctl status socksdeck-api.service'"
else
  ui_ok "$(sd_t post_install_checks)"
fi

if [[ "$UI_MODE" == "frame" ]] && declare -F sdu_summary_box >/dev/null 2>&1; then
  if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    PANEL_DISPLAY="http://$DOMAIN:$PANEL_PORT"
  else
    PANEL_DISPLAY="https://$DOMAIN"
  fi
  sdu_summary_box "SocksDeck — Instalación completada" \
    "Panel web" "$PANEL_DISPLAY" "ok" \
    "Perfil" "$PROFILE" "ok" \
    "PostgreSQL" "$(systemctl is-active --quiet postgresql && echo "$(sd_t service_on)" || echo "$(sd_t service_off)")" "$(systemctl is-active --quiet postgresql && echo ok || echo bad)" \
    "Caddy" "$(systemctl is-active --quiet caddy && echo "$(sd_t service_on)" || echo "$(sd_t service_off)")" "$(systemctl is-active --quiet caddy && echo ok || echo bad)" \
    "API / Panel" "$(systemctl is-active --quiet socksdeck-api.service && echo "$(sd_t service_on)" || echo "$(sd_t service_off)")" "$(systemctl is-active --quiet socksdeck-api.service && echo ok || echo bad)" \
    "3proxy" "$(systemctl is-active --quiet socksdeck-3proxy.service && echo "$(sd_t service_on)" || echo "$(sd_t service_off)")" "$(systemctl is-active --quiet socksdeck-3proxy.service && echo ok || echo bad)" \
    "SOCKS5 / HTTP" "$SOCKS_PORT / $HTTP_PORT" "ok" \
    "Respaldo" "$(sd_t backup_ready)" "ok" \
    "Menú ADM" "socksdeck-adm" "ok"
fi
