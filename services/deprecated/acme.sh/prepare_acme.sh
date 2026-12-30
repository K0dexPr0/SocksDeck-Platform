mkdir -p /opt/socksdeck-manager/data/services/acme.sh/www/.well-known/acme-challenge
echo "location /.well-known/acme-challenge {root /opt/socksdeck-manager/data/services/acme.sh/www/;}" >/opt/socksdeck-manager/data/services/nginx/parts/acme.conf
chown -R nginx /opt/socksdeck-manager/data/services/acme.sh/www/

systemctl restart socksdeck-nginx