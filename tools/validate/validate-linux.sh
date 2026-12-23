#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

require() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required tool: $1" >&2
    exit 2
  }
}

require bash
require sh
require python3
require node
require dotnet

SDK_VERSION="$(dotnet --version)"
case "$SDK_VERSION" in
  10.*) ;;
  *) echo ".NET SDK 10 is required; found $SDK_VERSION" >&2; exit 2 ;;
esac

echo "[1/4] Linux installer and privileged-helper tests"
sh -n deploy/installer/linux/detect-platform.sh
sh tests/installer/test-linux-platform-detection.sh
sh -n deploy/installer/linux/check-resources.sh
sh tests/installer/test-linux-resource-preflight.sh
sh -n deploy/installer/linux/check-ports.sh
sh tests/installer/test-linux-port-preflight.sh
sh -n deploy/installer/linux/check-dependencies.sh
sh tests/installer/test-linux-dependency-preflight.sh
sh tests/installer/test-linux-agent-installer.sh
sh tests/installer/test-linux-control-plane-installer.sh
bash tests/installer/test-linux-adm-updater.sh
bash tests/installer/test-linux-standalone-installer.sh
bash tests/installer/test-linux-vps-bootstrap.sh
bash tests/installer/test-protocol-engine-install.sh
python3 -m py_compile deploy/privileged/socksdeck-hostctl-server.py deploy/privileged/socksdeck-proxyctl-server.py deploy/privileged/socksdeck-protocolctl-server.py
python3 tests/installer/test-hostctl-helper.py
python3 tests/installer/test-proxyctl-helper.py
python3 tests/installer/test-protocolctl-helper.py

python3 tests/release/test-linux-tarball.py

echo "[2/4] Web panel syntax and contract tests"
node --check src/SocksDeck.Api/wwwroot/auth.js
node --check src/SocksDeck.Api/wwwroot/app.js
node tests/web/verify-web-panel.mjs

echo "[3/4] .NET restore and Release build"
dotnet restore SocksDeck.sln
dotnet build SocksDeck.sln --configuration Release --no-restore

echo "[4/4] CLI and agent/API runtime tests"
dotnet run --project tests/SocksDeck.Cli.Tests/SocksDeck.Cli.Tests.csproj --configuration Release --no-build
dotnet run --project tests/SocksDeck.Api.Tests/SocksDeck.Api.Tests.csproj --configuration Release --no-build

echo "SocksDeck Linux local validation completed successfully."
if [[ -n "${SOCKSDECK_TEST_POSTGRES:-}" ]]; then
  echo "PostgreSQL integration suite was enabled (includes migrations 001-014 and forced-RLS/function checks)."
else
  echo "PostgreSQL integration suite skipped; set SOCKSDECK_TEST_POSTGRES to run migrations 001-014 and database checks."
fi
