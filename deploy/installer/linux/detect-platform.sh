#!/bin/sh
set -eu
OS_RELEASE_FILE="${SOCKSDECK_OS_RELEASE_FILE:-/etc/os-release}"
if [ ! -r "$OS_RELEASE_FILE" ]; then echo "error=os_release_unavailable"; exit 3; fi
read_os_value() {
  key="$1"
  sed -n "s/^${key}=//p" "$OS_RELEASE_FILE" | head -n 1 | sed 's/^"//; s/"$//'
}
distro_id="$(read_os_value ID | tr '[:upper:]' '[:lower:]')"
version_id="$(read_os_value VERSION_ID)"
id_like="$(read_os_value ID_LIKE | tr '[:upper:]' '[:lower:]')"
architecture="$(uname -m)"
init_system="unknown"
package_manager="unknown"
systemd_available="false"
systemd_active="false"
candidate="false"
reason="unsupported_distribution"
case "$architecture" in x86_64|aarch64) ;; *) reason="unsupported_architecture" ;; esac
if command -v systemctl >/dev/null 2>&1; then
  systemd_available="true"
  init_system="systemd"
  if [ -d /run/systemd/system ] && [ "$(ps -p 1 -o comm= 2>/dev/null | tr -d ' ')" = "systemd" ]; then systemd_active="true"; fi
fi
case "$distro_id" in
  ubuntu) case "$version_id" in 20|20.*|22|22.*|24|24.*|26|26.*) candidate="true" ;; *) reason="unsupported_ubuntu_release" ;; esac ;;
  debian) case "$version_id" in 12|12.*|13|13.*) candidate="true" ;; *) reason="unsupported_debian_release" ;; esac ;;
  rocky|almalinux) case "$version_id" in 9|9.*) candidate="true" ;; *) reason="unsupported_enterprise_linux_release" ;; esac ;;
  *) case " $id_like " in *" rhel "*|*" fedora "*) reason="unvalidated_rhel_derivative" ;; esac ;;
esac
if command -v apt-get >/dev/null 2>&1; then package_manager="apt"
elif command -v dnf >/dev/null 2>&1; then package_manager="dnf"; fi
if [ "$candidate" = "true" ] && [ "$reason" = "unsupported_distribution" ]; then reason="recognized_candidate_not_yet_e2e_validated"; fi
if [ "$systemd_available" != "true" ]; then candidate="false"; reason="systemd_unavailable"; fi
if [ "$architecture" != "x86_64" ] && [ "$architecture" != "aarch64" ]; then candidate="false"; reason="unsupported_architecture"; fi
if [ "$package_manager" = "unknown" ]; then candidate="false"; reason="unsupported_package_manager"; fi
printf 'distro_id=%s\n' "$distro_id"
printf 'version_id=%s\n' "$version_id"
printf 'id_like=%s\n' "$id_like"
printf 'architecture=%s\n' "$architecture"
printf 'init_system=%s\n' "$init_system"
printf 'systemd_available=%s\n' "$systemd_available"
printf 'systemd_active=%s\n' "$systemd_active"
printf 'package_manager=%s\n' "$package_manager"
printf 'validation_candidate=%s\n' "$candidate"
printf 'status=%s\n' "$reason"
if [ "$candidate" = "true" ]; then exit 0; fi
exit 2
