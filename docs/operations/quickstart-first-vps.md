# Quickstart — primera instalación funcional de SocksDeck VPS

> **Canal de desarrollo / beta privada.** Este procedimiento construye un paquete desde la rama de desarrollo actual. No es una release estable ni una certificación de producción. Instálalo primero en una VPS limpia y desechable.

Este es el camino corto para tener una primera instalación utilizable de SocksDeck en una sola VPS. No requiere GitHub Actions, una release pública ni hacer público el repositorio.

## Qué tendrás al terminar

- Panel web HTTPS detrás de Caddy.
- Cuenta owner y organización inicial creadas desde el navegador.
- PostgreSQL local con las migraciones de SocksDeck.
- Administración local de servicios del host mediante el ejecutor privilegiado restringido.
- Gestión de cuentas 3proxy para SOCKS5 y HTTP CONNECT.
- En perfil Full, instalación de Xray y sing-box para las funciones de protocolo que expone la versión. El perfil Lite mantiene esos motores diferidos para proteger RAM y almacenamiento.
- CLI ADM para diagnóstico y operaciones locales.

El perfil Lite está diseñado para una VPS pequeña y una carga inicial reducida; no es una promesa de alto rendimiento ni de alta concurrencia. El modo standalone administra la VPS donde está instalado. El control multi-VPS y los agentes Windows/Linux remotos se conectan como siguiente paso; no confundas el primer panel operativo con el producto comercial multiusuario terminado.

## Requisitos

### Equipo desde el que construyes el paquete

- Windows 10/11.
- PowerShell 5.1 o PowerShell 7.
- .NET SDK 10.
- Python 3.
- Acceso de lectura al repositorio privado.

### VPS de destino

- VPS nueva o limpia, Debian 12/13 o Ubuntu 22.04/24.04/26.04.
- Arquitectura x86_64 o ARM64.
- systemd.
- **Perfil Lite:** VPS de 512 MB de RAM, 1 vCPU y 10 GB SSD/NVMe (el preflight exige 480 MiB de RAM total, 256 MiB disponibles y 7 GiB libres en `/`).
- **Perfil Full:** 2 GiB de RAM disponible, 2 vCPU y 10 GiB libres; incluye Xray y sing-box.
- Un dominio o subdominio que apunte a la IP pública de la VPS.
- TCP 80 y 443 permitidos en el firewall del proveedor y en el firewall del sistema.

**Importante:** el instalador se niega a reconfigurar instalaciones existentes de PostgreSQL, Caddy, 3proxy o SocksDeck. Para la primera beta utiliza una VPS limpia. No desinstales ni detengas servicios existentes para forzar la instalación.

## Paso 1 — construir el paquete

En Windows, abre PowerShell en la raíz del repositorio y ejecuta:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\tools\release\Build-Release.ps1 -Version v0.1.0
```

El número es una etiqueta local de empaquetado para esta prueba; no publica una release ni crea un tag. El proceso publica los binarios self-contained y genera los paquetes. El archivo que necesitas para una VPS x64 es:

`artifacts/releases/v0.1.0/SocksDeck-ControlPlane-linux-x64.tar.gz`

Para ARM64 utiliza `SocksDeck-ControlPlane-linux-arm64.tar.gz`.

El script también crea paquetes de agentes Windows/Linux y el manifiesto SHA-256. No activa GitHub Actions ni publica nada.

## Paso 2 — transferir el paquete

Copia el archivo de control plane correspondiente a tu VPS con WinSCP o SCP. Por ejemplo, desde PowerShell:

```powershell
scp .\artifacts\releases\v0.1.0\SocksDeck-ControlPlane-linux-x64.tar.gz usuario@IP_DE_TU_VPS:/tmp/
```

Sustituye el usuario y la IP por los datos reales de tu VPS. No compartas contraseñas ni claves privadas.

## Paso 3 — extraer e inspeccionar

Conéctate por SSH:

```bash
ssh usuario@IP_DE_TU_VPS
mkdir -p ~/socksdeck-install
tar -xzf /tmp/SocksDeck-ControlPlane-linux-x64.tar.gz -C ~/socksdeck-install
cd ~/socksdeck-install
```

Comprueba que existen `SocksDeck.Api`, `wwwroot/`, `install.sh`, `database/` y `deploy/`.

## Paso 4 — preflight sin modificar la VPS

Ejecuta:

```bash
sudo bash ./install.sh --profile lite --domain panel.TU-DOMINIO.com --dry-run
```

Este modo revisa plataforma, recursos, puertos y bundle. No instala paquetes ni modifica servicios.

Si informa conflictos de puertos, PostgreSQL existente, Caddy existente, 3proxy existente o instalación SocksDeck previa, detente y revisa el servidor. No elimines esos servicios automáticamente.

## Paso 5 — instalar

Solo después de revisar el preflight y confirmar que esta es la VPS destinada a la prueba:

```bash
sudo bash ./install.sh --profile lite --domain panel.TU-DOMINIO.com
```

El perfil Lite instala y configura el ADM local, PostgreSQL ajustado para poca memoria, Caddy HTTPS y 3proxy (SOCKS5 + HTTP CONNECT); aplica las migraciones 001–015 y comprueba la disponibilidad del API. No instala Xray ni sing-box, no crea swap y no modifica las reglas del firewall ni el DNS. Para solicitar los motores opcionales en una VPS con recursos suficientes, usa `--profile full` (mínimo 2 GiB disponibles y 2 vCPU).

## Paso 6 — crear el administrador

Abre:

`https://panel.TU-DOMINIO.com`

