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
PINNED_RELEASE_PUBLIC_KEY_SHA256="bb80d4434c3cc732455e33c82652d8a626a6fc76ded12d293a12f48958a10124"
TMP=""
NEW=""
log(){ printf '[SocksDeck updater] %s\n' "$*"; }
fail(){ log "ERROR: $*"; exit 1; }
OLD=""
BACKUP=""
UPDATE_SUCCEEDED=0
cleanup(){
  local exit_code=$?
  set +e
  # If the process exits after moving the live directory aside, restore it.
  # Preserve a failed candidate under the update backup for post-mortem review.
  if [[ -n "$OLD" && -d "$OLD" && "$UPDATE_SUCCEEDED" -ne 1 ]]; then
    if [[ -e "$PREFIX" || -L "$PREFIX" ]]; then
      systemctl stop "$SERVICE" >/dev/null 2>&1
      if [[ -n "${BACKUP:-}" && -d "$BACKUP" && ! -e "$BACKUP/control-plane-interrupted" ]]; then
        mv "$PREFIX" "$BACKUP/control-plane-interrupted" || log "ERROR CRÍTICO: no se pudo preservar el candidato fallido en $BACKUP."
      else
        # Startup recovery can fail before a per-update backup exists. Preserve
        # the candidate separately; never delete it merely because BACKUP is unset.
        RECOVERY_CANDIDATE="$(mktemp -d "$BACKUPS/interrupted-candidate.XXXXXX")" &&
          chown root:root "$RECOVERY_CANDIDATE" &&
          chmod 0700 "$RECOVERY_CANDIDATE" &&
          mv "$PREFIX" "$RECOVERY_CANDIDATE/control-plane-interrupted" ||
          log "ERROR CRÍTICO: no se pudo preservar el candidato fallido; inspecciona $PREFIX y $BACKUPS."
      fi
    fi
    if mv "$OLD" "$PREFIX"; then
      OLD=""
      systemctl daemon-reload >/dev/null 2>&1
      systemctl start "$SERVICE" >/dev/null 2>&1 || log "ATENCIÓN: se restaur?? el directorio anterior, pero el servicio no pudo arrancar."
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
[[ "$PINNED_RELEASE_PUBLIC_KEY_SHA256" =~ ^[a-fA-F0-9]{64}$ ]] || fail "La clave pública Ed25519 de releases aún no está fijada en este updater; actualización bloqueada por seguridad."
for cmd in curl python3 sha256sum tar systemctl flock runuser pg_lsclusters pg_dump psql openssl; do command -v "$cmd" >/dev/null || fail "Falta dependencia: $cmd"; done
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
  [[ -x "$STALE_OLD_PATH/SocksDeck.Api" && -d "$STALE_OLD_PATH/wwwroot" ]] || fail "El directorio rollback interrumpido no parece una instalaci??n válida: $STALE_OLD_PATH"
  RECOVERY_DIR="$(mktemp -d "$BACKUPS/interrupted.XXXXXX")"
  chown root:root "$RECOVERY_DIR"
  chmod 0700 "$RECOVERY_DIR"
  if [[ ! -e "$PREFIX" && ! -L "$PREFIX" ]]; then
    OLD="$STALE_OLD_PATH"
    mv "$OLD" "$PREFIX" || fail "No se pudo restaurar la instalaci??n previa desde $STALE_OLD_PATH."
    OLD=""
    systemctl daemon-reload
    systemctl start "$SERVICE" || fail "Se restaur?? el directorio previo, pero el servicio no pudo arrancar."
    log "Se recuper?? la instalaci??n previa tras detectar una interrupción del cambio de directorio."
  elif curl --fail --silent --max-time 3 http://127.0.0.1:5080/health/ready >/dev/null; then
    mv "$STALE_OLD_PATH" "$RECOVERY_DIR/previous-control-plane"
    log "Se detectó una instalaci??n activa y saludable; el directorio anterior quedó preservado en $RECOVERY_DIR."
  else
    systemctl stop "$SERVICE" || true
    mv "$PREFIX" "$RECOVERY_DIR/failed-control-plane" || fail "No se pudo preservar el directorio activo no saludable."
    OLD="$STALE_OLD_PATH"
    mv "$OLD" "$PREFIX" || fail "No se pudo restaurar el directorio previo desde $STALE_OLD_PATH."
    OLD=""
    systemctl daemon-reload
    systemctl start "$SERVICE" || fail "Se restaur?? el directorio previo, pero el servicio no pudo arrancar."
    log "Se restaur?? la versión previa porque la instalaci??n activa no superó /health/ready."
  fi
fi

[[ -x "$PREFIX/SocksDeck.Api" && -d "$PREFIX/wwwroot" ]] || fail "No se detectó una instalaci??n válida en $PREFIX."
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
signature=assets.get("SHA256SUMS.txt.sig")
public_key=assets.get("SocksDeck-Release-Public-Key.pub")
def trusted_asset(value,asset):
    parsed=urlparse(value or "")
    expected=f"/K0dexPr0/SocksDeck-Platform/releases/download/{tag}/{asset}"
    return (parsed.scheme=="https" and parsed.netloc=="github.com" and
            parsed.path==expected and not parsed.query and not parsed.fragment)
if (not trusted_asset(url,name) or not trusted_asset(sums,"SHA256SUMS.txt") or
    not trusted_asset(signature,"SHA256SUMS.txt.sig") or
    not trusted_asset(public_key,"SocksDeck-Release-Public-Key.pub")):
    raise SystemExit(f"Release incompleta o URL de asset no confiable: {name}.")
with open(sys.argv[2],"w",encoding="utf-8") as f:
    for k,v in (("TAG",tag),("ASSET",name),("URL",url),("SUMS",sums),("SIGNATURE",signature),("PUBLIC_KEY",public_key)):
        f.write(f"{k}={v}\n")
PY
source "$TMP/release.env"
CURRENT="$(cat "$STATE/current-version" 2>/dev/null || printf 'unknown')"
[[ "$CURRENT" != "$TAG" ]] || { log "Ya está instalada la versión $TAG."; exit 0; }
log "Descargando $TAG ($ASSET)..."
curl --fail --silent --show-error --location --retry 3 --max-filesize 1073741824 "$URL" -o "$TMP/$ASSET" || fail "Descarga del paquete fallida."
curl --fail --silent --show-error --location --retry 3 --max-filesize 16384 "$SUMS" -o "$TMP/SHA256SUMS.txt" || fail "No se pudo descargar el manifiesto SHA-256."
curl --fail --silent --show-error --location --retry 3 --max-filesize 16384 "$SIGNATURE" -o "$TMP/SHA256SUMS.txt.sig" || fail "No se pudo descargar la firma Ed25519."
curl --fail --silent --show-error --location --retry 3 --max-filesize 16384 "$PUBLIC_KEY" -o "$TMP/SocksDeck-Release-Public-Key.pub" || fail "No se pudo descargar la clave pública Ed25519."
[[ -s "$TMP/SHA256SUMS.txt" && -s "$TMP/SHA256SUMS.txt.sig" && -s "$TMP/SocksDeck-Release-Public-Key.pub" ]] || fail "Faltan el manifiesto, la firma o la clave pública."
ACTUAL_KEY_SHA256="$(sha256sum "$TMP/SocksDeck-Release-Public-Key.pub" | awk '{print $1}')"
[[ "$ACTUAL_KEY_SHA256" == "$PINNED_RELEASE_PUBLIC_KEY_SHA256" ]] || fail "La huella de la clave pública de release no coincide con la clave fijada."
openssl pkeyutl -verify -rawin -pubin -inkey "$TMP/SocksDeck-Release-Public-Key.pub" -in "$TMP/SHA256SUMS.txt" -sigfile "$TMP/SHA256SUMS.txt.sig" >/dev/null 2>&1 || fail "La firma Ed25519 del manifiesto no es válida; actualización cancelada."
EXPECTED="$(awk -v n="$ASSET" '$2==n || $2=="*"n {print $1}' "$TMP/SHA256SUMS.txt")"
[[ "$EXPECTED" =~ ^[a-fA-F0-9]{64}$ ]] || fail "El manifiesto no contiene un SHA-256 válido para $ASSET."
printf '%s  %s\n' "$EXPECTED" "$TMP/$ASSET" | sha256sum --check --status || fail "El checksum del paquete no coincide."
# Validate the complete archive before extraction. Never let tar create links,
# special files, duplicate paths, traversal paths or unbounded expansion.
python3 - "$TMP/$ASSET" <<'PY'
import os, pathlib, sys, tarfile
if os.path.getsize(sys.argv[1]) > 1024 * 1024 * 1024:
    raise SystemExit("Compressed archive exceeds the 1 GiB download limit")
seen={}
total=0
try:
    with tarfile.open(sys.argv[1], "r:gz") as archive:
        for index, member in enumerate(archive, start=1):
            path=pathlib.PurePosixPath(member.name)
            if index > 100000 or path.is_absolute() or ".." in path.parts:
                raise ValueError(f"unsafe archive path: {member.name}")
            normalized=str(path)
            if member.name == "" or normalized in seen:
                raise ValueError(f"duplicate or empty archive path: {member.name}")
            if not (member.isfile() or member.isdir()):
                raise ValueError(f"unsupported archive entry type: {member.name}")
            if normalized in ("", ".") and not member.isdir():
                raise ValueError("archive root entry must be a directory")
            for parent in path.parents:
                parent_name=str(parent)
                if parent_name in seen and seen[parent_name] == "file":
                    raise ValueError(f"archive file is used as a parent directory: {parent_name}")
            if member.isfile() and any(existing.startswith(normalized + "/") for existing in seen):
                raise ValueError(f"archive file conflicts with an existing child path: {normalized}")
            seen[normalized] = "file" if member.isfile() else "dir"
            total += member.size
            if member.size < 0 or total > 2 * 1024 * 1024 * 1024:
                raise ValueError("archive exceeds the 2 GiB uncompressed size limit")
except (OSError, tarfile.TarError, ValueError) as error:
    raise SystemExit(f"release archive rejected: {error}")
if not seen:
    raise SystemExit("release archive rejected: archive is empty")
PY
mkdir "$TMP/payload"
tar --extract --gzip --file "$TMP/$ASSET" --directory "$TMP/payload" --no-same-owner --no-same-permissions
[[ -x "$TMP/payload/SocksDeck.Api" && -d "$TMP/payload/wwwroot" ]] || fail "El paquete descargado no contiene API/panel."
[[ -d "$TMP/payload/database/migrations" ]] || fail "El paquete no incluye migraciones."
[[ -f "$TMP/payload/deploy/installer/linux/socksdeck-update.sh" && -f "$TMP/payload/deploy/installer/linux/socksdeck-adm-menu.sh" && -f "$TMP/payload/deploy/installer/linux/lib/socksdeck-i18n.sh" ]] || fail "El paquete no incluye los componentes de actualización del ADM."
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
DB_LEDGER_STATE="$(runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -Atqc "SELECT COALESCE(MIN(version), '-') || ' ' || COALESCE(MAX(version), '-') || ' ' || COUNT(*)::text FROM public.socksdeck_updater_migrations;")" || fail "No se pudo leer el registro de migraciones de PostgreSQL."
read -r DB_LEDGER_MIN DB_SCHEMA_VERSION DB_LEDGER_COUNT <<< "$DB_LEDGER_STATE"
[[ "$DB_LEDGER_COUNT" =~ ^[0-9]+$ ]] || fail "El registro de migraciones de PostgreSQL contiene un contador inválido."
if [[ "$DB_LEDGER_COUNT" == "0" ]]; then
  [[ "$DB_LEDGER_MIN" == "-" && "$DB_SCHEMA_VERSION" == "-" ]] || fail "El registro de migraciones vacío tiene metadatos inconsistentes."
  runuser -u postgres -- psql -p "$PG_PORT" -d socksdeck -v ON_ERROR_STOP=1 \
    -c "INSERT INTO public.socksdeck_updater_migrations(version) VALUES ('$SCHEMA_VERSION')" || fail "No se pudo inicializar el registro de migraciones con el esquema instalado."
  DB_LEDGER_MIN="$SCHEMA_VERSION"
  DB_SCHEMA_VERSION="$SCHEMA_VERSION"
  DB_LEDGER_COUNT=1
fi
[[ "$DB_LEDGER_MIN" =~ ^[0-9]{3}$ && "$DB_SCHEMA_VERSION" =~ ^[0-9]{3}$ ]] || fail "El registro de migraciones de PostgreSQL contiene una versión inválida."
(( 10#$DB_SCHEMA_VERSION - 10#$DB_LEDGER_MIN + 1 == DB_LEDGER_COUNT )) || fail "El registro de migraciones de PostgreSQL contiene saltos; se requiere reconciliación manual."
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
# Existing IP-mode installations created before HTTP cookie support need the
# AllowHttp flag in control-plane.env so login works over plain http://IP:port.
if [[ -r "$ENV_FILE" ]] && ! grep -q '^SocksDeck__Security__AllowHttp=' "$ENV_FILE"; then
  if grep -Eq '^SocksDeck__PublicHost="?[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+"?$' "$ENV_FILE" ||
     { [[ -r "$CONFIG/panel-url" ]] && grep -q '^http://' "$CONFIG/panel-url"; }; then
    printf '\nSocksDeck__Security__AllowHttp="true"\n' >> "$ENV_FILE"
    log "Añadido SocksDeck__Security__AllowHttp=true a $ENV_FILE (modo IP HTTP)."
  fi
fi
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
  fail "Actualizaci??n revertida automáticamente. Revisa journalctl -u $SERVICE."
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
  fail "Actualizaci??n revertida: la API no superó /health/ready."
fi
# Refresh the privileged entry points and CLI before discarding the rollback directory.
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-update.sh" /usr/local/sbin/socksdeck-update.new
install -o root -g root -m 0755 "$PREFIX/deploy/installer/linux/socksdeck-adm-menu.sh" /usr/local/sbin/socksdeck-adm.new
install -d -o root -g root -m 0755 /usr/local/share/socksdeck-menu
install -o root -g root -m 0644 "$PREFIX/deploy/installer/linux/lib/socksdeck-i18n.sh" /usr/local/share/socksdeck-menu/socksdeck-i18n.sh
if [[ -d "$PREFIX/scripts" ]]; then
  install -d -o root -g root -m 0755 /opt/socksdeck/scripts /opt/socksdeck/scripts/common /opt/socksdeck/data
  for rel in common/utils.sh install.sh menu.sh status.sh update.sh restart.sh uninstall.sh apply_configs.sh socksdeck-profile.sh socksdeck-completion.bash; do
    if [[ -f "$PREFIX/scripts/$rel" ]]; then
      install -o root -g root -m 0755 "$PREFIX/scripts/$rel" "/opt/socksdeck/scripts/$rel"
    fi
  done
  if [[ -f "$PREFIX/scripts/socksdeck" ]]; then
    install -o root -g root -m 0755 "$PREFIX/scripts/socksdeck" /usr/bin/socksdeck
  fi
  if [[ -f "$PREFIX/scripts/socksdeck-profile.sh" ]]; then
    install -o root -g root -m 0644 "$PREFIX/scripts/socksdeck-profile.sh" /etc/profile.d/socksdeck.sh
  fi
  printf '%s\n' "$TAG" > /opt/socksdeck/data/version
  chmod 0644 /opt/socksdeck/data/version
fi
mv -f /usr/local/sbin/socksdeck-update.new /usr/local/sbin/socksdeck-update
mv -f /usr/local/sbin/socksdeck-adm.new /usr/local/sbin/socksdeck-adm
printf '%s\n' "$TAG" > "$STATE/current-version.tmp"
chmod 0644 "$STATE/current-version.tmp"
mv "$STATE/current-version.tmp" "$STATE/current-version"
rm -rf "$OLD"
OLD=""
UPDATE_SUCCEEDED=1
log "Actualizaci??n completada: $CURRENT -> $TAG"
log "Panel web actualizado. Configuraci??n, secretos, base de datos y claves se conservaron."
