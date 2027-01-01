#!/usr/bin/env bash
# =============================================================================
# SocksDeck - Reparacion del proxy SOCKS5 KodexDev (listener + credenciales)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/repair-socks.sh | sudo bash
#
# Que hace (idempotente):
#   1. Escribe la cuenta estatica SOCKS (usuario y clave locales) y el puerto.
#   2. Instala el inyector socks5_xray_inject.py (si no existe).
#   3. Agrega un hook PERSISTENTE en services/xray/pre-start.sh que re-inyecta el
#      inbound SOCKS5 en el xray.json generado ANTES de arrancar Xray (sobrevive
#      a `hiddify apply`, que regenera xray.json), y re-afirma el firewall.
#   4. Inyecta ya, abre el puerto (TCP/UDP), persiste iptables y reinicia Xray.
#   5. Prueba autenticacion SOCKS5 + salida a Internet y muestra el enlace/QR.
#
# Variables opcionales:
#   SOCKS_PORT=10808 SOCKS_USER=JoelDLC SOCKS_PASS='TU_CLAVE' \
#   SOCKS_EXPIRY=2099-12-31 bash repair-socks.sh
#   Si no se define SOCKS_PASS, se reutiliza la clave existente o se genera una.
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
PORT="${SOCKS_PORT:-10808}"
USER="${SOCKS_USER:-JoelDLC}"
PASS="${SOCKS_PASS:-}"
EXPIRY="${SOCKS_EXPIRY:-2099-12-31}"
RAW="https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main"

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_C=$'\033[36m'; C_0=$'\033[0m'
ok()   { echo "${C_G}[OK]${C_0} $*"; }
info() { echo "${C_C}[..]${C_0} $*"; }
warn() { echo "${C_Y}[!]${C_0} $*"; }
err()  { echo "${C_R}[XX]${C_0} $*" >&2; }

[ "$(id -u)" -eq 0 ] || { err "Ejecuta como root (sudo)."; exit 77; }
[ -d "$HIDDIFY_DIR" ] || { err "No existe $HIDDIFY_DIR. Instala primero SocksDeck/Hiddify."; exit 1; }

PY="$HIDDIFY_DIR/.venv313/bin/python"; [ -x "$PY" ] || PY="$(command -v python3 || echo python3)"

USERS_F="$HIDDIFY_DIR/socks5_users.txt"
PORT_F="$HIDDIFY_DIR/socks5_port.conf"
INJ="$HIDDIFY_DIR/scripts/common/socks5_xray_inject.py"
PRE="$HIDDIFY_DIR/services/xray/pre-start.sh"

mkdir -p "$HIDDIFY_DIR/scripts/common"

# No guardamos claves en el repo: reutiliza la cuenta del VPS o genera una.
if [ -z "$PASS" ] && [ -f "$USERS_F" ]; then
  PASS="$(awk -F: -v u="$USER" '$1 == u {print $2; exit}' "$USERS_F" 2>/dev/null)"
fi
if [ -z "$PASS" ]; then
  if command -v openssl >/dev/null 2>&1; then
    PASS="SD$(openssl rand -hex 12)"
  else
    PASS="SD$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
  fi
fi

# ── 1. Cuenta y puerto ───────────────────────────────────────────────────────
info "Configurando cuenta SOCKS estatica en puerto $PORT ..."
# Conservar otras lineas de usuarios y reemplazar la de este usuario.
if [ -f "$USERS_F" ]; then
  grep -vE "^${USER//./\\.}:" "$USERS_F" > "${USERS_F}.tmp" 2>/dev/null || true
  mv "${USERS_F}.tmp" "$USERS_F"
fi
echo "${USER}:${PASS}:${EXPIRY}" >> "$USERS_F"
chmod 0600 "$USERS_F" 2>/dev/null || true
echo "$PORT" > "$PORT_F"
ok "Cuenta ${USER} (expira ${EXPIRY}) y puerto ${PORT} guardados."

