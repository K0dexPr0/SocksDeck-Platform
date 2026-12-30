apt install sniproxy -y

systemctl disable sniproxy
kill -9 `lsof -t -i:443`
kill -9 `lsof -t -i:80`
ln -sf $(pwd)/socksdeck-sniproxy.service /etc/systemd/system/socksdeck-sniproxy.service
systemctl enable socksdeck-sniproxy.service
