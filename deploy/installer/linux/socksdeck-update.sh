#!/usr/bin/env bash
set -Eeuo pipefail
IFS=$'\n\t'
REPO="K0dexPr0/SocksDeck-Platform"
API="https://api.github.com/repos/${REPO}"
PREFIX="/opt/socksdeck-control-plane"
CONFIG="/etc/socksdeck"
STATE="/var/lib/socksdeck-updater"
BACKUPS="/var/backups/socksdeck"
SERVICE="socksdeck-api.service"
TMP=""
NEW=""
log(){ printf '[SocksDeck updater] %s\n' "$*"; }
fail(){ log "ERROR: $*"; exit 1; }
OLD=""
UPDATE_SUCCEEDED=0
cleanup(){
  local exit_code=$?
  set +e
  # If the process exits after moving the live directory aside, restore it.
  # Preserve a failed candidate under the update backup for post-mortem review.
  if [[ -n "$OLD" && -d "$OLD" && "$UPDATE_SUCCEEDED" -ne 1 ]]; then
    if [[ -e "$PREFIX" || -L "$PREFIX" ]]; then
      systemctl stop "$SERVICE" >/dev/null 2>&1
      if [[ ! -e "$BACKUP/control-plane-interrupted" ]]; then
        mv "$PREFIX" "$BACKUP/control-plane-interrupted"
      else
        rm -rf "$PREFIX"
      fi
    fi
    if mv "$OLD" "$PREFIX"; then
      OLD=""
      systemctl daemon-reload >/dev/null 2>&1
      systemctl start "$SERVICE" >/dev/null 2>&1 || log "ATENCIÓN: se restauró el directorio anterior, pero el servicio no pudo arrancar."
    else
      log "ERROR CRÍTICO: no se pudo restaurar $OLD. No elimines el respaldo $BACKUP."
    fi
  fi
  [[ -z "$TMP" || ! -d "$TMP" ]] || rm -rf "$TMP"
  # A staging directory is safe to remove only while it still has its staging name.
  [[ -z "$NEW" || ! -d "$NEW" ]] || rm -rf "$NEW"
  return "$exit_code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
[[ "$EUID" -eq 0 ]] || fail "Ejecuta como root: sudo socksdeck-update"
for cmd in curl python3 sha256sum tar systemctl flock runuser pg_lsclusters pg_dump psql; do command -v "$cmd" >/dev/null || fail "Falta dependencia: $cmd"; done
mkdir -p "$STATE" "$BACKUPS"
chmod 0700 "$STATE" "$BACKUPS"
exec 9>"$STATE/update.lock"
flock -n 9 || fail "Ya hay otra actualización en curso."

# Recover an interrupted directory swap before requiring the active app path.
shopt -s nullglob
STALE_OLD=( "$PREFIX".old.* )
shopt -u nullglob
if ((${#STALE_OLD[@]} > 1)); then
  fail "Se encontraron varios directorios rollback antiguos; se requiere recuperación manual: ${STALE_OLD[*]}"
elif ((${#STALE_OLD[@]} == 1)); then
  STALE_OLD_PATH="${STALE_OLD[0]}"
  [[ -x "$STALE_OLD_PATH/SocksDeck.Api" && -d "$STALE_OLD_PATH/wwwroot" ]] || fail "El directorio rollback interrumpido no parece una instalación válida: $STALE_OLD_PATH"
  RECOVERY_DIR="$(mktemp -d "$BACKUPS/interrupted.XXXXXX")"
  chown root:root "$RECOVERY_DIR"
  chmod 0700 "$RECOVERY_DIR"
  if [[ ! -e "$PREFIX" && ! -L "$PREFIX" ]]; then
    OLD="$STALE_OLD_PATH"
    mv "$OLD" "$PREFIX" || fail "No se pudo restaurar la instalación previa desde $STALE_OLD_PATH."
    OLD=""
    systemctl daemon-reload
    systemctl start "$SERVICE" || fail "Se restauró el directorio previo, pero el servicio no pudo arrancar."
    log "Se recuperó la instalación previa tras detectar una interrupción del cambio de directorio."
  elif curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then
    mv "$STALE_OLD_PATH" "$RECOVERY_DIR/previous-control-plane"
    log "Se detectó una instalación activa y saludable; el directorio anterior quedó preservado en $RECOVERY_DIR."
  else
    systemctl stop "$SERVICE" || true
    mv "$PREFIX" "$RECOVERY_DIR/failed-control-plane" || fail "No se pudo preservar el directorio activo no saludable."
    OLD="$STALE_OLD_PATH"
    mv "$OLD" "$PREFIX" || fail "No se pudo restaurar el directorio previo desde $STALE_OLD_PATH."
    OLD=""
    systemctl daemon-reload
    systemctl start "$SERVICE" || fail "Se restauró el directorio previo, pero el servicio no pudo arrancar."
    log "Se restauró la versión previa porque la instalación activa no superó /health/ready."
  fi
fi

[[ -x "$PREFIX/SocksDeck.Api" && -d "$PREFIX/wwwroot" ]] || fail "No se detectó una instalación válida en $PREFIX."
systemctl is-active --quiet "$SERVICE" || fail "El servicio $SERVICE no está activo; revisa el servicio antes de actualizar."
TMP="$(mktemp -d /var/tmp/socksdeck-update.XXXXXX)"
chmod 0700 "$TMP"
log "Consultando la última versión estable publicada en GitHub..."
curl --fail --silent --show-error --location --retry 3 --retry-delay 2 \
  -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
  "$API/releases/latest" -o "$TMP/release.json" || fail "No se pudo consultar GitHub Releases."
python3 - "$TMP/release.json" "$TMP/release.env" <<'PY'
import json,sys,re,platform
from urllib.parse import urlparse
r=json.load(open(sys.argv[1],encoding="utf-8"))
if r.get("draft") or r.get("prerelease"): raise SystemExit("La versión más reciente no es estable.")
tag=r.get("tag_name","")
if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?",tag): raise SystemExit("Etiqueta de versión inválida.")
machine=platform.machine().lower()
if machine in ("aarch64","arm64"): rid="linux-arm64"
elif machine in ("x86_64","amd64"): rid="linux-x64"
else: raise SystemExit("Arquitectura no soportada por el paquete.")
name=f"SocksDeck-ControlPlane-{rid}.tar.gz"
assets={a.get("name"):a.get("browser_download_url") for a in r.get("assets",[])}
url=assets.get(name)
sums=assets.get("SHA256SUMS.txt")
def trusted_asset(value,asset):
    parsed=urlparse(value or "")
    expected=f"/K0dexPr0/SocksDeck-Platform/releases/download/{tag}/{asset}"
    return parsed.scheme=="https" and parsed.netloc=="github.com" and parsed.path==expected
if not trusted_asset(url,name) or not trusted_asset(sums,"SHA256SUMS.txt"):
    raise SystemExit(f"Release incompleta o URL de asset no confiable: {name}.")
with open(sys.argv[2],"w",encoding="utf-8") as f:
    for k,v in (("TAG",tag),("ASSET",name),("URL",url),("SUMS",sums)):
        f.write(f"{k}={v}\n")
PY
source "$TMP/release.env"
CURRENT="$(cat "$STATE/current-version" 2>/dev/null || printf 'unknown')"
[[ "$CURRENT" != "$TAG" ]] || { log "Ya está instalada la versión $TAG."; exit 0; }
log "Descargando $TAG ($ASSET)..."
curl --fail --silent --show-error --location --retry 3 "$URL" -o "$TMP/$ASSET" || fail "Descarga del paquete fallida."
curl --fail --silent --show-error --location --retry 3 "$SUMS" -o "$TMP/SHA256SUMS.txt" || fail "No se pudo descargar el manifiesto SHA-256."
EXPECTED="$(awk -v n="$ASSET" '$2==n || $2=="*"n {print $1}' "$TMP/SHA256SUMS.txt")"
[[ "$EXPECTED" =~ ^[a-fA-F0-9]{64}$ ]] || fail "El manifiesto no contiene un SHA-256 válido para $ASSET."
printf '%s  %s\n' "$EXPECTED" "$TMP/$ASSET" | sha256sum --check --status || fail "El checksum del paquete no coincide."
mkdir "$TMP/payload"
tar --extract --gzip --file "$TMP/$ASSET" --directory "$TMP/payload" --no-same-owner --no-same-permissions
[[ -x "$TMP/payload/SocksDeck.Api" && -d "$TMP/payload/wwwroot" ]] || fail "El paquete descargado no contiene API/panel."
[[ -d "$TMP/payload/database/migrations" ]] || fail "El paquete no incluye migraciones."
[[ -f "$TMP/payload/deploy/installer/linux/socksdeck-update.sh" && -f "$TMP/payload/deploy/installer/linux/socksdeck-adm-menu.sh" ]] || fail "El paquete no incluye los componentes de actualización del ADM."
# Keep local secrets, database, Data Protection keys, Caddy and proxy configuration untouched.
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
# mktemp guarantees a unique backup directory even if two updates start
# within the same second (the update lock still serializes active runs).
BACKUP="$(mktemp -d "$BACKUPS/${STAMP}.XXXXXX")"
chown root:root "$BACKUP"
chmod 0700 "$BACKUP"
cp -a "$PREFIX" "$BACKUP/control-plane"
cp -a "$STATE/current-version" "$BACKUP/" 2>/dev/null || true
log "Respaldando PostgreSQL antes de comprobar migraciones..."
command -v pg_lsclusters >/dev/null || fail "No se encontró pg_lsclusters; no se tocará la base de datos."
command -v pg_dump >/dev/null || fail "No se encontró pg_dump; no se tocará la base de datos."
# Resolve the exact PostgreSQL endpoint used by the installed API. Never guess
# by selecting the first online cluster when the host has multiple clusters.
ENV_FILE="$CONFIG/control-plane.env"
[[ -r "$ENV_FILE" ]] || fail "No se puede leer la configuración local $ENV_FILE."
read -r DB_HOST DB_PORT DB_NAME < <(python3 - "$ENV_FILE" <<'PY'
import sys
values=[]
for line in open(sys.argv[1], encoding="utf-8"):
    if line.lstrip().startswith("SocksDeck__Database__ConnectionString="):
        raw=line.split("=",1)[1].strip()
        if len(raw)>=2 and raw[0]==raw[-1] and raw[0] in "\""+"'":
            raw=raw[1:-1]
        parts={}
        for item in raw.split(";"):
            if "=" in item:
                key,value=item.split("=",1)
                parts[key.strip().lower()]=value.strip()
        values.append(parts)
if len(values)!=1:
    raise SystemExit("La configuración debe contener exactamente una connection string.")
cfg=values[0]
host=cfg.get("host","")
database=cfg.get("database","")
port=cfg.get("port","")
if not port.isdigit() or not 1 <= int(port) <= 65535:
    raise SystemExit("Puerto PostgreSQL inválido en la configuración.")
print(host, port, database)
PY
) || fail "No se pudo interpretar la conexión PostgreSQL configurada."
[[ "$DB_HOST" == "127.0.0.1" && "$DB_NAME" == "socksdeck" ]] || fail "La configuración no apunta a la base local socksdeck esperada; actualización cancelada."
[[ "$DB_PORT" =~ ^[0-9]{1,5}$ ]] || fail "Puerto PostgreSQL inválido."
if ! read -r PG_VERSION PG_CLUSTER PG_PORT PG_STATUS PG_DATA < <(pg_lsclusters --no-header | awk -v port="$DB_PORT" '$3 == port && $4 == "online" { row=$1 " " $2 " " $3 " " $4 " " $6; count++ } END { if (count == 1) print row; else exit 1 }'); then
  fail "No se encontró exactamente un clúster PostgreSQL online en el puerto configurado $DB_PORT."
fi
[[ -n "${PG_PORT:-}" && "$PG_PORT" == "$DB_PORT" && "${PG_STATUS:-}" == "online" ]] || fail "El clúster PostgreSQL configurado no está online."
runuser -u postgres -- pg_dump -p "$PG_PORT" -Fc socksdeck > "$BACKUP/socksdeck-before-update.dump" || fail "Falló el respaldo de PostgreSQL."
chmod 0600 "$BACKUP/socksdeck-before-update.dump"
SCHEMA_VERSION="$(cat "$STATE/schema-version" 2>/dev/null || printf '013')"
[[ "$SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "Versión de esquema local inválida."
# Inventory and validate the complete migration chain before changing PostgreSQL.
mapfile -t MIGRATIONS < <(find "$TMP/payload/database/migrations" -maxdepth 1 -type f -name '[0-9][0-9][0-9]_*.sql' -printf '%f\n' | sort)
(("${#MIGRATIONS[@]}" > 0)) || fail "El paquete no contiene migraciones SQL."
EXPECTED_NEXT=$((10#$SCHEMA_VERSION + 1))
CURRENT_MIGRATION_PRESENT=0
for migration in "${MIGRATIONS[@]}"; do
  number="${migration%%_*}"
  [[ "$number" =~ ^[0-9]{3}$ ]] || fail "Nombre de migración inválido: $migration"
  (( 10#$number > 0 )) || fail "Número de migración inválido: $migration"
  (( 10#$number == 10#$SCHEMA_VERSION )) && CURRENT_MIGRATION_PRESENT=1
  if (( 10#$number > 10#$SCHEMA_VERSION )); then
    (( 10#$number == EXPECTED_NEXT )) || fail "Cadena de migraciones incompleta: se esperaba $(printf '%03d' "$EXPECTED_NEXT") y se encontró $number. PostgreSQL no ha sido modificado."
    EXPECTED_NEXT=$((EXPECTED_NEXT + 1))
  fi
done
(( CURRENT_MIGRATION_PRESENT == 1 )) || fail "El paquete no contiene la migración base $SCHEMA_VERSION; se rechaza una actualización con esquema desconocido."

# Keep a database-side migration ledger in the same transaction as each
# migration. The local marker is a checkpoint/cache, not the sole authority.
runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 <<'SQL' || fail "No se pudo preparar el registro de migraciones de PostgreSQL."
CREATE TABLE IF NOT EXISTS public.socksdeck_updater_migrations (
    version VARCHAR(3) PRIMARY KEY CHECK (version ~ '^[0-9]{3}' AND length(version) = 3),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.socksdeck_updater_migrations OWNER TO socksdeck_migrator;
REVOKE ALL ON TABLE public.socksdeck_updater_migrations FROM PUBLIC, socksdeck_runtime, socksdeck_api, socksdeck_agent_authenticator;
GRANT SELECT, INSERT ON TABLE public.socksdeck_updater_migrations TO socksdeck_migrator;
SQL
DB_SCHEMA_VERSION="$(runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -Atqc "SELECT COALESCE(MAX(version), '') FROM public.socksdeck_updater_migrations;")" || fail "No se pudo leer el registro de migraciones de PostgreSQL."
if [[ -z "$DB_SCHEMA_VERSION" ]]; then
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$SCHEMA_VERSION')" || fail "No se pudo inicializar el registro de migraciones con el esquema instalado."
  DB_SCHEMA_VERSION="$SCHEMA_VERSION"
fi
[[ "$DB_SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "El registro de migraciones de PostgreSQL contiene una versión inválida."
if (( 10#$DB_SCHEMA_VERSION < 10#$SCHEMA_VERSION )); then
  fail "El marcador local ($SCHEMA_VERSION) está por delante del registro PostgreSQL ($DB_SCHEMA_VERSION); se requiere reconciliación manual."
fi
if (( 10#$DB_SCHEMA_VERSION > 10#$SCHEMA_VERSION )); then
  DB_BASELINE_PRESENT=0
  for migration in "${MIGRATIONS[@]}"; do
    [[ "${migration%%_*}" == "$DB_SCHEMA_VERSION" ]] && DB_BASELINE_PRESENT=1
  done
  (( DB_BASELINE_PRESENT == 1 )) || fail "El paquete no contiene la versión confirmada por PostgreSQL ($DB_SCHEMA_VERSION)."
  SCHEMA_VERSION="$DB_SCHEMA_VERSION"
  printf '%s\n' "$SCHEMA_VERSION" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  log "Marcador local reconciliado con el registro PostgreSQL: $SCHEMA_VERSION."
}

LATEST_MIGRATION="$SCHEMA_VERSION"
for migration in "${MIGRATIONS[@]}"; do
  (( 10#$number > 10#$SCHEMA_VERSION )) || continue
  log "Aplicando migración $migration..."
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 -1 \
    -c 'SET ROLE socksdeck_migrator' \
    -f "$TMP/payload/database/migrations/$migration" \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$number')" || fail "Falló $migration. La aplicación no se ha sustituido; la última migración confirmada es $LATEST_MIGRATION. Respaldo DB: $BACKUP/socksdeck-before-update.dump"
  # Each migration commits independently. Persist its version immediately so a
  # later migration failure never causes a committed migration to run twice.
  printf '%s\n' "$number" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  LATEST_MIGRATION="$number"
done
systemctl stop "$SERVICE"
# Use independent random suffixes so stale staging/rollback directories from an
# interrupted earlier run can never be reused or merged into a later release.
NEW="$(mktemp -d "$PREFIX.new.XXXXXX")"
OLD="$PREFIX.old.${NEW##*.new.}"
[[ ! -e "$OLD" ]] || fail "Rollback staging path already exists; refusing to overwrite it."
chown root:root "$NEW"
chmod 0755 "$NEW"
cp -a "$TMP/payload/." "$NEW/"
chown -R root:root "$NEW"
chmod 0755 "$NEW/SocksDeck.Api"
mv "$PREFIX" "$OLD"
if ! mv "$NEW" "$PREFIX"; then mv "$OLD" "$PREFIX"; OLD=""; systemctl daemon-reload; systemctl start "$SERVICE" || true; fail "No se pudo activar el paquete nuevo; restauración aplicada."; fi
systemctl daemon-reload
if ! systemctl start "$SERVICE"; then
  log "La nueva versión no inició. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida automáticamente. Revisa journalctl -u $SERVICE."
fi
READY=0
for _ in {1..30}; do
  if curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then READY=1; break; fi
  sleep 2
done
if [[ "$READY" -ne 1 ]]; then
  log "Health check fallido. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida: la API no superó /health/ready."
fi
# Refresh the privileged entry points before discarding the rollback directory.
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-update.sh" /usr/local/sbin/socksdeck-update.new
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm.new
mv -f /usr/local/sbin/socksdeck-update.new /usr/local/sbin/socksdeck-update
mv -f /usr/local/sbin/socksdeck-adm.new /usr/local/sbin/socksdeck-adm
printf '%s\n' "$TAG" > "$STATE/current-version.tmp"
chmod 0644 "$STATE/current-version.tmp"
mv "$STATE/current-version.tmp" "$STATE/current-version"
rm -rf "$OLD"
OLD=""
UPDATE_SUCCEEDED=1
log "Actualización completada: $CURRENT -> $TAG"
log "Panel web actualizado. Configuración, secretos, base de datos y claves se conservaron."
),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.socksdeck_updater_migrations OWNER TO socksdeck_migrator;
REVOKE ALL ON TABLE public.socksdeck_updater_migrations FROM PUBLIC, socksdeck_runtime, socksdeck_api, socksdeck_agent_authenticator;
GRANT SELECT, INSERT ON TABLE public.socksdeck_updater_migrations TO socksdeck_migrator;
SQL
DB_SCHEMA_VERSION="$(runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -Atqc "SELECT COALESCE(MAX(version), '') FROM public.socksdeck_updater_migrations;")" || fail "No se pudo leer el registro de migraciones de PostgreSQL."
if [[ -z "$DB_SCHEMA_VERSION" ]]; then
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$SCHEMA_VERSION')" || fail "No se pudo inicializar el registro de migraciones con el esquema instalado."
  DB_SCHEMA_VERSION="$SCHEMA_VERSION"
fi
[[ "$DB_SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "El registro de migraciones de PostgreSQL contiene una versión inválida."
if (( 10#$DB_SCHEMA_VERSION < 10#$SCHEMA_VERSION )); then
  fail "El marcador local ($SCHEMA_VERSION) está por delante del registro PostgreSQL ($DB_SCHEMA_VERSION); se requiere reconciliación manual."
fi
if (( 10#$DB_SCHEMA_VERSION > 10#$SCHEMA_VERSION )); then
  DB_BASELINE_PRESENT=0
  for migration in "${MIGRATIONS[@]}"; do
    [[ "${migration%%_*}" == "$DB_SCHEMA_VERSION" ]] && DB_BASELINE_PRESENT=1
  done
  (( DB_BASELINE_PRESENT == 1 )) || fail "El paquete no contiene la versión confirmada por PostgreSQL ($DB_SCHEMA_VERSION)."
  SCHEMA_VERSION="$DB_SCHEMA_VERSION"
  printf '%s\n' "$SCHEMA_VERSION" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  log "Marcador local reconciliado con el registro PostgreSQL: $SCHEMA_VERSION."
fi

LATEST_MIGRATION="$SCHEMA_VERSION"
for migration in "${MIGRATIONS[@]}"; do
  number="${migration%%_*}"
  (( 10#$number > 10#$SCHEMA_VERSION )) || continue
  log "Aplicando migración $migration..."
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 -1 \
    -c 'SET ROLE socksdeck_migrator' -f "$TMP/payload/database/migrations/$migration" || fail "Falló $migration. La aplicación no se ha sustituido; la última migración confirmada es $LATEST_MIGRATION. Respaldo DB: $BACKUP/socksdeck-before-update.dump"
  # Each migration commits independently. Persist its version immediately so a
  # later migration failure never causes a committed migration to run twice.
  printf '%s\n' "$number" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  LATEST_MIGRATION="$number"
done
systemctl stop "$SERVICE"
# Use independent random suffixes so stale staging/rollback directories from an
# interrupted earlier run can never be reused or merged into a later release.
NEW="$(mktemp -d "$PREFIX.new.XXXXXX")"
OLD="$PREFIX.old.${NEW##*.new.}"
[[ ! -e "$OLD" ]] || fail "Rollback staging path already exists; refusing to overwrite it."
chown root:root "$NEW"
chmod 0755 "$NEW"
cp -a "$TMP/payload/." "$NEW/"
chown -R root:root "$NEW"
chmod 0755 "$NEW/SocksDeck.Api"
mv "$PREFIX" "$OLD"
if ! mv "$NEW" "$PREFIX"; then mv "$OLD" "$PREFIX"; OLD=""; systemctl daemon-reload; systemctl start "$SERVICE" || true; fail "No se pudo activar el paquete nuevo; restauración aplicada."; fi
systemctl daemon-reload
if ! systemctl start "$SERVICE"; then
  log "La nueva versión no inició. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida automáticamente. Revisa journalctl -u $SERVICE."
fi
READY=0
for _ in {1..30}; do
  if curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then READY=1; break; fi
  sleep 2
done
if [[ "$READY" -ne 1 ]]; then
  log "Health check fallido. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida: la API no superó /health/ready."
fi
# Refresh the privileged entry points before discarding the rollback directory.
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-update.sh" /usr/local/sbin/socksdeck-update.new
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm.new
mv -f /usr/local/sbin/socksdeck-update.new /usr/local/sbin/socksdeck-update
mv -f /usr/local/sbin/socksdeck-adm.new /usr/local/sbin/socksdeck-adm
printf '%s\n' "$TAG" > "$STATE/current-version.tmp"
chmod 0644 "$STATE/current-version.tmp"
mv "$STATE/current-version.tmp" "$STATE/current-version"
rm -rf "$OLD"
OLD=""
UPDATE_SUCCEEDED=1
log "Actualización completada: $CURRENT -> $TAG"
log "Panel web actualizado. Configuración, secretos, base de datos y claves se conservaron."
),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.socksdeck_updater_migrations OWNER TO socksdeck_migrator;
REVOKE ALL ON TABLE public.socksdeck_updater_migrations FROM PUBLIC, socksdeck_runtime, socksdeck_api, socksdeck_agent_authenticator;
GRANT SELECT, INSERT ON TABLE public.socksdeck_updater_migrations TO socksdeck_migrator;
SQL
DB_SCHEMA_VERSION="$(runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -Atqc "SELECT COALESCE(MAX(version), '') FROM public.socksdeck_updater_migrations;")" || fail "No se pudo leer el registro de migraciones de PostgreSQL."
if [[ -z "$DB_SCHEMA_VERSION" ]]; then
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$SCHEMA_VERSION')" || fail "No se pudo inicializar el registro de migraciones con el esquema instalado."
  DB_SCHEMA_VERSION="$SCHEMA_VERSION"
fi
[[ "$DB_SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "El registro de migraciones de PostgreSQL contiene una versión inválida."
if (( 10#$DB_SCHEMA_VERSION < 10#$SCHEMA_VERSION )); then
  fail "El marcador local ($SCHEMA_VERSION) está por delante del registro PostgreSQL ($DB_SCHEMA_VERSION); se requiere reconciliación manual."
fi
if (( 10#$DB_SCHEMA_VERSION > 10#$SCHEMA_VERSION )); then
  DB_BASELINE_PRESENT=0
  for migration in "${MIGRATIONS[@]}"; do
    [[ "${migration%%_*}" == "$DB_SCHEMA_VERSION" ]] && DB_BASELINE_PRESENT=1
  done
  (( DB_BASELINE_PRESENT == 1 )) || fail "El paquete no contiene la versión confirmada por PostgreSQL ($DB_SCHEMA_VERSION)."
  SCHEMA_VERSION="$DB_SCHEMA_VERSION"
  printf '%s\n' "$SCHEMA_VERSION" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  log "Marcador local reconciliado con el registro PostgreSQL: $SCHEMA_VERSION."
}

LATEST_MIGRATION="$SCHEMA_VERSION"
for migration in "${MIGRATIONS[@]}"; do
  number="${migration%%_*}"
  (( 10#$number > 10#$SCHEMA_VERSION )) || continue
  log "Aplicando migración $migration..."
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 -1 \
    -c 'SET ROLE socksdeck_migrator' \
    -f "$TMP/payload/database/migrations/$migration" \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$number')" || fail "Falló $migration. La aplicación no se ha sustituido; la última migración confirmada es $LATEST_MIGRATION. Respaldo DB: $BACKUP/socksdeck-before-update.dump"
  # Each migration commits independently. Persist its version immediately so a
  # later migration failure never causes a committed migration to run twice.
  printf '%s\n' "$number" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  LATEST_MIGRATION="$number"
done
systemctl stop "$SERVICE"
# Use independent random suffixes so stale staging/rollback directories from an
# interrupted earlier run can never be reused or merged into a later release.
NEW="$(mktemp -d "$PREFIX.new.XXXXXX")"
OLD="$PREFIX.old.${NEW##*.new.}"
[[ ! -e "$OLD" ]] || fail "Rollback staging path already exists; refusing to overwrite it."
chown root:root "$NEW"
chmod 0755 "$NEW"
cp -a "$TMP/payload/." "$NEW/"
chown -R root:root "$NEW"
chmod 0755 "$NEW/SocksDeck.Api"
mv "$PREFIX" "$OLD"
if ! mv "$NEW" "$PREFIX"; then mv "$OLD" "$PREFIX"; OLD=""; systemctl daemon-reload; systemctl start "$SERVICE" || true; fail "No se pudo activar el paquete nuevo; restauración aplicada."; fi
systemctl daemon-reload
if ! systemctl start "$SERVICE"; then
  log "La nueva versión no inició. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida automáticamente. Revisa journalctl -u $SERVICE."
fi
READY=0
for _ in {1..30}; do
  if curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then READY=1; break; fi
  sleep 2
done
if [[ "$READY" -ne 1 ]]; then
  log "Health check fallido. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida: la API no superó /health/ready."
fi
# Refresh the privileged entry points before discarding the rollback directory.
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-update.sh" /usr/local/sbin/socksdeck-update.new
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm.new
mv -f /usr/local/sbin/socksdeck-update.new /usr/local/sbin/socksdeck-update
mv -f /usr/local/sbin/socksdeck-adm.new /usr/local/sbin/socksdeck-adm
printf '%s\n' "$TAG" > "$STATE/current-version.tmp"
chmod 0644 "$STATE/current-version.tmp"
mv "$STATE/current-version.tmp" "$STATE/current-version"
rm -rf "$OLD"
OLD=""
UPDATE_SUCCEEDED=1
log "Actualización completada: $CURRENT -> $TAG"
log "Panel web actualizado. Configuración, secretos, base de datos y claves se conservaron."
),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.socksdeck_updater_migrations OWNER TO socksdeck_migrator;
REVOKE ALL ON TABLE public.socksdeck_updater_migrations FROM PUBLIC, socksdeck_runtime, socksdeck_api, socksdeck_agent_authenticator;
GRANT SELECT, INSERT ON TABLE public.socksdeck_updater_migrations TO socksdeck_migrator;
SQL
DB_SCHEMA_VERSION="$(runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -Atqc "SELECT COALESCE(MAX(version), '') FROM public.socksdeck_updater_migrations;")" || fail "No se pudo leer el registro de migraciones de PostgreSQL."
if [[ -z "$DB_SCHEMA_VERSION" ]]; then
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$SCHEMA_VERSION')" || fail "No se pudo inicializar el registro de migraciones con el esquema instalado."
  DB_SCHEMA_VERSION="$SCHEMA_VERSION"
fi
[[ "$DB_SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "El registro de migraciones de PostgreSQL contiene una versión inválida."
if (( 10#$DB_SCHEMA_VERSION < 10#$SCHEMA_VERSION )); then
  fail "El marcador local ($SCHEMA_VERSION) está por delante del registro PostgreSQL ($DB_SCHEMA_VERSION); se requiere reconciliación manual."
fi
if (( 10#$DB_SCHEMA_VERSION > 10#$SCHEMA_VERSION )); then
  DB_BASELINE_PRESENT=0
  for migration in "${MIGRATIONS[@]}"; do
    [[ "${migration%%_*}" == "$DB_SCHEMA_VERSION" ]] && DB_BASELINE_PRESENT=1
  done
  (( DB_BASELINE_PRESENT == 1 )) || fail "El paquete no contiene la versión confirmada por PostgreSQL ($DB_SCHEMA_VERSION)."
  SCHEMA_VERSION="$DB_SCHEMA_VERSION"
  printf '%s\n' "$SCHEMA_VERSION" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  log "Marcador local reconciliado con el registro PostgreSQL: $SCHEMA_VERSION."
fi

LATEST_MIGRATION="$SCHEMA_VERSION"
for migration in "${MIGRATIONS[@]}"; do
  number="${migration%%_*}"
  (( 10#$number > 10#$SCHEMA_VERSION )) || continue
  log "Aplicando migración $migration..."
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 -1 \
    -c 'SET ROLE socksdeck_migrator' -f "$TMP/payload/database/migrations/$migration" || fail "Falló $migration. La aplicación no se ha sustituido; la última migración confirmada es $LATEST_MIGRATION. Respaldo DB: $BACKUP/socksdeck-before-update.dump"
  # Each migration commits independently. Persist its version immediately so a
  # later migration failure never causes a committed migration to run twice.
  printf '%s\n' "$number" > "$STATE/schema-version.tmp"
  chmod 0644 "$STATE/schema-version.tmp"
  chown root:root "$STATE/schema-version.tmp"
  mv -f "$STATE/schema-version.tmp" "$STATE/schema-version"
  LATEST_MIGRATION="$number"
done
systemctl stop "$SERVICE"
# Use independent random suffixes so stale staging/rollback directories from an
# interrupted earlier run can never be reused or merged into a later release.
NEW="$(mktemp -d "$PREFIX.new.XXXXXX")"
OLD="$PREFIX.old.${NEW##*.new.}"
[[ ! -e "$OLD" ]] || fail "Rollback staging path already exists; refusing to overwrite it."
chown root:root "$NEW"
chmod 0755 "$NEW"
cp -a "$TMP/payload/." "$NEW/"
chown -R root:root "$NEW"
chmod 0755 "$NEW/SocksDeck.Api"
mv "$PREFIX" "$OLD"
if ! mv "$NEW" "$PREFIX"; then mv "$OLD" "$PREFIX"; OLD=""; systemctl daemon-reload; systemctl start "$SERVICE" || true; fail "No se pudo activar el paquete nuevo; restauración aplicada."; fi
systemctl daemon-reload
if ! systemctl start "$SERVICE"; then
  log "La nueva versión no inició. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida automáticamente. Revisa journalctl -u $SERVICE."
fi
READY=0
for _ in {1..30}; do
  if curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then READY=1; break; fi
  sleep 2
done
if [[ "$READY" -ne 1 ]]; then
  log "Health check fallido. Restaurando la versión anterior..."
  systemctl stop "$SERVICE" || true
  rm -rf "$PREFIX"
  mv "$OLD" "$PREFIX"
  OLD=""
  systemctl daemon-reload
  systemctl start "$SERVICE" || true
  fail "Actualización revertida: la API no superó /health/ready."
fi
# Refresh the privileged entry points before discarding the rollback directory.
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-update.sh" /usr/local/sbin/socksdeck-update.new
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm.new
mv -f /usr/local/sbin/socksdeck-update.new /usr/local/sbin/socksdeck-update
mv -f /usr/local/sbin/socksdeck-adm.new /usr/local/sbin/socksdeck-adm
printf '%s\n' "$TAG" > "$STATE/current-version.tmp"
chmod 0644 "$STATE/current-version.tmp"
mv "$STATE/current-version.tmp" "$STATE/current-version"
rm -rf "$OLD"
OLD=""
UPDATE_SUCCEEDED=1
log "Actualización completada: $CURRENT -> $TAG"
log "Panel web actualizado. Configuración, secretos, base de datos y claves se conservaron."
