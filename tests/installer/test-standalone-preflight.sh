#!/bin/sh
set -eu
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)"
SCRIPT="$ROOT/deploy/installer/standalone-preflight.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
mkdir -p "$TMP/bin" "$TMP/deploy/installer/linux"
cat > "$TMP/deploy/installer/linux/detect-platform.sh" <<'MOCK'
#!/bin/sh
printf '%s\n' 'validation_candidate=true' 'systemd_active=true' 'package_manager=apt' 'status=recognized_candidate_not_yet_e2e_validated'
MOCK
cat > "$TMP/deploy/installer/linux/check-resources.sh" <<'MOCK'
#!/bin/sh
[ "$1" = control-plane ] || exit 64
printf '%s\n' 'status=resource_preflight_passed' 'memory_ok=true' 'cpu_ok=true' 'disk_ok=true'
MOCK
chmod +x "$TMP/deploy/installer/linux/"*.sh
for name in curl openssl tar ss getent; do
  printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/$name"
  chmod +x "$TMP/bin/$name"
done
# Resolve the script's sibling layout against a temporary fixture without touching the host.
FIXTURE="$TMP/deploy/installer"
mkdir -p "$FIXTURE/linux"
cp "$TMP/deploy/installer/linux/"*.sh "$FIXTURE/linux/"
cp "$SCRIPT" "$FIXTURE/standalone-preflight.sh"
PATH="$TMP/bin:/usr/bin:/bin" sh "$FIXTURE/standalone-preflight.sh" > "$TMP/pass.out"
grep -qx 'installation_mutations=none' "$TMP/pass.out"
grep -qx 'status=preflight_passed_pending_release_validation' "$TMP/pass.out"

cat > "$TMP/deploy/installer/linux/detect-platform.sh" <<'MOCK'
#!/bin/sh
printf '%s\n' 'validation_candidate=false' 'systemd_active=false' 'package_manager=unknown' 'status=unsupported_distribution'
exit 2
MOCK
cp "$TMP/deploy/installer/linux/detect-platform.sh" "$FIXTURE/linux/detect-platform.sh"
set +e
PATH="$TMP/bin:/usr/bin:/bin" sh "$FIXTURE/standalone-preflight.sh" > "$TMP/fail.out" 2>&1
status=$?
set -e
[ "$status" -eq 2 ]
grep -q 'error=unsupported_platform' "$TMP/fail.out"
echo 'Standalone installer preflight tests passed.'
