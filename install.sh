#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

PAYLOAD_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PANEL_DOMAIN=""
DRY_RUN=0
ASSUME_YES=0
BACKUP_DIR="/var/backups/socksdeck-installer"
PREFIX="/opt/socksdeck-control-plane"
CONFIG_DIR="/etc/socksdeck"
PG_CERT_DIR="/etc/postgresql/socksdeck"
SERVICE_USER="socksdeck-api"
SERVICE_GROUP="socksdeck-api"
DB_NAME="socksdeck"
DB_USER="socksdeck_api"
DB_ROLE="socksdeck_runtime"
DB_PASSWORD=""
TEMP_FILES=()

usage() {
  cat <<'EOF'
SocksDeck standalone VPS installer
Usage:
  sudo bash install.sh --domain panel.example.com
  sudo bash install.sh --domain panel.example.com --dry-run

Options:
  --domain FQDN    Public hostname for the HTTPS administration panel.
  --payload DIR    Extracted SocksDeck Control Plane release directory.
  --dry-run        Validate platform, resources, ports and bundle; make no changes.
  --yes            Do not ask for confirmation (required for non-interactive install).
  --help           Show this help.

Supported OS: Debian 12/13 and Ubuntu 22.04/24.04, x86_64 and aarch64.
The installer creates a local PostgreSQL instance, TLS-verifies its loopback
connection, applies migrations, installs the API and restricted Hostd broker,
and configures Caddy HTTPS.
It installs the 3proxy engine without opening a listener until an administrator creates one in the panel. It does not open firewall ports, modify DNS, or kill processes.
EOF
}

fail() { printf 'error=%s\n' "$1" >&2; exit "${2:-1}"; }
log() { printf '[SocksDeck] %s\n' "$*"; }
cleanup() {
  local file
  for file in "${TEMP_FILES[@]:-}"; do
    [[ -n "$file" && -f "$file" ]] && rm -f -- "$file"
  done
}
trap cleanup EXIT

