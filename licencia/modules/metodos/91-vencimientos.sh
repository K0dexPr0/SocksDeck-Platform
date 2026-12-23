#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
HOY=$(date +%s)
awk -F: '$7=="/bin/false" || $7=="/usr/sbin/nologin"{print $1}' /etc/passwd | while read -r u; do
  E=$(chage -l "$u" 2>/dev/null | sed -n 's/^Account expires *: //p')
  [ -z "$E" ] || [ "$E" = never ] && continue
  T=$(date -d "$E" +%s 2>/dev/null) || continue
  if [ "$T" -lt "$HOY" ]; then
    pkill -KILL -u "$u" 2>/dev/null || true
    userdel -f "$u" 2>/dev/null || true
    rm -f "$EST/lim.$u"
    echo "$(date -u +%FT%TZ) vencido $u" >> "$EST/vencidos.log"
  fi
done
