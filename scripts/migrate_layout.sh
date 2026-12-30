#!/bin/bash
# After unzip -o of a new release over /opt/socksdeck-manager, leftover v10
# folders remain. If singbox/ still exists, this is an old layout: keep
# MySQL/Redis passwords and move leftover folders to old/.
# If singbox/ is gone, this is a clean install or an already-migrated tree.

set -euo pipefail

SOCKSDECK_DIR="${SOCKSDECK_DIR:-/opt/socksdeck-manager}"
cd "$SOCKSDECK_DIR"

SERVICES="$SOCKSDECK_DIR/services"
SCRIPTS="$SOCKSDECK_DIR/scripts"
DATA="$SOCKSDECK_DIR/data"
OLD="$SOCKSDECK_DIR/old"

log() { echo "[migrate-layout] $*"; }

# Note: $DATA/mysql/db (the actual datadir) is intentionally not created here —
# mysql/utils.sh's migrate_mysql_datadir needs that path absent or already
# populated to do its atomic mv; see that file for details.
mkdir -p "$SERVICES/mysql" "$SERVICES/redis" \
    "$DATA/ssl" "$DATA/log/system" "$DATA/mysql" "$DATA/redis" \
    "$DATA/socksdeck-panel" "$SOCKSDECK_DIR/generated"

