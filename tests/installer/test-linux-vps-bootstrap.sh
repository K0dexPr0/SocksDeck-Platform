#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
BOOTSTRAP="$ROOT/install-vps.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
export SOCKSDECK_FIXTURE="$TMP"
export SOCKSDECK_TEST_LOG="$TMP/install.log"
export SOCKSDECK_SUDO_LOG="$TMP/sudo.log"
export PATH="$TMP/bin:$PATH"

cat > "$TMP/bin/gh" <<'MOCK_GH'
#!/usr/bin/env bash
set -Eeuo pipefail
case "$1" in
  auth)
    [[ "$2" == status && "$3" == --hostname && "$4" == github.com ]]
    ;;
  api)
    printf 'v1.2.3\tfalse\tfalse\n'
    ;;
  release)
    [[ "$2" == download ]]
    shift 2
    tag="$1"; shift
    [[ "$tag" == v1.2.3 ]]
    while (($#)); do
      case "$1" in
        --repo) [[ "$2" == K0dexPr0/SocksDeck-Platform ]]; shift 2 ;;
        --pattern) shift 2 ;;
        --dir) out="$2"; shift 2 ;;
        *) exit 64 ;;
      esac
    done
    mkdir -p "$SOCKSDECK_FIXTURE/payload/deploy/installer/linux" "$out"
    cat > "$SOCKSDECK_FIXTURE/payload/install.sh" <<'INSTALLER'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$SOCKSDECK_TEST_LOG"
INSTALLER
    : > "$SOCKSDECK_FIXTURE/payload/deploy/installer/linux/install-standalone.sh"
    case "$(uname -m)" in
      x86_64|amd64) rid=linux-x64 ;;
      aarch64|arm64) rid=linux-arm64 ;;
      *) exit 65 ;;
    esac
    asset="SocksDeck-ControlPlane-$rid.tar.gz"
    tar -czf "$out/$asset" -C "$SOCKSDECK_FIXTURE/payload" .
    hash="$(sha256sum "$out/$asset" | awk '{print $1}')"
    if [[ "${GH_BAD_CHECKSUM:-0}" == 1 ]]; then hash="$(printf '0%.0s' {1..64})"; fi
    printf '%s  %s\n' "$hash" "$asset" > "$out/SHA256SUMS.txt"
    ;;
  *) exit 64 ;;
esac
MOCK_GH
cat > "$TMP/bin/sudo" <<'MOCK_SUDO'
#!/usr/bin/env bash
set -Eeuo pipefail
printf "sudo invoked\\n" >> "$SOCKSDECK_SUDO_LOG"
exec "$@"
MOCK_SUDO
chmod 0755 "$TMP/bin/gh" "$TMP/bin/sudo"

bash -n "$BOOTSTRAP"
bash "$BOOTSTRAP" --help >/dev/null
if bash "$BOOTSTRAP" --domain bad..example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an invalid domain." >&2
  exit 1
fi
if [[ "$EUID" -eq 0 ]]; then
  echo "Run this contract test as a non-root user." >&2
  exit 1
fi

# The verified dry-run reaches the packaged installer without invoking sudo.
bash "$BOOTSTRAP" --domain panel.example.test --dry-run
grep -Fxq -- '--domain' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'panel.example.test' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- '--dry-run' "$SOCKSDECK_TEST_LOG"
[[ ! -e "$SOCKSDECK_SUDO_LOG" ]] || { echo "Dry-run unexpectedly invoked sudo." >&2; exit 1; }

# A normal install is delegated through sudo only after checksum verification.
rm -f "$SOCKSDECK_TEST_LOG"
bash "$BOOTSTRAP" --domain panel.example.test
grep -Fxq -- '--domain' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'panel.example.test' "$SOCKSDECK_TEST_LOG"
[[ "$(wc -l < "$SOCKSDECK_SUDO_LOG")" -eq 1 ]] || { echo "Expected exactly one sudo invocation for installation." >&2; exit 1; }
if [[ -e "$SOCKSDECK_TEST_LOG" ]]; then rm -f "$SOCKSDECK_TEST_LOG"; fi

# A tampered package must be rejected before the privileged installer starts.
if GH_BAD_CHECKSUM=1 bash "$BOOTSTRAP" --domain panel.example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted a package with a mismatched checksum." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || {
  echo "Privileged installer ran after checksum verification failed." >&2
  exit 1
}

[[ "$(wc -l < "$SOCKSDECK_SUDO_LOG")" -eq 1 ]] || { echo "Checksum failure reached sudo unexpectedly." >&2; exit 1; }
echo "SocksDeck VPS bootstrap integration tests passed."
