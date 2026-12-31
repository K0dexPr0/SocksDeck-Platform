#!/usr/bin/env bash
# =============================================================================
# SocksDeck / Hiddify Manager — Fix HAProxy en Debian 13 (trixie)
#
# Problema: el instalador de Hiddify escribe el repo de HAProxy con ruta
#   performance/ubuntu/ha34 <codename>
# incluso en Debian. Para Debian 13 (trixie) esa ruta no existe (404) y el
# paquete haproxy-awslc no se instala; por eso hiddify-haproxy no arranca y
# el panel (publicado por 80/443) no abre.
#
# Solucion: usar la ruta performance/debian/ha34 (existe para trixie),
# instalar haproxy-awslc, validar la config generada y reiniciar el servicio.
#
# Uso:
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/scripts/fixes/fix-haproxy-debian.sh | sudo bash
# =============================================================================
set -u

# --preinstall: solo prepara el repo e instala el paquete HAProxy ANTES de que
# el instalador de Hiddify ejecute su paso de servicios. En este modo no exige
# que exista haproxy.cfg ni reinicia el servicio de Hiddify.
PREINSTALL=0
for arg in "$@"; do
  [ "$arg" = "--preinstall" ] && PREINSTALL=1
done

INSTALL_DIR="/opt/hiddify-manager"
HAP_INSTALL="${INSTALL_DIR}/services/haproxy/install.sh"
HAP_CFG="${INSTALL_DIR}/generated/haproxy.cfg"
UNIT="hiddify-haproxy"

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_B=$'\033[1m'; C_0=$'\033[0m'
ok()   { printf '%s[OK]%s %s\n' "$C_G" "$C_0" "$*"; }
info() { printf '%s[..]%s %s\n' "$C_Y" "$C_0" "$*"; }
err()  { printf '%s[XX]%s %s\n' "$C_R" "$C_0" "$*" >&2; }

if [[ "$(id -u)" -ne 0 ]]; then
  err "Ejecuta como root (sudo)."
  exit 77
fi

# ── 1. Detectar distro/codename ───────────────────────────────────────────────
. /etc/os-release 2>/dev/null || true
D_ID="${ID:-}"
D_LIKE="${ID_LIKE:-}"
CODENAME="${VERSION_CODENAME:-}"
[[ -z "$CODENAME" ]] && CODENAME="$(. /etc/os-release 2>/dev/null; echo "${VERSION_CODENAME:-}")"

IS_DEBIAN=0
if [[ "$D_ID" == "debian" ]]; then IS_DEBIAN=1; fi
if [[ "$D_ID" != "ubuntu" && "$D_LIKE" == *"debian"* ]]; then IS_DEBIAN=1; fi

# Serie HAProxy que espera el instalador de Hiddify (por defecto 3.4)
SERIES="3.4"
if [[ -f "$HAP_INSTALL" ]]; then
  s="$(grep -E '^HAPROXY_SERIES=' "$HAP_INSTALL" | head -1 | cut -d= -f2 | tr -d '[:space:]"' || true)"
  [[ -n "$s" ]] && SERIES="$s"
fi
REPO_TAG="ha${SERIES//./}"
FLAVOR="ubuntu"
[[ "$IS_DEBIAN" == "1" ]] && FLAVOR="debian"

info "Distro: ${D_ID:-?} ${CODENAME:-?}  |  repo HAProxy: ${FLAVOR}/${REPO_TAG}"

# ── 2. Parchear el install.sh de Hiddify (idempotente) ────────────────────────
if [[ -f "$HAP_INSTALL" ]]; then
  if ! grep -q 'socksdeck-haproxy-debian-fix' "$HAP_INSTALL"; then
    cp -a "$HAP_INSTALL" "${HAP_INSTALL}.bak-socksdeck" 2>/dev/null || true
    # Unico cambio necesario: la ruta del repo performance/<distro>/...
    sed -i "s#performance/ubuntu/#performance/${FLAVOR}/#g" "$HAP_INSTALL"
    # Marcador en comentario para hacer el parche idempotente (no altera variables).
    printf '\n# socksdeck-haproxy-debian-fix: repo path corrected for this distro\n' >> "$HAP_INSTALL"
    ok "install.sh de Hiddify parcheado (performance/ubuntu -> performance/${FLAVOR})."
  else
    ok "install.sh ya estaba parcheado."
  fi
else
  info "No existe ${HAP_INSTALL}; se configurara el repo directamente."
fi

# ── 3. Escribir el repo correcto e instalar haproxy-awslc ─────────────────────
KEYRING="/usr/share/keyrings/HAPROXY-key-community.asc"
install -d -m 0755 /usr/share/keyrings
if [[ ! -s "$KEYRING" ]]; then
  info "Descargando clave GPG de HAProxy..."
  if command -v wget >/dev/null 2>&1; then
    wget -qO "$KEYRING" "https://pks.haproxy.com/linux/community/RPM-GPG-KEY-HAProxy" || true
  fi
  if [[ ! -s "$KEYRING" ]] && command -v curl >/dev/null 2>&1; then
    curl -fsSL "https://pks.haproxy.com/linux/community/RPM-GPG-KEY-HAProxy" -o "$KEYRING" || true
  fi
  chmod 0644 "$KEYRING" 2>/dev/null || true
