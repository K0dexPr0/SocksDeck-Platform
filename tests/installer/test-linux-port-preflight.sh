#!/bin/sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/linux/check-ports.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/ss" <<'MOCK'
#!/bin/sh
case "$*" in
  *-ltn*) printf '%s\n' 'LISTEN 0 128 0.0.0.0:18080 0.0.0.0:*' ;;
  *-lun*) printf '%s\n' 'UNCONN 0 0 127.0.0.1:5353 0.0.0.0:*' ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$TMP/ss"
set +e
PATH="$TMP:$PATH" sh "$SCRIPT" tcp:18080 > "$TMP/tcp.out"; status=$?
set -e
[ "$status" -eq 2 ]
grep -qx 'port=tcp:18080 status=in_use' "$TMP/tcp.out"
grep -qx 'status=port_conflict' "$TMP/tcp.out"
set +e
PATH="$TMP:$PATH" sh "$SCRIPT" udp:5353 > "$TMP/udp.out"; status=$?
set -e
[ "$status" -eq 2 ]
grep -qx 'port=udp:5353 status=in_use' "$TMP/udp.out"
PATH="$TMP:$PATH" sh "$SCRIPT" tcp:18081 > "$TMP/free.out"
grep -qx 'port=tcp:18081 status=available' "$TMP/free.out"
grep -qx 'status=port_preflight_passed' "$TMP/free.out"
set +e
PATH="$TMP:$PATH" sh "$SCRIPT" tcp:0 >/dev/null 2>&1; status=$?
set -e
[ "$status" -eq 64 ]
echo 'Linux installer port preflight tests passed.'
