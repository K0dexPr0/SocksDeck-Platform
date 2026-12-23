#!/usr/bin/env bash
# SocksDeck VPS bootstrap: download a stable, checksummed release before invoking
# the privileged installer. Run this script as a normal user, not through sudo.
set -Eeuo pipefail
IFS=$'\n\t'
REPO="K0dexPr0/SocksDeck-Platform"
TMP=""
DOMAIN=""
DRY_RUN=0
log(){ printf '[SocksDeck installer] %s\n' "$*"; }
fail(){ log "ERROR: $*"; exit 1; }
cleanup(){ [[ -z "$TMP" || ! -d "$TMP" ]] || rm -rf "$TMP"; }
trap cleanup EXIT
usage(){
  cat <<'EOF'
SocksDeck VPS bootstrap

Usage:
  bash install-vps.sh --domain panel.example.com [--dry-run]

Requirements:
  GitHub CLI (gh), authenticated to a GitHub account that can read the
  private SocksDeck-Platform repository; tar, sha256sum, awk, uname, and sudo.

This script downloads the latest stable release, verifies its SHA-256
manifest, extracts it to a private temporary directory, then invokes
the packaged standalone installer with sudo.
EOF
}
while (($#)); do
  case "$1" in
    --domain) [[ $# -ge 2 ]] || fail "--domain requiere un valor"; DOMAIN="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) fail "argumento desconocido: $1" ;;
  esac
done
[[ -n "$DOMAIN" ]] || fail "Indica --domain panel.example.com"
DOMAIN="$(printf '%s' "$DOMAIN" | tr '[:upper:]' '[:lower:]')"
[[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || fail "Dominio FQDN inválido."
[[ "$EUID" -ne 0 ]] || fail "Ejecuta este bootstrap como usuario normal; el instalador solicitará sudo al final."
for cmd in gh tar sha256sum awk uname sudo; do command -v "$cmd" >/dev/null || fail "Falta dependencia: $cmd"; done
gh auth status --hostname github.com >/dev/null 2>&1 || fail "Autentica primero gh con una cuenta que tenga acceso al repositorio privado: gh auth login"
machine="$(uname -m)"
case "$machine" in
  x86_64|amd64) rid="linux-x64" ;;
  aarch64|arm64) rid="linux-arm64" ;;
  *) fail "Arquitectura no soportada: $machine" ;;
esac
TMP="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-install.XXXXXX")"
chmod 0700 "$TMP"
log "Consultando la última versión estable..."
release="$(gh api "repos/$REPO/releases/latest" --jq '[.tag_name, (.draft|tostring), (.prerelease|tostring)] | @tsv')" || fail "No se pudo consultar GitHub Releases."
IFS=$'\t' read -r tag draft prerelease <<< "$release"
[[ "$draft" == false && "$prerelease" == false ]] || fail "La release más reciente no es estable."
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([+-][A-Za-z0-9.-]+)?$ ]] || fail "Etiqueta de release inválida."
asset="SocksDeck-ControlPlane-$rid.tar.gz"
log "Descargando $tag ($asset)..."
gh release download "$tag" --repo "$REPO" --pattern "$asset" --pattern SHA256SUMS.txt --dir "$TMP" || fail "No se pudieron descargar los assets de la release."
[[ -s "$TMP/$asset" && -s "$TMP/SHA256SUMS.txt" ]] || fail "Faltan el paquete o el manifiesto SHA-256."
expected="$(awk -v n="$asset" '$2==n || $2=="*"n {print $1}' "$TMP/SHA256SUMS.txt")"
[[ "$expected" =~ ^[a-fA-F0-9]{64}$ ]] || fail "El manifiesto no contiene un SHA-256 válido para $asset."
printf '%s  %s\n' "$expected" "$TMP/$asset" | sha256sum --check --status || fail "El checksum no coincide; paquete rechazado."
mkdir "$TMP/payload"
tar --extract --gzip --file "$TMP/$asset" --directory "$TMP/payload" --no-same-owner --no-same-permissions
[[ -f "$TMP/payload/install.sh" && -f "$TMP/payload/deploy/installer/linux/install-standalone.sh" ]] || fail "El paquete no contiene el instalador standalone esperado."
log "Paquete verificado. Se ejecutará el preflight del instalador."
if [[ "$DRY_RUN" -eq 1 ]]; then
  bash "$TMP/payload/install.sh" --domain "$DOMAIN" --dry-run
  exit 0
fi
sudo bash "$TMP/payload/install.sh" --domain "$DOMAIN"
