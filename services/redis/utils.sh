# Redis helpers — source after scripts/common/utils.sh

SOCKSDECK_REDIS_DATA="$SOCKSDECK_DATA/redis"
SOCKSDECK_REDIS_PASS_FILE="$SOCKSDECK_REDIS_DATA/redis_pass"
SOCKSDECK_REDIS_LIVE_CONF="$SOCKSDECK_REDIS_DATA/redis.conf"

function ensure_redis_data_dirs() {
    mkdir -p "$SOCKSDECK_REDIS_DATA"
    chown redis:redis "$SOCKSDECK_REDIS_DATA" 2>/dev/null || true
}

function redis_pass_from_conf() {
    local conf="$1"
    local pass=""
    [ -f "$conf" ] || return 1
    pass="$(grep '^requirepass ' "$conf" 2>/dev/null | awk '{print $2}' | tail -n1 || true)"
    [ -n "$pass" ] || return 1
    printf '%s\n' "$pass"
}

function get_redis_password() {
    cat "$SOCKSDECK_REDIS_PASS_FILE"
}

# The log file of the template's "logfile" (the live conf follows it: the log folder moved from data/log/system to
# data/log in v14, and a live conf still naming the old one stops Redis from starting). Owned by redis.
function ensure_redis_log() {
    local template="$1" logfile
    logfile="$(awk '$1 == "logfile" {print $2}' "$template" | tail -n1)"
    [ -n "$logfile" ] || return 0
    if grep -q '^logfile ' "$SOCKSDECK_REDIS_LIVE_CONF"; then
        sed -i "s#^logfile .*#logfile $logfile#" "$SOCKSDECK_REDIS_LIVE_CONF"
    else
        echo "logfile $logfile" >>"$SOCKSDECK_REDIS_LIVE_CONF"
    fi
    mkdir -p "$(dirname "$logfile")"
    touch "$logfile"
    chown redis:redis "$logfile" 2>/dev/null || true
}

# Idempotent Redis durable state under data/.
# - Password file: created once (migrate from conf requirepass, else generate)
# - Live conf: copied from package template once; requirepass injected only when
#   missing or when --sync is passed (install-time repairs / password changes)
function ensure_redis_data() {
    ensure_redis_data_dirs
    local force_sync=0
    if [ "${1:-}" = "--sync" ]; then
        force_sync=1
        shift
    fi
    local template="${1:-$SOCKSDECK_SERVICES/redis/redis.conf}"
    local pass

    if [ ! -f "$SOCKSDECK_REDIS_PASS_FILE" ]; then
        pass="$(redis_pass_from_conf "$SOCKSDECK_REDIS_LIVE_CONF" || redis_pass_from_conf "$template" || true)"
        [ -n "$pass" ] || pass="$(socksdeck_random_password)"
        echo "$pass" >"$SOCKSDECK_REDIS_PASS_FILE"
        chmod 600 "$SOCKSDECK_REDIS_PASS_FILE"
    fi

    # Keep packaged template free of secrets
    sed -i '/^requirepass /d' "$template" 2>/dev/null || true

    if [ ! -f "$SOCKSDECK_REDIS_LIVE_CONF" ]; then
        cp "$template" "$SOCKSDECK_REDIS_LIVE_CONF"
        force_sync=1
    fi

    # Not when it already holds exactly the password: this runs on every boot while socksdeck-redis is starting, and a
    # Redis reading the conf between the delete and the append would run without a password
    if { [ "$force_sync" = 1 ] || ! grep -q '^requirepass ' "$SOCKSDECK_REDIS_LIVE_CONF"; } &&
        [ "$(grep '^requirepass ' "$SOCKSDECK_REDIS_LIVE_CONF")" != "requirepass $(cat "$SOCKSDECK_REDIS_PASS_FILE")" ]; then
        sed -i '/^requirepass /d' "$SOCKSDECK_REDIS_LIVE_CONF"
        echo "requirepass $(cat "$SOCKSDECK_REDIS_PASS_FILE")" >>"$SOCKSDECK_REDIS_LIVE_CONF"
    fi
    ensure_redis_log "$template"
    chmod 600 "$SOCKSDECK_REDIS_LIVE_CONF" "$SOCKSDECK_REDIS_PASS_FILE"
    chown redis:redis "$SOCKSDECK_REDIS_LIVE_CONF" "$SOCKSDECK_REDIS_PASS_FILE" 2>/dev/null || true
}
