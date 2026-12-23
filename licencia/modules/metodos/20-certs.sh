#!/usr/bin/env bash
# Emisión con máquina de estados. --host h [--autofirmado]
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro; mkest
H=""; MODE=acme
while (( $# )); do case "$1" in --host) H=$2; shift 2;; --autofirmado) MODE=self; shift;; *) shift;; esac; done
[ -n "$H" ] || { echo "falta --host"; exit 10; }
B="$EST/cert.$H"; mkdir -p "$B"
DEST=/etc/adm/certs; install -d -m 750 "$DEST"

if [ "$MODE" = self ]; then
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -days 365 -nodes \
    -keyout "$DEST/$H.key" -out "$DEST/$H.pem" -subj "/CN=$H" >>"$LOG" 2>&1
  printf 'self\n' > "$B/emisor"
else
  export CF_Token="$(cfg CF_TOKEN)"
  /root/.acme.sh/acme.sh --issue --dns dns_cf -d "$H" --keylength ec-256 --force >>"$LOG" 2>&1 \
    || { echo "fallo acme, cae a autofirmado"; exec bash "$0" --host "$H" --autofirmado; }
  /root/.acme.sh/acme.sh --install-cert -d "$H" --ecc \
    --fullchain-file "$DEST/$H.pem" --key-file "$DEST/$H.key" \
    --reloadcmd "bash $MET_DIR/modules/metodos/30-sni-router.sh --recargar" >>"$LOG" 2>&1
  printf 'acme\n' > "$B/emisor"
fi
chmod 640 "$DEST/$H.key"
# validación real del par
openssl x509 -in "$DEST/$H.pem" -noout -checkend 0 >/dev/null 2>&1 || { echo "cert invalido"; exit 33; }
openssl pkey -in "$DEST/$H.key" -pubout 2>/dev/null | sha256sum > "$B/pub.key"
openssl x509 -in "$DEST/$H.pem" -pubkey -noout 2>/dev/null | sha256sum > "$B/pub.crt"
cmp -s "$B/pub.key" "$B/pub.crt" || { echo "clave y cert no coinciden"; exit 33; }
openssl x509 -in "$DEST/$H.pem" -noout -enddate | cut -d= -f2 > "$B/vence"
estado_set "cert.$H" ok
echo "emitido $H ($(cat "$B/emisor"))"
