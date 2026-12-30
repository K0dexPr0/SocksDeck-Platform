#!/bin/bash
# =============================================================================
# SocksDeck SOCKS5 Manager - Despliegue idempotente sobre Hiddify Manager
#
# En el VPS (como root):
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/deploy-socks-manager.sh | sudo bash
#
# Que hace:
#   - Instala scripts/socks-manager.sh + inyector Python + cron horario
#   - Anade el hook CUSTOM_SOCKS5_INJECT a services/xray/pre-start.sh
#   - Anade la entrada "SOCKS5 Manager" al menu whiptail (si no existe)
#   - Crea /usr/local/bin/socks-manager
#   - Crea /etc/cron.d/socks5-expiration
# No reinicia Xray si no hay usuarios/cambios; usa el menu (opcion 9) para aplicar.
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
FILES_BASE="${FILES_BASE:-https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /tmp)"
LOCAL_ROOT=""
if [ -f "$SCRIPT_DIR/../../scripts/socks-manager.sh" ]; then
  LOCAL_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
fi

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_0=$'\033[0m'
ok()   { echo "${C_G}[OK]${C_0} $*"; }
info() { echo "${C_Y}[..]${C_0} $*"; }
err()  { echo "${C_R}[XX]${C_0} $*" >&2; }

[ "$(id -u)" -eq 0 ] || { err "Ejecuta como root (sudo)."; exit 77; }

if [ ! -d "$HIDDIFY_DIR" ]; then
  err "No existe $HIDDIFY_DIR. Instala primero Hiddify/SocksDeck y vuelve a ejecutar este despliegue."
  exit 1
fi

# Dependencias minimas
export DEBIAN_FRONTEND=noninteractive
command -v whiptail >/dev/null 2>&1 || { apt-get update -qq || true; apt-get install -y -qq whiptail || true; }
command -v curl >/dev/null 2>&1 || apt-get install -y -qq curl || true
command -v cron >/dev/null 2>&1 || apt-get install -y -qq cron || true
systemctl enable --now cron >/dev/null 2>&1 || systemctl enable --now crond >/dev/null 2>&1 || true

mkdir -p "$HIDDIFY_DIR/scripts/common" "$HIDDIFY_DIR/data/log"

install_file() { # $1 = ruta relativa dentro del repo
  local rel="$1"
  local dst="$HIDDIFY_DIR/$rel"
  mkdir -p "$(dirname "$dst")"
  if [ -n "$LOCAL_ROOT" ] && [ -f "$LOCAL_ROOT/$rel" ]; then
    cp -a "$LOCAL_ROOT/$rel" "$dst"
    ok "copiado (local) $rel"
  else
    curl -fsSL --retry 3 --connect-timeout 20 "$FILES_BASE/$rel" -o "$dst" \
      && ok "descargado $rel" || { err "no se pudo descargar $FILES_BASE/$rel"; return 1; }
  fi
}

info "Instalando componentes..."
install_file "scripts/socks-manager.sh" || exit 1
install_file "scripts/common/socks5_xray_inject.py" || exit 1
install_file "scripts/common/socks5-cron.sh" || exit 1
chmod 0755 "$HIDDIFY_DIR/scripts/socks-manager.sh" "$HIDDIFY_DIR/scripts/common/socks5-cron.sh"
chmod 0644 "$HIDDIFY_DIR/scripts/common/socks5_xray_inject.py"

# Datos por defecto (no se sobrescriben)
[ -f "$HIDDIFY_DIR/socks5_port.conf" ] || echo "10808" > "$HIDDIFY_DIR/socks5_port.conf"
if [ ! -f "$HIDDIFY_DIR/socks5_users.txt" ]; then
  cat > "$HIDDIFY_DIR/socks5_users.txt" <<'USERS'
# SocksDeck SOCKS5 users - formato: usuario:contrasena:AAAA-MM-DD|ilimitado
# Gestiona con: sudo socks-manager
USERS
  chmod 600 "$HIDDIFY_DIR/socks5_users.txt"
fi

# ── Hook en pre-start.sh (idempotente) ───────────────────────────────────────
PRE="$HIDDIFY_DIR/services/xray/pre-start.sh"
if [ -f "$PRE" ] && ! grep -q "CUSTOM_SOCKS5_INJECT_START" "$PRE"; then
  cp -a "$PRE" "${PRE}.bak-socksdeck" 2>/dev/null || true
  cat >> "$PRE" <<'HOOK'

