#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="/opt/socksdeck-control-plane"
CONFIG_DIR="/etc/socksdeck"
ENV_DEST="$CONFIG_DIR/control-plane.env"
CA_DEST="$CONFIG_DIR/postgres-ca.crt"
UNIT="/etc/systemd/system/socksdeck-api.service"
PAYLOAD=""
ENV_SOURCE=""
CA_SOURCE=""
DRY_RUN=0

usage() {
  cat <<'EOF'
SocksDeck Control Plane installer (Linux/systemd)
Usage: sudo install-control-plane.sh --payload DIRECTORY --env-file FILE --postgres-root-cert FILE [--dry-run]
The payload must contain the self-contained SocksDeck.Api binary and wwwroot/ panel assets.
The environment file must configure PostgreSQL TLS VerifyFull and OIDC/web-client settings.
Existing /etc/socksdeck PostgreSQL configuration from the standalone database provisioner is preserved.
The installer creates and enables the service but does not start it.
After configuring Caddy and DNS, start it with: sudo systemctl start socksdeck-api.service
EOF
}

while (($#)); do
  case "$1" in
    --payload) [[ $# -ge 2 ]] || { echo "error=payload_required" >&2; exit 64; }; PAYLOAD="$2"; shift 2 ;;
    --env-file) [[ $# -ge 2 ]] || { echo "error=env_file_required" >&2; exit 64; }; ENV_SOURCE="$2"; shift 2 ;;
    --postgres-root-cert) [[ $# -ge 2 ]] || { echo "error=postgres_root_certificate_required" >&2; exit 64; }; CA_SOURCE="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "error=unknown_argument:$1" >&2; usage >&2; exit 64 ;;
  esac
done

[[ -n "$PAYLOAD" && -n "$ENV_SOURCE" && -n "$CA_SOURCE" ]] || { echo "error=required_input_missing" >&2; exit 64; }
PAYLOAD="$(realpath "$PAYLOAD")"
ENV_SOURCE="$(realpath "$ENV_SOURCE")"
CA_SOURCE="$(realpath "$CA_SOURCE")"
[[ -x "$PAYLOAD/SocksDeck.Api" && -d "$PAYLOAD/wwwroot" ]] || { echo "error=control_plane_payload_incomplete" >&2; exit 2; }
[[ -f "$ENV_SOURCE" && -r "$ENV_SOURCE" && -s "$ENV_SOURCE" ]] || { echo "error=environment_file_unreadable_or_empty" >&2; exit 2; }
ENV_UID="$(stat -c '%u' "$ENV_SOURCE")"
ENV_MODE="$(stat -c '%a' "$ENV_SOURCE")"
[[ "$ENV_UID" == 0 ]] || { echo "error=environment_file_must_be_root_owned" >&2; exit 2; }
if (( (8#$ENV_MODE & 0007) != 0 )); then
  echo "error=environment_file_world_permissions_too_open" >&2
  exit 2
fi
if (( (8#$ENV_MODE & 0070) != 0 )); then
  ENV_GROUP="$(stat -c '%G' "$ENV_SOURCE")"
  [[ "$ENV_MODE" == 640 && "$ENV_GROUP" == "socksdeck-api" ]] || {
    echo "error=environment_file_group_permissions_too_open" >&2; exit 2;
  }
fi
[[ -r "$CA_SOURCE" && -s "$CA_SOURCE" ]] || { echo "error=postgres_root_certificate_unreadable_or_empty" >&2; exit 2; }

for key in SocksDeck__Database__ConnectionString SocksDeck__Authentication__Authority SocksDeck__Authentication__Audience SocksDeck__Web__ClientId SocksDeck__Web__Scope SocksDeck__Web__RedirectUri; do
  grep -Eq "^[[:space:]]*$key=" "$ENV_SOURCE" || { echo "error=missing_configuration:$key" >&2; exit 2; }
done
grep -Eiq 'Ssl Mode=VerifyFull' "$ENV_SOURCE" || { echo "error=postgres_ssl_verifyfull_required" >&2; exit 2; }
grep -Eiq 'Root Certificate=/etc/socksdeck/postgres-ca\.crt' "$ENV_SOURCE" || { echo "error=postgres_root_certificate_path_mismatch" >&2; exit 2; }

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'plan=install_binary=%s/SocksDeck.Api\nplan=install_unit=%s\nplan=install_env=%s\nplan=install_postgres_ca=%s\nplan=preserve_existing_database_config=yes\nplan=enable_service=yes\nplan=start_service=no\n' "$PREFIX" "$UNIT" "$ENV_DEST" "$CA_DEST"
  exit 0
fi

[[ "$EUID" -eq 0 ]] || { echo "error=root_required" >&2; exit 77; }
command -v systemctl >/dev/null 2>&1 || { echo "error=systemctl_missing" >&2; exit 3; }
systemctl is-system-running >/dev/null 2>&1 || {
  state="$(systemctl is-system-running 2>/dev/null || true)"
  [[ "$state" == "degraded" ]] || { echo "error=systemd_not_running" >&2; exit 3; }
}
[[ ! -e "$UNIT" && ! -e "$PREFIX" ]] || { echo "error=existing_control_plane_installation; refusing_to_overwrite" >&2; exit 4; }
# Detect conflicting configuration before creating users or copying binaries.
if [[ -e "$ENV_DEST" ]]; then
  EXISTING_DB_LINE="$(grep -E '^[[:space:]]*SocksDeck__Database__ConnectionString=' "$ENV_DEST" || true)"
  NEW_DB_LINE="$(grep -E '^[[:space:]]*SocksDeck__Database__ConnectionString=' "$ENV_SOURCE" || true)"
  [[ -n "$EXISTING_DB_LINE" && "$EXISTING_DB_LINE" == "$NEW_DB_LINE" ]] || {
    echo "error=existing_database_connection_differs_refusing_overwrite" >&2; exit 4;
  }
fi
if [[ -e "$CA_DEST" ]] && ! cmp -s "$CA_SOURCE" "$CA_DEST"; then
  echo "error=existing_postgres_ca_differs_refusing_overwrite" >&2; exit 4
fi
if [[ -e "$CONFIG_DIR" ]]; then
  [[ -d "$CONFIG_DIR" && ! -L "$CONFIG_DIR" ]] || { echo "error=unsafe_socksdeck_config_path" >&2; exit 4; }
  CONFIG_UID="$(stat -c '%u' "$CONFIG_DIR")"
  CONFIG_MODE="$(stat -c '%a' "$CONFIG_DIR")"
  [[ "$CONFIG_UID" == 0 ]] && (( (8#$CONFIG_MODE & 0007) == 0 )) || {
    echo "error=unsafe_socksdeck_config_permissions" >&2; exit 4;
  }
else
  install -d -o root -g root -m 0700 "$CONFIG_DIR"
fi
if ! getent group socksdeck-api >/dev/null 2>&1; then groupadd --system socksdeck-api; fi
if id socksdeck-api >/dev/null 2>&1; then
  SERVICE_GID="$(id -g socksdeck-api)"
  EXPECTED_GID="$(getent group socksdeck-api | cut -d: -f3)"
  SERVICE_SHELL="$(getent passwd socksdeck-api | cut -d: -f7)"
  [[ "$SERVICE_GID" == "$EXPECTED_GID" && "$SERVICE_SHELL" == */nologin ]] || {
    echo "error=existing_service_account_not_compatible" >&2; exit 4;
  }
else
  useradd --system --gid socksdeck-api --home-dir /nonexistent --no-create-home --shell /usr/sbin/nologin socksdeck-api
fi
install -d -o root -g root -m 0755 "$PREFIX"
cp -a "$PAYLOAD/." "$PREFIX/"
chown -R root:root "$PREFIX"
chmod 0755 "$PREFIX/SocksDeck.Api"
chown root:socksdeck-api "$CONFIG_DIR"
chmod 0750 "$CONFIG_DIR"
install -o root -g socksdeck-api -m 0640 "$ENV_SOURCE" "$ENV_DEST"
if [[ -e "$CA_DEST" ]]; then
  cmp -s "$CA_SOURCE" "$CA_DEST" || { echo "error=existing_postgres_ca_differs_refusing_overwrite" >&2; exit 4; }
else
  install -o root -g socksdeck-api -m 0640 "$CA_SOURCE" "$CA_DEST"
fi
install -o root -g root -m 0644 "$SCRIPT_DIR/../../systemd/socksdeck-api.service.example" "$UNIT"
systemctl daemon-reload
systemctl enable socksdeck-api.service
printf 'status=installed\nservice=socksdeck-api.service\nstarted=no\nconfig_preserved=yes\n'
