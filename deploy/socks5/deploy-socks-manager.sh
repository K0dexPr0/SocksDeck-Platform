#!/bin/bash
# =============================================================================
# SocksDeck - Despliegue del Gestor de Usuarios SOCKS/Panel (NATIVO Hiddify)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/deploy-socks-manager.sh | sudo bash
#
# Instala un menu whiptail que crea/edita/elimina usuarios a traves de la API
# oficial de Hiddify Panel (los usuarios aparecen en la web y el panel les mide
# trafico/caducidad). No inyecta configs paralelas en xray.json.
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

# ── Retirar el sistema SOCKS inyectado legado (v1) ────────────────────────────
# La version anterior inyectaba un inbound socks5-direct-in directamente en
# xray.json mediante un bloque en pre-start.sh + un cron. Eso creaba un SOCKS
# "paralelo" invisible para el Panel y podia chocar por el puerto 10808 con el
# Custom Proxy nativo del Panel. Se desactiva de forma segura (con backup),
# conservando socks5_users.txt y el inyector como respaldo.
cleanup_legacy_injector() {
  local pre="$HIDDIFY_DIR/services/xray/pre-start.sh"
  if [ -f "$pre" ] && grep -q "CUSTOM_SOCKS5_INJECT_START" "$pre"; then
    cp -a "$pre" "${pre}.bak-socksdeck-legacy" 2>/dev/null || true
    PYBIN="$(command -v python3 || echo /opt/hiddify-manager/.venv313/bin/python)"
    "$PYBIN" - "$pre" <<'PYCLEAN'
import re, sys, pathlib
p = pathlib.Path(sys.argv[1])
s = p.read_text(encoding="utf-8", errors="replace")
s2 = re.sub(r"\n?# CUSTOM_SOCKS5_INJECT_START.*?# CUSTOM_SOCKS5_INJECT_END\n?",
            "\n", s, flags=re.S)
p.write_text(s2, encoding="utf-8")
print("legacy pre-start hook removido")
PYCLEAN
  fi
  if [ -f /etc/cron.d/socks5-expiration ]; then
    rm -f /etc/cron.d/socks5-expiration
    echo "cron legado socks5-expiration removido"
  fi
}
cleanup_legacy_injector

export DEBIAN_FRONTEND=noninteractive
command -v whiptail >/dev/null 2>&1 || { apt-get update -qq || true; apt-get install -y -qq whiptail || true; }
command -v curl >/dev/null 2>&1 || apt-get install -y -qq curl || true
# qrencode: codigos QR de los proxies SOCKS en el menu (Hiddify ya lo suele traer).
command -v qrencode >/dev/null 2>&1 || apt-get install -y -qq qrencode || true

mkdir -p "$HIDDIFY_DIR/scripts/common"

install_file() {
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

info "Instalando gestor nativo de panel..."
install_file "scripts/socks-manager.sh" || exit 1
install_file "scripts/common/socks_panel.py" || exit 1
chmod 0755 "$HIDDIFY_DIR/scripts/socks-manager.sh"
chmod 0644 "$HIDDIFY_DIR/scripts/common/socks_panel.py"

# Symlink global
ln -sf "$HIDDIFY_DIR/scripts/socks-manager.sh" /usr/local/bin/socks-manager
chmod 0755 /usr/local/bin/socks-manager
ok "Comando global: socks-manager"

# Entrada en menu.sh (idempotente, via Python)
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
           '        socks "SOCKS5 / Usuarios (SocksDeck)"\n')
if opt_anchor in s and '"socks"' not in s:
    s = s.replace(opt_anchor, opt_add, 1)
case_anchor = '    "status")\n'
case_block = (
    '    "socks")\n'
    '        if [ -x /usr/local/bin/socks-manager ]; then /usr/local/bin/socks-manager;\n'
    '        elif [ -f /opt/hiddify-manager/scripts/socks-manager.sh ]; then bash /opt/hiddify-manager/scripts/socks-manager.sh; fi\n'
    '        NEED_KEY=0\n'
    '        ;;\n'
    '    "status")\n'
)
if case_anchor in s and '"socks")' not in s:
    s = s.replace(case_anchor, case_block, 1)
