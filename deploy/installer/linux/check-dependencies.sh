#!/bin/sh
set -eu
OS_RELEASE=${OS_RELEASE_FILE:-/etc/os-release}
if [ ! -r "$OS_RELEASE" ]; then echo "error=os_release_unavailable"; exit 3; fi
. "$OS_RELEASE"
id=${ID:-unknown}
version=${VERSION_ID:-unknown}
arch=$(uname -m 2>/dev/null || echo unknown)
pkg=unavailable
for candidate in apt-get dnf yum zypper apk pacman; do
  if command -v "$candidate" >/dev/null 2>&1; then pkg=$candidate; break; fi
done
systemd=unavailable
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then systemd=active
elif command -v systemctl >/dev/null 2>&1; then systemd=installed_inactive
fi
unit=absent
if [ "$systemd" = active ]; then
  if systemctl list-unit-files --type=service --no-legend 2>/dev/null | awk '{print $1}' | grep -qx 'socksdeck-agent.service'; then unit=present; fi
fi
printf 'distribution=%s\nrelease=%s\narchitecture=%s\npackage_manager=%s\nsystemd=%s\nsocksdeck_agent_unit=%s\n' "$id" "$version" "$arch" "$pkg" "$systemd" "$unit"
if [ "$pkg" = unavailable ]; then echo "status=blocked"; exit 2; fi
echo "status=inspection_complete"
