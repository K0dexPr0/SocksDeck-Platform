#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
T="$MET_DIR/etc/operadores.tsv"
awk -F'\t' '!/^#/{print $4}' "$T" | sort -u | while read -r h; do
  s=$(salud_get "$h")
  if [ "$s" -lt 40 ]; then
    bash "$MET_DIR/modules/metodos/95-test.sh" "$h" 443 >/dev/null 2>&1 || true
    n=$(salud_get "$h")
    [ "$n" -lt 40 ] && echo "degradado $h ($n%)" >> "$EST/degradados.log"
  fi
done
