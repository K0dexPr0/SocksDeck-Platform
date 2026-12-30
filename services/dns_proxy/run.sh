#!/bin/bash
# Enable/disable per-domain DNS tunnel units from generated/dns_proxy/{proto}/.
set -euo pipefail
source /opt/socksdeck-manager/scripts/common/utils.sh
source /opt/socksdeck-manager/services/dns_proxy/utils.sh

BASE="$(cd "$(dirname "$0")" && pwd)"
GEN="${SOCKSDECK_GENERATED}/dns_proxy"
PROTOS=(dnstt slipstream masterdns)

mkdir -p "$GEN"/{dnstt,slipstream,masterdns}
dns_proxy_normalize_layout "$GEN"
dns_proxy_write_masterdns_keys "$GEN"
dns_proxy_fix_permissions "$GEN"

for proto in "${PROTOS[@]}"; do
    dns_proxy_sync_proto_instances "$proto" "$GEN"
done

# DNSTM multi-tunnel router on :53
if dns_proxy_write_router_config "${SOCKSDECK_GENERATED}/dnstm.json" "${SOCKSDECK_GENERATED}/dnstm"; then
    ln -sfn "$BASE/socksdeck-dnstm-router.service" /etc/systemd/system/socksdeck-dnstm-router.service
    systemctl daemon-reload
    systemctl enable socksdeck-dnstm-router.service >/dev/null 2>&1 || true
    # Always restart: dnstm only reads its routes at startup.
    if [ "${DOCKER_MODE:-}" = "true" ]; then
        # The Docker systemctl can lose track of a running router; a leftover one keeps :53 with the old routes.
        systemctl stop socksdeck-dnstm-router.service >/dev/null 2>&1 || true
        pkill -x dnstm 2>/dev/null || true
    fi
    systemctl restart socksdeck-dnstm-router.service || true
else
    systemctl disable --now socksdeck-dnstm-router.service >/dev/null 2>&1 || true
fi
