#!/usr/bin/env bash
# =============================================================================
# SocksDeck ADM bootstrap (compatibility alias)
#
# The legacy signed-manifest bootstrap depended on a separate license-office
# server. SocksDeck now installs exclusively from the public GitHub repository
# and GitHub Releases through the root install.sh. This wrapper accepts the
# historical flags and forwards them to the official installer so no customer
# path depends on the old server.
# =============================================================================
set -Eeuo pipefail

REPO="K0dexPr0/SocksDeck-Platform"
RAW_INSTALL_URL="https://raw.githubusercontent.com/${REPO}/main/install.sh"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_INSTALLER="${SOCKSDECK_INSTALL_SH:-$SCRIPT_DIR/../../../install.sh}"

if [[ -r "$LOCAL_INSTALLER" && -f "$LOCAL_INSTALLER" ]]; then
  exec bash "$LOCAL_INSTALLER" "$@"
fi

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'EOF'
SocksDeck ADM installer (GitHub Releases)

Usage (recommended):
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh -o /tmp/socksdeck-install.sh
  sudo bash /tmp/socksdeck-install.sh [options]

Options include:
  --ip IPV4                  Serve the panel at http://IPV4:8080 (auto-detected by default)
  --domain FQDN              Serve the panel with Caddy HTTPS on the domain
  --panel-port PORT          Panel port in IP mode (default 8080)
  --profile full|lite        full = 3proxy + Xray + sing-box (default), lite = 3proxy only
  --socks-port / --http-port / --xray-port / --shadowsocks-port PORT
  --key KEY / --key-file PATH Optional ADM license key; omit for free mode
  --no-key                   Force free mode without any license key
  --lang es|en|pt            UI language
  --dry-run / --preview      Validate and show the plan without installing
  --uninstall                Remove SocksDeck completely
  --help                     Show this help
EOF
  exit 0
fi

for cmd in curl mktemp; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "[SocksDeck installer] Falta dependencia: $cmd" >&2; exit 1; }
done
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-bootstrap.XXXXXX")"
chmod 0700 "$TMP_DIR"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

printf '[SocksDeck installer] Descargando el instalador oficial desde GitHub...\n' >&2
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 \
  --max-filesize 1048576 "$RAW_INSTALL_URL" -o "$TMP_DIR/install.sh" || {
  echo "[SocksDeck installer] No se pudo descargar el instalador oficial desde GitHub." >&2
  exit 1
}
set +e
bash "$TMP_DIR/install.sh" "$@"
status=$?
set -e
if (( status != 0 )); then
  echo "[SocksDeck installer] El instalador oficial falló (código $status)." >&2
  exit "$status"
fi
