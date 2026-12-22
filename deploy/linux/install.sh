#!/usr/bin/env bash
set -Eeuo pipefail

SERVICE_NAME="socksdeck-agent"
SERVICE_USER="socksdeck-agent"
SERVICE_GROUP="socksdeck-agent"
INSTALL_DIR="/opt/socksdeck-agent"
DATA_DIR="/var/lib/socksdeck-agent"
UNIT_PATH="/etc/systemd/system/socksdeck-agent.service"
BUNDLE_DIR=""

CREATED_GROUP=0
CREATED_USER=0
CREATED_DATA=0
DATA_PREEXISTED=0
CREATED_INSTALL=0
CREATED_UNIT=0
SUCCESS=0
STAGING_DIR=""

usage() {
  cat <<'EOF'
Usage:
  sudo bash install.sh --bundle <self-contained-linux-x64-publish-directory>

Installs the SocksDeck Agent binary and a systemd unit. It does not enroll,
enable or start the service. Enroll the node first, then enable/start it.

The installer is systemd-based and does not install OS packages. It detects
the distribution family and package manager for diagnostics only.
EOF
}

rollback() {
  local status="$1"
  if [[ "$SUCCESS" -eq 1 || "$status" -eq 0 ]]; then
    return 0
  fi

  echo "Installation failed; rolling back files created by this run." >&2
  if [[ -n "$STAGING_DIR" && -e "$STAGING_DIR" ]]; then rm -rf -- "$STAGING_DIR" || true; fi
  if [[ "$CREATED_UNIT" -eq 1 ]]; then rm -f -- "$UNIT_PATH" || true; fi
  if [[ "$CREATED_INSTALL" -eq 1 ]]; then rm -rf -- "$INSTALL_DIR" || true; fi
  if [[ "$CREATED_DATA" -eq 1 ]]; then rm -rf -- "$DATA_DIR" || true; fi
  if [[ "$DATA_PREEXISTED" -eq 0 && "$CREATED_USER" -eq 1 ]]; then userdel "$SERVICE_USER" >/dev/null 2>&1 || true; fi
  if [[ "$DATA_PREEXISTED" -eq 0 && "$CREATED_GROUP" -eq 1 ]]; then groupdel "$SERVICE_GROUP" >/dev/null 2>&1 || true; fi
  local systemd_state=""
  if command -v systemctl >/dev/null 2>&1; then
    systemd_state="$(systemctl is-system-running 2>/dev/null || true)"
    case "$systemd_state" in
      running|degraded|starting|maintenance) systemctl daemon-reload >/dev/null 2>&1 || true ;;
    esac
  fi
  return 0
}
on_exit() {
  local status="$?"
  trap - EXIT
  rollback "$status"
  exit "$status"
}
trap on_exit EXIT
trap 'exit 130' INT TERM

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle)
      [[ $# -ge 2 ]] || { echo "Missing value for --bundle." >&2; exit 64; }
      BUNDLE_DIR="$2"
      shift 2
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 64
      ;;
  esac
done

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run this installer as root (sudo)." >&2
  exit 1
fi

if [[ -z "$BUNDLE_DIR" ]]; then
  usage
  exit 64
fi
BUNDLE_DIR="$(cd "$BUNDLE_DIR" && pwd -P)"
if [[ ! -d "$BUNDLE_DIR" || ! -f "$BUNDLE_DIR/SocksDeck.Agent" || -L "$BUNDLE_DIR/SocksDeck.Agent" ]]; then
  echo "Bundle must contain a regular self-contained Linux executable named SocksDeck.Agent." >&2
  exit 1
fi

if [[ "$(uname -m)" != "x86_64" ]]; then
  echo "This installer build is validated for Linux x86_64 only. ARM64 packaging is pending its CI matrix." >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo "Cannot identify the Linux distribution: /etc/os-release is missing." >&2
  exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
OS_ID="${ID:-unknown}"
OS_LIKE="${ID_LIKE:-}"
DISTRO_FAMILY="generic"
case " $OS_ID $OS_LIKE " in
  *" ubuntu "*|*" debian "*) DISTRO_FAMILY="debian" ;;
  *" rhel "*|*" fedora "*|*" rocky "*|*" almalinux "*|*" ol "*) DISTRO_FAMILY="rhel" ;;
  *" suse "*|*" opensuse "*|*" sles "*) DISTRO_FAMILY="suse" ;;
esac

PACKAGE_MANAGER="not-detected"
if command -v apt-get >/dev/null 2>&1; then PACKAGE_MANAGER="apt"
elif command -v dnf >/dev/null 2>&1; then PACKAGE_MANAGER="dnf"
elif command -v yum >/dev/null 2>&1; then PACKAGE_MANAGER="yum"
elif command -v zypper >/dev/null 2>&1; then PACKAGE_MANAGER="zypper"
fi

for command_name in systemctl useradd userdel groupadd groupdel getent install cp find chmod chown awk id mv rm dirname uname; do
  command -v "$command_name" >/dev/null 2>&1 || {
    echo "Required system command is missing: $command_name" >&2
    exit 1
  }
done
SYSTEMD_VERSION="$(systemctl --version 2>/dev/null | awk 'NR == 1 { print $2 }')"
if [[ ! "$SYSTEMD_VERSION" =~ ^[0-9]+$ ]] || (( SYSTEMD_VERSION < 239 )); then
  echo "systemd 239 or newer is required. This installer does not support OpenRC or SysV init." >&2
  exit 1
fi

if [[ -e "$INSTALL_DIR" || -e "$UNIT_PATH" ]]; then
  echo "SocksDeck Agent is already installed. Use the upgrade workflow when it is available; this installer will not overwrite an existing installation." >&2
  exit 1
