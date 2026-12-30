#!/bin/bash
cd /opt/socksdeck-manager
source /opt/socksdeck-manager/scripts/common/utils.sh
function main(){
    # Purge deletes the WARP account files: give this server's place on the WARP+ key back first (5 devices at most)
    [[ "$1" == "purge" ]] && bash services/warp/usque/release.sh purge
    # Every unit (also the template instances and WireGuard): stopped and disabled, so nothing comes back after a reboot
    for s in netdata socksdeck-nginx $(socksdeck_service_units); do
        systemctl kill "$s" 2>/dev/null
        systemctl disable "$s" 2>/dev/null
    done
    rm -rf /etc/cron.d/socksdeck*
    rm -f /usr/bin/socksdeck /etc/bash_completion.d/socksdeck /etc/profile.d/socksdeck.sh
    service cron reload
    if [[ "$1" == "purge" ]];then
        rm -rf services/panel
        apt-get purge -y nginx gunicorn mariadb-* #python3-pip python3
        rm -rf *
        echo "We have completely removed socksdeck panel"
    fi
}

mkdir -p /opt/socksdeck-manager/data/log/
main $@|& tee /opt/socksdeck-manager/data/log/uninstall.log
