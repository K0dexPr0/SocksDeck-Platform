#!/usr/bin/env bash
# =============================================================================
# SocksDeck - KodexDev SOCKS DENTRO de TODAS las suscripciones (sin enlace aparte)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/install-extra-links.sh | sudo bash
#
# Hace todo en un solo paso:
#   1. Instala el hook de suscripcion y el parche idempotente de Hiddify.
#   2. Sincroniza usuarios del panel a cuentas SOCKS nativas uuid:h.
#   3. Mantiene la cuenta fija JoelDLC como respaldo.
#   4. Inyecta el inbound SOCKS en Xray y deja persistencia pre-start + cron.
#   5. Parchea /sub64/, /sub/, la suscripcion Hiddify/sing-box y Xray/Clash.
#   6. Reinicia xray/panel y ejecuta check-sub.sh para verificar cada usuario.
#
# Para anadir mas proxies manuales a TODAS las suscripciones, agrega una linea
# share en /opt/hiddify-manager/socksdeck_extra_links.txt y reinicia el panel.
# =============================================================================
set -u

HD=/opt/hiddify-manager
RAW="https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main"
PY="$HD/.venv313/bin/python"
[ -x "$PY" ] || PY="$(command -v python3)"

COMMON="$HD/scripts/common"
EXTRA="$HD/socksdeck_extra_links.txt"
HIDDEN_F="$HD/socksdeck_hidden_users.txt"
HOOK_DST="$COMMON/socksdeck_subscription_hook.py"
PATCHER="$COMMON/patch_subscription_extra.py"
PANEL_PY="$COMMON/socks_panel.py"
INJ="$COMMON/socks5_xray_inject.py"
USERS_F="$HD/socks5_users.txt"
NATIVE_F="$HD/socks5_native_users.txt"
PORT_F="$HD/socks5_port.conf"
PRE="$HD/services/xray/pre-start.sh"

SOCKS_HOST="${SOCKS_HOST:-207.246.117.82}"
SOCKS_PORT="${SOCKS_PORT:-10808}"
SOCKS_USER="${SOCKS_USER:-JoelDLC}"
# Sin contrasena por defecto en el repo (evita publicar credenciales).
# Si no se pasa SOCKS_PASS, se reutiliza la cuenta existente en el VPS o se
# genera una aleatoria que solo queda en /opt/hiddify-manager/socks5_users.txt.
SOCKS_PASS="${SOCKS_PASS:-}"
SOCKS_NAME="${SOCKS_NAME:-KodexDev-SOCKS}"

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo."; exit 77; }
mkdir -p "$COMMON"

step() { printf '\n== %s ==\n' "$*"; }
warn() { echo "  [!] $*"; }
die() { echo "  [XX] $*" >&2; exit 1; }

step "1/8 Descargando hook, parche y sincronizador"
curl -fsSL --retry 3 --connect-timeout 20 "$RAW/scripts/common/socksdeck_subscription_hook.py" -o "$HOOK_DST" \
  || die "No se pudo descargar socksdeck_subscription_hook.py"
curl -fsSL --retry 3 --connect-timeout 20 "$RAW/deploy/socks5/patch_subscription_extra.py" -o "$PATCHER" \
  || die "No se pudo descargar patch_subscription_extra.py"
curl -fsSL --retry 3 --connect-timeout 20 "$RAW/scripts/common/socks_panel.py" -o "$PANEL_PY" \
  || warn "No se pudo actualizar socks_panel.py; se usara el existente."
curl -fsSL --retry 3 --connect-timeout 20 "$RAW/scripts/common/socks5_xray_inject.py" -o "$INJ" \
  || warn "No se pudo actualizar el inyector; se usara el existente."
chmod 0644 "$HOOK_DST" "$PATCHER" "$PANEL_PY" "$INJ" 2>/dev/null || true
"$PY" -m py_compile "$HOOK_DST" "$PATCHER" "$INJ" 2>/dev/null || warn "Validacion Python omitida/avisó."

step "2/8 Cuentas SOCKS: cuenta fija + usuarios nativos uuid:h"
if [ -z "$SOCKS_PASS" ] && [ -f "$USERS_F" ]; then
  SOCKS_PASS="$(awk -F: -v u="$SOCKS_USER" '$1 == u {print $2; exit}' "$USERS_F" 2>/dev/null)"
