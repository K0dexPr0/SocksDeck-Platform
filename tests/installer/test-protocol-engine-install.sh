#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/install-protocol-engines.sh"
[[ -f "$SCRIPT" ]]
bash -n "$SCRIPT"
grep -Fq 'v26.12.22' "$SCRIPT"
grep -Fq 'v1.14.10' "$SCRIPT"
grep -Fq 'Xray-linux-64.zip' "$SCRIPT"
grep -Fq 'Xray-linux-arm64-v8a.zip' "$SCRIPT"
grep -Fq 'sing-box-1.14.10-linux-amd64.tar.gz' "$SCRIPT"
grep -Fq 'sing-box-1.14.10-linux-arm64.tar.gz' "$SCRIPT"
grep -Fq 'sha256sum --check --status' "$SCRIPT"
grep -Fq 'User=socksdeck-xray' "$ROOT/deploy/systemd/socksdeck-xray.service.example"
grep -Fq 'User=socksdeck-sing-box' "$ROOT/deploy/systemd/socksdeck-sing-box.service.example"
grep -Fq 'NoNewPrivileges=true' "$ROOT/deploy/systemd/socksdeck-xray.service.example"
grep -Fq 'NoNewPrivileges=true' "$ROOT/deploy/systemd/socksdeck-sing-box.service.example"
grep -Fq 'socksdeck-xray.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
grep -Fq 'socksdeck-sing-box.service' "$ROOT/deploy/privileged/managed-services.allowlist.example"
printf 'protocol engine installer manifest tests passed\n'
