#!/usr/bin/env bash
# --exportar | --importar archivo
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
case "$1" in
  --exportar) bash "$MET_DIR/modules/metodos/93-backup.sh";;
  --importar)
    [ -s "$2" ] || { echo "falta archivo"; exit 1; }
    K="$EST/backup.key"; [ -s "$K" ] || { echo "sin clave local"; exit 33; }
    openssl enc -d -aes-256-cbc -pbkdf2 -pass "file:$K" -in "$2" | tar -xzf - -C /
    echo "importado";;
esac
