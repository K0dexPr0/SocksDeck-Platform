#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
K="$EST/backup.key"; [ -s "$K" ] || openssl rand -hex 32 > "$K"
F=/tmp/adm-backup-$(date +%F).tgz.enc
tar -czf - /etc/adm /etc/dropbear /etc/squid/passwd /etc/passwd /etc/shadow \
  /etc/systemd/system/adm-*.service /root/adm/estado 2>/dev/null \
  | openssl enc -aes-256-cbc -pbkdf2 -salt -pass "file:$K" -out "$F"
T=$(cfg TELEGRAM_TOKEN); D=$(cfg TELEGRAM_DUE)
if [ -n "$T" ] && [ -n "$D" ] && [ -s "$F" ]; then
  curl -s --max-time 120 -F chat_id="$D" -F document=@"$F" \
    "https://api.telegram.org/bot$T/sendDocument" >/dev/null || true
fi
ls -1 /tmp/adm-backup-*.tgz.enc 2>/dev/null | sort | head -n -3 | xargs -r rm -f
echo "backup: $F"
