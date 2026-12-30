#!/usr/bin/env bash
# =============================================================================
# SocksDeck ADM — Instalador de un comando (estilo SocksDeck Manager)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash
#
# Todo se descarga desde GitHub Releases del repositorio público:
#   - bundle precompilado para linux-x64 / linux-arm64
#   - SHA256SUMS.txt + firma Ed25519 + clave pública (huella fijada abajo)
# Sin clave de licencia: modo gratuito, panel en http://IP_PUBLICA:PANEL_PORT
# Con dominio: panel HTTPS con Caddy (https://dominio)
# =============================================================================
set -Eeuo pipefail

# ── Presentación ──────────────────────────────────────────────────────────────
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_CYAN=$'\033[38;5;45m'; C_GREEN=$'\033[38;5;48m'
  C_AMBER=$'\033[38;5;214m'; C_RED=$'\033[38;5;197m'; C_WHITE=$'\033[38;5;255m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""; C_AMBER=""; C_RED=""; C_WHITE=""
fi

log()  { printf '%s[%s]%s %s\n' "$C_CYAN" "$(date '+%H:%M:%S')" "$C_RESET" "$*"; }
step() { printf '\n%s▸%s %s%s%s\n' "$C_CYAN" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
ok()   { printf '%s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$C_AMBER" "$C_RESET" "$*"; }
err()  { printf '%s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
fail() { err "$*"; exit 1; }

# ── Constantes ────────────────────────────────────────────────────────────────
REPO="K0dexPr0/SocksDeck-Platform"
RELEASE_BASE="https://github.com/${REPO}/releases/latest/download"
PINNED_RELEASE_PUBLIC_KEY_SHA256="6b80edfb43579df56d88b2b89fa55746343445eb3acc4a4c3aa526f04152223c"

# ── Valores por defecto ───────────────────────────────────────────────────────
DOMAIN="${SOCKSDECK_DOMAIN:-}"
VPS_IP="${SOCKSDECK_IP:-}"
PANEL_PORT="${SOCKSDECK_PANEL_PORT:-8080}"
SOCKS_PORT="${SOCKSDECK_SOCKS_PORT:-1080}"
PROXY_HTTP_PORT="${SOCKSDECK_PROXY_HTTP_PORT:-3128}"
XRAY_PORT="${SOCKSDECK_XRAY_PORT:-8443}"
SHADOWSOCKS_PORT="${SOCKSDECK_SHADOWSOCKS_PORT:-8388}"
PROFILE="${SOCKSDECK_PROFILE:-full}"
ADM_KEY="${SOCKSDECK_ADM_KEY:-}"
ADM_API="${SOCKSDECK_API:-}"
LANG_CODE="${SOCKSDECK_LANG:-es}"
FORCE=0
DRY_RUN=0
PREVIEW=0
UNINSTALL=0
NON_INTERACTIVE=0

usage() {
  cat <<'EOF'
SocksDeck ADM — Instalador de un comando

Uso:
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash
  curl -fsSL .../install.sh | bash -s -- [opciones]

Sin opciones instala el perfil full, sin clave de licencia, y sirve el panel en
http://IP_PUBLICA_DEL_VPS:8080 (HTTP directo, sin dominio ni TLS).

Opciones (también disponibles como variables SOCKSDECK_*):

  --domain FQDN            Dominio público del panel (Caddy + HTTPS automático).
  --ip IPV4                IPv4 pública del VPS (si se omite, se detecta sola).
  --panel-port PORT        Puerto del panel cuando se usa IP (defecto 8080).
  --socks-port PORT        Puerto SOCKS5 de 3proxy (defecto 1080).
  --http-port PORT         Puerto HTTP CONNECT de 3proxy (defecto 3128).
  --xray-port PORT         Puerto Xray VLESS/REALITY (defecto 8443, perfil full).
  --shadowsocks-port PORT  Puerto sing-box Shadowsocks 2022 (defecto 8388, full).
  --profile full|lite      full = 3proxy + Xray + sing-box (defecto)
                           lite = solo 3proxy (menos RAM)
  --adm-key KEY / --key KEY  Clave ADM opcional (ADM-XXXX-XXXX-XXXX).
  --key-file PATH          Lee la clave ADM opcional desde un archivo (cloud-init).
  --no-key                 Fuerza modo gratuito sin licencia.
  --api URL                API de licencias (solo si se aporta clave ADM).
  --lang es|en|pt          Idioma de la interfaz (defecto es).
  --force                  Continúa aunque falten mínimos recomendados de RAM.
  --dry-run                Valida y muestra el plan sin instalar.
  --preview                Igual que --dry-run en modo vista previa.
  --uninstall              Desinstala SocksDeck por completo (pide confirmación).
  --help, -h               Muestra esta ayuda.

Ejemplos:

  # Instalación recomendada (sin clave, panel por IP:puerto)
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash

  # Perfil ligero con panel en el puerto 8080 y SOCKS5 en 1080
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh \
    | bash -s -- --profile lite --panel-port 8080 --socks-port 1080

  # Con dominio propio (HTTPS automático con Caddy)
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh \
    | bash -s -- --domain panel.midominio.com
EOF
  exit 0
}

# ── Parseo de argumentos (--opcion valor y --opcion=valor) ────────────────────
need_val() { [[ $# -ge 2 ]] || fail "Falta valor para $1"; }
while (($#)); do
  case "$1" in
    --domain) need_val "$@"; DOMAIN="$2"; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; shift ;;
    --ip) need_val "$@"; VPS_IP="$2"; shift 2 ;;
    --ip=*) VPS_IP="${1#*=}"; shift ;;
    --panel-port) need_val "$@"; PANEL_PORT="$2"; shift 2 ;;
    --panel-port=*) PANEL_PORT="${1#*=}"; shift ;;
    --socks-port) need_val "$@"; SOCKS_PORT="$2"; shift 2 ;;
    --socks-port=*) SOCKS_PORT="${1#*=}"; shift ;;
    --http-port) need_val "$@"; PROXY_HTTP_PORT="$2"; shift 2 ;;
    --http-port=*) PROXY_HTTP_PORT="${1#*=}"; shift ;;
    --xray-port) need_val "$@"; XRAY_PORT="$2"; shift 2 ;;
    --xray-port=*) XRAY_PORT="${1#*=}"; shift ;;
    --shadowsocks-port|--ss-port) need_val "$@"; SHADOWSOCKS_PORT="$2"; shift 2 ;;
    --shadowsocks-port=*|--ss-port=*) SHADOWSOCKS_PORT="${1#*=}"; shift ;;
    --profile) need_val "$@"; PROFILE="$2"; shift 2 ;;
    --profile=*) PROFILE="${1#*=}"; shift ;;
    --adm-key|--key) need_val "$@"; ADM_KEY="$2"; shift 2 ;;
    --adm-key=*|--key=*) ADM_KEY="${1#*=}"; shift ;;
    --key-file) need_val "$@"; [[ -r "$2" && -f "$2" ]] || fail "Archivo de clave no legible: $2"; ADM_KEY="$(head -n 1 "$2" | tr -d '[:space:]')"; shift 2 ;;
    --key-file=*) ADM_KEY="$(head -n 1 "${1#*=}" 2>/dev/null | tr -d '[:space:]' || true)"; [[ -n "$ADM_KEY" ]] || fail "Archivo de clave no legible: ${1#*=}"; shift ;;
    --no-key) ADM_KEY=""; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --api) need_val "$@"; ADM_API="$2"; shift 2 ;;
    --api=*) ADM_API="${1#*=}"; shift ;;
    --lang) need_val "$@"; LANG_CODE="$2"; shift 2 ;;
    --lang=*) LANG_CODE="${1#*=}"; shift ;;
    --force) FORCE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --preview|--ephemeral) PREVIEW=1; DRY_RUN=1; shift ;;
    --non-interactive|--yes|-y) NON_INTERACTIVE=1; shift ;;
    --help|-h) usage ;;
    *) fail "Argumento desconocido: $1 (usa --help)" ;;
  esac
