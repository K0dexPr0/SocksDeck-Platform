#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALL="$ROOT/install.sh"
STANDALONE="$ROOT/deploy/installer/linux/install-standalone.sh"
UPDATER="$ROOT/deploy/installer/linux/socksdeck-update.sh"
BOOTSTRAP="$ROOT/install-vps.sh"
ADM_BOOTSTRAP="$ROOT/deploy/installer/linux/bootstrap-adm.sh"
RESOURCES="$ROOT/deploy/installer/linux/check-resources.sh"
ALLOWLIST="$ROOT/deploy/privileged/managed-services.allowlist.example"

# Mock environment for non-Linux hosts (Windows/Git Bash): provide a fake
# /etc/os-release stub plus stub systemctl/apt-get so detect-platform.sh and
# check-resources.sh can run their preflight. On real Linux CI these resolve
# naturally via /etc/os-release and system packages.
export SOCKSDECK_OS_RELEASE_FILE="${SOCKSDECK_OS_RELEASE_FILE:-/tmp/mockbin/os-release}"
if [[ ! -r "$SOCKSDECK_OS_RELEASE_FILE" ]]; then
  mkdir -p /tmp/mockbin
  printf 'NAME="Ubuntu"\nVERSION_ID="24.04"\nID=ubuntu\nID_LIKE=debian\nPRETTY_NAME="Ubuntu 24.04"\n' > "$SOCKSDECK_OS_RELEASE_FILE"
fi
mkdir -p /tmp/mockbin
[[ -x /tmp/mockbin/systemctl ]] || printf '#!/usr/bin/env bash\nexit 0\n' > /tmp/mockbin/systemctl
[[ -x /tmp/mockbin/apt-get ]] || printf '#!/usr/bin/env bash\nexit 0\n' > /tmp/mockbin/apt-get
chmod 0755 /tmp/mockbin/systemctl /tmp/mockbin/apt-get
export PATH="/tmp/mockbin:$PATH"

# Syntax and CLI contract.
bash -n "$INSTALL"
bash -n "$STANDALONE"
bash -n "$BOOTSTRAP"
bash -n "$ADM_BOOTSTRAP"
bash "$INSTALL" --help >/dev/null
bash "$STANDALONE" --help >/dev/null
bash "$BOOTSTRAP" --help >/dev/null
bash "$ADM_BOOTSTRAP" --help >/dev/null

expect_fail() {
  if "$@" >/dev/null 2>&1; then
    echo "Command unexpectedly succeeded: $*" >&2
    exit 1
  fi
}

# The one-line downloader validates arguments before downloading anything.
expect_fail bash "$INSTALL" --domain "bad..example.test" --dry-run
expect_fail bash "$INSTALL" --profile invalid --ip 203.0.113.10 --dry-run
expect_fail bash "$INSTALL" --ip 203.0.113.10 --dry-run --socks-port 80
expect_fail bash "$INSTALL" --ip 203.0.113.10 --dry-run --socks-port 11080 --http-port 11080
expect_fail bash "$INSTALL" --ip 203.0.113.10 --dry-run --key ADM-12
if [[ "$EUID" -ne 0 ]]; then
  status=0
  bash "$INSTALL" --ip 203.0.113.10 --dry-run >/dev/null 2>&1 || status=$?
  [[ "$status" -eq 77 ]] || { echo "Downloader did not enforce root before download (status=$status)." >&2; exit 1; }
  status=0
  bash "$INSTALL" --ip 203.0.113.10 --dry-run --key ADM-1234-5678-9ABC >/dev/null 2>&1 || status=$?
  [[ "$status" -eq 77 ]] || { echo "Downloader rejected a valid ADM key format (status=$status)." >&2; exit 1; }
fi

# Standalone installer validation (also before platform/host inspection).
expect_fail bash "$STANDALONE" --domain "bad..example.test" --dry-run
expect_fail bash "$STANDALONE" --profile invalid --domain panel.example.test --dry-run
expect_fail bash "$STANDALONE" --domain panel.example.test --dry-run --socks-port 80
expect_fail bash "$STANDALONE" --domain panel.example.test --dry-run --socks-port 11080 --http-port 11080
expect_fail bash "$STANDALONE" --ip 203.0.113.10 --dry-run --panel-port 1080
expect_fail bash "$STANDALONE" --domain panel.example.test --dry-run --key ADM-12
expect_fail bash "$STANDALONE" --domain panel.example.test --dry-run --key-file /nonexistent/key

# Keyless/free mode is supported: no key argument is accepted and no license
# office is contacted unless a key is supplied.
grep -Fq -- '--no-key' "$STANDALONE"
grep -Fq 'modo gratuito' "$STANDALONE"
if grep -Fq 'Se requiere una clave de licencia ADM' "$STANDALONE"; then
  echo "Standalone installer still requires an ADM license key." >&2
  exit 1
fi

assert_plan() {
  local plan="$1" expected="$2"
  if ! grep -Fqx -- "$expected" <<<"$plan"; then
    echo "Missing installer plan entry: $expected" >&2
    exit 1
  fi
}

