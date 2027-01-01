#!/usr/bin/env bash
# =============================================================================
# SocksDeck - SOCKS nativo por-usuario (uuid:h) + cuenta estatica JoelDLC
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/finalize-native-socks.sh | sudo bash
#
# Hace, en orden:
#   1. Actualiza socks_panel.py y el inyector SOCKS desde el repo.
#   2. Sincroniza los usuarios del panel -> socks5_native_users.txt (uuid:h).
#   3. Asegura la cuenta estatica JoelDLC.
#   4. Inyecta el inbound SOCKS (estaticas + uuid:h) en xray.json.
#   5. Abre firewall 10808 y reinicia hiddify-xray.
#   6. Reinicia hiddify-panel para limpiar cache de suscripcion.
#   7. Verifica auth SOCKS y ejecuta check-sub.sh (lista nodos por usuario).
# =============================================================================
set -u
HD=/opt/hiddify-manager
PY="$HD/.venv313/bin/python"; [ -x "$PY" ] || PY="$(command -v python3)"
RAW="https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main"
SP="$HD/scripts/common/socks_panel.py"
INJ="$HD/scripts/common/socks5_xray_inject.py"
USERS_F="$HD/socks5_users.txt"
PORT_F="$HD/socks5_port.conf"
PORT=10808

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta con sudo."; exit 77; }
mkdir -p "$HD/scripts/common"

echo "== 1/7 Actualizando cliente e inyector =="
curl -fsSL --retry 3 "$RAW/scripts/common/socks_panel.py" -o "$SP"
curl -fsSL --retry 3 "$RAW/scripts/common/socks5_xray_inject.py" -o "$INJ"
chmod 0644 "$SP" "$INJ"

echo "== 2/7 Sincronizando usuarios del panel (uuid:h) =="
"$PY" "$SP" sync-socks-users || echo "  [!] sync-socks-users aviso (¿panel API?); se continua."

echo "== 3/7 Asegurando cuenta estatica (clave local, no incluida en el repo) =="
[ -f "$USERS_F" ] || : > "$USERS_F"
STATIC_USER="${SOCKS_USER:-JoelDLC}"
STATIC_PASS="${SOCKS_PASS:-}"
if [ -z "$STATIC_PASS" ]; then
  STATIC_PASS="$(awk -F: -v u="$STATIC_USER" '$1 == u {print $2; exit}' "$USERS_F" 2>/dev/null)"
fi
if [ -z "$STATIC_PASS" ]; then
  STATIC_PASS="SD$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
fi
if ! grep -q "^${STATIC_USER}:" "$USERS_F"; then
  printf '%s:%s:2099-12-31\n' "$STATIC_USER" "$STATIC_PASS" >> "$USERS_F"
  echo "  cuenta $STATIC_USER anadida a socks5_users.txt"
fi
chmod 0600 "$USERS_F" 2>/dev/null || true
echo "$PORT" > "$PORT_F"

echo "== 4/7 Inyectando inbound SOCKS en xray.json =="
"$PY" "$INJ" || echo "  [!] inyector aviso; xray.json puede aun no existir."

echo "== 5/7 Firewall + reinicio Xray =="
if command -v iptables >/dev/null 2>&1; then
  iptables -C INPUT -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null || true
  iptables -C INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p udp --dport "$PORT" -j ACCEPT 2>/dev/null || true
  command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
fi
systemctl restart hiddify-xray 2>/dev/null || systemctl restart xray 2>/dev/null || true
sleep 7

echo "== 6/7 Reiniciando panel (limpia cache de suscripcion) =="
systemctl restart hiddify-panel 2>/dev/null || true
sleep 8

echo "== 7/7 Verificacion SOCKS local =="
SOCKS_PORT="$PORT" SOCKS_USER="$STATIC_USER" SOCKS_PASS="$STATIC_PASS" "$PY" - <<'PYTEST'
import os, socket, struct, sys
port=int(os.environ["SOCKS_PORT"]); user=os.environ["SOCKS_USER"].encode(); pw=os.environ["SOCKS_PASS"].encode()
s=socket.socket(); s.settimeout(8)
try:
    s.connect(("127.0.0.1", port)); s.sendall(b"\x05\x01\x02")
    assert s.recv(2)[1]==2
    s.sendall(b"\x01"+bytes([len(user)])+user+bytes([len(pw)])+pw)
    assert s.recv(2)[1]==0
    h=b"api.ipify.org"
    s.sendall(b"\x05\x01\x00\x03"+bytes([len(h)])+h+struct.pack(">H",80))
    assert s.recv(4)[1]==0
    s.sendall(b"GET / HTTP/1.0\r\nHost: api.ipify.org\r\n\r\n")
    d=b""
    try:
        while len(d)<2048:
            c=s.recv(1024)
            if not c: break
            d+=c
    except socket.timeout: pass
    print("  [OK] SOCKS JoelDLC funciona. IP salida:", d.split(b"\r\n\r\n",1)[-1].decode(errors="replace").strip())
except Exception as e:
    print("  [XX] SOCKS test:", type(e).__name__, e)
PYTEST

echo
echo "== Suscripciones por usuario (check-sub) =="
curl -fsSL --retry 2 "$RAW/deploy/socks5/check-sub.sh" -o /tmp/check-sub.sh && bash /tmp/check-sub.sh || true

echo
echo "Listo. En Hiddify refresca la suscripcion de CADA usuario (o vuelve a copiar su enlace)."
echo "El nodo SOCKS de cada usuario usa su UUID con password 'h'; JoelDLC sigue como cuenta fija."
