#!/usr/bin/env bash
# =============================================================================
# SocksDeck VPS bootstrap (compatibility alias)
#
# Customer installations live in the repository root install.sh, which downloads
# signed release artifacts from GitHub Releases and verifies them with a pinned
# Ed25519 public key. This file is kept so existing commands keep working; it
# never talks to any SocksDeck server other than GitHub.
# =============================================================================
set -Eeuo pipefail

REPO="K0dexPr0/SocksDeck-Platform"
RAW_INSTALL_URL="https://raw.githubusercontent.com/${REPO}/main/install.sh"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_INSTALLER="${SOCKSDECK_INSTALL_SH:-$SCRIPT_DIR/install.sh}"

if [[ -r "$LOCAL_INSTALLER" && -f "$LOCAL_INSTALLER" ]]; then
  exec bash "$LOCAL_INSTALLER" "$@"
fi

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  cat <<'EOF'
SocksDeck VPS installer (GitHub Releases)

Usage:
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash
  curl -fsSL .../install.sh | sudo bash -s -- [--profile full|lite] [--ip IPV4 | --domain FQDN]
                                                [--panel-port PORT] [--socks-port PORT]
                                                [--http-port PORT] [--lang es|en|pt]
                                                [--no-key | --key ADM-XXXX-XXXX-XXXX]
                                                [--dry-run] [--preview] [--uninstall] [--help]

This compatibility wrapper downloads the official root installer from GitHub.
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
