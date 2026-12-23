#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
BOOTSTRAP="$ROOT/install-vps.sh"
bash -n "$BOOTSTRAP"
bash "$BOOTSTRAP" --help >/dev/null
if bash "$BOOTSTRAP" --domain bad..example.test >/dev/null 2>&1; then
  echo "VPS bootstrap accepted an invalid domain." >&2
  exit 1
fi
grep -Fq 'gh auth status --hostname github.com' "$BOOTSTRAP"
grep -Fq 'gh api "repos/$REPO/releases/latest"' "$BOOTSTRAP"
grep -Fq 'gh release download' "$BOOTSTRAP"
grep -Fq 'sha256sum --check' "$BOOTSTRAP"
grep -Fq 'SocksDeck-ControlPlane-$rid.tar.gz' "$BOOTSTRAP"
grep -Fq 'sudo bash "$TMP/payload/install.sh"' "$BOOTSTRAP"
echo "SocksDeck VPS bootstrap contract tests passed."
