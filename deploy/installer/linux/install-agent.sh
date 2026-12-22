#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="/opt/socksdeck-agent"
UNIT="/etc/systemd/system/socksdeck-agent.service"
DATA="/var/lib/socksdeck-agent"
PAYLOAD=""
DRY_RUN=0

usage() {
  cat <<'EOF'
SocksDeck Agent installer (Linux/systemd)
Usage: sudo install-agent.sh --payload DIRECTORY [--dry-run]
The payload directory must contain the published single-file binary: SocksDeck.Agent
Installation creates the service and enables it, but does not start it.
Enroll the agent as its service account, then start it:
  sudo -u socksdeck-agent /opt/socksdeck-agent/SocksDeck.Agent enroll https://panel.example.com node-name
  sudo systemctl start socksdeck-agent
EOF
}

while (($#)); do
  case "$1" in
    --payload) [[ $# -ge 2 ]] || { echo "error=payload_required" >&2; exit 64; }; PAYLOAD="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "error=unknown_argument:$1" >&2; usage >&2; exit 64 ;;
  esac
done

[[ -n "$PAYLOAD" ]] || { echo "error=payload_required" >&2; exit 64; }
PAYLOAD="$(realpath "$PAYLOAD")"
BINARY="$PAYLOAD/SocksDeck.Agent"
[[ -f "$BINARY" && -x "$BINARY" ]] || { echo "error=published_agent_binary_missing" >&2; exit 2; }

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'plan=create_user=socksdeck-agent\nplan=install_binary=%s/SocksDeck.Agent\nplan=install_unit=%s\nplan=preserve_data=%s\nplan=start_service=no\n' "$PREFIX" "$UNIT" "$DATA"
  exit 0
fi

[[ "$EUID" -eq 0 ]] || { echo "error=root_required" >&2; exit 77; }
command -v systemctl >/dev/null 2>&1 || { echo "error=systemctl_missing" >&2; exit 3; }
systemctl is-system-running >/dev/null 2>&1 || {
  state="$(systemctl is-system-running 2>/dev/null || true)"
  [[ "$state" == "degraded" ]] || { echo "error=systemd_not_running" >&2; exit 3; }
}
[[ ! -e "$UNIT" ]] || { echo "error=service_unit_already_exists; refusing_to_overwrite" >&2; exit 4; }
[[ ! -e "$PREFIX" ]] || { echo "error=install_directory_already_exists; use_upgrade_workflow" >&2; exit 4; }
[[ ! -e "$DATA" ]] || { echo "error=agent_data_directory_already_exists; refusing_to_adopt_identity" >&2; exit 4; }
if getent group socksdeck-agent >/dev/null || id socksdeck-agent >/dev/null 2>&1; then
  echo "error=service_account_already_exists; refusing_to_reuse_unverified_account" >&2
  exit 4
fi
groupadd --system socksdeck-agent
useradd --system --gid socksdeck-agent --home-dir "$DATA" --no-create-home --shell /usr/sbin/nologin socksdeck-agent
install -d -o root -g root -m 0755 "$PREFIX"
install -d -o socksdeck-agent -g socksdeck-agent -m 0700 "$DATA"
install -o root -g root -m 0755 "$BINARY" "$PREFIX/SocksDeck.Agent"
install -o root -g root -m 0644 "$SCRIPT_DIR/../../systemd/socksdeck-agent.service.example" "$UNIT"
systemctl daemon-reload
systemctl enable socksdeck-agent.service
printf 'status=installed\nservice=socksdeck-agent.service\nstarted=no\ndata_preserved=yes\n'