fi

NOLOGIN="$(command -v nologin || true)"
if [[ -z "$NOLOGIN" ]]; then
  if [[ -x /usr/sbin/nologin ]]; then NOLOGIN="/usr/sbin/nologin"
  elif [[ -x /sbin/nologin ]]; then NOLOGIN="/sbin/nologin"
  else echo "A nologin shell is required for the dedicated service account." >&2; exit 1
  fi
fi

if getent passwd "$SERVICE_USER" >/dev/null 2>&1; then
  CURRENT_GROUP="$(id -gn "$SERVICE_USER")"
  EXISTING_GROUPS="$(id -nG "$SERVICE_USER")"
  EXISTING_HOME="$(getent passwd "$SERVICE_USER" | awk -F: '{print $6}')"
  EXISTING_SHELL="$(getent passwd "$SERVICE_USER" | awk -F: '{print $7}')"
  if [[ "$EXISTING_GROUPS" != "$SERVICE_GROUP" || "$EXISTING_HOME" != "$DATA_DIR" ]]; then
    echo "Existing $SERVICE_USER account must have only the $SERVICE_GROUP group and home $DATA_DIR." >&2
    exit 1
  fi
  if [[ "$EXISTING_SHELL" != "$NOLOGIN" && "$EXISTING_SHELL" != "/sbin/nologin" && "$EXISTING_SHELL" != "/usr/sbin/nologin" ]]; then
    echo "Existing $SERVICE_USER account must use a nologin shell." >&2
    exit 1
  fi
  if [[ "$CURRENT_GROUP" != "$SERVICE_GROUP" ]]; then
    echo "Existing $SERVICE_USER account must use primary group $SERVICE_GROUP." >&2
    exit 1
  fi
  getent group "$SERVICE_GROUP" >/dev/null 2>&1 || {
    echo "Existing service account has no matching primary group." >&2
    exit 1
  }
else
  if ! getent group "$SERVICE_GROUP" >/dev/null 2>&1; then
    groupadd --system "$SERVICE_GROUP"
    CREATED_GROUP=1
  fi
  useradd --system --gid "$SERVICE_GROUP" --home-dir "$DATA_DIR" --shell "$NOLOGIN" --no-create-home "$SERVICE_USER"
  CREATED_USER=1
fi

if [[ -L "$DATA_DIR" ]]; then
  echo "Agent data directory cannot be a symbolic link." >&2
  exit 1
fi
if [[ -e "$DATA_DIR" ]]; then
  [[ -d "$DATA_DIR" ]] || { echo "Agent data path exists and is not a directory." >&2; exit 1; }
  DATA_PREEXISTED=1
else
  install -d -m 0700 "$DATA_DIR"
  CREATED_DATA=1
fi
chown "$SERVICE_USER:$SERVICE_GROUP" "$DATA_DIR"
chmod 0700 "$DATA_DIR"
for state_file in agent-key.p8 agent.json; do
  state_path="$DATA_DIR/$state_file"
  if [[ -L "$state_path" ]]; then
    echo "Refusing symbolic link in agent data directory: $state_path" >&2
    exit 1
  fi
  if [[ -e "$state_path" && ! -f "$state_path" ]]; then
    echo "Agent state path exists but is not a regular file: $state_path" >&2
    exit 1
  fi
  if [[ -f "$state_path" ]]; then
    chown "$SERVICE_USER:$SERVICE_GROUP" "$state_path"
    chmod 0600 "$state_path"
  fi
done

STAGING_DIR="/opt/.socksdeck-agent-staging-$$"
install -d -m 0755 "$STAGING_DIR"
cp -a "$BUNDLE_DIR/." "$STAGING_DIR/"
chown -R root:root "$STAGING_DIR"
find "$STAGING_DIR" -type d -exec chmod 0755 {} +
find "$STAGING_DIR" -type f -exec chmod 0644 {} +
chmod 0755 "$STAGING_DIR/SocksDeck.Agent"
mv "$STAGING_DIR" "$INSTALL_DIR"
STAGING_DIR=""
CREATED_INSTALL=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
UNIT_SOURCE="$SCRIPT_DIR/../systemd/socksdeck-agent.service.example"
[[ -f "$UNIT_SOURCE" ]] || { echo "systemd unit template is missing: $UNIT_SOURCE" >&2; exit 1; }
install -m 0644 "$UNIT_SOURCE" "$UNIT_PATH"
CREATED_UNIT=1

SYSTEMD_STATE="$(systemctl is-system-running 2>/dev/null || true)"
case "$SYSTEMD_STATE" in
  running|degraded|starting|maintenance) systemctl daemon-reload ;;
  *) echo "systemd is installed but not running in this environment; run systemctl daemon-reload after boot." ;;
esac

SUCCESS=1
echo "SocksDeck Agent installed."
echo "Detected distribution: $OS_ID (${DISTRO_FAMILY}); package manager: $PACKAGE_MANAGER."
echo "Binary: $INSTALL_DIR/SocksDeck.Agent"
echo "Data: $DATA_DIR (owner $SERVICE_USER:$SERVICE_GROUP, mode 0700)"
echo "Service unit: $UNIT_PATH"
echo
echo "Next steps:"
echo "  sudo -u $SERVICE_USER $INSTALL_DIR/SocksDeck.Agent enroll https://YOUR-CONTROL-PLANE node-name"
echo "  sudo systemctl enable --now $SERVICE_NAME"
echo
echo "The installer did not enroll, enable, start or expose any service."
