#!/bin/bash
# telemt hot-reloads users (ExecReload sends SIGHUP), but domain changes need a restart.
# Not running (e.g. it failed on an earlier config): start it with the new config; the try-* commands would skip it.
if ! systemctl is-active --quiet socksdeck-telegram-proxy.service; then
    systemctl reset-failed socksdeck-telegram-proxy.service 2>/dev/null
    systemctl start socksdeck-telegram-proxy.service
elif [ "$1" = "domain" ]; then
    systemctl restart socksdeck-telegram-proxy.service
else
    systemctl reload socksdeck-telegram-proxy.service
fi
