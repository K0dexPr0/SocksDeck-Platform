#!/usr/bin/env bash
set -Eeuo pipefail
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cd "$TMP"

XRAY_ASSET="Xray-linux-64.zip"
XRAY_SHA256="70d9c5eaee8950b117c1a00ee118ae1e65d3bfd4217c7447a4b37b0cb9d7d34e"
SINGBOX_ASSET="sing-box-1.14.10-linux-amd64.tar.gz"
SINGBOX_SHA256="735c69efe07748af75f29ab5cb6c75b233980cc8591cb8439b037e2d1d1d00ef"

curl --fail --location --retry 3 --retry-all-errors \
  "https://github.com/XTLS/Xray-core/releases/download/v26.12.22/$XRAY_ASSET" -o "$XRAY_ASSET"
printf '%s  %s\n' "$XRAY_SHA256" "$XRAY_ASSET" | sha256sum --check --status
unzip -q "$XRAY_ASSET" -d xray
XRAY="$TMP/xray/xray"
"$XRAY" version | grep -Fq '26.12.22'
KEY_OUTPUT="$("$XRAY" x25519)"
PRIVATE_KEY="$(printf '%s\n' "$KEY_OUTPUT" | awk -F': ' 'tolower($1) ~ /^private[ ]*key$/ { print $2; exit }')"
PUBLIC_KEY="$(printf '%s\n' "$KEY_OUTPUT" | awk -F': ' 'tolower($1) == "password" { print $2; exit }')"
[[ -n "$PRIVATE_KEY" && -n "$PUBLIC_KEY" ]]
python3 - "$PRIVATE_KEY" <<'PY'
import json
import sys
private_key = sys.argv[1]
config = {
    "log": {"loglevel": "warning"},
    "inbounds": [{
        "listen": "0.0.0.0",
        "port": 8443,
        "protocol": "vless",
        "settings": {"clients": [], "decryption": "none"},
        "streamSettings": {
            "network": "raw",
            "security": "reality",
            "realitySettings": {
                "show": False,
                "target": "www.microsoft.com:443",
                "xver": 0,
                "serverNames": ["www.microsoft.com"],
                "privateKey": private_key,
                "shortIds": ["0123456789abcdef"],
            },
        },
    }],
    "outbounds": [{"protocol": "freedom", "tag": "direct"}],
}
with open("xray-config.json", "w", encoding="utf-8") as stream:
    json.dump(config, stream)
PY
"$XRAY" run -test -config "$TMP/xray-config.json"

curl --fail --location --retry 3 --retry-all-errors \
  "https://github.com/SagerNet/sing-box/releases/download/v1.14.10/$SINGBOX_ASSET" -o "$SINGBOX_ASSET"
printf '%s  %s\n' "$SINGBOX_SHA256" "$SINGBOX_ASSET" | sha256sum --check --status
SINGBOX_MEMBER="$(tar -tzf "$SINGBOX_ASSET" | awk -F/ '$NF == "sing-box" { print; exit }')"
[[ -n "$SINGBOX_MEMBER" ]]
mkdir sing-box
tar -xzf "$SINGBOX_ASSET" -C sing-box "$SINGBOX_MEMBER"
SINGBOX="$TMP/sing-box/$SINGBOX_MEMBER"
"$SINGBOX" version | grep -Fq '1.14.10'
SERVER_PASSWORD="$(head -c 16 /dev/urandom | base64 -w0)"
python3 - "$SERVER_PASSWORD" <<'PY'
import json
import sys
config = {
    "log": {"level": "warn"},
    "inbounds": [{
        "type": "shadowsocks",
        "tag": "socksdeck-shadowsocks",
        "listen": "0.0.0.0",
        "listen_port": 8388,
        "method": "2022-blake3-aes-128-gcm",
        "password": sys.argv[1],
        "users": [],
    }],
    "outbounds": [{"type": "direct", "tag": "direct"}],
    "route": {"final": "direct"},
}
with open("sing-box-config.json", "w", encoding="utf-8") as stream:
    json.dump(config, stream)
PY
"$SINGBOX" check -c "$TMP/sing-box-config.json"
printf 'Xray and sing-box pinned binaries and generated protocol configs validated\\n'
