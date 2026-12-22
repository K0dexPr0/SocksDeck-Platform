#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
TEMP_DIR="$(mktemp -d)"
PROXY_PID=""
HTTP_PID=""
cleanup() {
  [[ -z "$PROXY_PID" ]] || kill "$PROXY_PID" 2>/dev/null || true
  [[ -z "$HTTP_PID" ]] || kill "$HTTP_PID" 2>/dev/null || true
  if command -v sudo >/dev/null 2>&1; then
    sudo rm -rf /var/lib/socksdeck-proxy /var/log/socksdeck-proxy
  fi
  rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

sudo install -d -m 0755 /usr/share/keyrings
sudo curl -fsSL https://3proxy.org/repo/3proxy-release-key.asc \
  -o /usr/share/keyrings/3proxy-release-key.asc
sudo tee /etc/apt/sources.list.d/3proxy.sources >/dev/null <<'EOF'
Types: deb
URIs: https://3proxy.org/repo/deb
Suites: current
Components: main
Signed-By: /usr/share/keyrings/3proxy-release-key.asc
EOF
sudo systemctl mask --runtime 3proxy.service || true
sudo apt-get update
sudo apt-get install -y 3proxy
sudo systemctl unmask --runtime 3proxy.service || true
sudo systemctl disable --now 3proxy.service || true

command -v 3proxy >/dev/null
command -v 3proxy_crypt >/dev/null
PASSWORD="SocksDeck-Integration-Password-42"
HASH="$(3proxy_crypt 0123456789abcdef "$PASSWORD")"
[[ "$HASH" == CR:\$3\$* ]] || { echo "3proxy_crypt returned an unexpected hash format." >&2; exit 1; }

sudo install -d -o "$(id -u)" -g "$(id -g)" -m 0750 \
  /var/lib/socksdeck-proxy /var/log/socksdeck-proxy
dotnet run --project "$ROOT/src/SocksDeck.Hostd/SocksDeck.Hostd.csproj" \
  --configuration Release --no-build -- \
  --emit-test-config "$HASH" 39081 39082 > "$TEMP_DIR/3proxy.cfg"

python3 -m http.server 39083 --bind 127.0.0.1 >"$TEMP_DIR/http.log" 2>&1 &
HTTP_PID="$!"
3proxy "$TEMP_DIR/3proxy.cfg" >"$TEMP_DIR/3proxy.log" 2>&1 &
PROXY_PID="$!"

python3 "$ROOT/tests/installer/test-3proxy-auth.py"
kill "$PROXY_PID" 2>/dev/null || true
wait "$PROXY_PID" 2>/dev/null || true
PROXY_PID=""
echo "3proxy authenticated SOCKS5 and HTTP CONNECT integration tests passed."
