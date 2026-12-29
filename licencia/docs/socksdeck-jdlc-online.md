# ADM · Dominio de producción (socksdeck-jdlc.online)

Registros DNS requeridos en Namecheap (nameservers BasicDNS: `dns1/dns2.registrar-servers.com`, TTL Automatic). Apuntan a la IP pública de la VPS correspondiente (ejemplo: `207.246.117.82`):

| Host | Tipo | Valor | Uso |
|------|------|-------|-----|
| `@` | A | `207.246.117.82` | Panel web + API de SocksDeck (`--domain socksdeck-jdlc.online`) |
| `www` | CNAME | `socksdeck-jdlc.online` | Redirección al dominio raíz |
| `api` | A | `207.246.117.82` | Oficina de licencias: `/i`, `/v1/manifest`, `/v1/activate`, etc. |
| `panel` | A | `207.246.117.82` | Panel web alternativo (`--domain panel.socksdeck-jdlc.online`) |
| `docs` | A | `207.246.117.82` | Documentación |
| `status` | A | `207.246.117.82` | Estado del servicio |

> **Si Namecheap no deja guardar el registro `@`:** borra antes cualquier `URL Redirect Record`, `CNAME` o `ALIAS` existente en el host `@` (los dominios nuevos suelen traer un redirect de parking a `www`). Un `CNAME`/redirect en `@` no puede convivir con un `A` en `@`.
>
> `api` y `panel` pueden apuntar a la VPS maestra de licencias, pero `@` debe apuntar a la VPS donde se instale el panel SocksDeck. Si el panel y la oficina de licencias van en la **misma** VPS, ambos Caddy pelearían por los puertos 80/443: usa VPS distintas o un único reverse proxy.
>
> Comprobación desde cualquier equipo: `nslookup socksdeck-jdlc.online 1.1.1.1` y `nslookup api.socksdeck-jdlc.online 1.1.1.1` deben devolver la IP de la VPS (un SOA sin dirección A significa que el registro aún no existe o no ha propagado).

## Variables y endpoints por defecto

- `ADM_API=https://api.socksdeck-jdlc.online/v1`
- Bootstrap (`/i`): `curl -fsSL https://api.socksdeck-jdlc.online/i -o /tmp/socksdeck-bootstrap.sh && sudo bash /tmp/socksdeck-bootstrap.sh <TU-KEY>`
- Firma de manifest: `adm-release@socksdeck-jdlc.online`, namespace `adm-release`.
- Verificación del bootstrap: `ssh-keygen -Y verify -f allowed_signers -I adm-release@socksdeck-jdlc.online -n adm-release -s manifest.sig < manifest`.

> **Importante:** `<TU-KEY>` y `ADM-XXXX-XXXX-XXXX` son marcadores de formato, **no** una clave real. La clave real tiene el formato `ADM-` seguido de tres grupos de 4 caracteres alfanuméricos (A-Z, 0-9), por ejemplo `ADM-A1B2-C3D4-E5F6`. Cada `X` representa un carácter aleatorio que genera la oficina de licencias.

## Generar una clave de licencia (KEY)

Las claves se guardan en la base SQLite de la oficina (`licencia/server/db.sqlite`, tabla `keys`). Para generar una clave nueva:

1. En el host de la oficina de licencias (o dentro del contenedor), ejecuta el generador. La primera vez crea la base y aplica `schema.sql` automáticamente:

   ```bash
   bash licencia/new-key.sh --plan full --slots 1 --expires 2027-12-31
   ```

   Opciones:
   - `--plan NAME` — plan de la clave (por defecto `basic`).
   - `--slots N` — máximo de activaciones/IPs simultáneas (por defecto `1`).
   - `--expires YYYY-MM-DD` — fecha de caducidad (por defecto: sin caducidad).
   - `--count N` — cuántas claves generar (por defecto `1`).
   - `--db PATH` — ruta alternativa de la base SQLite.

   La salida es una clave nueva, por ejemplo:

   ```text
   ADM-A1B2-C3D4-E5F6
   ```

2. Guarda la clave en un lugar seguro. Es el secreto compartido entre la oficina y la VPS instalada (el instalador la guarda en `/root/.adm/key` con permisos `0600`).

