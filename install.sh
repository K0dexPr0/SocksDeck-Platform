#!/usr/bin/env bash
# =============================================================================
# SocksDeck ADM — Instalador de un comando (estilo Hiddify Manager)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash
#
# Descarga el release bundle pre-compilado, lo verifica y lo instala.
# Sin clave de licencia obligatoria. Panel por http://IP:PUERTO si no hay dominio.
# =============================================================================
set -Eeuo pipefail

# ── Colores estilo Hiddify ──
C_RESET="\033[0m"
C_BOLD="\033[1m"
C_CYAN="\033[38;5;45m"
C_EMERALD="\033[38;5;48m"
C_AMBER="\033[38;5;214m"
C_CRIMSON="\033[38;5;197m"
C_WHITE="\033[38;5;255m"

have_tty() { [[ -t 1 ]] && [[ -z "${NO_COLOR:-}" ]] && [[ "${TERM:-dumb}" != "dumb" ]]; }
c() { if have_tty; then printf '%s' "$1"; fi; }

log()   { printf '%b[%s]%b %s\n' "$(c $C_CYAN)" "$(date '+%H:%M:%S')" "$(c $C_RESET)" "$*"; }
ok()    { printf '%b✓%b %s\n' "$(c $C_EMERALD)" "$(c $C_RESET)" "$*"; }
warn()  { printf '%b⚠%b %s\n' "$(c $C_AMBER)" "$(c $C_RESET)" "$*"; }
err()   { printf '%b✗%b %s\n' "$(c $C_CRIMSON)" "$(c $C_RESET)" "$*" >&2; }
info()  { printf '%bℹ%b %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$*"; }

spin() {
  local pid=$1 msg=$2
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏' i=0
  while kill -0 "$pid" 2>/dev/null; do
    i=$(( (i+1) % 10 ))
    printf '\r%s%s%s %s' "$(c $C_CYAN)" "${frames:$i:1}" "$(c $C_RESET)" "$msg"
    sleep 0.1
  done
  printf '\r\033[K'
}

# ── Valores por defecto ──
DOMAIN="${SOCKSDECK_DOMAIN:-}"
HTTP_PORT="${SOCKSDECK_HTTP_PORT:-8080}"
SOCKS_PORT="${SOCKSDECK_SOCKS_PORT:-1080}"
PROFILE="${SOCKSDECK_PROFILE:-lite}"
ADM_KEY="${SOCKSDECK_ADM_KEY:-}"
NON_INTERACTIVE=1
ADM_API="${SOCKSDECK_API:-https://api.socksdeck-jdlc.online/v1}"

usage() {
  cat <<EOF
SocksDeck ADM — Instalador de un comando desde GitHub

  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash

Opciones (variable de entorno o --opcion=valor):

  SOCKSDECK_DOMAIN / --domain=FQDN      Dominio del panel (opcional; sin él: http://IP:PUERTO)
  SOCKSDECK_HTTP_PORT / --http-port=N   Puerto del panel (defecto 8080)
  SOCKSDECK_SOCKS_PORT / --socks-port=N Puerto SOCKS5 (defecto 1080)
  SOCKSDECK_PROFILE / --profile=lite|full  (defecto lite)
  SOCKSDECK_ADM_KEY / --adm-key=KEY     Clave de licencia ADM (opcional; modo gratuito sin ella)
  SOCKSDECK_NO_KEY / --no-key           Forzar modo gratuito
  --help / -h                           Esta ayuda

Ejemplos:

  # Gratuito, rápido, por IP (sin clave, sin dominio)
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash

  # Con dominio y clave
  SOCKSDECK_DOMAIN=panel.midominio.com SOCKSDECK_ADM_KEY=ADM-ABCD-EFGH-IJKL \\
    bash <(curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh)

  # Perfil completo con puertos personalizados
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh \\
    | bash -s -- --profile full --http-port 8443 --socks-port 1080
EOF
  exit 0
}

# ── Parsear argumentos ──
while (($#)); do
  case "$1" in
    --domain) [[ $# -ge 2 ]] || { err "Falta valor para --domain"; exit 64; }; DOMAIN="$2"; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; shift ;;
    --http-port) [[ $# -ge 2 ]] || { err "Falta valor para --http-port"; exit 64; }; HTTP_PORT="$2"; shift 2 ;;
    --http-port=*) HTTP_PORT="${1#*=}"; shift ;;
    --socks-port) [[ $# -ge 2 ]] || { err "Falta valor para --socks-port"; exit 64; }; SOCKS_PORT="$2"; shift 2 ;;
    --socks-port=*) SOCKS_PORT="${1#*=}"; shift ;;
    --profile) [[ $# -ge 2 ]] || { err "Falta valor para --profile"; exit 64; }; PROFILE="$2"; shift 2 ;;
    --profile=*) PROFILE="${1#*=}"; shift ;;
    --adm-key) [[ $# -ge 2 ]] || { err "Falta valor para --adm-key"; exit 64; }; ADM_KEY="$2"; shift 2 ;;
    --adm-key=*) ADM_KEY="${1#*=}"; shift ;;
    --no-key) ADM_KEY=""; shift ;;
    --help|-h) usage ;;
    *) err "Argumento desconocido: $1"; usage; exit 64 ;;
  esac
done

# ── Validaciones básicas ──
case "$PROFILE" in
  full|lite) ;;
  *) err "Perfil inválido: $PROFILE (usa lite o full)"; exit 64 ;;
