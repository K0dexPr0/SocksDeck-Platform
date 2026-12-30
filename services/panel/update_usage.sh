#!/bin/bash

cd $(dirname -- "$0")
source /opt/socksdeck-manager/scripts/common/utils.sh
NAME="update_usage"
function main() {
    echo "trying to update usage"
    
    
    socksdeck-http-api admin/update_user_usage/
    if [ "$?" != 0 ] && [ -z $(pgrep -f 'socksdeckpanel update-usage') ]; then
        socksdeck-panel-cli "update-usage"
    fi
    

}

set_lock $NAME
main |& tee -a /opt/socksdeck-manager/data/log/update_usage.log
remove_lock $NAME