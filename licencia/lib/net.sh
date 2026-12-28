#!/usr/bin/env bash
# =============================================================================
# ADM · lib/net.sh — transporte de la oficina de licencias
# net_call: POST firmado HMAC-SHA256(key, "v1|acción|ip|ts|nonce") contra la
# oficina de licencias, con backoff exponencial, votación de IP pública y
# protección contra replay (nonces) en el servidor.
# =============================================================================
set -Eeuo pipefail

NET_API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"
NET_SSL="--tlsv1.2 --proto =https"

# --- IP pública con votación mayoritaria ------------------------------------
net_ip() {
  local -a hits=()
  local u best="" bc=0 c j i
  for u in https://api.ipify.org https://ifconfig.me https://icanhazip.com; do
    hits+=("$(curl -4 -fsS --max-time 8 $NET_SSL "$u" 2>/dev/null | tr -d '[:space:]' || true)")
  done
  for i in "${hits[@]}"; do
    [ -z "$i" ] && continue
    c=0
    for j in "${hits[@]}"; do [ "$i" = "$j" ] && c=$((c+1)); done
    if (( c > bc )); then best="$i"; bc="$c"; fi
  done
  [ -n "$best" ] || return 1
  printf '%s' "$best"
}

# --- HMAC-SHA256 -----------------------------------------------------------
net_hmac() {  # net_hmac <key> <acción> <ip> <ts> <nonce> -> firma
  local key="$1" act="$2" ip="$3" ts="$4" nonce="$5"
  printf 'v1|%s|%s|%s|%s' "$act" "$ip" "$ts" "$nonce" \
    | openssl dgst -sha256 -hmac "$key" | awk '{print $NF}'
}

# --- llamada autenticada ---------------------------------------------------
net_call() {  # net_call <acción> <key> <ip> <salida.json> [endpoint-extra]
  local act="$1" key="$2" ip="$3" out="$4"
  local ts nonce sig
  ts="$(date +%s)"
  nonce="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
  sig="$(printf 'v1|%s|%s|%s|%s' "$act" "$ip" "$ts" "$nonce" \
    | openssl dgst -sha256 -hmac "$key" | awk '{print $NF}')"
  local attempt=0 delay=1
  while :; do
    attempt=$((attempt+1))
    if curl -4 -fsS --max-time 30 $NET_SSL \
         --data-urlencode "key=$key" \
         --data-urlencode "ip=$ip" \
         --data-urlencode "ts=$ts" \
         --data-urlencode "nonce=$nonce" \
         --data-urlencode "sig=$sig" \
         -o "$out" "${NET_API}/${act}" 2>/dev/null; then
      return 0
    fi
    if (( attempt >= 5 )); then return 1; fi
    sleep "$delay"
    delay=$((delay*2))
    [[ "$delay" -gt 30 ]] && delay=30
  done
}