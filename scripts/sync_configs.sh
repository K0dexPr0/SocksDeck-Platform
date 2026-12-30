#!/bin/bash
# Regenerate server configs from the panel (no service restart).
cd /opt/socksdeck-manager/services/panel
source /opt/socksdeck-manager/scripts/common/utils.sh
ensure_socksdeck_data_dirs
activate_python_venv

reload_all_configs >/dev/null
if [[ $? != 0 ]]; then
    error "Failed to read configs from SocksDeck Panel"
    exit 4
fi

bash /opt/socksdeck-manager/scripts/common/replace_variables.sh