fi
PASS_GENERATED=0
if [ -z "$SOCKS_PASS" ]; then
  if command -v openssl >/dev/null 2>&1; then
    SOCKS_PASS="SD$(openssl rand -hex 12)"
  else
    SOCKS_PASS="SD$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
  fi
  PASS_GENERATED=1
fi
STATIC_LINK="socks://${SOCKS_USER}:${SOCKS_PASS}@${SOCKS_HOST}:${SOCKS_PORT}#${SOCKS_NAME}"

touch "$USERS_F"
if grep -q "^${SOCKS_USER}:" "$USERS_F" 2>/dev/null; then
  sed -i "s|^${SOCKS_USER}:.*|${SOCKS_USER}:${SOCKS_PASS}:2099-12-31|" "$USERS_F"
else
  printf '%s:%s:2099-12-31\n' "$SOCKS_USER" "$SOCKS_PASS" >> "$USERS_F"
fi
chmod 0600 "$USERS_F" 2>/dev/null || true
echo "$SOCKS_PORT" > "$PORT_F"

if [ -f "$PANEL_PY" ]; then
  "$PY" "$PANEL_PY" sync-socks-users || warn "sync-socks-users fallo; se conserva la cuenta JoelDLC."
else
  warn "No existe socks_panel.py; no se sincronizaron UUID."
fi

step "3/8 Persistencia del inbound SOCKS (pre-start + cron)"
[ -f "$PRE" ] || { mkdir -p "$(dirname "$PRE")"; printf '#!/bin/bash\n' > "$PRE"; chmod +x "$PRE"; }
if ! grep -q "SOCKSDECK_STATIC_INJECT_START" "$PRE" 2>/dev/null; then
  cat >> "$PRE" <<'HOOK'

# >>> SOCKSDECK_STATIC_INJECT_START >>>
# Inbound SOCKS5 de SocksDeck/KodexDev (cuentas estaticas + uuid:h del panel).
SD_INJ="/opt/hiddify-manager/scripts/common/socks5_xray_inject.py"
SD_PY=/opt/hiddify-manager/.venv313/bin/python; [ -x "$SD_PY" ] || SD_PY=python3
[ -f "$SD_INJ" ] && "$SD_PY" "$SD_INJ" >/dev/null 2>&1 || true
SD_PORT="$(head -n1 /opt/hiddify-manager/socks5_port.conf 2>/dev/null | tr -dc '0-9')"; SD_PORT="${SD_PORT:-10808}"
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$SD_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$SD_PORT" -j ACCEPT 2>/dev/null || true
  iptables -C INPUT -p udp --dport "$SD_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport "$SD_PORT" -j ACCEPT 2>/dev/null || true
fi
# <<< SOCKSDECK_STATIC_INJECT_END <<<
HOOK
  echo "  hook pre-start instalado."
else
  echo "  hook pre-start ya existia."
fi

step "4/8 Inyectando inbound y abriend firewall"
"$PY" "$INJ" || warn "El inyector reporto un aviso."
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$SOCKS_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$SOCKS_PORT" -j ACCEPT 2>/dev/null || true
  iptables -C INPUT -p udp --dport "$SOCKS_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport "$SOCKS_PORT" -j ACCEPT 2>/dev/null || true
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  elif command -v iptables-save >/dev/null 2>&1 && [ -d /etc/iptables ]; then
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  fi
fi

systemctl restart hiddify-xray 2>/dev/null || systemctl restart xray 2>/dev/null || true
echo "  esperando que Xray levante..."
sleep 8

step "5/8 Probando autenticacion SOCKS (JoelDLC y uuid:h)"
RESULT_FILE="/run/socksdeck-socks-check.env"
rm -f "$RESULT_FILE"
SOCKS_PORT="$SOCKS_PORT" \
SOCKS_STATIC_USER="$SOCKS_USER" \
SOCKS_STATIC_PASS="$SOCKS_PASS" \
SOCKS_NATIVE_FILE="$NATIVE_F" \
RESULT_FILE="$RESULT_FILE" \
"$PY" - <<'PYTEST'
import os, socket, struct, time, pathlib

port = int(os.environ["SOCKS_PORT"])
result_file = os.environ["RESULT_FILE"]