# ── 2. Inyector (siempre la version reciente; es idempotente) ───────────────
info "Actualizando inyector SOCKS ..."
curl -fsSL --retry 3 --connect-timeout 20 "$RAW/scripts/common/socks5_xray_inject.py" -o "$INJ" \
  || { [ -f "$INJ" ] && warn "No se pudo actualizar; se usa el inyector existente." \
       || { err "No se pudo descargar socks5_xray_inject.py"; exit 1; }; }
chmod 0644 "$INJ"
ok "Inyector presente: $INJ"

# ── 3. Hook persistente en pre-start.sh ─────────────────────────────────────
[ -f "$PRE" ] || { printf '#!/bin/bash\n' > "$PRE"; chmod +x "$PRE"; }
# Retirar bloque LEGADO (marcador antiguo) si existiera, para evitar duplicados.
if grep -q "CUSTOM_SOCKS5_INJECT_START" "$PRE"; then
  cp -a "$PRE" "${PRE}.bak-repair" 2>/dev/null || true
  "$PY" - "$PRE" <<'PYCLEAN'
import re, sys, pathlib
p = pathlib.Path(sys.argv[1]); s = p.read_text(encoding="utf-8", errors="replace")
s = re.sub(r"\n?# CUSTOM_SOCKS5_INJECT_START.*?# CUSTOM_SOCKS5_INJECT_END\n?", "\n", s, flags=re.S)
p.write_text(s, encoding="utf-8")
PYCLEAN
fi
# Agregar el bloque NUEVO solo si no esta.
if ! grep -q "SOCKSDECK_STATIC_INJECT_START" "$PRE"; then
  cat >> "$PRE" <<'HOOK'

# >>> SOCKSDECK_STATIC_INJECT_START >>>
# Inbound SOCKS5 estatico de SocksDeck/KodexDev (inyectado antes de arrancar Xray).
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
  ok "Hook persistente instalado en pre-start.sh"
else
  ok "Hook persistente ya existia."
fi

# ── 4. Inyectar ahora + firewall + reiniciar Xray ────────────────────────────
info "Inyectando inbound en xray.json ..."
"$PY" "$INJ" || warn "El inyector reporto un aviso (puede que xray.json aun no exista)."

if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || true
  iptables -C INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport "$PORT" -j ACCEPT 2>/dev/null || true
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  elif command -v iptables-save >/dev/null 2>&1 && [ -d /etc/iptables ]; then
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  fi
  ok "Firewall TCP/UDP $PORT abierto y persistido."
fi

info "Reiniciando hiddify-xray ..."
systemctl restart hiddify-xray 2>/dev/null || systemctl restart xray 2>/dev/null || warn "No se pudo reiniciar xray por systemd."
sleep 6

# ── 5. Verificacion local SOCKS5 ─────────────────────────────────────────────
echo
info "Escucha en el puerto:"
ss -tlnp 2>/dev/null | grep ":$PORT" | sed 's/^/    /' || warn "Nada escuchando en $PORT aun."

echo
info "Prueba SOCKS5 (auth + salida) ..."
SOCKS_PORT="$PORT" SOCKS_USER="$USER" SOCKS_PASS="$PASS" "$PY" - <<'PYTEST'
import os, socket, struct, sys
port=int(os.environ["SOCKS_PORT"]); user=os.environ["SOCKS_USER"]; pw=os.environ["SOCKS_PASS"]
s=socket.socket(); s.settimeout(10)
try:
    s.connect(("127.0.0.1", port))
    s.sendall(b"\x05\x01\x02")
    if s.recv(2)[1] != 2:
        print("    [XX] El servidor no ofrece user/pass"); sys.exit(1)
    ub,pb=user.encode(),pw.encode()
    s.sendall(b"\x01"+bytes([len(ub)])+ub+bytes([len(pb)])+pb)
    if s.recv(2)[1] != 0:
        print("    [XX] Auth rechazada"); sys.exit(1)
    h=b"api.ipify.org"
    s.sendall(b"\x05\x01\x00\x03"+bytes([len(h)])+h+struct.pack(">H",80))
    if s.recv(4)[1] != 0:
        print("    [XX] CONNECT rechazado"); sys.exit(1)
    s.sendall(b"GET / HTTP/1.0\r\nHost: api.ipify.org\r\n\r\n")
    data=b""
    try:
        while len(data)<4096:
            c=s.recv(2048)
            if not c: break
            data+=c
    except socket.timeout:
        pass
    ip=data.split(b"\r\n\r\n",1)[-1].decode(errors="replace").strip()
    print(f"    [OK] SOCKS5 funciona. IP de salida: {ip}")
