# ADM · Dominio de producción (socksdeck-jdlc.online)

Registros A configurados en Namecheap (TTL Automatic) apuntando a `207.246.117.82`:

| Host | FQDN | Uso |
|------|------|-----|
| `@` | `socksdeck-jdlc.online` | Panel web + API de SocksDeck (`--domain socksdeck-jdlc.online`) |
| `panel` | `panel.socksdeck-jdlc.online` | Panel web alternativo (`--domain panel.socksdeck-jdlc.online`) |
| `api` | `api.socksdeck-jdlc.online` | Oficina de licencias: `/i`, `/v1/manifest`, `/v1/activate`, etc. |
| `docs` | `docs.socksdeck-jdlc.online` | Documentación |
| `status` | `status.socksdeck-jdlc.online` | Estado del servicio |

## Variables y endpoints por defecto

- `ADM_API=https://api.socksdeck-jdlc.online/v1`
- Bootstrap (`/i`): `sudo bash <(curl -fsSL https://api.socksdeck-jdlc.online/i) <TU-KEY>`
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

```bash
cd licencia
cp Caddyfile.example Caddyfile
docker compose up -d
```

El tráfico entra por Caddy (`80/443`) hacia PHP-FPM (`api:9000`), con el
front controller en `server/public/index.php` y la base SQLite en `server/db.sqlite`.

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
