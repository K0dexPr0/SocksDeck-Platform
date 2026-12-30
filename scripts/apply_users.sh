#!/bin/bash
# Regenerate the configs that change with the user list, then reload those services.
# $1: "domain" (domains changed: telemt restarts) or "users" (only users changed: xray gets them from the panel live).
# Output and errors are kept in the log dir: apply-users.out.log and apply-users.err.log.
cd /opt/socksdeck-manager
source /opt/socksdeck-manager/scripts/common/utils.sh

if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run by root" >&2
    exit 1
fi

apply_users() {
    ensure_generated_permissions
    echo "Dumping user configs into $SOCKSDECK_GENERATED"
    dump_server_configs "xray,socksdeck-core,wireguard,telemt" || {
        error "Failed to dump user configs into $SOCKSDECK_GENERATED"
        return 1
    }
    echo "Reloading services"
    ensure_generated_permissions
    for svc in xray socksdeck-core wireguard telegram/telemt; do 
        echo "Reloading $svc"
        run_timed "$svc" bash "$SOCKSDECK_SERVICES/$svc/reload.sh" "$1" &
    done
    echo "Waiting for services to reload"
    wait
    echo "Services reloaded"
}

run_logged apply-users apply_users "$1"
