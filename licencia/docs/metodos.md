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
| 80, 443, 8080 | dropbear (443 y 8080 detrás de TLS) |
| 3128 | squid |
| 7300 | udpgw, solo loopback |
| 8443 | xray reality |
| 143 | backend interno de dropbear para stunnel |

`reservar` impide colisiones y el panel debe liberar al desinstalar usuario.

## Salud

`salud_add` guarda ventana móvil de 20 intentos por host. Bajo 40% el host se
marca degradado y la rotación lo re-testea. Los payloads deben consumir el host
con mejor salud del operador.

## Reglas

- Nunca asignar 443 a dos servicios: o stunnel o router SNI.
- Certificado siempre por DNS-01; HTTP-01 falla con el 80 tomado.
- `Host` del payload debe coincidir con el SNI y con el certificado.
- Límites con `connlimit` por UID y cuota con `quota` en mangle, reseteada por cron.
