#!/usr/bin/env bash
# =============================================================================
# ADM · ETAPA 1 (bootstrap). Se sirve en /i  (https://api.socksdeck-jdlc.online/i)
# Nunca ejecuta nada del servidor sin antes verificar la firma ed25519 del
# manifest. Si la firma no cierra, aborta: un host comprometido no instala nada.
# =============================================================================
set -Eeuo pipefail
export LC_ALL=C.UTF-8

ADM_API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"
ADM_BASE="${ADM_API%/v1}"
ADM_BOOTSTRAP_URL="${ADM_BOOTSTRAP_URL:-${ADM_BASE}/i}"
ADM_SIGNER='adm-release@socksdeck-jdlc.online'
# Clave pública del firmante (coleccionable en keys/allowed_signers)
ADM_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICJbH7oK8mFfnja2GdHldzB1Vo/IRFpnfyEYKNaFRWFz'
ADM_NS='adm-release'
KEY="${1:-}"

die() { printf '\n\e[1;31m✖ %s\e[0m\n\n' "$2"; exit "$1"; }

for d in curl ssh-keygen sha256sum tar; do
  command -v "$d" >/dev/null 2>&1 || die 10 "Falta '$d' en el sistema."
done
[ "$(id -u)" -eq 0 ] || die 20 "Corré como root: sudo bash <(curl -fsSL $ADM_BOOTSTRAP_URL) $KEY"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
printf '%s %s\n' "$ADM_SIGNER" "$ADM_PUBKEY" > "$T/allowed"

printf '\n  \e[38;2;45;212;232mADM\e[0m · verificando origen…\n'

curl -4 -fsS --max-time 20 "$ADM_API/manifest"     -o "$T/m.json"     || die 30 "No se pudo leer el manifest."
curl -4 -fsS --max-time 20 "$ADM_API/manifest.sig" -o "$T/m.sig"    || die 30 "No se pudo leer la firma."

# Verificación de firma ed25519 (bootstrap‑only, sin dependencias nuevas)
ssh-keygen -Y verify -f "$T/allowed" -I "$ADM_SIGNER" -n "$ADM_NS" -s "$T/m.sig" \
  < "$T/m.json" >/dev/null 2>&1 \
  || die 32 "La firma del manifest NO es válida. No se instala nada."

SHA=$(sed -n 's/.*"installer"[^}]*"sha256":"\([0-9a-f]\{64\}\)".*/\1/p' "$T/m.json")
[ -n "$SHA" ] || die 32 "Manifest sin hash de instalador."

curl -4 -fsS --max-time 60 "$ADM_API/blob/installer.tgz" -o "$T/installer.tgz" || die 30 "No se pudo bajar el instalador."
printf '%s  %s\n' "$SHA" "$T/installer.tgz" | sha256sum -c --status || die 33 "El instalador no coincide con el hash firmado."

# Extract a staging dir (no escribir directamente sobre /etc /usr etc.)
STAGE="$(mktemp -d)"
tar -xzf "$T/installer.tgz" -C "$STAGE" install.sh || die 40 "Paquete corrupto."
chmod +x "$STAGE/install.sh"

# --- Pasar el testigo al instalador real, pasándole la key ---
exec bash "$STAGE/install.sh" --key "$KEY" --api "$ADM_API"