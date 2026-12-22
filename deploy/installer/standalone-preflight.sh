#!/bin/sh
# Read-only preflight for the standalone SocksDeck VPS installer.
# This script never installs packages, changes services, opens ports or edits files.
set -eu
ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
DETECT="$ROOT_DIR/deploy/installer/linux/detect-platform.sh"
RESOURCES="$ROOT_DIR/deploy/installer/linux/check-resources.sh"
fail() { printf 'status=preflight_failed\nerror=%s\n' "$1"; exit 2; }
[ -x "$DETECT" ] || [ -r "$DETECT" ] || fail "platform_detector_missing"
[ -r "$RESOURCES" ] || fail "resource_checker_missing"

platform_output="$(sh "$DETECT" 2>&1)" || {
  printf '%s\n' "$platform_output"
  fail "unsupported_platform"
}
printf '%s\n' "$platform_output"
value() { printf '%s\n' "$platform_output" | sed -n "s/^$1=//p" | head -n 1; }
candidate="$(value validation_candidate)"
systemd_active="$(value systemd_active)"
package_manager="$(value package_manager)"
[ "$candidate" = true ] || fail "platform_not_candidate"
[ "$systemd_active" = true ] || fail "systemd_not_active"
case "$package_manager" in apt|dnf) ;; *) fail "unsupported_package_manager" ;; esac

for command_name in curl openssl tar ss getent; do
  command -v "$command_name" >/dev/null 2>&1 || fail "missing_dependency:$command_name"
done

firewall_manager=unknown
firewall_state=unknown
if command -v ufw >/dev/null 2>&1; then
  firewall_manager=ufw
  firewall_output="$(ufw status 2>/dev/null || true)"
  case "$firewall_output" in *"Status: active"*) firewall_state=active ;; *"Status: inactive"*) firewall_state=inactive ;; esac
elif command -v firewall-cmd >/dev/null 2>&1; then
  firewall_manager=firewalld
  firewall_output="$(firewall-cmd --state 2>/dev/null || true)"
  [ "$firewall_output" = running ] && firewall_state=active || firewall_state=inactive
elif command -v nft >/dev/null 2>&1; then
  firewall_manager=nftables
  nft list ruleset >/dev/null 2>&1 && firewall_state=present || firewall_state=unknown
elif command -v iptables >/dev/null 2>&1; then
  firewall_manager=iptables
  iptables -S >/dev/null 2>&1 && firewall_state=present || firewall_state=unknown
fi
printf 'firewall_manager=%s\\n' "$firewall_manager"
printf 'firewall_state=%s\\n' "$firewall_state"

resource_output="$(sh "$RESOURCES" control-plane 2>&1)" || {
  printf '%s\n' "$resource_output"
  fail "resource_requirements_not_met"
}
printf '%s\n' "$resource_output"
printf 'standalone_mode=single_vps\n'
printf 'installation_mutations=none\n'
printf 'status=preflight_passed_pending_release_validation\n'
