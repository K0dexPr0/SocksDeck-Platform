#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
C=$(ss -Htu 2>/dev/null | wc -l)
R1=$(awk '/^MemTotal/{t=$2}/^MemAvailable/{a=$2}END{print int((t-a)*100/t)}' /proc/meminfo)
RX=$(cat /sys/class/net/*/statistics/rx_bytes 2>/dev/null | awk '{s+=$1}END{print s+0}')
TX=$(cat /sys/class/net/*/statistics/tx_bytes 2>/dev/null | awk '{s+=$1}END{print s+0}')
LA=$(cut -d' ' -f1 /proc/loadavg)
printf '{"conn":%s,"ram_pct":%s,"rx":%s,"tx":%s,"load":%s,"ts":"%s"}\n' \
  "$C" "$R1" "$RX" "$TX" "$LA" "$(date -u +%FT%TZ)" > "$EST/metrica.json"
T=$(cfg TELEGRAM_TOKEN); D=$(cfg TELEGRAM_DUE)
if [ -n "$T" ] && [ -n "$D" ]; then
  [ "$R1" -ge 92 ] && curl -s --max-time 8 "https://api.telegram.org/bot$T/sendMessage" \
    -d chat_id="$D" -d text="RAM al ${R1}% en $(hostname)" >/dev/null || true
  [ "$C" -ge 900 ] && curl -s --max-time 8 "https://api.telegram.org/bot$T/sendMessage" \
    -d chat_id="$D" -d text="Conexiones: $C en $(hostname)" >/dev/null || true
fi
