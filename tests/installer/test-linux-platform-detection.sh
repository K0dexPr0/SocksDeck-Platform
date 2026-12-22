#!/bin/sh
set -eu
SCRIPT="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/deploy/installer/linux/detect-platform.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
cat > "$TMP/os-release" <<'EOF'
ID=ubuntu
VERSION_ID="24.04"
ID_LIKE=debian
EOF
mkdir -p "$TMP/bin"
cat > "$TMP/bin/uname" <<'EOF'
#!/bin/sh
if [ "$1" = "-m" ]; then echo x86_64; else exec /usr/bin/uname "$@"; fi
EOF
cat > "$TMP/bin/systemctl" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$TMP/bin/uname" "$TMP/bin/systemctl"
output="$(PATH="$TMP/bin:/usr/bin:/bin" SOCKSDECK_OS_RELEASE_FILE="$TMP/os-release" sh "$SCRIPT")"
printf '%s\n' "$output" | grep -qx 'distro_id=ubuntu'
printf '%s\n' "$output" | grep -qx 'version_id=24.04'
printf '%s\n' "$output" | grep -qx 'architecture=x86_64'
printf '%s\n' "$output" | grep -qx 'package_manager=apt'
printf '%s\n' "$output" | grep -qx 'validation_candidate=true'
printf '%s\n' "$output" | grep -qx 'status=recognized_candidate_not_yet_e2e_validated'
cat > "$TMP/os-release" <<'EOF'
ID=ubuntu
VERSION_ID="26.04"
ID_LIKE=debian
EOF
output="$(PATH="$TMP/bin:/usr/bin:/bin" SOCKSDECK_OS_RELEASE_FILE="$TMP/os-release" sh "$SCRIPT")"
printf '%s\n' "$output" | grep -qx 'version_id=26.04'
printf '%s\n' "$output" | grep -qx 'validation_candidate=true'
cat > "$TMP/os-release" <<'EOF'
ID=arch
VERSION_ID=rolling
EOF
set +e
PATH="$TMP/bin:/usr/bin:/bin" SOCKSDECK_OS_RELEASE_FILE="$TMP/os-release" sh "$SCRIPT" > "$TMP/unsupported.out"
status=$?
set -e
[ "$status" -eq 2 ]
grep -qx 'validation_candidate=false' "$TMP/unsupported.out"
echo "Linux installer platform detection tests passed."
