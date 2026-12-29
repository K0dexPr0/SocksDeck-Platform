#!/usr/bin/env bash
# Public-release bootstrap. Run as a normal user; sudo is invoked only after
# the release asset has been downloaded and its SHA-256 has been verified.
set -Eeuo pipefail
IFS=$'\n\t'

REPO="K0dexPr0/SocksDeck-Platform"
API="https://api.github.com/repos/${REPO}/releases/latest"
TMP=""
DOMAIN=""
PROFILE="full"
DRY_RUN=0
PINNED_RELEASE_PUBLIC_KEY_SHA256="bb80d4434c3cc732455e33c82652d8a626a6fc76ded12d293a12f48958a10124"

log(){ printf '[SocksDeck installer] %s\n' "$*"; }
fail(){ log "ERROR: $*"; exit 1; }
cleanup(){ [[ -z "$TMP" || ! -d "$TMP" ]] || rm -rf "$TMP"; }
trap cleanup EXIT

usage(){
  cat <<'EOF'
SocksDeck VPS bootstrap

Usage:
  bash install-vps.sh --domain panel.example.com [--profile full|lite] [--dry-run]

Requirements:
  curl, python3, tar, sha256sum, awk, uname, openssl, and sudo.

The repository and its stable GitHub Releases are public. No GitHub CLI,
GitHub account, access token, or private credential is required.
This bootstrap downloads the latest stable release, verifies the Ed25519 signature
of SHA256SUMS.txt using a pinned public-key fingerprint, verifies the package hash,
and only then invokes the installer.
EOF
}