p.write_text(s, encoding="utf-8")
print("menu patched")
PYMENU
  if bash -n "$MENU" 2>/dev/null; then ok "Entrada anadida a menu.sh"; else err "menu.sh sintaxis rara; revisa backup .bak-socksdeck"; fi
else
  ok "menu.sh ya contiene la entrada (o no existe)"
fi

# ── Parche persistente del validador SOCKS del Panel (Tarea A) ────────────────
# Instala el parche y un cron que lo re-aplica si una actualizacion pip del panel
# reemplaza custom_proxy_validate.py. El wrapper reinicia el panel solo si cambia.
fetch_to() { # $1 = rel en repo, $2 = ruta absoluta destino
  local rel="$1" dest="$2"
  mkdir -p "$(dirname "$dest")"
  if [ -n "$LOCAL_ROOT" ] && [ -f "$LOCAL_ROOT/$rel" ]; then
    cp -a "$LOCAL_ROOT/$rel" "$dest"
  else
    curl -fsSL --retry 3 --connect-timeout 20 "$FILES_BASE/$rel" -o "$dest"
  fi
}

PATCH_PY_DST="$HIDDIFY_DIR/scripts/common/patch_panel_socks.py"
PATCH_SH_DST="$HIDDIFY_DIR/scripts/common/socks-panel-patch.sh"
if fetch_to "deploy/socks5/patch_panel_socks.py" "$PATCH_PY_DST" \
   && fetch_to "deploy/socks5/patch-panel-socks.sh" "$PATCH_SH_DST"; then
  chmod 0644 "$PATCH_PY_DST"; chmod 0755 "$PATCH_SH_DST"
  # Ejecutar una vez (parchea y reinicia panel solo si hace falta)
  "$PATCH_SH_DST" || true
  # Auto-reparacion horaria tras actualizar Hiddify Panel
  cat > /etc/cron.d/socks-panel-patch <<'CRON'
# SocksDeck: re-aplica el parche del validador SOCKS si una actualizacion del panel lo revierte
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
23 * * * * root /opt/hiddify-manager/scripts/common/socks-panel-patch.sh >> /opt/hiddify-manager/data/log/socks-panel-patch.log 2>&1
CRON
  chmod 0644 /etc/cron.d/socks-panel-patch
  ok "Parche del validador SOCKS instalado + auto-reparacion horaria"
else
  err "No se pudieron instalar los archivos del parche del validador"
fi

# Reparador HAProxy/Debian (lo usa el menu: opcion 16 Certificados/HAProxy)
if fetch_to "scripts/fixes/fix-haproxy-debian.sh" "$HIDDIFY_DIR/scripts/common/fix-haproxy-debian.sh"; then
  chmod 0755 "$HIDDIFY_DIR/scripts/common/fix-haproxy-debian.sh"
  ok "Reparador HAProxy/Debian instalado (menu opcion 16)"
else
  err "No se pudo instalar scripts/fixes/fix-haproxy-debian.sh"
fi

# ── Selector de login SSH (banner KodexDev + SocksDeck/Hiddify/Shell) ─────────
LOGIN_SH="$HIDDIFY_DIR/scripts/socksdeck-login.sh"
if install_file "scripts/socksdeck-login.sh" "$LOGIN_SH"; then
  chmod 0755 "$LOGIN_SH"
  # Comando global para relanzar el selector cuando se quiera.
  cat > /usr/local/bin/socksdeck-login <<'EOF'
#!/usr/bin/env bash
exec env -u SOCKSDECK_LOGIN_CHOOSER_DONE SOCKSDECK_FORCE_LOGIN=1 \
  bash /opt/hiddify-manager/scripts/socksdeck-login.sh
