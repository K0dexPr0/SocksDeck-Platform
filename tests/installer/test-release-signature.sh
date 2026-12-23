#!/usr/bin/env bash
set -Eeuo pipefail

for command in openssl sha256sum; do
  command -v "$command" >/dev/null || { echo "Missing required command: $command" >&2; exit 1; }
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
printf 'SocksDeck release signature regression fixture\n' > "$TMP/SHA256SUMS.txt"

openssl genpkey -algorithm ED25519 -out "$TMP/release-private.pem"
openssl pkey -in "$TMP/release-private.pem" -pubout -out "$TMP/release-public.pub"
openssl genpkey -algorithm ED25519 -out "$TMP/wrong-private.pem"
openssl pkey -in "$TMP/wrong-private.pem" -pubout -out "$TMP/wrong-public.pub"

openssl pkeyutl -sign -rawin -inkey "$TMP/release-private.pem" \
  -in "$TMP/SHA256SUMS.txt" -out "$TMP/SHA256SUMS.txt.sig"
openssl pkeyutl -verify -rawin -pubin -inkey "$TMP/release-public.pub" \
  -in "$TMP/SHA256SUMS.txt" -sigfile "$TMP/SHA256SUMS.txt.sig" >/dev/null

if openssl pkeyutl -verify -rawin -pubin -inkey "$TMP/wrong-public.pub" \
  -in "$TMP/SHA256SUMS.txt" -sigfile "$TMP/SHA256SUMS.txt.sig" >/dev/null 2>&1; then
  echo "A signature verified with the wrong public key." >&2
  exit 1
fi

printf 'tampered\n' >> "$TMP/SHA256SUMS.txt"
if openssl pkeyutl -verify -rawin -pubin -inkey "$TMP/release-public.pub" \
  -in "$TMP/SHA256SUMS.txt" -sigfile "$TMP/SHA256SUMS.txt.sig" >/dev/null 2>&1; then
  echo "A modified release manifest passed signature verification." >&2
  exit 1
fi

echo "SocksDeck Ed25519 release signature tests passed."
