#!/usr/bin/env bash
# SocksDeck ADM — Funciones compartidas para instalador, menú y CLI.
# Inspirado en Hiddify Manager (utils.sh), adaptado para .NET 10 + PostgreSQL.
set -Euo pipefail
IFS=$'\n\t'

export SOCKSDECK_DIR="${SOCKSDECK_DIR:-/opt/socksdeck}"
export SOCKSDECK_SCRIPTS="${SOCKSDECK_DIR}/scripts"
export SOCKSDECK_SERVICES="${SOCKSDECK_DIR}/services"
export SOCKSDECK_DATA="${SOCKSDECK_DIR}/data"
export SOCKSDECK_LOCKS="/run/socksdeck/locks"
export SOCKSDECK_LOG="${SOCKSDECK_LOG:-/var/log/socksdeck}"
export SOCKSDECK_VERSION_FILE="${SOCKSDECK_DATA}/version"
export SOCKSDECK_TMP="${SOCKSDECK_TMP:-/tmp/socksdeck-install}"

# ── Colores ──
sd_reset=""; sd_bold=""; sd_dim=""; sd_cyan=""; sd_emerald=""
sd_amber=""; sd_crimson=""; sd_white=""; sd_gray=""
sd_init_colors() {
  if [[ -n "${NO_COLOR:-}" || "${TERM:-dumb}" == "dumb" || ! -t 1 ]]; then
    sd_reset=""; sd_bold=""; sd_dim=""; sd_cyan=""; sd_emerald=""
    sd_amber=""; sd_crimson=""; sd_white=""; sd_gray=""; return
  fi
  sd_reset=$'\e[0m'; sd_bold=$'\e[1m'; sd_dim=$'\e[2m'
  sd_cyan=$'\e[38;5;45m'; sd_emerald=$'\e[38;5;48m'
  sd_amber=$'\e[38;5;214m'; sd_crimson=$'\e[38;5;197m'
  sd_white=$'\e[38;5;255m'; sd_gray=$'\e[38;5;244m'
}

# ── Logging ──
sd_log_file() {
  local name="${1:-unknown}"
  mkdir -p "${SOCKSDECK_LOG}" 2>/dev/null || true
  echo "${SOCKSDECK_LOG}/${name}.log"
}

sd_log() {
  local level="$1"; shift
  printf '%s [%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$level" "$*" | tee -a "${SOCKSDECK_LOG}/socksdeck.log" >&2
}

sd_info() { sd_log "INFO" "$@"; }
sd_warn() { sd_log "WARN" "$@"; }
sd_error() { sd_log "ERROR" "$@"; }

# ── Locks ──
sd_acquire_lock() {
  local name="$1"
  mkdir -p "${SOCKSDECK_LOCKS}" 2>/dev/null || true
  if [[ -f "${SOCKSDECK_LOCKS}/${name}.lock" ]]; then
    local pid
    pid="$(cat "${SOCKSDECK_LOCKS}/${name}.lock" 2>/dev/null || echo '')"
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      sd_error "Ya hay un proceso en ejecución: $name (PID $pid)"
      return 1
    fi
    sd_warn "Lock obsoleto encontrado para $name, eliminando..."
  fi
  printf '%s' "$$" > "${SOCKSDECK_LOCKS}/${name}.lock"
  trap "rm -f '${SOCKSDECK_LOCKS}/${name}.lock'; exit" EXIT INT TERM
}

sd_remove_lock() {
  local name="$1"
  rm -f "${SOCKSDECK_LOCKS}/${name}.lock"
}

# ── Tareas paralelas con progreso ──
SD_TASK_QUEUE=()
SD_TASK_LABELS=()
SD_TASK_UNITS=()
SD_TASK_PROGRESS=0
SD_TASK_TOTAL=0

sd_add_task() {
  # sd_add_task [-n UNITS] "Label" command args...
  local units=1
  if [[ "$1" == "-n" ]]; then units="$2"; shift 2; fi
  local label="$1"; shift
  SD_TASK_QUEUE+=("$*")
  SD_TASK_LABELS+=("$label")
  SD_TASK_UNITS+=("$units")
  SD_TASK_TOTAL=$((SD_TASK_TOTAL + units))
}