def check(user, password):
    last = "unknown"
    for _ in range(3):
        s = None
        try:
            s = socket.socket()
            s.settimeout(8)
            s.connect(("127.0.0.1", port))
            s.sendall(b"\x05\x01\x02")
            r = s.recv(2)
            if len(r) < 2 or r[1] != 2:
                raise OSError("el servidor no ofrecio user/pass")
            u = user.encode("utf-8")
            p = password.encode("utf-8")
            s.sendall(b"\x01" + bytes([len(u)]) + u + bytes([len(p)]) + p)
            r = s.recv(2)
            if len(r) < 2 or r[1] != 0:
                raise PermissionError("auth rechazada")
            host = b"api.ipify.org"
            s.sendall(b"\x05\x01\x00\x03" + bytes([len(host)]) + host + struct.pack(">H", 80))
            r = s.recv(4)
            if len(r) < 2 or r[1] != 0:
                raise OSError("CONNECT rechazado")
            s.sendall(b"GET / HTTP/1.0\r\nHost: api.ipify.org\r\n\r\n")
            data = b""
            try:
                while len(data) < 4096:
                    chunk = s.recv(1024)
                    if not chunk:
                        break
                    data += chunk
            except socket.timeout:
                pass
            ip = data.split(b"\r\n\r\n", 1)[-1].decode("utf-8", "replace").strip()
            return True, ip or "ok"
        except Exception as exc:
            last = f"{type(exc).__name__}: {exc}"
            time.sleep(1.2)
        finally:
            try:
                if s:
                    s.close()
            except Exception:
                pass
    return False, last

static_ok, static_info = check(os.environ["SOCKS_STATIC_USER"], os.environ["SOCKS_STATIC_PASS"])
print(f"  JoelDLC: {'OK - ' + static_info if static_ok else 'FALLO - ' + static_info}")

native_total = 0
native_ok = 0
native_path = pathlib.Path(os.environ["SOCKS_NATIVE_FILE"])
if native_path.is_file():
    for line in native_path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(":", 2)
        if len(parts) < 2:
            continue
        uuid, password = parts[0], parts[1]
        native_total += 1
        ok, info = check(uuid, password)
        if ok:
            native_ok += 1
            print(f"  uuid {uuid[:8]}...:h OK - {info}")
        else:
            print(f"  uuid {uuid[:8]}...:h FALLO - {info}")

pathlib.Path(result_file).write_text(
    f"STATIC_OK={1 if static_ok else 0}\n"
    f"NATIVE_OK={native_ok}\n"
    f"NATIVE_TOTAL={native_total}\n",
    encoding="utf-8",
)
PYTEST

[ -f "$RESULT_FILE" ] && . "$RESULT_FILE" || true
STATIC_OK="${STATIC_OK:-0}"
NATIVE_OK="${NATIVE_OK:-0}"
NATIVE_TOTAL="${NATIVE_TOTAL:-0}"

if [ "$NATIVE_TOTAL" -gt 0 ] && [ "$NATIVE_OK" = "$NATIVE_TOTAL" ]; then
  MANAGED_LINK="socks://{uuid}:h@${SOCKS_HOST}:${SOCKS_PORT}#${SOCKS_NAME}"
  MODE="uuid:h por usuario"
else
  MANAGED_LINK="$STATIC_LINK"
  MODE="cuenta fija JoelDLC"
fi
echo "  Modo de suscripcion elegido: $MODE"

step "6/8 Escribiendo proxy Kodex en el archivo de suscripciones extra"
if [ ! -f "$HIDDEN_F" ]; then
  cat > "$HIDDEN_F" <<'HIDDEN'
# Usuarios (UUID o nombre) que NO reciben los proxies extra/Kodex.
# Una entrada por linea. Ejemplo:
# e18178e0-8074-4b0c-b5d4-115dde76718e
HIDDEN
  chmod 0644 "$HIDDEN_F"
fi
MANAGED_LINK="$MANAGED_LINK" EXTRA_FILE="$EXTRA" "$PY" - <<'PYEOF'
import os, pathlib, re
extra = pathlib.Path(os.environ["EXTRA_FILE"])
link = os.environ["MANAGED_LINK"].strip()
start = "# >>> SOCKSDECK_KODEX_MANAGED_START >>>"
end = "# <<< SOCKSDECK_KODEX_MANAGED_END <<<"
block = f"{start}\n{link}\n{end}\n"
text = extra.read_text(encoding="utf-8", errors="replace") if extra.is_file() else ""
pattern = re.compile(re.escape(start) + r".*?" + re.escape(end) + r"\n?", re.S)
if pattern.search(text):
    text = pattern.sub(block, text, count=1)
