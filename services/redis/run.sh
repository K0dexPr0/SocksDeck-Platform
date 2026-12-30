source /opt/socksdeck-manager/scripts/common/utils.sh
source /opt/socksdeck-manager/services/redis/utils.sh
cd "$(dirname -- "$0")"

# Apply-only path skips install.sh; ensure durable conf/password exist (no regen if present)
ensure_redis_data "$(pwd)/redis.conf"
systemctl start socksdeck-redis
