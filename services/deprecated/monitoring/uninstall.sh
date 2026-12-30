systemctl kill socksdeck_monitoring_web.service
systemctl disable socksdeck_monitoring_web.service
rm -rf /etc/cron.d/socksdeck-monitoring
service cron reload