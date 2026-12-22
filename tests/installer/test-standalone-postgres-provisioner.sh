#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/provision-local-postgres.sh"
bash -n "$SCRIPT"
grep -q 'SSL Mode=VerifyFull' "$SCRIPT"
grep -q 'Root Certificate=%s' "$SCRIPT"
grep -q 'ALTER SYSTEM SET ssl = .on.' "$SCRIPT"
grep -q 'chmod 0640 "$DB_SECRET_DIR/control-plane.env"' "$SCRIPT"
grep -q 'chown root:socksdeck-api "$DB_SECRET_DIR/control-plane.env"' "$SCRIPT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FIXTURE="$TMP/repo"
mkdir -p "$FIXTURE/deploy/installer/linux" "$FIXTURE/database/provisioning" "$FIXTURE/database/migrations"
cp "$SCRIPT" "$FIXTURE/deploy/installer/linux/provision-local-postgres.sh"
cat > "$FIXTURE/deploy/installer/linux/detect-platform.sh" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' 'validation_candidate=true' 'systemd_active=true' 'package_manager=apt'
MOCK
chmod +x "$FIXTURE/deploy/installer/linux/detect-platform.sh"
printf '%s\n' '-- role fixture --' > "$FIXTURE/database/provisioning/001_create_roles.example.sql"
for migration in \
  001_stage_1d_operation_security.sql \
  002_runtime_role_grants.sql \
  003_stage_1e_tenant_identity_isolation.sql \
  004_stage_1g_membership_resolution.sql \
  005_stage_1i_node_registry.sql \
  006_stage_1j_enrollment_audit.sql \
  007_stage_1k_agent_enrollment.sql \
  008_stage_1l_signed_agent_heartbeat.sql; do
  printf '%s\n' '-- migration fixture --' > "$FIXTURE/database/migrations/$migration"
done

HELP_OUTPUT="$(bash "$SCRIPT" --help)"
grep -q 'does not start the SocksDeck API' <<<"$HELP_OUTPUT"
DRY_RUN="$(bash "$FIXTURE/deploy/installer/linux/provision-local-postgres.sh" --dry-run)"
grep -qx 'plan=database:socksdeck' <<<"$DRY_RUN"
grep -qx 'plan=apply_migrations:8' <<<"$DRY_RUN"
grep -qx 'network_listen=disabled_by_this_script' <<<"$DRY_RUN"
grep -qx 'api_service=not_started' <<<"$DRY_RUN"
grep -qx 'status=dry_run_validated_inputs_only' <<<"$DRY_RUN"

if bash "$SCRIPT" --invalid >/dev/null 2>&1; then
  echo "Unknown argument was accepted." >&2
  exit 1
fi
rm "$FIXTURE/database/migrations/008_stage_1l_signed_agent_heartbeat.sql"
if bash "$FIXTURE/deploy/installer/linux/provision-local-postgres.sh" --dry-run > "$TMP/missing-migration.out" 2>&1; then
  echo "Provisioner accepted an incomplete migration set." >&2
  exit 1
fi
grep -q 'error=required_migration_missing:008_stage_1l_signed_agent_heartbeat.sql' "$TMP/missing-migration.out"
echo "Standalone PostgreSQL provisioner tests passed."
