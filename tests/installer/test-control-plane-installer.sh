#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/install-control-plane.sh"
bash -n "$SCRIPT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FIXTURE="$TMP/bundle"
mkdir -p "$FIXTURE/deploy/installer/linux" "$FIXTURE/deploy/systemd" "$FIXTURE/wwwroot"
cp "$SCRIPT" "$FIXTURE/deploy/installer/linux/install-control-plane.sh"
cp "$ROOT/deploy/systemd/socksdeck-api.service.example" "$FIXTURE/deploy/systemd/"
printf '#!/bin/sh\nexit 0\n' > "$FIXTURE/SocksDeck.Api"
chmod 0755 "$FIXTURE/SocksDeck.Api"
ENV_FILE="$TMP/control-plane.env"
cat > "$ENV_FILE" <<'ENV'
SocksDeck__Database__ConnectionString=Host=localhost;Database=socksdeck;Username=socksdeck_api;Password=fixture;Ssl Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt
SocksDeck__Authentication__Authority=https://identity.example.test/
SocksDeck__Authentication__Audience=socksdeck-api
SocksDeck__Web__ClientId=socksdeck-panel
SocksDeck__Web__Scope=openid profile email api
SocksDeck__Web__RedirectUri=https://panel.example.test/
ENV
chmod 0600 "$ENV_FILE"
CA_FILE="$TMP/postgres-ca.crt"
printf '%s\n' 'fixture CA certificate' > "$CA_FILE"
chmod 0644 "$CA_FILE"

OUTPUT="$(bash "$SCRIPT" --payload "$FIXTURE" --env-file "$ENV_FILE" --postgres-root-cert "$CA_FILE" --dry-run)"
grep -qx 'plan=preserve_existing_database_config=yes' <<<"$OUTPUT"
grep -qx 'plan=enable_service=yes' <<<"$OUTPUT"
grep -qx 'plan=start_service=no' <<<"$OUTPUT"

chmod 0644 "$ENV_FILE"
if bash "$SCRIPT" --payload "$FIXTURE" --env-file "$ENV_FILE" --postgres-root-cert "$CA_FILE" --dry-run >"$TMP/open-env.out" 2>&1; then
  echo "Installer accepted a world-readable environment file." >&2
  exit 1
fi
grep -q 'error=environment_file_world_permissions_too_open' "$TMP/open-env.out"

chmod 0600 "$ENV_FILE"
sed -i 's#Root Certificate=/etc/socksdeck/postgres-ca.crt#Root Certificate=/tmp/wrong-ca.crt#' "$ENV_FILE"
if bash "$SCRIPT" --payload "$FIXTURE" --env-file "$ENV_FILE" --postgres-root-cert "$CA_FILE" --dry-run >"$TMP/wrong-ca.out" 2>&1; then
  echo "Installer accepted a mismatched PostgreSQL CA path." >&2
  exit 1
fi
grep -q 'error=postgres_root_certificate_path_mismatch' "$TMP/wrong-ca.out"
echo "Control-plane installer tests passed."
