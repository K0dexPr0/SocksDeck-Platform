
systemctl kill socksdeck_monitoring_web.service
mkdir -p /opt/socksdeck-manager/data/log/stats/
ln -sf $(pwd)/socksdeck_monitoring_web.service /etc/systemd/system/socksdeck_monitoring_web.service
echo "0,15,30,45 * * * * root $(pwd)/cron.sh" > /etc/cron.d/socksdeck-monitoring
service cron reload
systemctl enable socksdeck_monitoring_web.service
systemctl restart socksdeck_monitoring_web.service
