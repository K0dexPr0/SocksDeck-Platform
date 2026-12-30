source /opt/socksdeck-manager/scripts/common/utils.sh
activate_python_venv
apt install -y cron
pip install -U git+https://github.com/socksdeck/socksdeck-monitoring
pip install bottle pandas numpy

systemctl kill socksdeck_monitoring_web.service