#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Both legacy entry points are GitHub-only compatibility wrappers around the
# official root installer. They must not reference the old license-office VPS.
for wrapper in install-vps.sh deploy/installer/linux/bootstrap-adm.sh; do
  path="$ROOT/$wrapper"
  bash -n "$path"
  if grep -Fq 'api.socksdeck-jdlc.online' "$path"; then
    echo "$wrapper still references the legacy license-office VPS." >&2
    exit 1
  fi
  grep -Fq 'https://raw.githubusercontent.com/${REPO}/main/install.sh' "$path"
  bash "$path" --help >/dev/null
done

# When downloaded standalone (without the repository root install.sh next to
# it), each wrapper fetches the official installer from raw.githubusercontent.com
# and forwards every argument to it. No sudo/root is requested by the wrapper.
mkdir -p "$TMP/bin" "$TMP/seen"
cat > "$TMP/bin/curl" <<'MOCK_CURL'
#!/usr/bin/env bash
set -Eeuo pipefail
out=""
url=""
while (($#)); do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    --retry|--retry-delay|--max-filesize) shift 2 ;;
    -*) shift ;;
    http://*|https://*) url="$1"; shift ;;
    *) shift ;;
  esac
done
[[ -n "$out" && -n "$url" ]]
printf '%s\n' "$url" > "${MOCK_CURL_URL_LOG:?}"
cat > "$out" <<'INSTALLER'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${MOCK_INSTALLER_ARGS_LOG:?}"
printf 'mock-installer-ran\n'
INSTALLER
MOCK_CURL
chmod 0755 "$TMP/bin/curl"

run_wrapper() {
  local source="$1" copy="$2"
  mkdir -p "$TMP/$copy"
  cp "$ROOT/$source" "$TMP/$copy/script.sh"
  rm -f "$TMP/seen/args" "$TMP/seen/url"
  : > "$TMP/seen/args"
  : > "$TMP/seen/url"
  PATH="$TMP/bin:$PATH" \
  MOCK_INSTALLER_ARGS_LOG="$TMP/seen/args" \
  MOCK_CURL_URL_LOG="$TMP/seen/url" \
    bash "$TMP/$copy/script.sh" --profile lite --ip 203.0.113.10 --dry-run --no-key >/dev/null
  grep -Fxq 'https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh' "$TMP/seen/url"
  grep -Fxq -- '--profile' "$TMP/seen/args"
  grep -Fxq -- 'lite' "$TMP/seen/args"
  grep -Fxq -- '--ip' "$TMP/seen/args"
  grep -Fxq -- '203.0.113.10' "$TMP/seen/args"
  grep -Fxq -- '--dry-run' "$TMP/seen/args"
  grep -Fxq -- '--no-key' "$TMP/seen/args"
}

run_wrapper install-vps.sh vps-wrapper
run_wrapper deploy/installer/linux/bootstrap-adm.sh adm-wrapper

# A local override can point the wrapper at a checkout of install.sh.
rm -f "$TMP/seen/args"
: > "$TMP/seen/args"
cat > "$TMP/local-install.sh" <<'LOCAL_INSTALLER'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$MOCK_INSTALLER_ARGS_LOG"
LOCAL_INSTALLER
PATH="$TMP/bin:$PATH" MOCK_INSTALLER_ARGS_LOG="$TMP/seen/args" \
  SOCKSDECK_INSTALL_SH="$TMP/local-install.sh" \
  bash "$ROOT/install-vps.sh" --domain panel.example.test --dry-run >/dev/null
grep -Fxq -- '--domain' "$TMP/seen/args"
grep -Fxq -- 'panel.example.test' "$TMP/seen/args"

# Child exit codes are propagated to the caller.
cat > "$TMP/failing-install.sh" <<'FAILING_INSTALLER'
#!/usr/bin/env bash
exit 42
FAILING_INSTALLER
status=0
SOCKSDECK_INSTALL_SH="$TMP/failing-install.sh" \
  bash "$ROOT/install-vps.sh" --dry-run >/dev/null 2>&1 || status=$?
[[ "$status" -eq 42 ]] || { echo "Wrapper did not propagate child exit code (status=$status)." >&2; exit 1; }

echo "SocksDeck GitHub-only bootstrap wrapper tests passed."
