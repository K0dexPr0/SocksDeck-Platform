#!/usr/bin/env bash
# SocksDeck — respaldo automático local (PostgreSQL + configuración/estado).
# Instalado por install-standalone.sh y ejecutado por /etc/cron.d/socksdeck-maintenance.
set -Eeuo pipefail
IFS=$'\n\t'

BACKUP_ROOT="/var/backups/socksdeck"
RETENTION_DAYS="${SOCKSDECK_BACKUP_RETENTION_DAYS:-7}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
DEST="$BACKUP_ROOT/$STAMP"

fail() { printf '[SocksDeck backup] ERROR: %s\n' "$*" >&2; exit "${2:-1}"; }
log() { printf '[SocksDeck backup] %s\n' "$*"; }

[[ "$EUID" -eq 0 ]] || fail "debe ejecutarse como root" 77
for cmd in runuser pg_dump pg_lsclusters tar find; do
  command -v "$cmd" >/dev/null || fail "falta dependencia: $cmd" 3
done

install -d -o root -g root -m 0700 "$BACKUP_ROOT"
install -d -o root -g root -m 0700 "$DEST"

read -r PG_PORT < <(pg_lsclusters --no-header | awk '$4 == "online" { print $3; exit }')
[[ -n "${PG_PORT:-}" ]] || fail "no hay un cluster PostgreSQL en línea" 3

runuser -u postgres -- pg_dump -p "$PG_PORT" -Fc socksdeck > "$DEST/socksdeck.dump"
chmod 0600 "$DEST/socksdeck.dump"

config_paths=()
for path in /etc/socksdeck /etc/socksdeck-proxy /etc/socksdeck-xray \
            /etc/socksdeck-sing-box /etc/caddy/socksdeck.Caddyfile \
            /root/.adm/key /root/.adm/estado.json; do
  [[ -e "$path" ]] && config_paths+=("${path#/}")
done
if (( ${#config_paths[@]} > 0 )); then
  tar -C / -cf "$DEST/config.tar" -- "${config_paths[@]}"
  chmod 0600 "$DEST/config.tar"
fi

printf 'created_at=%s\npg_port=%s\nfiles=%s\n' \
  "$(date -u +%FT%TZ)" "$PG_PORT" "$(find "$DEST" -maxdepth 1 -type f | wc -l | tr -d ' ')" \
  > "$DEST/backup.info"

find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -name '20??????T??????Z' \
  -mtime "+${RETENTION_DAYS}" -exec rm -rf {} + 2>/dev/null || true

log "respaldo completado: $DEST (retención ${RETENTION_DAYS} días)"
