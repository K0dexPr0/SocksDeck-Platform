#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
INSTALL="$ROOT/install.sh"
STANDALONE="$ROOT/deploy/installer/linux/install-standalone.sh"

bash -n "$INSTALL"
bash -n "$STANDALONE"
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
  echo "Standalone installer accepted an invalid resource profile." >&2
  exit 1
fi

PLAN="$(bash "$INSTALL" --domain panel.example.test --dry-run)"
printf '%s\n' "$PLAN" | grep -q '^plan=install_postgresql=yes$'
printf '%s\n' "$PLAN" | grep -q '^plan=apply_migrations=001-015$'
printf '%s\n' "$PLAN" | grep -q '^plan=authentication=local_cookie_session$'
printf '%s\n' "$PLAN" | grep -q '^plan=host_service_executor=yes$'
printf '%s\n' "$PLAN" | grep -q '^plan=proxy_executor=yes$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_3proxy=yes$'
printf '%s\n' "$PLAN" | grep -q '^plan=start_socks5_port=1080$'
printf '%s\n' "$PLAN" | grep -q '^plan=start_http_connect_port=3128$'
printf '%s\n' "$PLAN" | grep -q '^plan=profile=full
printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=yes
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=yes
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=yes
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"
grep -Fq 'warning=continuing_without_hardware_minimums_per_user_request' "$ROOT/deploy/installer/linux/check-resources.sh"
grep -Fq 'exit 0' "$ROOT/deploy/installer/linux/check-resources.sh"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"

printf '%s\n' "$PLAN" | grep -q '^plan=install_xray_core=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=install_sing_box=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=protocol_config_manager=no$'
printf '%s\n' "$PLAN" | grep -q '^plan=change_firewall=no$'
grep -Fq 'set_pg_setting shared_buffers "64MB"' "$STANDALONE"
grep -Fq 'set_pg_setting max_connections "10"' "$STANDALONE"
grep -Fq 'DOTNET_GCConserveMemory=9' "$STANDALONE"
grep -Fq 'if [[ "$PROFILE" == "full" ]]; then' "$STANDALONE"


grep -Fq 'systemctl show --no-pager --property=LoadState' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq "grep -qx 'LoadState=loaded'" "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'existing_postgresql_packages_detected_refusing_to_reconfigure_them' "$ROOT/deploy/installer/linux/install-standalone.sh"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"

grep -Fq '015_stage_2e_security_definer_search_path.sql' "$STANDALONE"
grep -Fq "printf '015\\n' > /var/lib/socksdeck-updater/schema-version" "$STANDALONE"
echo "Linux standalone installer dry-run contract tests passed."
grep -Fq 'ON_ERROR_STOP=1 -1' "$STANDALONE"