EOF
  chmod 0755 /usr/local/bin/socksdeck-login
  ok "Selector de login instalado: $LOGIN_SH (comando: socksdeck-login)"

  # Hiddify anade una linea desnuda `hiddify` (o `socksdeck`) a ~/.bashrc que
  # lanza su menu al entrar. La comentamos para que NO entre solo a Hiddify;
  # nuestro bloque llama al selector (que a su vez ofrece Hiddify).
  patch_bashrc() {
    local rc="$1"
    [ -f "$rc" ] || return 0
    cp -a "$rc" "${rc}.bak-socksdeck-login" 2>/dev/null || true
    sed -i -E \
      -e 's|^([[:space:]]*)(hiddify|socksdeck|socks-manager)([[:space:]]*)$|\1# \2  # deshabilitado por SocksDeck login chooser|' \
      -e 's|^([[:space:]]*)(/[^[:space:]]*/)?(hiddify|socksdeck)([[:space:]]*)$|\1# \2\3  # deshabilitado por SocksDeck login|' \
      -e 's|^([[:space:]]*)(bash[[:space:]]+)?/opt/(hiddify|socksdeck)-manager/(scripts/)?menu\.sh([[:space:]]*)$|\1# menu.sh auto  # deshabilitado por SocksDeck|' \
      "$rc"
    if ! grep -q "SocksDeck login chooser" "$rc" 2>/dev/null; then
      {
        echo ""
        echo "# >>> SocksDeck login chooser >>>"
        echo "[ -r $LOGIN_SH ] && . $LOGIN_SH"
        echo "# <<< SocksDeck login chooser <<<"
      } >> "$rc"
    fi
  }
  patch_bashrc /root/.bashrc
  for home in /home/*; do
    [ -d "$home" ] && patch_bashrc "$home/.bashrc"
  done
  ok "~/.bashrc configurado: al entrar por SSH veras el banner y el selector."

  # Cron: desactiva proxies SOCKS con caducidad vencida (meta local).
  CRON_PROXY=/etc/cron.d/socksdeck-proxy-expiry
  cat > "$CRON_PROXY" <<'CRONPX'
# SocksDeck: desactiva proxies SOCKS KodexDev cuya caducidad (meta) vencio.
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
17 * * * * root /opt/hiddify-manager/.venv313/bin/python /opt/hiddify-manager/scripts/common/socks_panel.py kodex-reconcile >> /opt/hiddify-manager/data/log/socksdeck-proxy-expiry.log 2>&1
CRONPX
  chmod 0644 "$CRON_PROXY"
  ok "Cron de caducidad de proxies instalado ($CRON_PROXY)."
else
  err "No se pudo instalar scripts/socksdeck-login.sh"
fi

# ── Memoria / swap para VPS de RAM baja (0.4-1 GB) ───────────────────────────
MEM_SH="$HIDDIFY_DIR/scripts/optimize-memory.sh"
if install_file "scripts/optimize-memory.sh" "$MEM_SH"; then
  chmod 0755 "$MEM_SH"
  info "Aplicando optimizacion de memoria (swap 2 GB, swappiness=10)..."
  bash "$MEM_SH" 2048 >/tmp/socksdeck-memory.log 2>&1 \
    && ok "Memoria optimizada (detalle: /tmp/socksdeck-memory.log)" \
    || warn "No se pudo optimizar memoria automaticamente; ejecuta: sudo bash $MEM_SH"
else
  warn "No se pudo instalar optimize-memory.sh"
fi

# Verificacion de conexion con la API del panel (solo lectura)
PYBIN="$(command -v python3 || echo /opt/hiddify-manager/.venv313/bin/python)"
if "$PYBIN" "$HIDDIFY_DIR/scripts/common/socks_panel.py" health >/tmp/socksdeck-health 2>&1; then
  ok "API del panel: $(cat /tmp/socksdeck-health)"
else
  err "No se pudo verificar la API del panel (el gestor intentara autodescubrir credenciales)."
  sed 's/^/    /' /tmp/socksdeck-health 2>/dev/null | head -n 6
fi
rm -f /tmp/socksdeck-health

echo
ok "Despliegue completado."
echo "  Gestion:  sudo socks-manager   (o la opcion SOCKS5 del menu de Hiddify)"
echo "  Los usuarios se crean en el Panel: aparecen en la web y con trafico/caducidad."
echo "  Exportar: opcion 6 -> /root/socks_panel_users.csv"