# CUSTOM_SOCKS5_INJECT_START
# Inyecta el inbound SOCKS5 directo multi-usuario (0.0.0.0) antes de arrancar Xray.
SOCKS5_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
SOCKS5_INJECTOR="$SOCKS5_SELF_DIR/../../scripts/common/socks5_xray_inject.py"
if [ -f "$SOCKS5_INJECTOR" ]; then
  if [ -x /opt/hiddify-manager/.venv313/bin/python ]; then
    /opt/hiddify-manager/.venv313/bin/python "$SOCKS5_INJECTOR" >/dev/null 2>&1 || true
  else
    python3 "$SOCKS5_INJECTOR" >/dev/null 2>&1 || true
  fi
fi
# CUSTOM_SOCKS5_INJECT_END
HOOK
  ok "Hook anadido a services/xray/pre-start.sh"
else
  ok "Hook pre-start ya presente (o no existe pre-start.sh)"
fi

# ── Entrada en menu.sh (idempotente, via Python) ──────────────────────────────
MENU="$HIDDIFY_DIR/scripts/menu.sh"
if [ -f "$MENU" ] && ! grep -q "socks-manager" "$MENU"; then
  cp -a "$MENU" "${MENU}.bak-socksdeck" 2>/dev/null || true
  PYBIN="$(command -v python3 || echo /opt/hiddify-manager/.venv313/bin/python)"
  "$PYBIN" - "$MENU" <<'PYMENU'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
s = p.read_text(encoding="utf-8", errors="replace")

opt_anchor = '        admin "Show admin link"\n'
opt_add = ('        admin "Show admin link"\n'
           '        socks "SOCKS5 Manager (multi-user + expiry)"\n')
if opt_anchor in s and '"socks"' not in s:
    s = s.replace(opt_anchor, opt_add, 1)

case_anchor = '    "status")\n'
case_block = (
    '    "socks")\n'
    '        if [ -x /usr/local/bin/socks-manager ]; then\n'
    '            /usr/local/bin/socks-manager\n'
    '        elif [ -f /opt/hiddify-manager/scripts/socks-manager.sh ]; then\n'
    '            bash /opt/hiddify-manager/scripts/socks-manager.sh\n'
    '        fi\n'
    '        NEED_KEY=0\n'
    '        ;;\n'
    '    "status")\n'
)
if case_anchor in s and '"socks")' not in s:
    s = s.replace(case_anchor, case_block, 1)

p.write_text(s, encoding="utf-8")
print("menu patched")
PYMENU
  if bash -n "$MENU" 2>/dev/null; then ok "Entrada SOCKS5 anadida a menu.sh"; else err "menu.sh quedo con sintaxis rara; revisa ${MENU}.bak-socksdeck"; fi
else
  ok "menu.sh ya contiene la entrada (o no existe)"
fi

# ── Symlink global ────────────────────────────────────────────────────────────
ln -sf "$HIDDIFY_DIR/scripts/socks-manager.sh" /usr/local/bin/socks-manager
chmod 0755 /usr/local/bin/socks-manager
ok "Comando global: socks-manager"

# ── Cron de expiracion ────────────────────────────────────────────────────────
cat > /etc/cron.d/socks5-expiration <<'CRON'
# SocksDeck SOCKS5: expiracion horaria y reinicio de hiddify-xray si cambian cuentas
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
7 * * * * root /opt/hiddify-manager/scripts/common/socks5-cron.sh
CRON
chmod 0644 /etc/cron.d/socks5-expiration
ok "Cron /etc/cron.d/socks5-expiration instalado (minuto 7 de cada hora)"

# ── Primera pasada del inyector (no reinicia si no hay cambios) ───────────────
PYBIN="$(command -v python3 || echo /opt/hiddify-manager/.venv313/bin/python)"
"$PYBIN" "$HIDDIFY_DIR/scripts/common/socks5_xray_inject.py" --check 2>/dev/null || true

echo
ok "Despliegue completado."
echo "  Gestion interactiva : sudo socks-manager"
echo "  Archivo de usuarios : $HIDDIFY_DIR/socks5_users.txt"
echo "  Puerto por defecto  : $(cat "$HIDDIFY_DIR/socks5_port.conf")"
echo "  Exportar activos     : opcion 6 del menu -> /root/proxies_socks5_export.txt"
echo
echo "Para aplicar el primer usuario: abre 'socks-manager', agrega una cuenta y elige"
echo "'Si' para aplicar+reiniciar Xray (o usa la opcion 9 del menu)."
