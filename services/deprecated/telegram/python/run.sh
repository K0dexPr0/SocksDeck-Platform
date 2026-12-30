ln -sf $(pwd)/socksdeck-telegram-proxy.service /etc/systemd/system/socksdeck-telegram-proxy.service
echo "ln -sf  $(pwd)/socksdeck-telegram-proxy.service /etc/systemd/system/socksdeck-telegram-proxy.service"
cp config.py mtprotoproxy/config.py
systemctl enable socksdeck-telegram-proxy.service
chmod 600 *.py*
systemctl restart socksdeck-telegram-proxy.service
systemctl status socksdeck-telegram-proxy --no-pager
