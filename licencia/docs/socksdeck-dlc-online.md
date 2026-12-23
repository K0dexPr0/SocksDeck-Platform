# ADM · Dominio de producción (socksdeck-dlc.online)

Registros A configurados en Namecheap (TTL Automatic) apuntando a `207.246.117.82`:

| Host | FQDN | Uso |
|------|------|-----|
| `panel` | `panel.socksdeck-dlc.online` | Panel web + API de SocksDeck (`--domain panel.socksdeck-dlc.online`) |
| `api` | `api.socksdeck-dlc.online` | Oficina de licencias: `/i`, `/v1/manifest`, `/v1/activate`, etc. |
| `docs` | `docs.socksdeck-dlc.online` | Documentación |
| `status` | `status.socksdeck-dlc.online` | Estado del servicio |

## Variables y endpoints por defecto

- `ADM_API=https://api.socksdeck-dlc.online/v1`
- Bootstrap (`/i`): `sudo bash <(curl -fsSL https://api.socksdeck-dlc.online/i) ADM-XXXX-XXXX-XXXX`
- Firma de manifest: `adm-release@socksdeck-dlc.online`, namespace `adm-release`.
- Verificación del bootstrap: `ssh-keygen -Y verify -f allowed_signers -I adm-release@socksdeck-dlc.online -n adm-release -s manifest.sig < manifest`.

## Despliegue rápido de la oficina (Docker)

```bash
cd licencia
cp Caddyfile.example Caddyfile
docker compose up -d
```

El tráfico entra por Caddy (`80/443`) hacia PHP-FPM (`api:9000`), con el
front controller en `server/public/index.php` y la base SQLite en `server/db.sqlite`.

## Instalación del nodo SocksDeck

```bash
sudo bash install.sh --profile full --domain panel.socksdeck-dlc.online \
  --adm-key ADM-XXXX-XXXX-XXXX --api https://api.socksdeck-dlc.online/v1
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