esac

for p in "$HTTP_PORT" "$SOCKS_PORT"; do
  [[ "$p" =~ ^[0-9]+$ ]] || { err "Puerto inválido: $p"; exit 64; }
  (( p >= 1024 && p <= 65535 )) || { err "Puerto fuera de rango: $p"; exit 64; }
done

if [[ "$EUID" -ne 0 ]]; then
  err "Este script debe ejecutarse como root (usa sudo)."
  exit 77
fi

for cmd in curl tar sha256sum awk hostname; do
  command -v "$cmd" >/dev/null 2>&1 || { err "Falta dependencia: $cmd"; exit 1; }
done

# ── Detectar arquitectura ──
ARCH="$(uname -m 2>/dev/null || echo unknown)"
case "$ARCH" in
  x86_64|amd64) ARCH_NAME="linux-x64"; BUNDLE="SocksDeck-ControlPlane-linux-x64.tgz" ;;
  aarch64|arm64) ARCH_NAME="linux-arm64"; BUNDLE="SocksDeck-ControlPlane-linux-arm64.tgz" ;;
  *) err "Arquitectura no soportada: $ARCH"; exit 1 ;;
esac

# ── Detectar IP del VPS ──
VPS_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
[[ -z "$VPS_IP" || "$VPS_IP" == "0.0.0.0" ]] && VPS_IP="$(hostname -i 2>/dev/null || echo '0.0.0.0')"

# ── Banner ──
printf '\n'
printf '%b================================================================%b\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '%b  SocksDeck ADM — Instalación desde GitHub%b\n' "$(c $C_BOLD)$(c $C_WHITE)" "$(c $C_RESET)"
printf '%b================================================================%b\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '\n'
printf '  %bModo:%b         %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$PROFILE"
printf '  %bPuerto HTTP:%b  %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$HTTP_PORT"
printf '  %bPuerto SOCKS5:%b %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$SOCKS_PORT"
printf '  %bLicencia:%b     %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "${ADM_KEY:-gratuita (sin clave)}"
printf '  %bIP del VPS:%b   %s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$VPS_IP"
printf '\n'

# ── Descargar el release bundle pre-compilado ──
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

log "Descargando release bundle ($ARCH_NAME) desde el servidor de licencias..."

# Obtener SHA-256 esperado del manifest
MANIFEST_URL="${ADM_API%/v1}/v1/manifest"
log "Consultando manifest: $MANIFEST_URL"

MANIFEST_FILE="$TMP_DIR/manifest.json"
if ! curl -fsS --max-time 30 "$MANIFEST_URL" -o "$MANIFEST_FILE" 2>/dev/null; then
  err "No se puede conectar a $MANIFEST_URL"
  err "Verifica que el VPS tenga acceso a internet y a api.socksdeck-jdlc.online"
  exit 1
fi

# Extraer SHA-256 usando python3 si está disponible, sino grep/awk
if command -v python3 >/dev/null 2>&1; then
  EXPECTED_SHA="$(python3 -c "