sd_progress_tick() {
  local pct=0
  SD_TASK_PROGRESS=$((SD_TASK_PROGRESS + 1))
  if (( SD_TASK_TOTAL > 0 )); then
    pct=$(( SD_TASK_PROGRESS * 100 / SD_TASK_TOTAL ))
  fi
  printf '\r%s[%3d%%]%s %s' "${sd_cyan}${sd_bold}" "$pct" "${sd_reset}" "$*" >&2
  if (( pct >= 100 )); then printf '\n' >&2; fi
}

sd_run_tasks() {
  local pids=() labels=() max_concurrent="${1:-3}"
  local running=0 i=0 rc=0

  for ((i = 0; i < ${#SD_TASK_QUEUE[@]}; i++)); do
    local label="${SD_TASK_LABELS[$i]}"
    local cmd="${SD_TASK_QUEUE[$i]}"

    while (( running >= max_concurrent )); do
      for pid_idx in "${!pids[@]}"; do
        if ! kill -0 "${pids[$pid_idx]}" 2>/dev/null; then
          wait "${pids[$pid_idx]}" 2>/dev/null || rc=$?
          sd_progress_tick "$label"
          unset 'pids[pid_idx]'
          running=$((running - 1))
        fi
      done
      sleep 0.1
    done

    sd_info "Iniciando tarea: $label"
    (
      eval "$cmd" >>"$(sd_log_file tasks)" 2>&1
    ) &
    pids+=("$!")
    running=$((running + 1))
  done

  for pid_idx in "${!pids[@]}"; do
    wait "${pids[$pid_idx]}" 2>/dev/null || rc=$?
    running=$((running - 1))
  done

  return "$rc"
}

sd_update_progress() {
  local title="$1" detail="$2" pct="$3"
  printf '\r%s[%3d%%]%s %s — %s\n' "${sd_cyan}${sd_bold}" "$pct" "${sd_reset}" "$title" "$detail" >&2
}

# ── OS Detection ──
sd_check_os() {
  if [[ ! -f /etc/os-release ]]; then
    sd_error "Sistema operativo no detectado (falta /etc/os-release)"
    return 1
  fi
  source /etc/os-release
  local os_id="${ID,,}"
  local os_ver="${VERSION_ID:-0}"

  case "$os_id" in
    debian)
      if [[ "$os_ver" =~ ^(12|13)$ ]]; then return 0; fi
      sd_error "Debian $os_ver no soportado (12 o 13 requerido)"
      return 1
      ;;
    ubuntu)
      if [[ "$os_ver" =~ ^(20\.04|22\.04|24\.04|26\.04)$ ]]; then return 0; fi
      sd_error "Ubuntu $os_ver no soportado (20.04/22.04/24.04/26.04 requerido)"
      return 1
      ;;
    *)
      sd_error "Distribución no soportada: $os_id"
      return 1
      ;;
  esac
}

sd_arch() {
  local arch
  arch="$(uname -m 2>/dev/null || echo 'unknown')"
  case "$arch" in
    x86_64|amd64) echo "linux-x64" ;;
    aarch64|arm64) echo "linux-arm64" ;;
    *) echo "unknown" ;;
  esac
}

