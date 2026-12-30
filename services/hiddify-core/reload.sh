#!/bin/bash
if ! systemctl cat socksdeck-core.service >/dev/null 2>&1; then
    echo "socksdeck-core is not installed"
    exit 0
fi
rm /opt/socksdeck-manager/data/socksdeck-core/tor/lock 2>/dev/null || true
systemctl try-reload-or-restart socksdeck-core.service