En la primera visita:

1. Introduce el correo del administrador.
2. Crea una contraseña única de al menos 12 caracteres.
3. Define el nombre de la organización y su identificador.
4. Completa la creación del owner.

Guarda las credenciales en un gestor de contraseñas. No existe una contraseña universal predeterminada.

## Paso 7 — comprobar los servicios

En la VPS:

```bash
sudo systemctl status socksdeck-api --no-pager
sudo systemctl status caddy --no-pager
sudo systemctl status postgresql --no-pager
sudo /usr/local/sbin/socksdeck-adm
```

Comprobación HTTP local:

```bash
curl -fsS http://127.0.0.1:5080/health/live
curl -fsS https://panel.TU-DOMINIO.com/health/ready
```

La respuesta de readiness debe indicar que la base de datos y el esquema están preparados. Si falla, consulta:

```bash
sudo journalctl -u socksdeck-api -n 100 --no-pager
sudo journalctl -u caddy -n 100 --no-pager
```

## Qué probar en esta primera sesión

1. Entrar y salir del panel.
2. Crear una cuenta de proxy de prueba.
3. Aplicar la configuración y comprobar el estado del servicio 3proxy.
4. Probar una conexión SOCKS5 y una HTTP CONNECT desde un cliente autorizado.
5. Consultar servicios del host y su auditoría.
6. Revisar los motores y clientes de protocolo disponibles.
7. Confirmar que la VPS sigue accesible por SSH y que no se han alterado servicios ajenos.

No habilites credenciales de proxy sin contraseña, no expongas PostgreSQL y no abras puertos de protocolos que no vayas a utilizar.

## Alcance y limitaciones de esta beta

- Esta primera instalación es un ADM standalone de una VPS, no la plataforma comercial SaaS terminada.
- El control multi-VPS y el agente Windows requieren completar su prueba de inscripción y operación extremo a extremo.
- El soporte de cada protocolo depende de que el motor, su configuración y el cliente real hayan pasado pruebas de interoperabilidad.
- El paquete construido desde esta rama no tiene firma de distribución independiente. El checksum detecta corrupción, pero no sustituye una firma autenticada del publicador.
- No instales esta versión en una VPS de producción ni la entregues a clientes finales.

## Diagnóstico y recuperación

El instalador no debe utilizarse para sobrescribir instalaciones existentes. Antes de una prueba de actualización o rollback, toma un snapshot de la VPS y utiliza el procedimiento de [actualización y recuperación](adm-self-update.md).

Si algo falla, conserva la salida completa del instalador y los logs de systemd. No ejecutes reinstalaciones destructivas para intentar corregirlo.

## Siguiente hito funcional

Una vez que el ADM standalone pase una instalación limpia y las pruebas de proxy, el siguiente hito es instalar el agente Linux en una segunda VPS, inscribirla desde el panel y completar el ciclo de supervisión remota. Después repetiremos el ciclo con Windows.
