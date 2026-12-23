#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
BOOTSTRAP="$ROOT/install-vps.sh"
TEST_BOOTSTRAP=""
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/fixture/payload/deploy/installer/linux"
export SOCKSDECK_FIXTURE="$TMP/fixture"
export SOCKSDECK_TEST_LOG="$TMP/install.log"
export SOCKSDECK_SUDO_LOG="$TMP/sudo.log"
export PATH="$TMP/bin:$PATH"

cat > "$TMP/bin/curl" <<'MOCK_CURL'
#!/usr/bin/env bash
set -Eeuo pipefail
output=""
url=""
while (($#)); do
  case "$1" in
    -o) output="$2"; shift 2 ;;
    http://*|https://*) url="$1"; shift ;;
    *) shift ;;
  esac
done
[[ -n "$output" && -n "$url" ]]
case "$url" in
  https://api.github.com/repos/K0dexPr0/SocksDeck-Platform/releases/latest)
    cp "$SOCKSDECK_FIXTURE/release.json" "$output"
    ;;
  https://github.com/K0dexPr0/SocksDeck-Platform/releases/download/v1.2.3/*)
    name="${url##*/}"
    if [[ "$name" == "SHA256SUMS.txt" && "${GH_BAD_CHECKSUM:-0}" == 1 ]]; then
      printf '%s  %s\n' "$(printf '0%.0s' {1..64})" "SocksDeck-ControlPlane-linux-x64.tar.gz" > "$output"
      openssl pkeyutl -sign -rawin -inkey "$SOCKSDECK_FIXTURE/test-private.pem" -in "$output" -out "$SOCKSDECK_FIXTURE/SHA256SUMS.txt.sig"
    elif [[ "$name" == "SHA256SUMS.txt" && "${GH_BAD_ARCHIVE:-0}" == 1 ]]; then
      hash="$(sha256sum "$SOCKSDECK_FIXTURE/unsafe.tar.gz" | awk '{print $1}')"
      printf '%s  %s\n' "$hash" "SocksDeck-ControlPlane-linux-x64.tar.gz" > "$output"
      openssl pkeyutl -sign -rawin -inkey "$SOCKSDECK_FIXTURE/test-private.pem" -in "$output" -out "$SOCKSDECK_FIXTURE/SHA256SUMS.txt.sig"
    elif [[ "$name" == "SocksDeck-ControlPlane-linux-x64.tar.gz" && "${GH_BAD_ARCHIVE:-0}" == 1 ]]; then
      cp "$SOCKSDECK_FIXTURE/unsafe.tar.gz" "$output"
    elif [[ "$name" == "SHA256SUMS.txt.sig" && "${GH_BAD_SIGNATURE:-0}" == 1 ]]; then
      printf 'invalid-signature' > "$output"
    elif [[ "$name" == "SocksDeck-Release-Public-Key.pub" && "${GH_BAD_KEY:-0}" == 1 ]]; then
      cp "$SOCKSDECK_FIXTURE/bad-public.pub" "$output"
    else
      cp "$SOCKSDECK_FIXTURE/$name" "$output"
    fi
    ;;
  *) echo "Unexpected URL: $url" >&2; exit 22 ;;
esac
MOCK_CURL

cat > "$TMP/bin/sudo" <<'MOCK_SUDO'
#!/usr/bin/env bash
set -Eeuo pipefail
printf 'sudo invoked\n' >> "$SOCKSDECK_SUDO_LOG"
exec "$@"
MOCK_SUDO

cat > "$SOCKSDECK_FIXTURE/payload/install.sh" <<'INSTALLER'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$SOCKSDECK_TEST_LOG"
INSTALLER
: > "$SOCKSDECK_FIXTURE/payload/deploy/installer/linux/install-standalone.sh"
tar -czf "$SOCKSDECK_FIXTURE/SocksDeck-ControlPlane-linux-x64.tar.gz" -C "$SOCKSDECK_FIXTURE/payload" .
hash="$(sha256sum "$SOCKSDECK_FIXTURE/SocksDeck-ControlPlane-linux-x64.tar.gz" | awk '{print $1}')"
printf '%s  %s\n' "$hash" "SocksDeck-ControlPlane-linux-x64.tar.gz" > "$SOCKSDECK_FIXTURE/SHA256SUMS.txt"
openssl genpkey -algorithm ED25519 -out "$SOCKSDECK_FIXTURE/test-private.pem"
openssl pkey -in "$SOCKSDECK_FIXTURE/test-private.pem" -pubout -out "$SOCKSDECK_FIXTURE/SocksDeck-Release-Public-Key.pub"
openssl genpkey -algorithm ED25519 -out "$SOCKSDECK_FIXTURE/bad-private.pem"
openssl pkey -in "$SOCKSDECK_FIXTURE/bad-private.pem" -pubout -out "$SOCKSDECK_FIXTURE/bad-public.pub"
fingerprint="$(sha256sum "$SOCKSDECK_FIXTURE/SocksDeck-Release-Public-Key.pub" | awk '{print $1}')"
openssl pkeyutl -sign -rawin -inkey "$SOCKSDECK_FIXTURE/test-private.pem" -in "$SOCKSDECK_FIXTURE/SHA256SUMS.txt" -out "$SOCKSDECK_FIXTURE/SHA256SUMS.txt.sig"
TEST_BOOTSTRAP="$TMP/install-vps.sh"
sed "s/__PIN_RELEASE_KEY_SHA256__/$fingerprint/" "$BOOTSTRAP" > "$TEST_BOOTSTRAP"
BOOTSTRAP="$TEST_BOOTSTRAP"

