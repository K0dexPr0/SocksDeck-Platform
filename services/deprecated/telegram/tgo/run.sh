systemctl kill socksdeck-telegram-proxy.service


ln -sf  $(pwd)/socksdeck-telegram-proxy.service /etc/systemd/system/socksdeck-telegram-proxy.service
systemctl enable socksdeck-telegram-proxy.service
chmod 600 *toml*
systemctl restart socksdeck-telegram-proxy.service

systemctl status socksdeck-telegram-proxy --no-pager