done

PROFILE="$(printf '%s' "$PROFILE" | tr '[:upper:]' '[:lower:]')"
case "$PROFILE" in full|lite) ;; *) fail "Perfil inválido: $PROFILE (usa full o lite)" ;; esac

case "$(printf '%s' "$LANG_CODE" | tr '[:upper:]' '[:lower:]')" in
  es*|espa*) LANG_CODE=es ;;
  en*|english*) LANG_CODE=en ;;
  pt*|portugu*) LANG_CODE=pt ;;
  *) fail "Idioma inválido: $LANG_CODE (usa es, en o pt)" ;;
esac

# ── Preguntas interactivas (perfil y puertos) ──────────────────────────────────
if [[ "$NON_INTERACTIVE" -eq 0 && "$UNINSTALL" -eq 0 && "$DRY_RUN" -eq 0 && -r /dev/tty ]]; then
  echo ""
  printf 'Perfil [full|lite]: '
  IFS= read -r ANS </dev/tty || ANS=""
  if [[ -n "${ANS:-}" ]]; then PROFILE="$(printf '%s' "$ANS" | tr '[:upper:]' '[:lower:]')"; fi
  case "$PROFILE" in full|lite) ;; *) fail "Perfil inválido: $PROFILE (usa full o lite)" ;; esac
  printf 'Puerto SOCKS5 [%s]: ' "$SOCKS_PORT"
  IFS= read -r ANS </dev/tty || ANS=""
  [[ -n "${ANS:-}" ]] && SOCKS_PORT="$ANS"
  printf 'Puerto HTTP CONNECT [%s]: ' "$PROXY_HTTP_PORT"
  IFS= read -r ANS </dev/tty || ANS=""
  [[ -n "${ANS:-}" ]] && PROXY_HTTP_PORT="$ANS"
  printf 'Puerto Xray [%s]: ' "$XRAY_PORT"
  IFS= read -r ANS </dev/tty || ANS=""
  [[ -n "${ANS:-}" ]] && XRAY_PORT="$ANS"
  printf 'Puerto Shadowsocks [%s]: ' "$SHADOWSOCKS_PORT"
  IFS= read -r ANS </dev/tty || ANS=""
  [[ -n "${ANS:-}" ]] && SHADOWSOCKS_PORT="$ANS"
  printf 'Puerto del panel [%s]: ' "$PANEL_PORT"
  IFS= read -r ANS </dev/tty || ANS=""
  [[ -n "${ANS:-}" ]] && PANEL_PORT="$ANS"
