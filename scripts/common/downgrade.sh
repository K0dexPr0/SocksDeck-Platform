cd /opt/socksdeck-manager/services/panel

source /opt/socksdeck-manager/scripts/common/utils.sh
activate_python_venv

socksdeck-panel-cli downgrade
if [ ! -f socksdeckpanel.db ] && [ -f socksdeckpanel.db.old ]; then
    mv socksdeckpanel.db.old socksdeckpanel.db
fi
cd /opt/socksdeck-manager


pip install socksdeckpanel==$(get_release_version socksdeck-panel)
curl -L -s -o socksdeck-manager.zip https://github.com/socksdeck/socksdeck-manager/releases/latest/download/socksdeck-manager.zip
unzip -o socksdeck-manager.zip
rm socksdeck-manager.zip
ln -s /opt/socksdeck-manager /opt/socksdeck-config
bash scripts/install.sh
