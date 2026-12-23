#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'

fail() { printf 'error=%s\n' "$1" >&2; exit "${2:-1}"; }
[[ "$EUID" -eq 0 ]] || fail root_required 77
[[ $# -eq 1 ]] || fail "usage: install-protocol-engines.sh x86_64|aarch64" 64
ARCH="$1"

case "$ARCH" in
  x86_64)
    XRAY_ASSET="Xray-linux-64.zip"
    XRAY_SHA256="70d9c5eaee8950b117c1a00ee118ae1e65d3bfd4217c7447a4b37b0cb9d7d34e"
    SINGBOX_ASSET="sing-box-1.14.10-linux-amd64.tar.gz"
    SINGBOX_SHA256="735c69efe07748af75f29ab5cb6c75b233980cc8591cb8439b037e2d1d1d00ef"
    ;;
  aarch64)
    XRAY_ASSET="Xray-linux-arm64-v8a.zip"
    XRAY_SHA256="8285bb6947cd549abdee391ec022860bdf1230a410b4fc57bd2ecbedbe9c4bd6"
    SINGBOX_ASSET="sing-box-1.14.10-linux-arm64.tar.gz"
    SINGBOX_SHA256="93eb704158172adbc85b44670a3dc547db43efd4613a99400e84fdc079de7578"
    ;;
  *) fail unsupported_architecture 2 ;;
esac

for account in socksdeck-xray socksdeck-sing-box; do
  if getent passwd "$account" >/dev/null 2>&1; then
    fail "preexisting_service_account:$account" 4
  fi
  if getent group "$account" >/dev/null 2>&1; then
    fail "preexisting_service_group:$account" 4
  fi
done
for path in /etc/socksdeck-xray /etc/socksdeck-sing-box \
            /var/log/socksdeck-xray /var/log/socksdeck-sing-box \
            /usr/local/share/xray /usr/local/bin/xray /usr/local/bin/sing-box \
            /etc/systemd/system/socksdeck-xray.service \
            /etc/systemd/system/socksdeck-sing-box.service; do
  [[ ! -e "$path" ]] || fail "preexisting_protocol_engine_path:$path" 4
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/xray" "$TMP/singbox"

XRAY_URL="https://github.com/XTLS/Xray-core/releases/download/v26.12.22/$XRAY_ASSET"
SINGBOX_URL="https://github.com/SagerNet/sing-box/releases/download/v1.14.10/$SINGBOX_ASSET"
curl --fail --location --retry 3 --retry-all-errors "$XRAY_URL" -o "$TMP/$XRAY_ASSET"
printf '%s  %s\n' "$XRAY_SHA256" "$TMP/$XRAY_ASSET" | sha256sum --check --status || fail xray_checksum_mismatch 3
unzip -q "$TMP/$XRAY_ASSET" -d "$TMP/xray"
[[ -x "$TMP/xray/xray" ]] || fail xray_binary_missing 3
install -o root -g root -m 0755 "$TMP/xray/xray" /usr/local/bin/xray
install -d -o root -g root -m 0755 /usr/local/share/xray
for asset in geoip.dat geosite.dat; do
  if [[ -f "$TMP/xray/$asset" ]]; then
    install -o root -g root -m 0644 "$TMP/xray/$asset" "/usr/local/share/xray/$asset"
  fi
done
/usr/local/bin/xray version | grep -Fq '26.12.22' || fail xray_version_verification_failed 3

curl --fail --location --retry 3 --retry-all-errors "$SINGBOX_URL" -o "$TMP/$SINGBOX_ASSET"
printf '%s  %s\n' "$SINGBOX_SHA256" "$TMP/$SINGBOX_ASSET" | sha256sum --check --status || fail singbox_checksum_mismatch 3
SINGBOX_MEMBER="$(tar -tzf "$TMP/$SINGBOX_ASSET" | awk -F/ '$NF == "sing-box" { print; exit }')"
[[ -n "$SINGBOX_MEMBER" ]] || fail singbox_binary_missing_from_archive 3
tar -xzf "$TMP/$SINGBOX_ASSET" -C "$TMP/singbox" "$SINGBOX_MEMBER"
install -o root -g root -m 0755 "$TMP/singbox/$SINGBOX_MEMBER" /usr/local/bin/sing-box
/usr/local/bin/sing-box version | grep -Fq '1.14.10' || fail singbox_version_verification_failed 3

useradd --system --user-group --no-create-home --home-dir /nonexistent \
  --shell /usr/sbin/nologin socksdeck-xray
useradd --system --user-group --no-create-home --home-dir /nonexistent \
  --shell /usr/sbin/nologin socksdeck-sing-box
install -d -o root -g socksdeck-xray -m 0750 /etc/socksdeck-xray
install -d -o socksdeck-xray -g socksdeck-xray -m 0750 /var/log/socksdeck-xray
install -d -o root -g socksdeck-sing-box -m 0750 /etc/socksdeck-sing-box
install -d -o socksdeck-sing-box -g socksdeck-sing-box -m 0750 /var/log/socksdeck-sing-box

printf 'xray_version=26.12.22\n'
printf 'xray_sha256=%s\n' "$XRAY_SHA256"
printf 'sing_box_version=1.14.10\n'
printf 'sing_box_sha256=%s\n' "$SINGBOX_SHA256"
printf 'xray_binary=/usr/local/bin/xray\n'
printf 'sing_box_binary=/usr/local/bin/sing-box\n'
