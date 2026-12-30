#!/bin/bash
set -e

mkdir -p /opt/socksdeck-manager/data/cert /opt/socksdeck-manager/data/log


chmod +x /opt/socksdeck-manager/services/docker/systemctl /opt/socksdeck-manager/services/docker/journalctl 
cp /opt/socksdeck-manager/services/docker/systemctl /usr/bin/systemctl 
cp /opt/socksdeck-manager/services/docker/journalctl /usr/bin/journalctl 


# Build URIs from passwords when only passwords are set (installer / custom .env).
if [ -z "${REDIS_URI_MAIN:-}" ] && [ -n "${REDIS_PASSWORD:-}" ]; then
    export REDIS_URI_MAIN="redis://:${REDIS_PASSWORD}@127.0.0.1:6379/1"
fi
if [ -z "${SQLALCHEMY_DATABASE_URI:-}" ] && [ -n "${MYSQL_PASSWORD:-}" ]; then
    export SQLALCHEMY_DATABASE_URI="mysql+mysqldb://socksdeckpanel:${MYSQL_PASSWORD}@127.0.0.1:3306/socksdeckpanel?charset=utf8mb4"
fi

if [ -z "${REDIS_URI_MAIN:-}" ]; then
    echo "env variables REDIS_URI_MAIN (or REDIS_PASSWORD) must be set"
    exit 1
fi

if [ -z "${SQLALCHEMY_DATABASE_URI:-}" ]; then
    echo "env variables SQLALCHEMY_DATABASE_URI (or MYSQL_PASSWORD) must be set"
    exit 1
fi

source .venv313/bin/activate
# The image has the UI built; a source tree mounted over it (docker-compose.override)
# must bring its own: build it on the host, the container has no Node.js.
if [ ! -f services/panel/src/socksdeckpanel/static/admin-v2/index.html ] ||
   [ ! -f services/panel/src/socksdeckpanel/static/user-front/manifest.json ]; then
    echo "WARNING: panel UIs are not built in the mounted panel source. On the host run:"
    echo "    make ui"
    echo "  (or: cd services/panel/src && make build-ui)"
fi
uv pip install -e services/panel/src 

# Logs must not fill the disk. No cron runs in the container: check the file logs from here. Every minute, as an error
# loop (rpxy-l4 out of file descriptors) can write over 1 GB a minute.
cp /opt/socksdeck-manager/scripts/common/logrotate.conf /etc/logrotate.d/socksdeck
chmod 644 /etc/logrotate.d/socksdeck
( while true; do logrotate /etc/logrotate.d/socksdeck || echo "WARNING: log rotation failed"; sleep 60; done ) &

DO_NOT_INSTALL=true /opt/socksdeck-manager/scripts/install.sh docker --no-gui $@
/opt/socksdeck-manager/scripts/status.sh --no-gui

echo SocksDeck is started!!!! in 5 seconds you will see the system logs
socksdeck admin
sleep 5
tail -f /opt/socksdeck-manager/data/log/*