while (($#)); do
  case "$1" in
    --domain) [[ $# -ge 2 ]] || fail "--domain requiere un valor"; DOMAIN="$2"; shift 2 ;;
    --profile) [[ $# -ge 2 ]] || fail "--profile requiere un valor"; PROFILE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) fail "argumento desconocido: $1" ;;
  esac
done

[[ "$PROFILE" == "full" || "$PROFILE" == "lite" ]] || fail "El perfil debe ser full o lite."
[[ -n "$DOMAIN" ]] || fail "Indica --domain panel.example.com"
DOMAIN="$(printf '%s' "$DOMAIN" | tr '[:upper:]' '[:lower:]')"
[[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || fail "Dominio FQDN inv??lido."
[[ "$EUID" -ne 0 ]] || fail "Ejecuta este bootstrap como usuario normal; el instalador solicitar?? sudo al final."
[[ "$PINNED_RELEASE_PUBLIC_KEY_SHA256" =~ ^[a-fA-F0-9]{64}$ ]] || fail "La clave p??blica Ed25519 de releases a??n no est?? fijada en este bootstrap; instalaci??n bloqueada por seguridad."

for cmd in curl python3 tar sha256sum awk uname sudo openssl; do
  command -v "$cmd" >/dev/null || fail "Falta dependencia: $cmd"
done

case "$(uname -m)" in
  x86_64|amd64) RID="linux-x64" ;;
  aarch64|arm64) RID="linux-arm64" ;;
  *) fail "Arquitectura no soportada: $(uname -m)" ;;
esac

TMP="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-install.XXXXXX")"
chmod 0700 "$TMP"

log "Consultando la ??ltima versi??n estable p??blica..."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 \
  -H 'Accept: application/vnd.github+json' \
  -H 'X-GitHub-Api-Version: 2022-11-28' \
  "$API" -o "$TMP/release.json" || fail "No se pudo consultar GitHub Releases."

python3 - "$TMP/release.json" "$RID" "$TMP/release.env" <<'PY'
import json, re, sys
from urllib.parse import urlparse

release_path, rid, output_path = sys.argv[1:]
with open(release_path, encoding="utf-8") as stream:
    release = json.load(stream)

if release.get("draft") or release.get("prerelease"):
    raise SystemExit("La versi??n m??s reciente no es estable.")

tag = release.get("tag_name", "")
if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?", tag):
    raise SystemExit("Etiqueta de release inv??lida.")

asset = f"SocksDeck-ControlPlane-{rid}.tar.gz"
assets = {item.get("name"): item.get("browser_download_url") for item in release.get("assets", [])}
package_url = assets.get(asset)
sums_url = assets.get("SHA256SUMS.txt")
signature_url = assets.get("SHA256SUMS.txt.sig")
public_key_url = assets.get("SocksDeck-Release-Public-Key.pub")

def valid_asset_url(value, name):
    parsed = urlparse(value or "")
    expected = f"/K0dexPr0/SocksDeck-Platform/releases/download/{tag}/{name}"
    return (parsed.scheme == "https" and parsed.netloc == "github.com" and
            parsed.path == expected and not parsed.query and not parsed.fragment)

if (not valid_asset_url(package_url, asset) or
    not valid_asset_url(sums_url, "SHA256SUMS.txt") or
    not valid_asset_url(signature_url, "SHA256SUMS.txt.sig") or
    not valid_asset_url(public_key_url, "SocksDeck-Release-Public-Key.pub")):
    raise SystemExit(f"Release incompleta o URL de asset no confiable: {asset}.")

with open(output_path, "w", encoding="ascii") as stream:
    stream.write(f"{tag}\n{asset}\n{package_url}\n{sums_url}\n{signature_url}\n{public_key_url}\n")
PY
[[ -s "$TMP/release.env" ]] || fail "La release no contiene los assets esperados."
mapfile -t RELEASE < "$TMP/release.env"
[[ "${#RELEASE[@]}" -eq 6 ]] || fail "No se pudo interpretar la metadata de la release."
TAG="${RELEASE[0]}"
ASSET="${RELEASE[1]}"
PACKAGE_URL="${RELEASE[2]}"
SUMS_URL="${RELEASE[3]}"
SIGNATURE_URL="${RELEASE[4]}"
PUBLIC_KEY_URL="${RELEASE[5]}"

log "Descargando $TAG ($ASSET)..."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 --max-filesize 1073741824 "$PACKAGE_URL" -o "$TMP/$ASSET" || fail "No se pudo descargar el paquete."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 --max-filesize 16384 "$SUMS_URL" -o "$TMP/SHA256SUMS.txt" || fail "No se pudo descargar el manifiesto SHA-256."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 --max-filesize 16384 "$SIGNATURE_URL" -o "$TMP/SHA256SUMS.txt.sig" || fail "No se pudo descargar la firma Ed25519."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 --max-filesize 16384 "$PUBLIC_KEY_URL" -o "$TMP/SocksDeck-Release-Public-Key.pub" || fail "No se pudo descargar la clave p??blica Ed25519."

[[ -s "$TMP/$ASSET" && -s "$TMP/SHA256SUMS.txt" && -s "$TMP/SHA256SUMS.txt.sig" && -s "$TMP/SocksDeck-Release-Public-Key.pub" ]] || fail "Faltan el paquete, el manifiesto, la firma o la clave p??blica."
ACTUAL_KEY_SHA256="$(sha256sum "$TMP/SocksDeck-Release-Public-Key.pub" | awk '{print $1}')"
[[ "$ACTUAL_KEY_SHA256" == "$PINNED_RELEASE_PUBLIC_KEY_SHA256" ]] || fail "La huella de la clave p??blica de release no coincide con la clave fijada."
openssl pkeyutl -verify -rawin -pubin -inkey "$TMP/SocksDeck-Release-Public-Key.pub" -in "$TMP/SHA256SUMS.txt" -sigfile "$TMP/SHA256SUMS.txt.sig" >/dev/null 2>&1 || fail "La firma Ed25519 del manifiesto no es v??lida; paquete rechazado."
EXPECTED="$(awk -v n="$ASSET" '$2==n || $2=="*"n {print $1}' "$TMP/SHA256SUMS.txt")"
[[ "$EXPECTED" =~ ^[a-fA-F0-9]{64}$ ]] || fail "El manifiesto no contiene un SHA-256 v??lido para $ASSET."
printf '%s  %s\n' "$EXPECTED" "$TMP/$ASSET" | sha256sum --check --status || fail "El checksum no coincide; paquete rechazado."

# First-pass validation runs before extraction; reject unsafe paths, links and special files.
python3 - "$TMP/$ASSET" <<'PY'
import os, pathlib, sys, tarfile
if os.path.getsize(sys.argv[1]) > 1024 * 1024 * 1024:
    raise SystemExit("Compressed archive exceeds the 1 GiB download limit")
with tarfile.open(sys.argv[1], "r:gz") as archive:
    seen={}
    total=0
    for index, member in enumerate(archive, start=1):
        path=pathlib.PurePosixPath(member.name)
        if index > 100000 or path.is_absolute() or ".." in path.parts:
            raise SystemExit(f"Unsafe archive entry: {member.name}")
        normalized=str(path)
        if member.name == "" or normalized in seen:
            raise SystemExit(f"Duplicate or empty archive path: {member.name}")
        if not (member.isfile() or member.isdir()):
            raise SystemExit(f"Unsupported archive entry type: {member.name}")
        if normalized in ("", ".") and not member.isdir():
            raise SystemExit("Archive root entry must be a directory")
        for parent in path.parents:
            parent_name=str(parent)
            if parent_name in seen and seen[parent_name] == "file":
                raise SystemExit(f"Archive file is used as a parent directory: {parent_name}")
        if member.isfile() and any(existing.startswith(normalized + "/") for existing in seen):
            raise SystemExit(f"Archive file conflicts with an existing child path: {normalized}")
        seen[normalized] = "file" if member.isfile() else "dir"
        total += member.size
        if member.size < 0 or total > 2 * 1024 * 1024 * 1024:
            raise SystemExit("Archive expansion limit exceeded (2 GiB)")
PY

mkdir "$TMP/payload"
tar --extract --gzip --file "$TMP/$ASSET" --directory "$TMP/payload" --no-same-owner --no-same-permissions
[[ -f "$TMP/payload/install.sh" && -f "$TMP/payload/deploy/installer/linux/install-standalone.sh" ]] || fail "El paquete no contiene los componentes esperados del instalador."

log "Paquete $TAG descargado y verificado. Se ejecutar?? el preflight del instalador."
if [[ "$DRY_RUN" -eq 1 ]]; then
  bash "$TMP/payload/install.sh" --profile "$PROFILE" --domain "$DOMAIN" --dry-run
  exit 0
fi

sudo bash "$TMP/payload/install.sh" --profile "$PROFILE" --domain "$DOMAIN"