except Exception as e:
    print(f"    [XX] {type(e).__name__}: {e}")
    sys.exit(1)
PYTEST
RC_TEST=$?

PUBIP="$(curl -4 -fsS --max-time 8 https://api.ipify.org 2>/dev/null || echo "207.246.117.82")"
USERINFO_B64="$(printf '%s:%s' "$USER" "$PASS" | base64 -w0 2>/dev/null)"
# Formato OFICIAL Hiddify para socks:// (user:pass CRUDOS, igual que final_link_maker).
LINK_STD="socks://${USER}:${PASS}@${PUBIP}:${PORT}#KodexDev-SOCKS-${PORT}"
# Variante v2ray/NekoBox (userinfo Base64) y esquema socks5 para apps que lo pidan.
LINK_B64="socks://${USERINFO_B64}@${PUBIP}:${PORT}#KodexDev-SOCKS-${PORT}"
LINK5="socks5://${USER}:${PASS}@${PUBIP}:${PORT}#KodexDev-SOCKS-${PORT}"

# ── 6. Suscripcion minima de UN nodo (independiente de los 300 del panel) ────
SUB_DIR="/opt/socksdeck-sub"
SUB_PORT="${SUB_PORT:-8880}"
mkdir -p "$SUB_DIR"
if [ -f "$SUB_DIR/token" ]; then TOKEN="$(cat "$SUB_DIR/token")"; else
  TOKEN="$(head -c18 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c16)"
  echo "$TOKEN" > "$SUB_DIR/token"; chmod 600 "$SUB_DIR/token"
fi
# El archivo de suscripcion es base64 de la lista de enlaces (una linea).
printf '%s\n' "$LINK_STD" | base64 -w0 > "$SUB_DIR/$TOKEN"
chmod 644 "$SUB_DIR/$TOKEN"

cat > /etc/systemd/system/socksdeck-sub.service <<UNIT
[Unit]
Description=SocksDeck minimal one-node subscription server
After=network.target

[Service]
WorkingDirectory=$SUB_DIR
ExecStart=/usr/bin/python3 -m http.server $SUB_PORT --bind 0.0.0.0
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload 2>/dev/null || true
systemctl enable --now socksdeck-sub.service 2>/dev/null || systemctl restart socksdeck-sub.service 2>/dev/null || true
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$SUB_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$SUB_PORT" -j ACCEPT 2>/dev/null || true
  command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
fi
SUB_URL="http://${PUBIP}:${SUB_PORT}/${TOKEN}"

echo
echo "============================================================"
echo "  SUSCRIPCION LIMPIA (solo tu proxy; anade esta URL en la app):"
echo "    $SUB_URL"
echo
echo "  ENLACES SOCKS directos:"
echo "    $LINK_STD   (formato Hiddify)"
echo "    $LINK_B64   (formato v2ray/NekoBox)"
echo "    $LINK5      (esquema socks5)"
echo
echo "  Config manual:  SOCKS5  $PUBIP  $PORT   $USER / $PASS"
if command -v qrencode >/dev/null 2>&1; then
  echo
  echo "  QR de la SUSCRIPCION (escanear para anadir el perfil):"
  qrencode -t UTF8 -m 2 "$SUB_URL"
  echo
  echo "  QR del enlace SOCKS directo:"
  qrencode -t UTF8 -m 2 "$LINK_STD"
fi
echo "============================================================"
[ "$RC_TEST" -eq 0 ] && ok "Listener SOCKS verificado." || warn "Listener no verificado: journalctl -u hiddify-xray -n 40 --no-pager"
ok "Suscripcion de un nodo servida en el puerto $SUB_PORT (servicio socksdeck-sub)."
exit 0
