#!/bin/bash
cd $( dirname -- "$0"; )
source /opt/socksdeck-manager/scripts/common/utils.sh

function main(){
    activate_python_venv
    # Runs before install.sh during updates, so it cannot rely on the installer having fixed ownership.
    ensure_panel_backup_dir
    socksdeck-panel-cli backup
}
main |& tee -a /opt/socksdeck-manager/data/log/backup.log