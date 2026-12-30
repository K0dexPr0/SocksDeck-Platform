#!/bin/bash
ln -sf "$(pwd)/socksdeck-telegram-proxy.service" /etc/systemd/system/socksdeck-telegram-proxy.service
systemctl enable socksdeck-telegram-proxy.service
systemctl restart socksdeck-telegram-proxy.service
# `systemctl status` is non-zero for some healthy transitional states; do not fail the step.
systemctl status socksdeck-telegram-proxy --no-pager || true
