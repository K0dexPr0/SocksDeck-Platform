#!/usr/bin/env bash
# Provisions the local PostgreSQL database and least-privilege roles for standalone mode.
# Does not expose PostgreSQL on a network interface and does not start the SocksDeck API.
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
ROLE_SQL="$REPO_ROOT/database/provisioning/001_create_roles.example.sql"
MIGRATIONS_DIR="$REPO_ROOT/database/migrations"
DB_NAME="socksdeck"
DB_SECRET_DIR="/etc/socksdeck"
DB_SECRET_FILE="$DB_SECRET_DIR/standalone-db.env"
DRY_RUN=0

usage() {
  cat <<'EOF'
SocksDeck standalone PostgreSQL provisioner
Usage: sudo bash provision-local-postgres.sh [--dry-run] [--help]

Installs the distribution PostgreSQL package, creates the local SocksDeck database,
applies the repository's role provisioning SQL and ordered migrations, and writes
a root-only API database secret file. It does not enable remote PostgreSQL access,
change firewall rules, or start the SocksDeck API.
EOF
}
while (($#)); do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "error=unknown_argument:$1" >&2; exit 64 ;;
  esac
done
[[ -r "$ROLE_SQL" ]] || { echo "error=role_provisioning_sql_missing" >&2; exit 2; }
[[ -d "$MIGRATIONS_DIR" ]] || { echo "error=migrations_directory_missing" >&2; exit 2; }
shopt -s nullglob
MIGRATIONS=("$MIGRATIONS_DIR"/*.sql)
REQUIRED_MIGRATIONS=(
  001_stage_1d_operation_security.sql
  002_runtime_role_grants.sql
  003_stage_1e_tenant_identity_isolation.sql
  004_stage_1g_membership_resolution.sql
  005_stage_1i_node_registry.sql
  006_stage_1j_enrollment_audit.sql
  007_stage_1k_agent_enrollment.sql
  008_stage_1l_signed_agent_heartbeat.sql
)
for required in "${REQUIRED_MIGRATIONS[@]}"; do
  [[ -s "$MIGRATIONS_DIR/$required" ]] || {
    echo "error=required_migration_missing:$required" >&2
    exit 2
  }
done
(("${#MIGRATIONS[@]}" >= "${#REQUIRED_MIGRATIONS[@]}")) || {
  echo "error=incomplete_migration_set" >&2
  exit 2
}
for migration in "${MIGRATIONS[@]}"; do
  [[ -s "$migration" ]] || { echo "error=empty_migration:$migration" >&2; exit 2; }
done

PLATFORM_OUTPUT="$(bash "$SCRIPT_DIR/detect-platform.sh" 2>&1)" || {
  printf '%s\n' "$PLATFORM_OUTPUT" >&2
  echo "error=unsupported_platform" >&2
  exit 2
}
printf '%s\n' "$PLATFORM_OUTPUT"
grep -qx 'validation_candidate=true' <<<"$PLATFORM_OUTPUT" || { echo "error=platform_not_candidate" >&2; exit 2; }
grep -qx 'systemd_active=true' <<<"$PLATFORM_OUTPUT" || { echo "error=systemd_not_active" >&2; exit 2; }
PACKAGE_MANAGER="$(sed -n 's/^package_manager=//p' <<<"$PLATFORM_OUTPUT" | head -n1)"
case "$PACKAGE_MANAGER" in apt|dnf) ;; *) echo "error=unsupported_package_manager" >&2; exit 2 ;; esac

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'plan=install_postgresql_package_manager:%s\n' "$PACKAGE_MANAGER"
  printf 'plan=database:%s\n' "$DB_NAME"
  printf 'plan=apply_role_sql:%s\n' "$ROLE_SQL"
  printf 'plan=apply_migrations:%s\n' "${#MIGRATIONS[@]}"
  printf 'plan=secret_file:%s mode=0600 owner=root\n' "$DB_SECRET_FILE"
  printf 'network_listen=disabled_by_this_script\n'
  printf 'api_service=not_started\n'
  printf 'status=dry_run_validated_inputs_only\n'
  exit 0
fi

[[ "$EUID" -eq 0 ]] || { echo "error=root_required" >&2; exit 77; }
command -v systemctl >/dev/null 2>&1 || { echo "error=systemctl_missing" >&2; exit 3; }
command -v runuser >/dev/null 2>&1 || { echo "error=runuser_missing" >&2; exit 3; }
command -v openssl >/dev/null 2>&1 || { echo "error=openssl_missing" >&2; exit 3; }
[[ ! -e "$DB_SECRET_FILE" ]] || { echo "error=database_secret_already_exists_refusing_overwrite" >&2; exit 4; }

if [[ "$PACKAGE_MANAGER" == apt ]]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y postgresql postgresql-client
else
  dnf install -y postgresql-server postgresql
  if [[ ! -f /var/lib/pgsql/data/PG_VERSION ]]; then postgresql-setup --initdb; fi
fi

systemctl enable --now postgresql
DB_EXISTS="$(runuser -u postgres -- psql --no-psqlrc -d postgres -Atqc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'")"
[[ "$DB_EXISTS" != 1 ]] || { echo "error=database_already_exists_refusing_to_modify" >&2; exit 4; }
for role in socksdeck_migrator socksdeck_runtime socksdeck_api socksdeck_identity_resolver socksdeck_agent_enroller socksdeck_agent_authenticator; do
  exists="$(runuser -u postgres -- psql --no-psqlrc -d postgres -Atqc "SELECT 1 FROM pg_roles WHERE rolname = '$role'")"
  [[ "$exists" != 1 ]] || { echo "error=database_role_already_exists:$role; refusing_to_reuse" >&2; exit 4; }
done

runuser -u postgres -- createdb --owner=postgres "$DB_NAME"
runuser -u postgres -- psql --no-psqlrc -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$ROLE_SQL"
runuser -u postgres -- psql --no-psqlrc -v ON_ERROR_STOP=1 -d postgres -c "ALTER DATABASE $DB_NAME OWNER TO socksdeck_migrator"
runuser -u postgres -- psql --no-psqlrc -v ON_ERROR_STOP=1 -d postgres -c "GRANT CONNECT ON DATABASE $DB_NAME TO socksdeck_runtime"
for migration in "${MIGRATIONS[@]}"; do
  echo "applying_migration=$(basename "$migration")"
  runuser -u postgres -- psql --no-psqlrc -v ON_ERROR_STOP=1 -d "$DB_NAME" -c 'SET ROLE socksdeck_migrator' -f "$migration"
done

install -d -o root -g root -m 0700 "$DB_SECRET_DIR"
DB_PASSWORD="$(openssl rand -base64 48 | tr -d '\n')"
printf "ALTER ROLE socksdeck_api PASSWORD '%s';\n" "$DB_PASSWORD" | runuser -u postgres -- psql --no-psqlrc -v ON_ERROR_STOP=1 -d postgres
umask 077
printf 'SOCKSDECK_DB_PASSWORD=%s\n' "$DB_PASSWORD" > "$DB_SECRET_FILE"
chown root:root "$DB_SECRET_FILE"
chmod 0600 "$DB_SECRET_FILE"
unset DB_PASSWORD
printf 'status=database_provisioned\ndatabase=%s\nsecret_file=%s\npostgres_network_access=unchanged\napi_service=not_started\n' "$DB_NAME" "$DB_SECRET_FILE"
