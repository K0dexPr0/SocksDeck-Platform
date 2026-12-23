# Módulo de métodos

Cadena de aprovisionamiento: hardening → certificado → ruta SNI → dropbear →
stunnel/squid/udpgw → xray → límites → payload → test → rotación.

## Estados

`host → cert → ruta → servicio → payload`

Un host no puede recibir ruta si el certificado no está emitido, vigente y con
clave coincidente. El test de humo es obligatorio antes de entregar acceso.

## Puertos reservados

| Puerto | Uso |
|---|---|
| 80, 8080 | dropbear (directo, sin TLS) |
| 443 | nginx stream (router SNI) **o** stunnel (nunca los dos) |
| 127.0.0.1:144 | backend TLS interno de dropbear (lo usan el router SNI y stunnel) |
| 3128 | squid |
| 7300 | udpgw, solo loopback (se publica por stunnel) |
| 8443 | xray reality |

`reservar` impide colisiones y el panel debe liberar al desinstalar usuario.
El router SNI agrega `stream { include /etc/nginx/stream.d/*.conf; }` vía
`/etc/nginx/modules-enabled/50-adm-stream.conf` (o al final de `nginx.conf` si
la distro no usa `modules-enabled`).

## Salud

`salud_add` guarda ventana móvil de 20 intentos por host. Bajo 40% el host se
marca degradado y la rotación lo re-testea. Los payloads deben consumir el host
con mejor salud del operador.

## Reglas

- Nunca asignar 443 a dos servicios: o stunnel o router SNI.
- Certificado siempre por DNS-01; HTTP-01 falla con el 80 tomado.
- `Host` del payload debe coincidir con el SNI y con el certificado.
- Límites con `connlimit` por UID y cuota con `quota` en mangle, reseteada por cron.