fi

# Optional ADM license key: format is validated before any download or host change.
if [[ -n "$ADM_KEY" ]]; then
  ADM_KEY="$(printf '%s' "$ADM_KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
  [[ "$ADM_KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]] || \
    fail "Formato de clave ADM invalido (usa ADM-XXXX-XXXX-XXXX con A-Z y 0-9)."
fi

is_ipv4() {
  local ip="$1" o
  [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  IFS='.' read -r -a octets <<< "$ip"
  for o in "${octets[@]}"; do (( o >= 0 && o <= 255 )) || return 1; done
  return 0
}

valid_port() {
  local p="$1"
  [[ "$p" =~ ^[0-9]+$ ]] || return 1
  (( p >= 1024 && p <= 65535 )) || return 1
  case "$p" in 80|443|5080|5432) return 1 ;; esac
  return 0
}

for p in "$PANEL_PORT" "$SOCKS_PORT" "$PROXY_HTTP_PORT" "$XRAY_PORT" "$SHADOWSOCKS_PORT"; do
  valid_port "$p" || fail "Puerto inválido: $p (usa 1024-65535, distinto de 80/443/5080/5432)"
done

if [[ -n "$DOMAIN" ]]; then
  DOMAIN="$(printf '%s' "$DOMAIN" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  if is_ipv4 "$DOMAIN"; then
    :
  elif [[ "$DOMAIN" =~ ^[0-9.]+$ ]]; then
    fail "IP inválida: $DOMAIN"
  elif [[ ! "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ || ${#DOMAIN} -gt 253 ]]; then
    fail "Dominio o IP inválidos: $DOMAIN"
  fi
fi
if [[ -n "$VPS_IP" ]]; then
  is_ipv4 "$VPS_IP" || fail "IP inválida: $VPS_IP"
fi

# Puertos distintos entre sí según el perfil / modo de acceso
used_ports=("$SOCKS_PORT" "$PROXY_HTTP_PORT")
[[ "$PROFILE" == "full" ]] && used_ports+=("$XRAY_PORT" "$SHADOWSOCKS_PORT")
if [[ -z "$DOMAIN" || "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then used_ports+=("$PANEL_PORT"); fi
for ((i=0; i<${#used_ports[@]}; i++)); do
  for ((j=i+1; j<${#used_ports[@]}; j++)); do
    if [[ "${used_ports[$i]}" == "${used_ports[$j]}" ]]; then
      fail "Conflicto de puertos: ${used_ports[$i]} está repetido. Ajusta --panel-port/--http-port/--xray-port/--shadowsocks-port."
    fi
  done
done

# ── Spinner helper for downloads/validation (non-blocking, respects NO_COLOR/TERM) ──
spin() {
  local msg="$1"; shift
  local frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local i=0 pid rc
  if [[ -t 2 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
    "$@" & pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r%s%s%s %s\n' "$C_CYAN" "$(date '+%H:%M:%S')" "$C_RESET" "$msg" >&2
      i=$(( (i+1) % 10 ))
      sleep 0.08
    done
    wait "$pid"; rc=$?
    printf '\r\033[K\n'
    return "$rc"
  else
    "$@"; return $?
  fi
}

# ── Root y dependencias base ──────────────────────────────────────────────────
if [[ "$EUID" -ne 0 ]]; then
  err "Este instalador debe ejecutarse como root."
  printf '  Descarga y ejecuta con sudo:\n\n' >&2
  printf '  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh -o /tmp/socksdeck-install.sh\n' >&2
  printf '  sudo bash /tmp/socksdeck-install.sh %s\n\n' "$*" >&2
  exit 77
fi

if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  case "${ID:-}${ID_LIKE:-}" in
    *ubuntu*|*debian*) : ;;
    *) warn "Distribución no validada: ${PRETTY_NAME:-desconocida}. SocksDeck soporta Ubuntu 20.04-26.04 y Debian 12/13." ;;
  esac
fi

missing=()
for cmd in curl tar gzip sha256sum openssl python3 awk sed grep; do
  command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
done
if ((${#missing[@]} > 0)); then
  if command -v apt-get >/dev/null 2>&1; then
    step "Instalando dependencias base: ${missing[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get update -qq || fail "No se pudo actualizar APT."
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates curl tar gzip coreutils openssl python3 || \
      fail "No se pudieron instalar las dependencias base."
  else
    fail "Faltan dependencias: ${missing[*]} (y apt-get no está disponible)"
  fi
fi

# ── Arquitectura ──────────────────────────────────────────────────────────────
case "$(uname -m 2>/dev/null || true)" in
  x86_64|amd64) RID="linux-x64" ;;
  aarch64|arm64) RID="linux-arm64" ;;
  *) fail "Arquitectura no soportada: $(uname -m). Usa x86_64 o aarch64." ;;
esac
ASSET="SocksDeck-ControlPlane-${RID}.tar.gz"

# ── IP pública real (no hostname -I / IP privada) ─────────────────────────────
detect_public_ip() {
  local u ip best="" best_count=0
  local -a hits=()
  for u in https://api.ipify.org https://ifconfig.me/ip https://icanhazip.com https://ipv4.icanhazip.com; do
    ip="$(curl -4 -fsS --max-time 8 --no-progress-meter "$u" 2>/dev/null | tr -d '[:space:]' || true)"
    if is_ipv4 "$ip"; then hits+=("$ip"); fi
  done
  ((${#hits[@]} > 0)) || return 1
  for ip in "${hits[@]}"; do
    local c=0 j
    for j in "${hits[@]}"; do [[ "$j" == "$ip" ]] && c=$((c + 1)); done
    if (( c > best_count )); then best="$ip"; best_count="$c"; fi
  done
  printf '%s' "$best"
}

MODE=""
PANEL_URL=""
if [[ "$UNINSTALL" -eq 0 ]]; then
  if [[ -z "$DOMAIN" ]]; then
    if [[ -z "$VPS_IP" ]]; then
      log "Detectando IP pública del VPS..."
      VPS_IP="$(detect_public_ip || true)"
    fi
    if [[ -z "$VPS_IP" && -r /dev/tty ]]; then
      printf 'No se pudo detectar la IP pública. Escribe la IPv4 pública del VPS: ' >/dev/tty
      IFS= read -r VPS_IP </dev/tty || VPS_IP=""
    fi
    is_ipv4 "$VPS_IP" || fail "No se pudo detectar la IP pública del VPS. Pásala con --ip TU_IP_PUBLICA."
    DOMAIN="$VPS_IP"
  elif is_ipv4 "$DOMAIN"; then
    # --domain con IP equivale a modo IP directa
    VPS_IP="$DOMAIN"
  else
    if [[ -z "$VPS_IP" ]]; then
      VPS_IP="$(detect_public_ip || true)"
    fi
  fi

  if is_ipv4 "$DOMAIN"; then
    MODE="ip"
    PANEL_URL="http://${DOMAIN}:${PANEL_PORT}"
  else
    MODE="domain"
    PANEL_URL="https://${DOMAIN}"
  fi
else
  MODE="uninstall"
fi

# ── Banner / resumen ──────────────────────────────────────────────────────────
printf '\n'
printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_CYAN" "$C_RESET"
printf '%s║%s  %sSocksDeck ADM · Instalador%s                                        %s║%s\n' "$C_CYAN" "$C_RESET" "$C_BOLD$C_WHITE" "$C_RESET" "$C_CYAN" "$C_RESET"
printf '%s║%s  Panel HUD · 3proxy · Xray · sing-box                              %s║%s\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_CYAN" "$C_RESET"
printf '\n'
if [[ "$UNINSTALL" -eq 0 ]]; then
  printf '  %-18s %s\n' "Perfil:" "$PROFILE"
  printf '  %-18s %s\n' "Acceso al panel:" "$PANEL_URL"
  printf '  %-18s %s\n' "Puerto SOCKS5:" "$SOCKS_PORT"
  printf '  %-18s %s\n' "Puerto HTTP proxy:" "$PROXY_HTTP_PORT"
  if [[ "$PROFILE" == "full" ]]; then
    printf '  %-18s %s\n' "Puerto Xray:" "$XRAY_PORT"
    printf '  %-18s %s\n' "Puerto Shadowsocks:" "$SHADOWSOCKS_PORT"
  fi
  printf '  %-18s %s\n' "Licencia:" "${ADM_KEY:+ADM (activación contra oficina)}${ADM_KEY:-modo gratuito (sin clave)}"
  printf '  %-18s %s\n' "Idioma:" "$LANG_CODE"
else
  printf '  %-18s %s\n' "Acción:" "Desinstalación completa"
  printf '  %-18s %s\n' "Idioma:" "$LANG_CODE"
fi
printf '\n'

if [[ "$MODE" == "ip" ]]; then
  warn "Asegúrate de permitir TCP/$PANEL_PORT (panel) en el firewall/security group del VPS."
fi

# ── Confirmación ────────────────────────────────────────────────────────────────
if [[ "$NON_INTERACTIVE" -eq 0 && "$DRY_RUN" -eq 0 && "$MODE" != "uninstall" && -r /dev/tty ]]; then
  echo ""
  printf '¿Continuar con la instalación? [s/N]: '
  IFS= read -r ANS </dev/tty || ANS=""
  case "$ANS" in
    s|S|y|Y) : ;;
    *) err "Instalación cancelada por el usuario."; exit 0 ;;
  esac
fi

# ── Descargar y verificar release desde GitHub ────────────────────────────────
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-install.XXXXXX")"
chmod 0700 "$TMP_DIR"
cleanup() { [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]] && rm -rf "$TMP_DIR"; return 0; }
trap cleanup EXIT

fetch() {
  local url="$1" out="$2" max_bytes="${3:-}"
  local -a args=(-fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 900)
  if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
    args=(-fL --progress-bar --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 900)
  fi
  [[ -n "$max_bytes" ]] && args+=(--max-filesize "$max_bytes")
  curl "${args[@]}" "$url" -o "$out"
}

step "Descargando SocksDeck desde GitHub Releases"
fetch "$RELEASE_BASE/SHA256SUMS.txt" "$TMP_DIR/SHA256SUMS.txt" 65536 || fail "No se pudo descargar SHA256SUMS.txt desde GitHub Releases."
fetch "$RELEASE_BASE/SHA256SUMS.txt.sig" "$TMP_DIR/SHA256SUMS.txt.sig" 65536 || fail "No se pudo descargar la firma SHA256SUMS.txt.sig."
fetch "$RELEASE_BASE/SocksDeck-Release-Public-Key.pub" "$TMP_DIR/SocksDeck-Release-Public-Key.pub" 65536 || fail "No se pudo descargar la clave pública de release."
fetch "$RELEASE_BASE/$ASSET" "$TMP_DIR/$ASSET" 1073741824 || fail "No se pudo descargar $ASSET desde GitHub Releases."

step "Verificando firma Ed25519 y SHA-256"
[[ -s "$TMP_DIR/SHA256SUMS.txt" && -s "$TMP_DIR/SHA256SUMS.txt.sig" && -s "$TMP_DIR/SocksDeck-Release-Public-Key.pub" && -s "$TMP_DIR/$ASSET" ]] || \
  fail "Faltan archivos de verificación en la descarga."

ACTUAL_KEY_SHA256="$(sha256sum "$TMP_DIR/SocksDeck-Release-Public-Key.pub" | awk '{print $1}')"
[[ "$ACTUAL_KEY_SHA256" == "$PINNED_RELEASE_PUBLIC_KEY_SHA256" ]] || \
  fail "La huella de la clave pública de release no coincide con la clave fijada."

# Normalizar finales de línea a LF antes de verificar (el manifiesto puede venir con CRLF desde Windows)
# Usamos sed para limpiar in-place y evitar diferencias de hash por EOL
sed -i 's/\r$//' "$TMP_DIR/SHA256SUMS.txt"

openssl pkeyutl -verify -rawin -pubin \
  -inkey "$TMP_DIR/SocksDeck-Release-Public-Key.pub" \
  -in "$TMP_DIR/SHA256SUMS.txt" \
  -sigfile "$TMP_DIR/SHA256SUMS.txt.sig" >/dev/null 2>&1 || \
  fail "La firma Ed25519 del manifiesto de release no es válida."

EXPECTED_SHA="$(awk -v n="$ASSET" '$2==n || $2=="*"n {print $1; exit}' "$TMP_DIR/SHA256SUMS.txt")"
[[ "$EXPECTED_SHA" =~ ^[a-fA-F0-9]{64}$ ]] || fail "SHA256SUMS.txt no contiene el hash de $ASSET."
printf '%s  %s\n' "$EXPECTED_SHA" "$TMP_DIR/$ASSET" | sha256sum --check --status || \
  fail "El SHA-256 del paquete no coincide."
ok "Paquete verificado correctamente (firma Ed25519 + SHA-256)"

step "Validando y extrayendo el paquete"
python3 - "$TMP_DIR/$ASSET" <<'PY' || fail "El archivo descargado no pasó la validación de seguridad."
import os, pathlib, sys, tarfile
if os.path.getsize(sys.argv[1]) > 1024 * 1024 * 1024:
    raise SystemExit("Compressed archive exceeds the 1 GiB download limit")
with tarfile.open(sys.argv[1], "r:gz") as archive:
    seen = {}
    total = 0
    for index, member in enumerate(archive, start=1):
        path = pathlib.PurePosixPath(member.name)
        if index > 100000 or path.is_absolute() or ".." in path.parts:
            raise SystemExit(f"Unsafe archive entry: {member.name}")
        normalized = str(path)
        if member.name == "" or normalized in seen:
            raise SystemExit(f"Duplicate or empty archive path: {member.name}")
        if not (member.isfile() or member.isdir()):
            raise SystemExit(f"Unsupported archive entry type: {member.name}")
        if normalized in ("", ".") and not member.isdir():
            raise SystemExit("Archive root entry must be a directory")
        for parent in path.parents:
            parent_name = str(parent)
            if parent_name in seen and seen[parent_name] == "file":
                raise SystemExit(f"Archive file is used as a parent directory: {parent_name}")
        if member.isfile() and any(existing.startswith(normalized + "/") for existing in seen):
            raise SystemExit(f"Archive file conflicts with an existing child path: {normalized}")
        seen[normalized] = "file" if member.isfile() else "dir"
        total += member.size
        if member.size < 0 or total > 2 * 1024 * 1024 * 1024:
            raise SystemExit("Archive exceeds the 2 GiB uncompressed size limit")
PY

mkdir -p "$TMP_DIR/payload"
tar -xzf "$TMP_DIR/$ASSET" -C "$TMP_DIR/payload" --no-same-owner --no-same-permissions
PAYLOAD="$TMP_DIR/payload"
[[ -f "$PAYLOAD/install.sh" && -f "$PAYLOAD/deploy/installer/linux/install-standalone.sh" && -d "$PAYLOAD/wwwroot" ]] || \
  fail "El paquete no contiene los componentes esperados de SocksDeck."
[[ -x "$PAYLOAD/SocksDeck.Api" || -f "$PAYLOAD/SocksDeck.Api" ]] || fail "El paquete no contiene el binario SocksDeck.Api."
chmod +x "$PAYLOAD/install.sh"
ok "Paquete extraído"

# ── Ejecutar instalador oficial ───────────────────────────────────────────────
step "Iniciando instalación de SocksDeck ADM"
printf '\n'

if [[ "$UNINSTALL" -eq 1 ]]; then
  INSTALL_ARGS=(--uninstall --lang "$LANG_CODE")
else
  INSTALL_ARGS=(
    --profile "$PROFILE"
    --lang "$LANG_CODE"
    --socks-port "$SOCKS_PORT"
    --http-port "$PROXY_HTTP_PORT"
    --panel-port "$PANEL_PORT"
    --xray-port "$XRAY_PORT"
    --shadowsocks-port "$SHADOWSOCKS_PORT"
    --non-interactive
  )
  if [[ "$MODE" == "ip" ]]; then
    INSTALL_ARGS+=(--ip "$DOMAIN")
  else
    INSTALL_ARGS+=(--domain "$DOMAIN")
  fi
  if [[ -n "$ADM_KEY" ]]; then
    INSTALL_ARGS+=(--adm-key "$ADM_KEY")
    [[ -n "$ADM_API" ]] && INSTALL_ARGS+=(--api "$ADM_API")
  else
    INSTALL_ARGS+=(--no-key)
  fi
  [[ "$FORCE" -eq 1 ]] && INSTALL_ARGS+=(--force)
  [[ "$DRY_RUN" -eq 1 ]] && INSTALL_ARGS+=(--dry-run)
  [[ "$PREVIEW" -eq 1 ]] && INSTALL_ARGS+=(--preview)
fi

if ! bash "$PAYLOAD/install.sh" "${INSTALL_ARGS[@]}"; then
  err "La instalación falló. Revisa /var/log/socksdeck-install.log (si existe) o el mensaje anterior."
  exit 1
fi

if [[ "$UNINSTALL" -eq 1 ]]; then
  exit 0
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf '\n%s✓ Preflight completado (modo simulación; no se modificó el sistema).%s\n\n' "$C_GREEN" "$C_RESET"
  exit 0
fi

# ── Resumen final ─────────────────────────────────────────────────────────────
HOST_FOR_PROXY="${VPS_IP:-$DOMAIN}"
printf '\n'
printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_GREEN" "$C_RESET"
printf '%s║%s  %sInstalación completada%s                                            %s║%s\n' "$C_GREEN" "$C_RESET" "$C_BOLD$C_GREEN" "$C_RESET" "$C_GREEN" "$C_RESET"
printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_GREEN" "$C_RESET"
printf '\n'
printf '  %sPanel web:%s        %s%s%s\n' "$C_CYAN" "$C_RESET" "$C_BOLD$C_WHITE" "$PANEL_URL" "$C_RESET"
printf '  %sSOCKS5:%s           %s\n' "$C_CYAN" "$C_RESET" "${HOST_FOR_PROXY:-$DOMAIN}:$SOCKS_PORT"
printf '  %sHTTP CONNECT:%s     %s\n' "$C_CYAN" "$C_RESET" "${HOST_FOR_PROXY:-$DOMAIN}:$PROXY_HTTP_PORT"
printf '  %sPerfil:%s           %s\n' "$C_CYAN" "$C_RESET" "$PROFILE"
printf '  %sLicencia:%s         %s\n' "$C_CYAN" "$C_RESET" "$([[ -n "$ADM_KEY" ]] && echo "ADM activada" || echo "modo gratuito")"
printf '\n'
printf '  %sPrimer acceso:%s abre el panel y crea el administrador local.\n' "$C_BOLD" "$C_RESET"
printf '  %sCLI:%s           socksdeck status | socksdeck menu\n' "$C_BOLD" "$C_RESET"
if [[ "$MODE" == "ip" ]]; then
  printf '  %sFirewall:%s      permite TCP/%s en el security group del VPS si aún no lo hiciste.\n' "$C_BOLD" "$C_RESET" "$PANEL_PORT"
fi
printf '\n'