install_socksdeck_cli() {
    chmod +x "$SCRIPTS/socksdeck" 2>/dev/null || true
    if [ -f "$SCRIPTS/socksdeck" ]; then
        ln -sf "$SCRIPTS/socksdeck" /usr/bin/socksdeck
        mkdir -p /etc/bash_completion.d /etc/profile.d
        if [ -f "$SCRIPTS/socksdeck-completion.bash" ]; then
            ln -sf "$SCRIPTS/socksdeck-completion.bash" /etc/bash_completion.d/socksdeck
            if [ -f "$HOME/.bashrc" ] && ! grep -qF 'socksdeck-completion.bash' "$HOME/.bashrc"; then
                echo '[ -f /opt/socksdeck-manager/scripts/socksdeck-completion.bash ] && . /opt/socksdeck-manager/scripts/socksdeck-completion.bash' >>"$HOME/.bashrc"
            fi
        fi
        if [ -f "$SCRIPTS/socksdeck-profile.sh" ]; then
            ln -sf "$SCRIPTS/socksdeck-profile.sh" /etc/profile.d/socksdeck.sh
        fi
        log "installed socksdeck CLI -> /usr/bin/socksdeck"
    fi
}
disable_all_services() {
    find /opt/socksdeck-manager/ -type d -name "services" -prune -o -type d -name "old" -prune -o -type f -name "*.service" -print |
    xargs -r -n1 basename |
    tee /dev/stderr |
    xargs -r -I{} systemctl disable --now {}
}
stop_old_units() {
    local link unit target
    local services_real hid_dir_real
    services_real="$(readlink -m "$SERVICES")"
    hid_dir_real="$(readlink -m "$SOCKSDECK_DIR")"
    for link in /etc/systemd/system/*.service; do
        [ -L "$link" ] || continue
        unit="$(basename "$link")"
        # -m also canonicalizes dangling links, whose target no longer exists
        target="$(readlink -m "$link" 2>/dev/null || true)"
        case "$target" in
            "$services_real"/*) continue ;; # current-layout unit: leave it alone
            "$hid_dir_real"/*|/opt/socksdeck-server/*|/opt/socksdeck-config/*) ;;
            *) continue ;;                  # not managed by socksdeck
        esac
        # Stop while the unit can still be resolved: once its file/target is
        # gone, systemd can no longer load it and the old process would keep
        # running (and holding its ports) until the next reboot.
        log "stopping leftover unit $unit"
        systemctl disable --now "$unit" >/dev/null 2>&1 || systemctl stop "$unit" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/multi-user.target.wants/$unit" "$link"
    done
    # stale enable links whose unit file is already gone
    for link in /etc/systemd/system/multi-user.target.wants/*.service; do
        [ -L "$link" ] || continue
        target="$(readlink -m "$link" 2>/dev/null || true)"
        case "$target" in
            "$services_real"/*) ;;
            "$hid_dir_real"/*|/opt/socksdeck-server/*|/opt/socksdeck-config/*)
                log "removing stale enable link $(basename "$link")"
                rm -f "$link"
                ;;
        esac
    done
}

rename_singbox_unit() {
    if [ -e /etc/systemd/system/socksdeck-singbox.service ] || [ -L /etc/systemd/system/socksdeck-singbox.service ]; then
        log "replacing socksdeck-singbox.service with socksdeck-core.service"
        systemctl disable --now socksdeck-singbox.service 2>/dev/null || true
        rm -f /etc/systemd/system/socksdeck-singbox.service
    fi
    if [ -f "$SERVICES/socksdeck-core/socksdeck-core.service" ]; then
        ln -sf "$SERVICES/socksdeck-core/socksdeck-core.service" /etc/systemd/system/socksdeck-core.service
        systemctl daemon-reload 2>/dev/null || true
        systemctl enable socksdeck-core.service 2>/dev/null || true
    fi
}

move_to_old() {
    local path="$1"
    local name
    name="$(basename "$path")"
    if [ -L "$path" ]; then
        log "removing leftover symlink $path"
        rm -f "$path"
        return 0
    fi
    if [ ! -e "$path" ]; then
        return 0
    fi
    mkdir -p "$OLD"
    local dest="$OLD/$name"
    if [ -e "$dest" ]; then
        dest="$OLD/${name}.$(date +%Y%m%d%H%M%S)"
    fi
    log "mv $path -> $dest"
    mv "$path" "$dest"
}

# Stop leftover old-layout services before their directories are moved away;
# otherwise their unit files turn into dangling symlinks, systemd cannot load
# them anymore, and the old processes keep running with their ports bound
# (which blocks the new-layout services from starting).
stop_old_units

# Clean install or already migrated: no leftover singbox/ directory.
if [ ! -d "$SOCKSDECK_DIR/singbox" ] || [ -L "$SOCKSDECK_DIR/singbox" ]; then
    disable_all_services

    if [ -L "$SOCKSDECK_DIR/singbox" ]; then
        log "removing leftover singbox symlink"
        rm -f "$SOCKSDECK_DIR/singbox"
    fi
    # acme.sh --upgrade can recreate the old working dir after migration.
    move_to_old "$SOCKSDECK_DIR/acme.sh"
    
    rename_singbox_unit
    install_socksdeck_cli
    exit 0
fi

log "singbox/ found; migrating leftover old-layout folders to old/"

# Reuse service helpers when available (same create-once paths under data/)
if [ -f "$SCRIPTS/common/utils.sh" ]; then
    # shellcheck source=/dev/null
    source "$SCRIPTS/common/utils.sh"
fi
if [ -f "$SERVICES/mysql/utils.sh" ]; then
    # shellcheck source=/dev/null
    source "$SERVICES/mysql/utils.sh"
fi
if [ -f "$SERVICES/redis/utils.sh" ]; then
    # shellcheck source=/dev/null
    source "$SERVICES/redis/utils.sh"
fi

preserve_mysql_pass() {
    local dest="${SOCKSDECK_MYSQL_PASS_FILE:-${SOCKSDECK_DATA:-$DATA}/mysql/mysql_pass}"
    local src
    mkdir -p "$(dirname "$dest")"
    if [ -f "$dest" ]; then
        return 0
    fi
    for src in \
        "$SERVICES/mysql/mysql_pass" \
        "$SOCKSDECK_DIR/other/mysql/mysql_pass" \
        "$SOCKSDECK_DIR/mysql/mysql_pass"
    do
        if [ -f "$src" ]; then
            cp -a "$src" "$dest"
            chmod 600 "$dest"
            log "kept MySQL password from $src -> $dest"
            return 0
        fi
    done
}

preserve_redis_pass() {
    local dest_pass="${SOCKSDECK_REDIS_PASS_FILE:-${SOCKSDECK_DATA:-$DATA}/redis/redis_pass}"
    local src pass=""
    mkdir -p "$(dirname "$dest_pass")"
    if [ -f "$dest_pass" ]; then
        return 0
    fi
    for src in \
        "${SOCKSDECK_REDIS_LIVE_CONF:-${SOCKSDECK_DATA:-$DATA}/redis/redis.conf}" \
        "$SERVICES/redis/redis.conf" \
        "$SOCKSDECK_DIR/other/redis/redis.conf" \
        "$SOCKSDECK_DIR/redis/redis.conf"
    do
        if type redis_pass_from_conf >/dev/null 2>&1; then
            pass="$(redis_pass_from_conf "$src" || true)"
        else
            pass="$(grep '^requirepass ' "$src" 2>/dev/null | awk '{print $2}' | tail -n1 || true)"
        fi
        if [ -n "$pass" ]; then
            log "kept Redis password from $src"
            break
        fi
    done
    [ -n "$pass" ] || return 0
    echo "$pass" >"$dest_pass"
    chmod 600 "$dest_pass"
    if type ensure_redis_data >/dev/null 2>&1; then
        ensure_redis_data --sync "$SERVICES/redis/redis.conf"
    fi
}

preserve_mysql_pass
preserve_redis_pass

for name in nginx haproxy singbox xray socksdeck-panel acme.sh other ssl log mysql redis; do
    move_to_old "$SOCKSDECK_DIR/$name"
done

# v10 common/ is leftover; keep only the packaged download.sh shim if present.
if [ -d "$SOCKSDECK_DIR/common" ] && [ ! -L "$SOCKSDECK_DIR/common" ]; then
    if [ -f "$SOCKSDECK_DIR/common/utils.sh" ] || [ -f "$SOCKSDECK_DIR/common/install.sh" ]; then
        shim=""
        if [ -f "$SOCKSDECK_DIR/common/download.sh" ]; then
            shim="$(mktemp)"
            cp "$SOCKSDECK_DIR/common/download.sh" "$shim"
        fi
        move_to_old "$SOCKSDECK_DIR/common"
        if [ -n "$shim" ]; then
            mkdir -p "$SOCKSDECK_DIR/common"
            mv "$shim" "$SOCKSDECK_DIR/common/download.sh"
        fi
    fi
fi

for f in apply_configs.sh docker-init.sh install.sh menu.sh restart.sh status.sh uninstall.sh update.sh current.json; do
    move_to_old "$SOCKSDECK_DIR/$f"
done

rename_singbox_unit
install_socksdeck_cli


