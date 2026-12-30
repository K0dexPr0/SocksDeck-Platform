#!/usr/bin/env bash
# =============================================================================
# SocksDeck — Instalador de un comando (fork de Hiddify Manager)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash
#
# Sin verificación de firma (como Hiddify Manager). Descarga directamente
# desde GitHub Releases del repositorio público.
# =============================================================================
set -Eeuo pipefail

REPO="K0dexPr0/SocksDeck-Platform"
RELEASE_BASE="https://github.com/${REPO}/releases/latest/download"

log()  { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
step() { printf '\n▸ %s\n' "$*"; }
ok()   { printf '✓ %s\n' "$*"; }
err()  { printf '✗ %s\n' "$*" >&2; }
fail() { err "$*"; exit 1; }

if [[ "$EUID" -ne 0 ]]; then
  err "Este instalador debe ejecutarse como root."
  exit 77
fi

# ── Arquitectura ──────────────────────────────────────────────────────────────
case "$(uname -m 2>/dev/null || true)" in
  x86_64|amd64) RID="linux-x64" ;;
  aarch64|arm64) RID="linux-arm64" ;;
  *) fail "Arquitectura no soportada: $(uname -m)" ;;
esac
ASSET="SocksDeck-ControlPlane-${RID}.tar.gz"

# ── Directorios temporales ─────────────────────────────────────────────────────
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-install.XXXXXX")"
chmod 0700 "$TMP_DIR"
cleanup() { [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]] && rm -rf "$TMP_DIR"; return 0; }
trap cleanup EXIT

fetch() {
  local url="$1" out="$2"
  curl -fL --progress-bar --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 900 "$url" -o "$out"
}

step "Descargando SocksDeck desde GitHub Releases"
fetch "$RELEASE_BASE/$ASSET" "$TMP_DIR/$ASSET"

step "Extrayendo el paquete"
mkdir -p "$TMP_DIR/payload"
tar -xzf "$TMP_DIR/$ASSET" -C "$TMP_DIR/payload" --no-same-owner --no-same-permissions
PAYLOAD="$TMP_DIR/payload"

[[ -f "$PAYLOAD/install.sh" && -f "$PAYLOAD/deploy/installer/linux/install-standalone.sh" ]] || \
  fail "El paquete no contiene los componentes esperados."
chmod +x "$PAYLOAD/install.sh"
ok "Paquete extraído"

step "Iniciando instalación de SocksDeck"
printf '\n'

# Forward all args to the inner installer
if ! bash "$PAYLOAD/install.sh" "$@"; then
  err "La instalación falló."
  exit 1
fi

printf '\n'
ok "Instalación completada"