fi

LIST="/etc/apt/sources.list.d/haproxy.list"
echo "deb [signed-by=${KEYRING}] https://www.haproxy.com/download/haproxy/performance/${FLAVOR}/${REPO_TAG} ${CODENAME} main" > "$LIST"
ok "Repo escrito: $(cat "$LIST")"

export DEBIAN_FRONTEND=noninteractive
info "Actualizando indices APT..."
apt-get update -o Dir::Etc::sourcelist="sources.list.d/haproxy.list" \
               -o Dir::Etc::sourceparts="-" \
               -o APT::Get::List-Cleanup="0" 2>/dev/null \
  || apt-get update -qq || true

info "Instalando haproxy-awslc (puede tardar)..."
if ! apt-get install -y -qq haproxy-awslc; then
  err "No se pudo instalar haproxy-awslc desde el repo de HAProxy."
  info "Intentando con el haproxy oficial de Debian como respaldo..."
  rm -f "$LIST"
  apt-get update -qq || true
  apt-get install -y -qq haproxy || { err "Tampoco se pudo instalar haproxy de Debian."; exit 1; }
fi

HAP_BIN="$(command -v haproxy || echo /usr/sbin/haproxy)"
[[ -x "$HAP_BIN" ]] || HAP_BIN=/usr/sbin/haproxy
ok "HAProxy instalado: $($HAP_BIN -v 2>/dev/null | head -1)"

# ── 4. El servicio por defecto de Debian no debe competir por 80/443 ─────────
systemctl stop haproxy >/dev/null 2>&1 || true
systemctl disable haproxy >/dev/null 2>&1 || true

if [ "$PREINSTALL" = "1" ]; then
  ok "Preinstalacion de HAProxy completada (repo + paquete). El instalador de Hiddify ya no fallara por haproxy-awslc."
  exit 0
fi

# ── 5. Asegurar config generada ───────────────────────────────────────────────
if [[ ! -f "$HAP_CFG" ]]; then
  info "No hay haproxy.cfg generado; regenerando configuracion del panel..."
  if [[ -f "${INSTALL_DIR}/scripts/common/replace_variables.sh" ]]; then
    ( cd "$INSTALL_DIR" && bash scripts/common/replace_variables.sh ) || true
  fi
fi
if [[ ! -f "$HAP_CFG" ]]; then
  err "Sigue sin existir $HAP_CFG. Ejecuta primero: sudo hiddify apply"
  exit 1
fi

info "Validando configuracion de HAProxy..."
if ! "$HAP_BIN" -c -q -f "$HAP_CFG"; then
  err "La configuracion generada no pasa la validacion de HAProxy."
  "$HAP_BIN" -c -f "$HAP_CFG" 2>&1 | tail -25 >&2 || true
  err "Copia estas lineas y compartelas para ajustar el parche."
  exit 1
fi
ok "Configuracion valida."

# ── 6. Enlazar y arrancar el servicio de Hiddify ─────────────────────────────
if [[ -f "${INSTALL_DIR}/services/haproxy/hiddify-haproxy.service" ]]; then
  ln -sf "${INSTALL_DIR}/services/haproxy/hiddify-haproxy.service" \
         /etc/systemd/system/hiddify-haproxy.service
fi
systemctl daemon-reload
systemctl reset-failed "$UNIT" 2>/dev/null || true
info "Reiniciando $UNIT..."
systemctl restart "$UNIT" || true
sleep 5

if systemctl is-active --quiet "$UNIT"; then
  ok "$UNIT esta ACTIVO."
else
  err "$UNIT no quedo activo. Ultimas lineas del journal:"
  journalctl -u "$UNIT" -n 40 --no-pager >&2 || true
  exit 1
fi

# ── 7. Diagnostico de escucha y enlaces ──────────────────────────────────────
echo
info "Puertos en escucha (80/443):"
( ss -ltnp 2>/dev/null || netstat -ltnp 2>/dev/null ) | grep -E '[:.]80 |[:.]443 ' || true

CODE="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 http://127.0.0.1/ || echo 000)"
info "Respuesta local en http://127.0.0.1/ -> HTTP ${CODE} (404/301/200 indican que HAProxy responde)."

echo
if command -v jq >/dev/null 2>&1 && [[ -f "${INSTALL_DIR}/data/current.json" ]]; then
  info "Enlaces del panel:"
  jq -r '.panel_links[]? // empty' "${INSTALL_DIR}/data/current.json" | awk '!seen[$0]++' | sed 's/^/    /'
else
  info "Enlaces del panel: ejecuta  sudo hiddify admin"
fi

echo
ok "Reparacion de HAProxy completada. Abre el enlace http://<IP>/<ruta-secreta>/ en el navegador."
info "Recuerda permitir 80/TCP y 443/TCP en el security group/firewall del VPS."