python3 - "$SOCKSDECK_FIXTURE/release.json" <<'PY'
import json,sys
tag="v1.2.3"
base=f"https://github.com/K0dexPr0/SocksDeck-Platform/releases/download/{tag}/"
release={
  "tag_name":tag,"draft":False,"prerelease":False,
  "assets":[
    {"name":"SocksDeck-ControlPlane-linux-x64.tar.gz","browser_download_url":base+"SocksDeck-ControlPlane-linux-x64.tar.gz"},
    {"name":"SHA256SUMS.txt","browser_download_url":base+"SHA256SUMS.txt"},
    {"name":"SHA256SUMS.txt.sig","browser_download_url":base+"SHA256SUMS.txt.sig"},
    {"name":"SocksDeck-Release-Public-Key.pub","browser_download_url":base+"SocksDeck-Release-Public-Key.pub"}
  ]
}
with open(sys.argv[1],"w",encoding="utf-8") as stream: json.dump(release,stream)
PY

# Unsafe archive fixture: a valid gzip tar whose member escapes the extraction root.
mkdir -p "$TMP/unsafe"
printf 'unsafe\n' > "$TMP/escape"
tar -czf "$SOCKSDECK_FIXTURE/unsafe.tar.gz" -C "$TMP" escape
# Rewrite the archive member name to a traversal path without changing the tar layout.
python3 - "$SOCKSDECK_FIXTURE/unsafe.tar.gz" <<'PY'
import io,sys,tarfile
source=sys.argv[1]
with tarfile.open(source,"r:gz") as archive:
    member=archive.getmembers()[0]
    data=archive.extractfile(member).read()
buffer=io.BytesIO()
with tarfile.open(fileobj=buffer,mode="w:gz") as archive:
    info=tarfile.TarInfo("../escape")
    info.size=len(data)
    archive.addfile(info,io.BytesIO(data))
open(source,"wb").write(buffer.getvalue())
PY

chmod 0755 "$TMP/bin/curl" "$TMP/bin/sudo"
bash -n "$BOOTSTRAP"
bash "$BOOTSTRAP" --help >/dev/null
if bash "$BOOTSTRAP" --domain bad..example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an invalid domain." >&2
  exit 1
fi
if bash "$BOOTSTRAP" --profile invalid --domain panel.example.test --dry-run >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an invalid profile." >&2
  exit 1
fi

if [[ "$EUID" -eq 0 ]]; then
  echo "Run this contract test as a non-root user." >&2
  exit 1
fi

# The checked-in placeholder must fail closed until the maintainer pins the production key.
if bash "$ROOT/install-vps.sh" --domain panel.example.test --dry-run >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an unpinned release key." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || { echo "Installer ran with an unpinned release key." >&2; exit 1; }

# Public release retrieval must not depend on GitHub CLI or authentication.
bash "$BOOTSTRAP" --domain panel.example.test --dry-run
grep -Fxq -- '--profile' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'full' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- '--domain' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'panel.example.test' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- '--dry-run' "$SOCKSDECK_TEST_LOG"
[[ ! -e "$SOCKSDECK_SUDO_LOG" ]] || { echo "Dry-run unexpectedly invoked sudo." >&2; exit 1; }

# Lite is forwarded explicitly for constrained hosts; it still reports resource warnings.
rm -f "$SOCKSDECK_TEST_LOG"
bash "$BOOTSTRAP" --profile lite --domain panel.example.test --dry-run
grep -Fxq -- '--profile' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'lite' "$SOCKSDECK_TEST_LOG"
[[ ! -e "$SOCKSDECK_SUDO_LOG" ]] || { echo "Lite dry-run unexpectedly invoked sudo." >&2; exit 1; }

# A normal install is delegated through sudo only after checksum verification.
rm -f "$SOCKSDECK_TEST_LOG"
bash "$BOOTSTRAP" --domain panel.example.test
grep -Fxq -- '--profile' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'full' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- '--domain' "$SOCKSDECK_TEST_LOG"
grep -Fxq -- 'panel.example.test' "$SOCKSDECK_TEST_LOG"
[[ "$(wc -l < "$SOCKSDECK_SUDO_LOG")" -eq 1 ]] || { echo "Expected exactly one sudo invocation for installation." >&2; exit 1; }

# A tampered package must be rejected before the privileged installer starts.
rm -f "$SOCKSDECK_TEST_LOG"
if GH_BAD_CHECKSUM=1 bash "$BOOTSTRAP" --domain panel.example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted a package with a mismatched checksum." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || { echo "Installer ran after checksum verification failed." >&2; exit 1; }
[[ "$(wc -l < "$SOCKSDECK_SUDO_LOG")" -eq 1 ]] || { echo "Checksum failure reached sudo unexpectedly." >&2; exit 1; }

# An archive containing a traversal path must be rejected before extraction.
rm -f "$SOCKSDECK_TEST_LOG"
if GH_BAD_ARCHIVE=1 bash "$BOOTSTRAP" --domain panel.example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an unsafe archive path." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || { echo "Installer ran after unsafe archive rejection failed." >&2; exit 1; }
[[ "$(wc -l < "$SOCKSDECK_SUDO_LOG")" -eq 1 ]] || { echo "Unsafe archive reached sudo unexpectedly." >&2; exit 1; }

rm -f "$SOCKSDECK_TEST_LOG"
if GH_BAD_SIGNATURE=1 bash "$BOOTSTRAP" --domain panel.example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an invalid Ed25519 signature." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || { echo "Installer ran after signature rejection failed." >&2; exit 1; }
if GH_BAD_KEY=1 bash "$BOOTSTRAP" --domain panel.example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted a release key with the wrong pinned fingerprint." >&2
  exit 1
fi
[[ ! -e "$SOCKSDECK_TEST_LOG" ]] || { echo "Installer ran after key fingerprint rejection failed." >&2; exit 1; }

echo "SocksDeck public VPS bootstrap contract tests passed."
