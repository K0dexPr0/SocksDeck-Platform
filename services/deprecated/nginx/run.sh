#!/bin/bash

source /opt/socksdeck-manager/scripts/common/utils.sh
mkdir -p /opt/socksdeck-manager/data/services/nginx/parts
touch /opt/socksdeck-manager/data/services/nginx/parts/short-link.conf
touch /opt/socksdeck-manager/data/services/nginx/parts/acme.conf
chown nginx -R /opt/socksdeck-manager/data/services/nginx
mkdir -p /opt/socksdeck-manager/services/nginx/run
chown nginx /opt/socksdeck-manager/services/nginx/run
set_files_in_folder_readable_to_socksdeck_common_group /opt/socksdeck-manager/data/services/nginx/parts/short-link.conf
chmod g+w /opt/socksdeck-manager/data/services/nginx/parts/short-link.conf

systemctl daemon-reload
systemctl restart socksdeck-nginx
systemctl start socksdeck-nginx