# ── Panel URL ──
sd_get_panel_url() {
  local panel_url=""
  if [[ -r /etc/socksdeck/panel-url ]]; then
    panel_url="$(head -n 1 /etc/socksdeck/panel-url 2>/dev/null || true)"
  fi
  if [[ -z "$panel_url" ]]; then
    panel_url="${SOCKSDECK_PANEL_URL:-}"
  fi
  if [[ -z "$panel_url" && -r /etc/socksdeck/control-plane.env ]]; then
    local host
    host="$(sed -n 's/^SocksDeck__PublicHost="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/socksdeck/control-plane.env | head -n 1)"
    if [[ "$host" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      panel_url="http://${host}"
    elif [[ -n "$host" ]]; then
      panel_url="https://${host}"
    fi
  fi
  printf '%s' "${panel_url:-http://127.0.0.1}"
}

# ── Versiones ──
sd_get_installed_version() {
  if [[ -f "$SOCKSDECK_VERSION_FILE" ]]; then
    head -n 1 "$SOCKSDECK_VERSION_FILE" 2>/dev/null || echo "unknown"
  else
    echo "not_installed"
  fi
}

sd_set_installed_version() {
  local ver="$1"
  mkdir -p "$SOCKSDECK_DATA" 2>/dev/null || true
  printf '%s\n' "$ver" > "$SOCKSDECK_VERSION_FILE"
}

# ── Sistema ──
sd_ensure_dirs() {
  mkdir -p "$SOCKSDECK_DIR" "$SOCKSDECK_SCRIPTS" "$SOCKSDECK_SERVICES" \
           "$SOCKSDECK_DATA" "$SOCKSDECK_LOG" 2>/dev/null || true
}

sd_ensure_libs() {
  local libs=("$@")
  if ((${#libs[@]} == 0)); then
    libs=(curl python3 openssl tar systemctl sudo)
  fi
  local missing=()
  for lib in "${libs[@]}"; do
    if ! command -v "$lib" >/dev/null 2>&1; then
      missing+=("$lib")
    fi
  done
  if ((${#missing[@]} > 0)); then
    sd_error "Faltan dependencias: ${missing[*]}"
    return 1
  fi
}

# ── Banner ──
sd_banner() {
  sd_init_colors
  printf '%s' "${sd_cyan}${sd_bold}"
  cat << 'EOF'
  ____             _        ____            _    _
 / ___|  ___   ___| | _____|  _ \  ___  ___| | __|
 \___ \ / _ \ / __| |/ / __| | | |/ _ \/ __| |/ /
  ___) | (_) | (__|   <\__ \ |_| |  __/ (__|   <
 |____/ \___/ \___|_|\_\___/____/ \___|\___|_|\_\
          VPS ADM · Joel DLC/KodexDev
EOF
  printf '%s' "${sd_reset}"
  printf '\n'
}

# ── Whiptail helpers ──
sd_whiptail_available() {
  command -v whiptail >/dev/null 2>&1
}

sd_msgbox() {
  if sd_whiptail_available; then
    whiptail --title "SocksDeck ADM" --msgbox "$1" 12 60
  else
    printf '\n%s\n\nPresiona Enter para continuar...\n' "$1"
    read -r
  fi
}

sd_yesno() {
  if sd_whiptail_available; then
    whiptail --title "SocksDeck ADM" --yesno "$1" 12 60
  else
    printf '\n%s [s/N]: ' "$1"
    local ans; read -r ans
    case "${ans,,}" in y|s|yes|si) return 0 ;; *) return 1 ;; esac
  fi
}

sd_inputbox() {
  local title="$1" prompt="$2" default="${3:-}"
  if sd_whiptail_available; then
    whiptail --title "$title" --inputbox "$prompt" 10 60 "$default" 3>&1 1>&2 2>&3
  else
    printf '%s [%s]: ' "$prompt" "$default"
    local ans; read -r ans
    echo "${ans:-$default}"
  fi
}

sd_passwordbox() {
  local title="$1" prompt="$2"
  if sd_whiptail_available; then
    whiptail --title "$title" --passwordbox "$prompt" 10 60 3>&1 1>&2 2>&3
  else
    printf '%s: ' "$prompt"
    local ans; read -rs ans; echo
    echo "$ans"
  fi
}

sd_gauge() {
  local title="$1" total="$2"
  if sd_whiptail_available && command -v whiptail >/dev/null 2>&1; then
    # whiptail gauge lee por stdin: "XXX\nporcentaje\ntexto\n"
    {
      local i=0
      while (( i <= total )); do
        local pct=0
        (( total > 0 )) && pct=$(( i * 100 / total ))
        printf 'XXX\n%d\n%s\nXXX\n' "$pct" "Progreso: $i / $total"
        i=$((i + 1))
        sleep 0.1
      done
    } | whiptail --title "$title" --gauge "Iniciando..." 8 60 0
  fi
}

# ── Descarga verificada ──
sd_download_verified() {
  local url="$1" out="$2" sha256_expected="${3:-}"
  sd_info "Descargando $url ..."
  if command -v curl >/dev/null 2>&1; then
    curl -4 -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 600 "$url" -o "$out"
  elif command -v wget >/dev/null 2>&1; then
    wget -4 -q --tries=3 --timeout=10 -O "$out" "$url"
  else
    sd_error "Se necesita curl o wget"
    return 1
  fi
  if [[ -n "$sha256_expected" ]]; then
    local actual
    actual="$(sha256sum "$out" | awk '{print $1}')"
    if [[ "$actual" != "$sha256_expected" ]]; then
      sd_error "SHA-256 no coincide: esperado=$sha256_expected actual=$actual"
      return 1
    fi
    sd_info "SHA-256 verificado"
  fi
}