3. Para revocar una clave manualmente:

   ```bash
   sqlite3 licencia/server/db.sqlite "UPDATE keys SET revoked=1 WHERE key='ADM-A1B2-C3D4-E5F6';"
   ```

## Despliegue rápido de la oficina (Docker)

Antes de desplegar, comprueba que `api.socksdeck-jdlc.online` resuelve a la IP de la VPS y que los puertos **80/tcp y 443/tcp** están abiertos tanto en el firewall del proveedor (p. ej. Vultr Firewall) como en la VPS (`ufw allow 80/tcp && ufw allow 443/tcp`). Un timeout en esos puertos impide que Caddy emita el certificado TLS y que `https://api.socksdeck-jdlc.online` responda.

```bash
cd licencia
cp Caddyfile.example Caddyfile
docker compose up -d
docker compose ps
curl -fsS https://api.socksdeck-jdlc.online/i | head   # debe devolver bootstrap.sh
```

El tráfico entra por Caddy (`80/443`) hacia PHP-FPM (`api:9000`), con el
front controller en `server/public/index.php` y la base SQLite en `server/db.sqlite`.

> **Permisos de SQLite en Docker:** el contenedor `api` corre PHP-FPM como `www-data` (UID `82` en Alpine). Si generas la base como `root` con `new-key.sh`, ajusta la propiedad para que la oficina pueda escribir en `db.sqlite` (WAL, tabla `acts`): `chown -R 82:82 server/`. Si no, las activaciones fallarán con error de base de datos de solo lectura.
>
> `/v1/manifest` devuelve `503 {"ok":false,"error":"sin_release"}` hasta que existan los artefactos de release en `server/store/`; es lo esperado antes de publicar una release.

### Alternativa sin Docker (Debian 13 trixie / Ubuntu)

En Debian no existe el paquete `docker-compose-plugin` (es del repositorio oficial de Docker). Si no quieres instalar Docker, usa Caddy + PHP-FPM del sistema:

```bash
apt-get update
apt-get install -y caddy php-fpm php-sqlite3 python3
ufw allow 80/tcp && ufw allow 443/tcp

# El paquete de licencias debe estar copiado en /opt/socksdeck-licencia
PHP_VER=$(ls /etc/php | sort -V | tail -n1)          # p. ej. 8.4
PHP_SOCK="/run/php/php${PHP_VER}-fpm.sock"
cat >/etc/caddy/Caddyfile <<EOF
api.socksdeck-jdlc.online {
    encode zstd gzip
    root * /opt/socksdeck-licencia/server/public
    php_fastcgi unix/${PHP_SOCK}
    file_server
}
EOF
systemctl enable --now "php${PHP_VER}-fpm" caddy
systemctl reload caddy

cd /opt/socksdeck-licencia
bash new-key.sh --plan full --slots 1 --expires 2027-12-31
chown -R www-data:www-data server   # PHP-FPM del host corre como www-data (UID 33)
```

Si prefieres Docker, instálalo desde el repositorio oficial (`docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`) en lugar de `docker.io` + `docker-compose-plugin`.

## Instalación del nodo SocksDeck

Con la clave real generada en el paso anterior (sustituye `<TU-KEY>`):

```bash
sudo bash install.sh --profile full --domain socksdeck-jdlc.online \
  --adm-key <TU-KEY> --api https://api.socksdeck-jdlc.online/v1
```

Si no necesitas activación de licencia, `--adm-key` es opcional:

```bash
sudo bash install.sh --profile full --domain socksdeck-jdlc.online
```

El instalador standalone copia `licencia/` desde el paquete a `/root/adm`,
instala el lanzador `/usr/local/bin/adm`, el cron de métodos y agrega la opción
**5) Métodos (aprovisionamiento VPS)** al menú `/usr/local/sbin/socksdeck-adm`.

```bash
socksdeck-adm   # opción 5 → Métodos
adm             # lanzador directo del menú de métodos
```

Caddy renueva automáticamente los certificados TLS de ambos hosts al resolver
la validación HTTP-01 contra `207.246.117.82`.
