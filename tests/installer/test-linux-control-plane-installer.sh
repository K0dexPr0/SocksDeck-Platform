#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALLER="$ROOT/deploy/installer/linux/install-control-plane.sh"
UNINSTALLER="$ROOT/deploy/installer/linux/uninstall-control-plane.sh"
bash -n "$INSTALLER"
bash -n "$UNINSTALLER"
bash "$INSTALLER" --help >/dev/null
bash "$UNINSTALLER" --help >/dev/null
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
mkdir -p "$TEMP_DIR/payload/wwwroot"
printf '#!/bin/sh\nexit 0\n' > "$TEMP_DIR/payload/SocksDeck.Api"
chmod 0755 "$TEMP_DIR/payload/SocksDeck.Api"
cat > "$TEMP_DIR/control-plane.env" <<'EOF'
SocksDeck__Database__ConnectionString="Host=db.example.test;Database=socksdeck;Username=socksdeck_api;Password=example;Ssl Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt"
SocksDeck__Authentication__Authority=https://identity.example.test/
SocksDeck__Authentication__Audience=socksdeck-api
SocksDeck__Web__ClientId=socksdeck-panel
SocksDeck__Web__Scope="openid profile email"
SocksDeck__Web__RedirectUri=https://panel.example.test/
EOF
chmod 0644 "$TEMP_DIR/control-plane.env"
if bash "$INSTALLER" --payload "$TEMP_DIR/payload" --env-file "$TEMP_DIR/control-plane.env" --postgres-root-cert "$TEMP_DIR/postgres-ca.crt" --dry-run >/dev/null 2>&1; then
  echo "Installer accepted a world-readable environment file." >&2
  exit 1
fi
chmod 0600 "$TEMP_DIR/control-plane.env"
printf 'test-ca-certificate\n' > "$TEMP_DIR/postgres-ca.crt"
PLAN="$(bash "$INSTALLER" --payload "$TEMP_DIR/payload" --env-file "$TEMP_DIR/control-plane.env" --postgres-root-cert "$TEMP_DIR/postgres-ca.crt" --dry-run)"
printf '%s\n' "$PLAN" | grep -q '^plan=install_binary=/opt/socksdeck-control-plane/SocksDeck.Api$'
printf '%s\n' "$PLAN" | grep -q '^plan=start_service=no$'
cat > "$TEMP_DIR/local-control-plane.env" <<'EOF'
SocksDeck__Database__ConnectionString="Host=localhost;Database=socksdeck;Username=socksdeck_api;Password=example;Ssl Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt"
EOF
chmod 0600 "$TEMP_DIR/local-control-plane.env"
LOCAL_PLAN="$(bash "$INSTALLER" --payload "$TEMP_DIR/payload" --env-file "$TEMP_DIR/local-control-plane.env" --postgres-root-cert "$TEMP_DIR/postgres-ca.crt" --dry-run)"
printf '%s\\n' "$LOCAL_PLAN" | grep -q '^plan=install_env=/etc/socksdeck/control-plane.env
  echo 'Unknown control-plane installer argument was unexpectedly accepted.' >&2
  exit 1
fi
echo 'Linux control-plane installer contract tests passed.'


if bash "$INSTALLER" --payload "$TEMP_DIR/payload" --env-file "$TEMP_DIR/control-plane.env" --postgres-root-cert "$TEMP_DIR/postgres-ca.crt" --unknown >/dev/null 2>&1; then
  echo 'Unknown control-plane installer argument was unexpectedly accepted.' >&2
  exit 1
fi
echo 'Linux control-plane installer contract tests passed.'