while (($#)); do
  case "$1" in
    --domain) (($# >= 2)) || fail "domain_required" 64; PANEL_DOMAIN="$2"; shift 2 ;;
    --payload) (($# >= 2)) || fail "payload_directory_required" 64; PAYLOAD_DIR="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --yes|-y) ASSUME_YES=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) fail "unknown_argument:$1" 64 ;;
  esac
done

PAYLOAD_DIR="$(realpath "$PAYLOAD_DIR")"
[[ -x "$PAYLOAD_DIR/SocksDeck.Api" ]] || fail "self_contained_api_binary_missing"
[[ -x "$PAYLOAD_DIR/SocksDeck.Hostd" ]] || fail "privileged_hostd_binary_missing"
[[ -d "$PAYLOAD_DIR/wwwroot" ]] || fail "web_panel_assets_missing"
[[ -d "$PAYLOAD_DIR/database/migrations" ]] || fail "database_migrations_missing"
[[ -f "$PAYLOAD_DIR/database/provisioning/001_create_roles.example.sql" ]] || fail "database_role_provisioning_missing"
[[ -f "$PAYLOAD_DIR/deploy/systemd/socksdeck-api.service.example" ]] || fail "systemd_unit_missing"
[[ -f "$PAYLOAD_DIR/deploy/systemd/socksdeck-hostd.service.example" ]] || fail "hostd_systemd_unit_missing"
[[ -f "$PAYLOAD_DIR/deploy/systemd/3proxy.service.example" ]] || fail "3proxy_systemd_unit_missing"
[[ -f "$PAYLOAD_DIR/deploy/installer/linux/detect-platform.sh" ]] || fail "platform_detector_missing"
[[ -f "$PAYLOAD_DIR/deploy/installer/linux/check-resources.sh" ]] || fail "resource_preflight_missing"
[[ -f "$PAYLOAD_DIR/deploy/installer/linux/check-ports.sh" ]] || fail "port_preflight_missing"

if [[ -z "$PANEL_DOMAIN" && -t 0 ]]; then
  read -r -p "Hostname HTTPS del panel (ej. panel.example.com): " PANEL_DOMAIN
fi
[[ -n "$PANEL_DOMAIN" ]] || fail "panel_domain_required_use_--domain" 64
PANEL_DOMAIN="${PANEL_DOMAIN,,}"
[[ "$PANEL_DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$ ]] || fail "invalid_panel_domain" 64

PLATFORM_OUTPUT="$("$PAYLOAD_DIR/deploy/installer/linux/detect-platform.sh" 2>&1)" || {
  printf '%s\n' "$PLATFORM_OUTPUT" >&2
  fail "unsupported_platform"
}
printf '%s\n' "$PLATFORM_OUTPUT"
. /etc/os-release
case "${ID:-}" in
  debian) [[ "${VERSION_ID:-}" == 12* || "${VERSION_ID:-}" == 13* ]] || fail "unsupported_debian_release" ;;
  ubuntu) [[ "${VERSION_ID:-}" == "22.04" || "${VERSION_ID:-}" == "24.04" ]] || fail "unsupported_ubuntu_release" ;;
  *) fail "supported_distributions_are_debian_12_13_and_ubuntu_22_04_24_04" ;;
esac
ARCH="$(uname -m)"
case "$ARCH" in x86_64|aarch64) ;; *) fail "unsupported_architecture:$ARCH" ;; esac

RESOURCE_OUTPUT="$("$PAYLOAD_DIR/deploy/installer/linux/check-resources.sh" control-plane 2>&1)" || {
  printf '%s\n' "$RESOURCE_OUTPUT" >&2
  fail "resource_preflight_failed"
}
printf '%s\n' "$RESOURCE_OUTPUT"
PORT_OUTPUT="$("$PAYLOAD_DIR/deploy/installer/linux/check-ports.sh" tcp:80 tcp:443 tcp:5080 tcp:5432 2>&1)" || {
  printf '%s\n' "$PORT_OUTPUT" >&2
  fail "port_preflight_failed"
}
printf '%s\n' "$PORT_OUTPUT"

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'plan=os=%s\nplan=architecture=%s\nplan=domain=%s\n' "$ID" "$ARCH" "$PANEL_DOMAIN"
  printf 'plan=database=local-postgresql-with-verify-full-tls\nplan=authentication=local-owner-bootstrap\n'
  printf 'plan=web=https-caddy\nplan=proxy_engine=3proxy-installed-no-listeners\n'
  exit 0
fi

[[ "$EUID" -eq 0 ]] || fail "root_required" 77
command -v systemctl >/dev/null 2>&1 || fail "systemd_required" 3
SYSTEM_STATE="$(systemctl is-system-running 2>/dev/null || true)"
[[ "$SYSTEM_STATE" == "running" || "$SYSTEM_STATE" == "degraded" ]] || fail "systemd_not_active" 3

for path in "$PREFIX" "/opt/socksdeck-hostd" "$CONFIG_DIR" "$PG_CERT_DIR" \
  "/etc/socksdeck-proxy" "/var/lib/socksdeck-proxy" "/var/log/socksdeck-proxy" \
  "/opt/socksdeck-proxy" "/etc/systemd/system/socksdeck-api.service" \
  "/etc/systemd/system/socksdeck-hostd.service" "/etc/systemd/system/3proxy.service" \
  "/etc/caddy/socksdeck"; do
  [[ ! -e "$path" ]] || fail "existing_path_refusing_to_overwrite:$path" 4
done
if runuser -u postgres -- psql -Atqc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'" postgres 2>/dev/null | grep -qx 1; then
  fail "database_already_exists_refusing_to_reuse"
fi
if dpkg-query -W -f='${Status}' 3proxy 2>/dev/null | grep -q 'install ok installed'; then
  fail "3proxy_package_already_installed_refusing_to_reuse"
fi
if getent passwd "$SERVICE_USER" >/dev/null || getent group "$SERVICE_GROUP" >/dev/null ||
   getent group socksdeck-hostd >/dev/null || getent passwd socksdeck-proxy >/dev/null ||
   getent group socksdeck-proxy >/dev/null; then
  fail "service_account_or_proxy_group_already_exists_refusing_to_reuse"
fi

if [[ "$ASSUME_YES" -ne 1 ]]; then
  printf '\nThis will install PostgreSQL, Caddy and SocksDeck, create a local database, configure TLS, and enable the panel service.\n'
  printf 'It will not change firewall rules or DNS. Ensure TCP 80/443 reach this VPS.\n'
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" == "y" || "$answer" == "Y" || "$answer" == "yes" || "$answer" == "YES" ]] || fail "installation_cancelled" 0
fi

log "Installing system dependencies and Caddy repository"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl gnupg openssl postgresql postgresql-contrib iproute2 debian-keyring debian-archive-keyring apt-transport-https

systemctl mask --runtime 3proxy.service
curl -fsSL https://3proxy.org/repo/3proxy-release-key.asc \
  -o /usr/share/keyrings/3proxy-release-key.asc
cat > /etc/apt/sources.list.d/3proxy.sources <<'EOF'
Types: deb
URIs: https://3proxy.org/repo/deb
Suites: current
Components: main
Signed-By: /usr/share/keyrings/3proxy-release-key.asc
EOF

install -d -m 0755 /usr/share/keyrings
curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key |
  gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt |
  tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
apt-get update
apt-get install -y caddy 3proxy
systemctl unmask --runtime 3proxy.service
systemctl disable --now 3proxy.service
command -v /usr/bin/3proxy >/dev/null 2>&1 || fail "3proxy_binary_missing"
command -v /usr/bin/3proxy_crypt >/dev/null 2>&1 || fail "3proxy_password_hasher_missing"

systemctl enable --now postgresql
command -v runuser >/dev/null 2>&1 || fail "runuser_missing"
runuser -u postgres -- psql -Atqc "SELECT version();" postgres >/dev/null || fail "postgresql_not_ready"
for role_name in socksdeck_migrator socksdeck_runtime socksdeck_api socksdeck_identity_resolver socksdeck_agent_enroller socksdeck_agent_authenticator socksdeck_local_authenticator; do
  if runuser -u postgres -- psql -Atqc "SELECT 1 FROM pg_roles WHERE rolname = '$role_name';" postgres | grep -qx 1; then
    fail "postgresql_role_already_exists_refusing_to_reuse:$role_name"
  fi
done
if runuser -u postgres -- psql -Atqc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME';" postgres | grep -qx 1; then
  fail "database_already_exists_refusing_to_reuse"
fi
groupadd --system "$SERVICE_GROUP"
groupadd --system socksdeck-hostd
groupadd --system socksdeck-proxy
useradd --system --gid socksdeck-proxy --home-dir /var/lib/socksdeck-proxy \
  --create-home --shell /usr/sbin/nologin socksdeck-proxy
install -d -o root -g socksdeck-proxy -m 2750 /etc/socksdeck-proxy
install -d -o socksdeck-proxy -g socksdeck-proxy -m 0750 \
  /var/lib/socksdeck-proxy /var/log/socksdeck-proxy
cat > /etc/socksdeck-proxy/3proxy.cfg <<'EOF'
maxconn 1024
nscache 65536
timeouts 1 5 30 60 180 1800 15 60
log /var/log/socksdeck-proxy/3proxy.log D
counter /var/lib/socksdeck-proxy/counter.dat D /var/log/socksdeck-proxy/traffic-%Y%m%d.log
EOF
chown root:socksdeck-proxy /etc/socksdeck-proxy/3proxy.cfg
chmod 0640 /etc/socksdeck-proxy/3proxy.cfg

log "Creating private PostgreSQL CA and loopback server certificate"
install -d -o root -g root -m 0700 /root/.socksdeck-ca
install -d -o root -g postgres -m 0750 "$PG_CERT_DIR"
install -d -o root -g "$SERVICE_GROUP" -m 0750 "$CONFIG_DIR"
CA_KEY="/root/.socksdeck-ca/ca.key"
CA_CERT="/etc/socksdeck/postgres-ca.crt"
SERVER_KEY="$PG_CERT_DIR/server.key"
SERVER_CERT="$PG_CERT_DIR/server.crt"
if [[ -e "$CA_KEY" || -e "$CA_CERT" || -e "$SERVER_KEY" || -e "$SERVER_CERT" ]]; then
  fail "postgresql_tls_material_already_exists"
fi
install -d -o root -g root -m 0755 "$CONFIG_DIR"
openssl req -x509 -newkey rsa:4096 -nodes -sha256 -days 3650 \
  -keyout "$CA_KEY" -out "$PG_CERT_DIR/ca.crt" \
  -subj "/CN=SocksDeck Local PostgreSQL CA"
chmod 0600 "$CA_KEY"
openssl req -new -newkey rsa:2048 -nodes \
  -keyout "$SERVER_KEY" -out "$PG_CERT_DIR/server.csr" \
  -subj "/CN=127.0.0.1"
cat > "$PG_CERT_DIR/server.ext" <<'EOF'
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:127.0.0.1,DNS:localhost
EOF
openssl x509 -req -in "$PG_CERT_DIR/server.csr" -CA "$PG_CERT_DIR/ca.crt" \
  -CAkey "$CA_KEY" -CAcreateserial -out "$SERVER_CERT" -days 825 -sha256 \
  -extfile "$PG_CERT_DIR/server.ext"
chown postgres:postgres "$SERVER_KEY" "$SERVER_CERT"
chmod 0600 "$SERVER_KEY"
chmod 0644 "$SERVER_CERT"
install -o root -g "$SERVICE_GROUP" -m 0640 "$PG_CERT_DIR/ca.crt" "$CA_CERT"

PG_HBA="$(runuser -u postgres -- psql -Atqc 'SHOW hba_file;' postgres)"
[[ -n "$PG_HBA" && -f "$PG_HBA" ]] || fail "postgres_hba_path_unavailable"
install -d -o root -g root -m 0700 "$BACKUP_DIR"
cp -a "$PG_HBA" "$BACKUP_DIR/pg_hba.conf.before-socksdeck"
if ! grep -Fq "hostssl $DB_NAME $DB_USER 127.0.0.1/32 scram-sha-256" "$PG_HBA"; then
  HBA_TEMP="$(mktemp)"
  TEMP_FILES+=("$HBA_TEMP")
  {
    printf 'hostnossl %s %s 127.0.0.1/32 reject\n' "$DB_NAME" "$DB_USER"
    printf 'hostssl %s %s 127.0.0.1/32 scram-sha-256\n' "$DB_NAME" "$DB_USER"
    cat "$PG_HBA"
  } > "$HBA_TEMP"
  chown postgres:postgres "$HBA_TEMP"
  chmod 0640 "$HBA_TEMP"
  mv "$HBA_TEMP" "$PG_HBA"
fi

PG_SSL_SQL="$(mktemp)"
TEMP_FILES+=("$PG_SSL_SQL")
cat > "$PG_SSL_SQL" <<EOF
ALTER SYSTEM SET ssl = 'on';
ALTER SYSTEM SET ssl_cert_file = '$SERVER_CERT';
ALTER SYSTEM SET ssl_key_file = '$SERVER_KEY';
ALTER SYSTEM SET ssl_min_protocol_version = 'TLSv1.2';
ALTER SYSTEM SET password_encryption = 'scram-sha-256';
EOF
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d postgres -f "$PG_SSL_SQL" >/dev/null
systemctl restart postgresql
runuser -u postgres -- psql -Atqc "SHOW ssl;" postgres | grep -qx on || fail "postgresql_ssl_not_enabled"

log "Creating dedicated SocksDeck database roles"
runuser -u postgres -- createdb "$DB_NAME"
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d "$DB_NAME" \
  -f "$PAYLOAD_DIR/database/provisioning/001_create_roles.example.sql" >/dev/null
DB_PASSWORD="$(openssl rand -hex 32)"
DB_ROLE_SQL="$(mktemp)"
TEMP_FILES+=("$DB_ROLE_SQL")
cat > "$DB_ROLE_SQL" <<EOF
ALTER ROLE $DB_USER WITH LOGIN PASSWORD '$DB_PASSWORD';
GRANT CONNECT ON DATABASE $DB_NAME TO $DB_ROLE;
EOF
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$DB_ROLE_SQL" >/dev/null
if command -v shred >/dev/null 2>&1; then shred -u "$DB_ROLE_SQL"; else rm -f "$DB_ROLE_SQL"; fi
unset DB_ROLE_SQL

log "Applying database migrations 001–010 as the restricted migration role"
MIGRATION_BUNDLE="$(mktemp)"
TEMP_FILES+=("$MIGRATION_BUNDLE")
printf 'SET ROLE socksdeck_migrator;\n' > "$MIGRATION_BUNDLE"
for migration in "$PAYLOAD_DIR"/database/migrations/*.sql; do
  [[ -f "$migration" ]] || continue
  printf '\n-- BEGIN %s\n' "$(basename "$migration")" >> "$MIGRATION_BUNDLE"
  cat "$migration" >> "$MIGRATION_BUNDLE"
  printf '\n-- END %s\n' "$(basename "$migration")" >> "$MIGRATION_BUNDLE"
done
printf '\nRESET ROLE;\n' >> "$MIGRATION_BUNDLE"
runuser -u postgres -- psql -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$MIGRATION_BUNDLE" >/dev/null

log "Verifying TLS-authenticated runtime database access"
PGPASSWORD="$DB_PASSWORD" psql \
  "host=127.0.0.1 port=5432 dbname=$DB_NAME user=$DB_USER sslmode=verify-full sslrootcert=$CA_CERT" \
  -v ON_ERROR_STOP=1 -Atqc "SELECT ssl FROM pg_stat_ssl WHERE pid = pg_backend_pid();" | grep -qx t ||
  fail "runtime_database_tls_verification_failed"
unset PGPASSWORD

log "Installing restricted API service account and application payload"
useradd --system --gid "$SERVICE_GROUP" --home-dir /nonexistent --no-create-home \
  --shell /usr/sbin/nologin "$SERVICE_USER"
usermod --append --groups socksdeck-hostd "$SERVICE_USER"
install -d -o root -g root -m 0755 "$PREFIX"
install -d -o root -g root -m 0755 /opt/socksdeck-hostd
install -o root -g root -m 0755 "$PAYLOAD_DIR/SocksDeck.Hostd" /opt/socksdeck-hostd/SocksDeck.Hostd
install -o root -g root -m 0644 \
  "$PAYLOAD_DIR/deploy/systemd/socksdeck-hostd.service.example" \
  /etc/systemd/system/socksdeck-hostd.service
install -o root -g root -m 0644 \
  "$PAYLOAD_DIR/deploy/systemd/3proxy.service.example" \
  /etc/systemd/system/3proxy.service
install -o root -g root -m 0755 "$PAYLOAD_DIR/SocksDeck.Api" "$PREFIX/SocksDeck.Api"
cp -a "$PAYLOAD_DIR/wwwroot" "$PREFIX/wwwroot"
install -d -o root -g root -m 0755 "$PREFIX/database/migrations" "$PREFIX/database/provisioning"
cp -a "$PAYLOAD_DIR/database/migrations/." "$PREFIX/database/migrations/"
cp -a "$PAYLOAD_DIR/database/provisioning/." "$PREFIX/database/provisioning/"
chown -R root:root "$PREFIX"

ENV_FILE="$CONFIG_DIR/control-plane.env"
cat > "$ENV_FILE" <<EOF
ASPNETCORE_ENVIRONMENT=Production
SocksDeck__Deployment__Mode=standalone
SocksDeck__Database__ConnectionString="Host=127.0.0.1;Port=5432;Database=$DB_NAME;Username=$DB_USER;Password=$DB_PASSWORD;SSL Mode=VerifyFull;Root Certificate=$CA_CERT"
EOF
chown root:"$SERVICE_GROUP" "$ENV_FILE"
chmod 0640 "$ENV_FILE"
unset DB_PASSWORD

install -o root -g root -m 0644 \
  "$PAYLOAD_DIR/deploy/systemd/socksdeck-api.service.example" \
  /etc/systemd/system/socksdeck-api.service

log "Configuring Caddy HTTPS ingress"
install -d -o root -g root -m 0755 /etc/caddy/socksdeck
CADDY_SITE="/etc/caddy/socksdeck/panel.caddy"
cat > "$CADDY_SITE" <<EOF
$PANEL_DOMAIN {
    encode zstd gzip
    reverse_proxy 127.0.0.1:5080
}
EOF
chown root:root "$CADDY_SITE"
chmod 0644 "$CADDY_SITE"
CADDYFILE="/etc/caddy/Caddyfile"
if [[ ! -f "$CADDYFILE" ]]; then
  printf 'import /etc/caddy/socksdeck/*.caddy\n' > "$CADDYFILE"
  chmod 0644 "$CADDYFILE"
elif ! grep -Fq 'import /etc/caddy/socksdeck/*.caddy' "$CADDYFILE"; then
  cp -a "$CADDYFILE" "$BACKUP_DIR/Caddyfile.before-socksdeck"
  printf '\n# SocksDeck managed site imports\nimport /etc/caddy/socksdeck/*.caddy\n' >> "$CADDYFILE"
fi
caddy validate --config "$CADDYFILE" --adapter caddyfile >/dev/null || fail "caddy_configuration_invalid"

systemctl daemon-reload
systemctl enable --now socksdeck-hostd.service
for attempt in $(seq 1 15); do
  [[ -S /run/socksdeck-hostd/control.sock ]] && break
  sleep 1
done
[[ -S /run/socksdeck-hostd/control.sock ]] || fail "hostd_socket_not_ready"
systemctl is-active --quiet socksdeck-hostd.service || fail "hostd_service_not_active"
systemctl enable --now socksdeck-api.service
systemctl enable caddy
systemctl reload caddy || systemctl restart caddy
systemctl is-active --quiet caddy || fail "caddy_service_not_active"

log "Waiting for API readiness"
ready=0
for attempt in $(seq 1 45); do
  if curl --silent --show-error --fail --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 2
done
if [[ "$ready" -ne 1 ]]; then
  journalctl -u socksdeck-api.service -n 60 --no-pager >&2 || true
  fail "api_readiness_timeout"
fi

printf 'status=installed\n'
printf 'panel_url=https://%s\n' "$PANEL_DOMAIN"
printf 'bootstrap_url=https://%s/\n' "$PANEL_DOMAIN"
printf 'database=local_postgresql_tls_verify_full\n'
printf 'api_bind=127.0.0.1:5080\n'
printf 'proxy_engine=3proxy-installed-no-listeners\n'
printf 'firewall=unchanged_allow_tcp_80_443_at_provider_or_host_firewall\n'
if ! getent ahosts "$PANEL_DOMAIN" >/dev/null 2>&1; then
  printf 'warning=dns_not_resolving_yet_caddy_will_retry_certificate_issuance\n'
fi