else:
    kept = []
    for line in text.splitlines():
        # Evita duplicados de una instalacion previa no gestionada.
        if line.strip() and not line.strip().startswith("#") and "207.246.117.82:10808" in line and "KodexDev" in line:
            continue
        kept.append(line)
    text = "\n".join(kept).rstrip() + "\n\n" + block
extra.write_text(text, encoding="utf-8")
try:
    os.chmod(extra, 0o640)
except Exception:
    pass
print("  archivo:", extra)
if "{uuid}" in link:
    print("  linea : socks://<UUID-usuario>:h@... (credencial nativa por usuario)")
else:
    print("  linea : socks://<cuenta-estatica-configurada>@... (clave no mostrada)")
PYEOF

# El panel corre como usuario hiddify-panel; si existe su grupo, dar lectura
# solo a root y a ese grupo. Si no, caer a 0644 para no romper la suscripcion.
if chgrp hiddify-panel "$EXTRA" "$HIDDEN_F" 2>/dev/null; then
  chmod 0640 "$EXTRA" "$HIDDEN_F" 2>/dev/null || true
else
  chmod 0644 "$EXTRA" "$HIDDEN_F" 2>/dev/null || true
fi

step "7/8 Parcheando Hiddify y dejando re-parche automatico"
"$PY" "$PATCHER"
PATCH_RC=$?
if [ "$PATCH_RC" = "1" ]; then
  die "El parche de user.py fallo. Revisa la version de Hiddify y pega la salida."
fi

cat > /etc/cron.d/socksdeck-sub-extra <<CRON
# SocksDeck: autocura de hook/parche e inyeccion SOCKS si Hiddify actualiza/regenera.
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/5 * * * * root [ -f "$HOOK_DST" ] || curl -fsSL "$RAW/scripts/common/socksdeck_subscription_hook.py" -o "$HOOK_DST" >/dev/null 2>&1; [ -f "$PATCHER" ] || curl -fsSL "$RAW/deploy/socks5/patch_subscription_extra.py" -o "$PATCHER" >/dev/null 2>&1; $PY $PATCHER >/dev/null 2>&1; [ \$? -eq 10 ] && systemctl restart hiddify-panel
*/4 * * * * root [ -f "$INJ" ] || curl -fsSL "$RAW/scripts/common/socks5_xray_inject.py" -o "$INJ" >/dev/null 2>&1; $PY $INJ >/dev/null 2>&1; [ \$? -eq 2 ] && systemctl restart hiddify-xray
CRON
chmod 0644 /etc/cron.d/socksdeck-sub-extra

systemctl restart hiddify-panel 2>/dev/null || true
echo "  esperando al panel..."
for _ in $(seq 1 15); do
  systemctl is-active --quiet hiddify-panel 2>/dev/null && break
  sleep 4
done
systemctl is-active hiddify-panel 2>/dev/null | sed 's/^/  hiddify-panel: /'

step "8/8 Verificacion local de suscripciones por usuario"
curl -fsSL --retry 2 "$RAW/deploy/socks5/check-sub.sh" -o /tmp/check-sub.sh \
  && bash /tmp/check-sub.sh || warn "check-sub no se pudo ejecutar."

cat <<EOF

============================================================
 LISTO: el proxy KodexDev queda DENTRO de la suscripcion normal.
------------------------------------------------------------
 Archivo extra : $EXTRA
 Modo          : $MODE
 Nodo          : $SOCKS_HOST:$SOCKS_PORT
 Usuario manual: $SOCKS_USER
 Clave manual  : guardada en $USERS_F (no se imprime en pantalla)
                 Ver: sudo grep '^${SOCKS_USER}:' "$USERS_F"

 En Hiddify:
   1. Elimina el perfil viejo si apunta a un UUID eliminado.
   2. Panel -> Usuarios -> copiar enlace del usuario actual.
   3. Pega/actualiza la suscripcion y refresca.
   4. Veras "KodexDev-SOCKS" dentro del mismo perfil, junto a
      los proxies generados; no necesitas un enlace separado.

 Si Hiddify app usa JSON (HiddifyNext), el nodo se inserta en
 Select/Auto. En v2rayNG/navegador se inserta como linea socks://.

 Para ocultar Kodex a un usuario concreto (sin reiniciar):
   sudo $PY $PANEL_PY extra-hide --user NOMBRE_O_UUID
   sudo $PY $PANEL_PY extra-hidden
   sudo $PY $PANEL_PY extra-unhide --user NOMBRE_O_UUID
============================================================
EOF
