#!/usr/bin/env bash
# =============================================================================
# ADM · lib/lic.sh — gestión de la oficina de licencias (claves, slots, caducidad)
# =============================================================================
set -Eeuo pipefail

NET_API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"

# Firma de petición: HMAC-SHA256(key, "v1|acción|ip|ts|nonce")
net_hmac_key() {  # net_hmac_key <acción> <ip> <ts> <nonce>
  printf 'v1|%s|%s|%s|%s' "$1" "$2" "$3" "$4" \
    | openssl dgst -sha256 -hmac "$ADM_KEY" | awk '{print $NF}'
}

# POST /v1/<acción> con clave + firma; imprime JSON
lic_call() {  # lic_call <acción>
  local act="$1" ts nonce sig ip
  ip="${ADM_IP:-$(net_ip)}"
  ts="$(date +%s)"
  nonce="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
  sig="$(net_hmac_key "$act" "$ip" "$ts" "$nonce")"
  curl -4 -fsS --max-time 30 \
    --data-urlencode "key=$ADM_KEY" \
    --data-urlencode "ip=$ip" \
    --data-urlencode "ts=$ts" \
    --data-urlencode "nonce=$nonce" \
    --data-urlencode "sig=$sig" \
    "$NET_API/$act"
}

# ------- acciones -------
lic_activate()   { lic_call activate;   }
lic_heartbeat()  { lic_call heartbeat;  }
lic_deactivate() { lic_call deactivate; }