# Full is the default and includes all bundled engines. With an IP, the panel
# is served directly over HTTP on PANEL_PORT.
PLAN="$(bash "$STANDALONE" --ip 203.0.113.10 --dry-run)"
assert_plan "$PLAN" "plan=profile=full"
assert_plan "$PLAN" "plan=install_postgresql=yes"
assert_plan "$PLAN" "plan=install_caddy=yes"
assert_plan "$PLAN" "plan=apply_migrations=001-016"
assert_plan "$PLAN" "plan=authentication=local_cookie_session"
assert_plan "$PLAN" "plan=host_service_executor=yes"
assert_plan "$PLAN" "plan=proxy_executor=yes"
assert_plan "$PLAN" "plan=install_3proxy=yes"
assert_plan "$PLAN" "plan=install_api_panel=yes"
assert_plan "$PLAN" "plan=install_xray_core=yes"
assert_plan "$PLAN" "plan=install_sing_box=yes"
assert_plan "$PLAN" "plan=protocol_config_manager=yes"
assert_plan "$PLAN" "plan=panel_port=8080"
assert_plan "$PLAN" "plan=https=http://203.0.113.10:8080"
assert_plan "$PLAN" "plan=start_api=yes"
assert_plan "$PLAN" "plan=start_socks5_port=1080"
assert_plan "$PLAN" "plan=start_http_connect_port=3128"
assert_plan "$PLAN" "plan=change_firewall=no"
assert_plan "$PLAN" "plan=deploy_to_external_vps=no"

# Domain mode keeps HTTPS on Caddy's standard port.
DOMAIN_PLAN="$(bash "$STANDALONE" --domain panel.example.test --dry-run)"
assert_plan "$DOMAIN_PLAN" "plan=panel_port=8080"
assert_plan "$DOMAIN_PLAN" "plan=https=https://panel.example.test"

# Custom listeners, both --opt value and --opt=value forms.
CUSTOM_PLAN="$(bash "$STANDALONE" --ip 203.0.113.10 --dry-run \
  --socks-port 11080 --http-port 13128 --panel-port 18080 \
  --xray-port 19443 --shadowsocks-port 19388)"
assert_plan "$CUSTOM_PLAN" "plan=panel_port=18080"
assert_plan "$CUSTOM_PLAN" "plan=https=http://203.0.113.10:18080"
assert_plan "$CUSTOM_PLAN" "plan=start_socks5_port=11080"
assert_plan "$CUSTOM_PLAN" "plan=start_http_connect_port=13128"
assert_plan "$CUSTOM_PLAN" "plan=xray_vless_port=19443"
assert_plan "$CUSTOM_PLAN" "plan=sing_box_shadowsocks_port=19388"

EQUALS_PLAN="$(bash "$STANDALONE" --profile=lite --ip=203.0.113.10 \
  --panel-port=18080 --socks-port=11080 --dry-run)"
assert_plan "$EQUALS_PLAN" "plan=profile=lite"
assert_plan "$EQUALS_PLAN" "plan=panel_port=18080"
assert_plan "$EQUALS_PLAN" "plan=start_socks5_port=11080"
assert_plan "$EQUALS_PLAN" "plan=install_xray_core=no"
assert_plan "$EQUALS_PLAN" "plan=install_sing_box=no"

# Explicit Lite remains available, but is never selected implicitly. Xray's
# default port is not a listener in lite mode, so it may collide with SOCKS5.
LITE_PLAN="$(bash "$STANDALONE" --profile lite --ip 203.0.113.10 --socks-port 8443 --dry-run)"
assert_plan "$LITE_PLAN" "plan=profile=lite"
assert_plan "$LITE_PLAN" "plan=start_socks5_port=8443"
assert_plan "$LITE_PLAN" "plan=install_xray_core=no"
assert_plan "$LITE_PLAN" "plan=install_sing_box=no"

# Resource limits are advisory; they must not terminate the preflight.
grep -Fq 'warning=continuing_without_hardware_minimums_per_user_request' "$RESOURCES"
grep -Fq 'warning=low_resources_may_cause_oom_slow_startup_or_insufficient_disk' "$RESOURCES"
grep -Fq 'exit 0' "$RESOURCES"

# Installation safety, migrations and service boundaries.
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$STANDALONE"
grep -Fq 'systemctl show --no-pager --property=LoadState' "$STANDALONE"
grep -Fq "grep -qx 'LoadState=loaded'" "$STANDALONE"
grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq '016_stage_3_unified_dashboard.sql' "$STANDALONE"
grep -Fq "printf '016\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
# Direct HTTP panel support (host-agnostic cookies) is persisted in IP mode.
grep -Fq 'SocksDeck__Security__AllowHttp="true"' "$STANDALONE"
grep -Fq 'SocksDeck__Security__AllowHttp=' "$UPDATER"
grep -Fq 'AllowHttpKey' "$ROOT/src/SocksDeck.Api/Program.cs"
grep -Fq 'SocksDeck:Security:AllowHttp' "$ROOT/src/SocksDeck.Api/Security/AuthenticationServiceCollectionExtensions.cs"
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

echo "Linux standalone installer dry-run contract tests passed."
