# Telegram proxies other than telemt (deprecated): erlang ran as mtproto-proxy; the others used socksdeck-telegram-proxy,
# which telemt now owns and restarts itself.
systemctl disable --now mtproto-proxy.service >/dev/null 2>&1
rm -rf /opt/socksdeck-manager/services/telegram/{erlang,orig,python,tgo}/
# The leftover templates would be rendered over the new install.sh / run.sh.
rm -f /opt/socksdeck-manager/services/telegram/install.sh.j2 /opt/socksdeck-manager/services/telegram/run.sh.j2

# v2ray (deprecated): the shadowsocks v2ray-plugin service
systemctl disable --now ss-v2ray.service >/dev/null 2>&1
rm -f /etc/systemd/system/ss-v2ray.service
rm -rf /opt/socksdeck-manager/services/v2ray/

# socksdeck-cli (deprecated)
systemctl disable --now socksdeck-cli.service >/dev/null 2>&1
rm -f /etc/systemd/system/socksdeck-cli.service
rm -rf /opt/socksdeck-manager/services/socksdeck-cli/

systemctl stop --now shadowtls >/dev/null 2>&1
systemctl disable shadowtls >/dev/null 2>&1
rm -rf /opt/socksdeck-manager/services/shadowtls/
# nginx (deprecated in v14): it only served acme.sh's challenge files; HAProxy answers the ACME challenges now
# (socksdeckpanel/acme). The nginx package stays installed.
systemctl disable --now socksdeck-nginx.service >/dev/null 2>&1
rm -f /etc/systemd/system/socksdeck-nginx.service
rm -rf /opt/socksdeck-manager/services/nginx/ /opt/socksdeck-manager/data/services/nginx/
rm -f /opt/socksdeck-manager/generated/nginx.cfg
rm -rf /opt/socksdeck-manager/generated/include/nginx/

# acme.sh (deprecated in v14): the panel issues the certificates (Let's Encrypt, ZeroSSL) and keeps them in its database
# (it imported acme.sh's data/ssl when upgrading). data/services/acme.sh (the old accounts) is kept as a backup.
if [ -d /opt/socksdeck-manager/services/acme.sh ]; then
    crontab -l 2>/dev/null | grep -v "acme.sh" | crontab - 2>/dev/null
    rm -rf /opt/socksdeck-manager/services/acme.sh/
fi

# Locks moved from data/locks to /run/socksdeck/locks (runtime state; flock files carry nothing). Old error markers too.
rm -rf /opt/socksdeck-manager/data/locks
rm -f /opt/socksdeck-manager/data/log/error.lock /opt/socksdeck-manager/data/log/*.lock /opt/socksdeck-manager/data/log/system/*.lock
