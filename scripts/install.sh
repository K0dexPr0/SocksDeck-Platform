#!/usr/bin/env bash
# SocksDeck ADM — Orquestador de instalación/reinstalación.
# Delegado desde `socksdeck install` o menú. Si existe un bundle extraído
# usa su instalador local; si no, ejecuta el instalador oficial de GitHub.
set -Euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SOCKSDECK_DIR="${SOCKSDECK_DIR:-/opt/socksdeck}"
LOG_DIR="/var/log/socksdeck"
LOG_FILE="$LOG_DIR/install.log"
GITHUB_INSTALL_URL="${SOCKSDECK_INSTALL_URL:-https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh}"

if [[ "$(id -u)" -eq 0 ]]; then
  mkdir -p "$LOG_DIR" 2>/dev/null || true
else
  LOG_FILE=""
fi

# 1) Bundle extraído (layout: <root>/scripts/install.sh + deploy/installer/linux/install-standalone.sh)
ROOT_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
BUNDLED_INSTALLER="$ROOT_DIR/deploy/installer/linux/install-standalone.sh"

run_logged() {
  if [[ -n "$LOG_FILE" ]]; then
    "$@" 2>&1 | tee -a "$LOG_FILE"
  else
    "$@"
  fi
}

if [[ -x "$BUNDLED_INSTALLER" || -f "$BUNDLED_INSTALLER" ]]; then
  echo "Usando instalador local del bundle SocksDeck..."
  run_logged bash "$BUNDLED_INSTALLER" "$@"
  exit $?
fi

# 2) Instalación/reinstalación desde GitHub (script oficial, verificado por firma)
if ! command -v curl >/dev/null 2>&1; then
  echo "error=curl_required" >&2
  echo "Instala curl o descarga el instalador desde GitHub Releases:" >&2
  echo "  $GITHUB_INSTALL_URL" >&2
  exit 1
fi

echo "Descargando instalador oficial de SocksDeck desde GitHub..."
TMP_INSTALLER="$(mktemp /tmp/socksdeck-install.XXXXXX.sh)"
trap 'rm -f "$TMP_INSTALLER"' EXIT
if ! curl -4 -fsSL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 120 \
    "$GITHUB_INSTALL_URL" -o "$TMP_INSTALLER"; then
  echo "error=github_installer_download_failed" >&2
  exit 1
fi
chmod 0700 "$TMP_INSTALLER"
run_logged bash "$TMP_INSTALLER" "$@"
