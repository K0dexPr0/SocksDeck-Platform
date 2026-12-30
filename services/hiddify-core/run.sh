source /opt/socksdeck-manager/scripts/common/utils.sh
ln -sf $(pwd)/socksdeck-core.service /etc/systemd/system/socksdeck-core.service
systemctl daemon-reload
systemctl enable socksdeck-core.service
# Drop the old unit name if it is still installed
if [ -e /etc/systemd/system/socksdeck-singbox.service ]; then
	systemctl disable --now socksdeck-singbox.service 2>/dev/null || true
	rm -f /etc/systemd/system/socksdeck-singbox.service
	systemctl daemon-reload
fi

mkdir -p /opt/socksdeck-manager/data/socksdeck-core
set_files_in_folder_readable_to_socksdeck_common_group /opt/socksdeck-manager/generated/socksdeck-core.json

# curl -s -x socks://127.0.0.1:3000 http://ip-api.com?fields=message,country,countryCode,city,isp,org,as,query

# socksdeck-core check -c /opt/socksdeck-manager/generated/socksdeck-core.json
rm /opt/socksdeck-manager/data/socksdeck-core/tor/lock 2>/dev/null || true
# A reload keeps the running binary: after install.sh put a new one in place, restart onto it. Otherwise reload a running
# core and start a stopped one (a fresh install): a bare reload of a stopped unit fails with "is not active, cannot
# reload", and a reload right after the restart would send SIGHUP to a core that is still starting.
main_pid=$(systemctl show -p MainPID --value socksdeck-core.service 2>/dev/null)
if [[ "$main_pid" != "" && "$main_pid" != "0" && "$(readlink /proc/$main_pid/exe 2>/dev/null)" == *" (deleted)" ]]; then
	systemctl restart socksdeck-core.service
else
	systemctl reload-or-restart socksdeck-core.service
fi