import json, sys
with open('$MANIFEST_FILE') as f:
    m = json.load(f)
arch = '$ARCH_NAME'
bundle = '$BUNDLE'
if arch not in m:
    print('ARCH_NOT_FOUND', file=sys.stderr); sys.exit(1)
if 'sha256' not in m[arch]:
    print('SHA256_NOT_FOUND', file=sys.stderr); sys.exit(1)
print(m[arch]['sha256'])
" 2>/dev/null)"
else
  EXPECTED_SHA="$(grep -o '"sha256"[[:space:]]*:[[:space:]]*"[0-9a-f]*"' "$MANIFEST_FILE" | head -1 | grep -o '[0-9a-f]\{64\}')"
fi

if [[ -z "$EXPECTED_SHA" || "$EXPECTED_SHA" == "ARCH_NOT_FOUND" || "$EXPECTED_SHA" == "SHA256_NOT_FOUND" ]]; then
  err "No se pudo extraer SHA-256 del manifest."
  err "Contenido del manifest:"
  cat "$MANIFEST_FILE" | head -20
  exit 1
fi
info "SHA-256 esperado: ${EXPECTED_SHA:0:16}..."

# Descargar el bundle
BUNDLE_URL="https://api.socksdeck-jdlc.online/v1/blob/${BUNDLE}"
log "Descargando bundle desde $BUNDLE_URL..."
(
  curl -fsS --retry 3 --retry-delay 3 --connect-timeout 30 --max-time 600 \
    "$BUNDLE_URL" -o "$TMP_DIR/$BUNDLE" &
  spin $! "Descargando $BUNDLE..."
)

if [[ ! -s "$TMP_DIR/$BUNDLE" ]]; then
  err "No se pudo descargar el bundle desde $BUNDLE_URL"
  exit 1
fi

# Verificar SHA-256
ACTUAL_SHA="$(sha256sum "$TMP_DIR/$BUNDLE" | awk '{print $1}')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  err "SHA-256 no coincide:"
  err "  Esperado: $EXPECTED_SHA"
  err "  Obtenido: $ACTUAL_SHA"
  exit 1
fi
ok "SHA-256 verificado"

# ── Extraer ──
log "Extrayendo bundle..."
(
  tar -xzf "$TMP_DIR/$BUNDLE" -C "$TMP_DIR" &
  spin $! "Extrayendo archivos..."
)

RELEASE_DIR="$TMP_DIR"
INSTALLER="$RELEASE_DIR/deploy/installer/linux/install-standalone.sh"
if [[ ! -f "$INSTALLER" ]]; then
  err "El instalador no se encontró en el bundle descargado."
  exit 1
fi
ok "Bundle extraído correctamente"

# ── Ejecutar instalador ──
log "Ejecutando instalador de SocksDeck..."
printf '\n'

INSTALL_ARGS=(
  --domain "$DOMAIN"
  --ip "$VPS_IP"
  --http-port "$HTTP_PORT"
  --socks-port "$SOCKS_PORT"
  --profile "$PROFILE"
  --non-interactive
)
[[ -n "$ADM_KEY" ]] && INSTALL_ARGS+=(--adm-key "$ADM_KEY") || INSTALL_ARGS+=(--no-key)

bash "$INSTALLER" "${INSTALL_ARGS[@]}"

echo ""
printf '%b================================================================%b\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '%b  ¡Instalación completada!%b\n' "$(c $C_BOLD)$(c $C_EMERALD)" "$(c $C_RESET)"
printf '%b================================================================%b\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '\n'
if [[ -z "$DOMAIN" ]]; then
  printf '  %bPanel web:%b   http://%s:%s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$VPS_IP" "$HTTP_PORT"
else
  printf '  %bPanel web:%b   https://%s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$DOMAIN"
fi
printf '  %bSOCKS5:%b       %s:%s\n' "$(c $C_CYAN)" "$(c $C_RESET)" "$VPS_IP" "$SOCKS_PORT"
printf '  %bMenú ADM:%b     sudo socksdeck menu\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '  %bEstado:%b       sudo socksdeck status\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '\n'
printf '  %bModo gratuito sin clave de licencia.%b\n' "$(c $C_CYAN)" "$(c $C_RESET)"
printf '\n'