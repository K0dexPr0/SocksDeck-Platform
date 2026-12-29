#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALL="$ROOT/install.sh"
STANDALONE="$ROOT/deploy/installer/linux/install-standalone.sh"
RESOURCES="$ROOT/deploy/installer/linux/check-resources.sh"
ALLOWLIST="$ROOT/deploy/privileged/managed-services.allowlist.example"

# Syntax and CLI contract.
bash -n "$INSTALL"
bash -n "$STANDALONE"
if grep -Fq 'eval' "$STANDALONE"; then
  echo "Standalone installer must not evaluate parsed preflight output." >&2
  exit 1
fi
bash "$INSTALL" --help >/dev/null

if bash "$INSTALL" --dry-run >/dev/null 2>&1; then
  echo "Standalone installer accepted a missing domain." >&2
  exit 1
fi

if bash "$INSTALL" --domain "bad..example.test" --dry-run >/dev/null 2>&1; then
  echo "Standalone installer accepted an invalid domain." >&2
  exit 1
fi

if bash "$INSTALL" --profile invalid --domain panel.example.test --dry-run >/dev/null 2>&1; then
  echo "Standalone installer accepted an invalid profile." >&2
  exit 1
fi

if bash "$INSTALL" --domain panel.example.test --dry-run --socks-port 80 >/dev/null 2>&1; then
  echo "Standalone installer accepted a privileged/reserved port." >&2
  exit 1
fi

if bash "$INSTALL" --domain panel.example.test --dry-run --socks-port 11080 --http-port 11080 >/dev/null 2>&1; then
  echo "Standalone installer accepted duplicate listener ports." >&2
  exit 1
fi

# Real installs require a valid license key before touching APT or the host.
if bash "$INSTALL" --domain panel.example.test --non-interactive >/dev/null 2>&1; then
  echo "Standalone installer allowed a real install without a license key." >&2
  exit 1
fi

if bash "$INSTALL" --domain panel.example.test --non-interactive --key ADM-12 >/dev/null 2>&1; then
  echo "Standalone installer accepted an invalid license key format." >&2
  exit 1
fi

# Full is the default and includes all bundled engines.
PLAN="$(bash "$INSTALL" --domain panel.example.test --dry-run)"
assert_plan() {
  local expected="$1"
  if ! grep -Fqx -- "$expected" <<<"$PLAN"; then
    echo "Missing installer plan entry: $expected" >&2
    exit 1
  fi
}

assert_plan "plan=profile=full"
assert_plan "plan=install_postgresql=yes"
assert_plan "plan=install_caddy=yes"
assert_plan "plan=apply_migrations=001-016"
assert_plan "plan=authentication=local_cookie_session"
assert_plan "plan=host_service_executor=yes"
assert_plan "plan=proxy_executor=yes"
assert_plan "plan=install_3proxy=yes"
assert_plan "plan=install_api_panel=yes"
assert_plan "plan=install_xray_core=yes"
assert_plan "plan=install_sing_box=yes"
assert_plan "plan=protocol_config_manager=yes"
assert_plan "plan=start_api=yes"
assert_plan "plan=start_socks5_port=1080"
assert_plan "plan=start_http_connect_port=3128"
assert_plan "plan=change_firewall=no"
assert_plan "plan=deploy_to_external_vps=no"

CUSTOM_PLAN="$(bash "$INSTALL" --domain panel.example.test --dry-run \
  --socks-port 11080 --http-port 13128 --xray-port 19443 --shadowsocks-port 19388)"
grep -Fqx "plan=start_socks5_port=11080" <<<"$CUSTOM_PLAN"
grep -Fqx "plan=start_http_connect_port=13128" <<<"$CUSTOM_PLAN"
grep -Fqx "plan=xray_vless_port=19443" <<<"$CUSTOM_PLAN"
grep -Fqx "plan=sing_box_shadowsocks_port=19388" <<<"$CUSTOM_PLAN"

# Explicit Lite remains available, but is never selected implicitly.
LITE_PLAN="$(bash "$INSTALL" --profile lite --domain panel.example.test --dry-run)"
grep -Fqx "plan=profile=lite" <<<"$LITE_PLAN"
grep -Fqx "plan=install_xray_core=no" <<<"$LITE_PLAN"
grep -Fqx "plan=install_sing_box=no" <<<"$LITE_PLAN"

