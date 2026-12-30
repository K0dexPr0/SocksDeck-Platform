source /opt/socksdeck-manager/scripts/common/utils.sh
activate_python_venv
install_package wireguard libev-dev libevdev2 default-libmysqlclient-dev build-essential pkg-config ssh

useradd -m socksdeck-panel -s /bin/bash >/dev/null 2>&1
usermod -aG socksdeck-common socksdeck-panel
# data/cert and data/backup were made at the start of the install, when this user did not exist yet (a fresh install),
# so they stayed root's: hand them to the panel now, before init-db writes the certificates (else "can not write its
# files") and before the panel's first backup
ensure_cert_dir
ensure_panel_backup_dir

echo -n "" >> /opt/socksdeck-manager/data/log/panel.log
chown socksdeck-panel /opt/socksdeck-manager/data/log/panel.log
chsh socksdeck-panel -s /bin/bash

chown -R socksdeck-panel:socksdeck-panel /home/socksdeck-panel/ >/dev/null 2>&1
localectl set-locale LANG=C.UTF-8 >/dev/null 2>&1
su socksdeck-panel -c update-locale LANG=C.UTF-8 >/dev/null 2>&1
chown -R socksdeck-panel:socksdeck-panel . >/dev/null 2>&1
# activate venv for socksdeck-panel user
if ! grep -Fxq "source /opt/socksdeck-manager/.venv313/bin/activate" "/home/socksdeck-panel/.bashrc" && ! grep -Fxq "export PATH=/opt/socksdeck-manager/.venv313/bin:\$PATH" "/home/socksdeck-panel/.bashrc"; then
    echo "source /opt/socksdeck-manager/.venv313/bin/activate" >> "/home/socksdeck-panel/.bashrc"
    echo "export PATH=/opt/socksdeck-manager/.venv313/bin:\$PATH" >> "/home/socksdeck-panel/.bashrc"
fi


ln -sf $(pwd)/socksdeck-panel.service /etc/systemd/system/socksdeck-panel.service
systemctl enable socksdeck-panel.service

# The background-tasks Celery worker+beat process was folded into an in-process
# APScheduler inside socksdeck-panel.service. Tear it down on upgrades so existing
# installs don't keep running it alongside the new scheduler (double usage/backup runs).
if [ -e /etc/systemd/system/socksdeck-panel-background-tasks.service ]; then
    systemctl disable --now socksdeck-panel-background-tasks.service 2>/dev/null || true
    rm -f /etc/systemd/system/socksdeck-panel-background-tasks.service
fi

# A development checkout installs the panel from its own submodule (editable: code changes need only a panel restart)
if [ -z "$SOCKSDECK_PANLE_SOURCE_DIR" ] && is_dev_checkout && [ -f "$SOCKSDECK_DIR/services/panel/src/pyproject.toml" ]; then
    export SOCKSDECK_PANLE_SOURCE_DIR="$SOCKSDECK_DIR/services/panel/src"
fi
if [ -n "$SOCKSDECK_PANLE_SOURCE_DIR" ]; then
    echo "NOTICE: building socksdeckpanel package from source..."
    echo "NOTICE: the source dir $SOCKSDECK_PANLE_SOURCE_DIR"
    build_panel_ui "$SOCKSDECK_PANLE_SOURCE_DIR" || exit 1
    uv pip install -e "$SOCKSDECK_PANLE_SOURCE_DIR" || exit 1
fi

rm -rf /etc/cron.d/{socksdeck_usage_update,socksdeck_auto_backup}
# echo "*/1 * * * * root $(pwd)/update_usage.sh" >/etc/cron.d/socksdeck_usage_update
# echo "0 */6 * * * socksdeck-panel $(pwd)/backup.sh" >/etc/cron.d/socksdeck_auto_backup
service cron reload >/dev/null 2>&1


##### download videos
# The GeoLite databases are optional (IP details): a failed download (GitHub not reachable) is not a failed panel install

if [[ ! -e "GeoLite2-ASN.mmdb" || $(find "GeoLite2-ASN.mmdb" -mtime +1) ]]; then
    curl --connect-timeout 10 -fsL -o GeoLite2-ASN.mmdb1 https://github.com/P3TERX/GeoLite.mmdb/raw/download/GeoLite2-ASN.mmdb && mv GeoLite2-ASN.mmdb1 GeoLite2-ASN.mmdb ||
        { rm -f GeoLite2-ASN.mmdb1; echo "WARNING: could not download GeoLite2-ASN.mmdb (optional; kept the old one if any)"; }
fi
if [[ ! -e "GeoLite2-Country.mmdb" || $(find "GeoLite2-Country.mmdb" -mtime +1) ]]; then
    curl --connect-timeout 10 -fsL -o GeoLite2-Country.mmdb1 https://github.com/P3TERX/GeoLite.mmdb/raw/download/GeoLite2-Country.mmdb && mv GeoLite2-Country.mmdb1 GeoLite2-Country.mmdb ||
        { rm -f GeoLite2-Country.mmdb1; echo "WARNING: could not download GeoLite2-Country.mmdb (optional; kept the old one if any)"; }
fi
if [[ ! -e "GeoLite2-City.mmdb" || $(find "GeoLite2-City.mmdb" -mtime +1) ]]; then
    curl --connect-timeout 10 -fsL -o GeoLite2-City.mmdb1 https://github.com/P3TERX/GeoLite.mmdb/raw/download/GeoLite2-City.mmdb && mv GeoLite2-City.mmdb1 GeoLite2-City.mmdb ||
        { rm -f GeoLite2-City.mmdb1; echo "WARNING: could not download GeoLite2-City.mmdb (optional; kept the old one if any)"; }
fi

# bash download_yt.sh &
