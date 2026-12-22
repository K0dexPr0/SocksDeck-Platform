#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALLER="$ROOT/install.sh"
bash -n "$INSTALLER"
bash "$INSTALLER" --help >/dev/null

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"' EXIT
PAYLOAD="$TEMP_DIR/payload"
mkdir -p "$PAYLOAD/wwwroot" "$PAYLOAD/deploy/installer/linux" \
  "$PAYLOAD/deploy/systemd" "$PAYLOAD/database/migrations" "$PAYLOAD/database/provisioning"
printf '#!/bin/sh\nexit 0\n' > "$PAYLOAD/SocksDeck.Api"
chmod 0755 "$PAYLOAD/SocksDeck.Api"
printf '#!/bin/sh\nexit 0\n' > "$PAYLOAD/SocksDeck.Hostd"
chmod 0755 "$PAYLOAD/SocksDeck.Hostd"
cp "$ROOT/deploy/installer/linux/detect-platform.sh" \
   "$ROOT/deploy/installer/linux/check-resources.sh" \
   "$ROOT/deploy/installer/linux/check-ports.sh" "$PAYLOAD/deploy/installer/linux/"
cp "$ROOT/deploy/systemd/socksdeck-api.service.example" \
   "$ROOT/deploy/systemd/socksdeck-hostd.service.example" \
   "$ROOT/deploy/systemd/3proxy.service.example" "$PAYLOAD/deploy/systemd/"
cp "$ROOT/database/migrations/010_stage_2a_local_auth_bootstrap.sql" "$PAYLOAD/database/migrations/"
cp "$ROOT/database/provisioning/001_create_roles.example.sql" "$PAYLOAD/database/provisioning/"

PLAN="$(bash "$INSTALLER" --payload "$PAYLOAD" --domain panel.example.test --dry-run)"
printf '%s\n' "$PLAN" | grep -q '^plan=domain=panel.example.test$'
printf '%s\n' "$PLAN" | grep -q '^plan=database=local-postgresql-with-verify-full-tls$'
printf '%s\n' "$PLAN" | grep -q '^plan=authentication=local-owner-bootstrap$'
printf '%s\n' "$PLAN" | grep -q '^plan=proxy_engine=3proxy-installed-no-listeners

if bash "$INSTALLER" --payload "$PAYLOAD" --domain 'https://panel.example.test' --dry-run >/dev/null 2>&1; then
  echo "Installer accepted a URL instead of a DNS hostname." >&2
  exit 1
fi
if bash "$INSTALLER" --payload "$PAYLOAD" --domain panel.example.test --unknown >/dev/null 2>&1; then
  echo "Installer accepted an unknown option." >&2
  exit 1
fi
echo "Linux standalone installer contract tests passed."


if bash "$INSTALLER" --payload "$PAYLOAD" --domain 'https://panel.example.test' --dry-run >/dev/null 2>&1; then
  echo "Installer accepted a URL instead of a DNS hostname." >&2
  exit 1
fi
if bash "$INSTALLER" --payload "$PAYLOAD" --domain panel.example.test --unknown >/dev/null 2>&1; then
  echo "Installer accepted an unknown option." >&2
  exit 1
fi
echo "Linux standalone installer contract tests passed."