# Resource limits are advisory; they must not terminate the preflight.
grep -Fq 'warning=continuing_without_hardware_minimums_per_user_request' "$RESOURCES"
grep -Fq 'warning=low_resources_may_cause_oom_slow_startup_or_insufficient_disk' "$RESOURCES"
grep -Fq 'exit 0' "$RESOURCES"

# Keep scheduler state in the installer shell; command substitution would hide worker states.
grep -Fq 'if sd_task_run_all >"$TASK_RUNNER_EVENTS_FILE"' "$STANDALONE"
grep -Fq 'if ! sd_task_run_all >"$APT_TASK_EVENTS_FILE"' "$STANDALONE"
if grep -Fq '="$(sd_task_run_all)"' "$STANDALONE"; then
  echo "Installer must not run the task scheduler in command substitution." >&2
  exit 1
fi

# Package provisioning is declared as an ordered DAG; APT mutations share one lock.
grep -Fq 'sd_task_add deps_core 3 - apt apt-get install -y' "$STANDALONE"
grep -Fq 'sd_task_add deps_build 2 deps_core apt apt-get install -y' "$STANDALONE"
grep -Fq 'sd_task_add deps_postgresql 4 deps_build apt apt-get install -y' "$STANDALONE"
grep -Fq 'apt_dependency_provisioning_failed' "$STANDALONE"
grep -Fq 'APT_TASK_LOG_DIR="$TEMP_DIR/apt-tasks"' "$STANDALONE"

# Installation safety, migrations and service boundaries.
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$STANDALONE"
grep -Fq 'systemctl show --no-pager --property=LoadState' "$STANDALONE"
grep -Fq "grep -qx 'LoadState=loaded'" "$STANDALONE"
grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq '016_stage_3_unified_dashboard.sql' "$STANDALONE"
grep -Fq "printf '016\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
# The API database password must be applied via a protected SQL file.
# psql does not interpolate variables inside -c SQL arguments.
grep -Fq 'DB_PASSWORD_SQL="$TEMP_DIR/set-api-password.sql"' "$STANDALONE"
grep -Fq 'chmod 0600 "$DB_PASSWORD_SQL"' "$STANDALONE"
grep -Fq -- '-f "$DB_PASSWORD_SQL"' "$STANDALONE"
if grep -Fq -- '-c "ALTER ROLE socksdeck_api WITH LOGIN PASSWORD' "$STANDALONE"; then
  echo "Installer incorrectly relies on psql variable interpolation inside -c." >&2
  exit 1
fi

grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"
grep -Fq 'socksdeck-xray.service' "$ALLOWLIST"
grep -Fq 'socksdeck-sing-box.service' "$ALLOWLIST"

# Lite-only database tuning and the constrained-runtime GC setting remain
# explicit profile behavior; they must not be mistaken for Full defaults.
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"

# Automatic SSH menu is opt-out, root-only and restricted to interactive SSH logins.
SSH_MENU="$ROOT/deploy/installer/linux/socksdeck-ssh-menu.sh"
SSH_LOGIN="$ROOT/deploy/installer/linux/socksdeck-ssh-login.sh"
bash -n "$SSH_MENU"
bash -n "$SSH_LOGIN"
grep -Fq 'SSH_CONNECTION' "$SSH_LOGIN"
grep -Fq 'case $- in *i*)' "$SSH_LOGIN"
grep -Fq 'SOCKSDECK_NO_AUTO_MENU' "$SSH_LOGIN"
grep -Fq 'EUID' "$SSH_LOGIN"
grep -Fq '/etc/socksdeck/ssh-menu.enabled' "$SSH_LOGIN"
grep -Fq 'socksdeck-ssh-menu.sh" /usr/local/sbin/socksdeck-ssh-menu' "$STANDALONE"
grep -Fq 'socksdeck-ssh-login.sh" /etc/profile.d/socksdeck-adm.sh' "$STANDALONE"
grep -Fq 'socksdeck-ssh-menu disable' "$SSH_MENU"
grep -Fq 'socksdeck-ssh-menu enable' "$SSH_MENU"
grep -Fq 'socksdeck-ssh-menu status' "$SSH_MENU"
grep -Fq '/usr/local/sbin/socksdeck-ssh-menu' "$STANDALONE"
grep -Fq '/etc/profile.d/socksdeck-adm.sh' "$STANDALONE"

echo "Linux standalone installer dry-run contract tests passed."
