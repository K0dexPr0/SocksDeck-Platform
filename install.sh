#!/usr/bin/env bash
# =============================================================================
# SocksDeck ADM — Instalador de un comando desde GitHub
# Estilo Hiddify Manager: una línea, sin claves, sin dominio obligatorio.
#
# Ejecutar como root en tu VPS:
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash
#
# Opciones (variables de entorno o argumentos):
#   SOCKSDECK_DOMAIN   --domain   Dominio del panel (opcional; por defecto usa IP del VPS)
#   SOCKSDECK_HTTP_PORT --http-port Puerto del panel web (defecto 8080)
#   SOCKSDECK_SOCKS_PORT --socks-port Puerto SOCKS5 (defecto 1080)
#   SOCKSDECK_PROFILE --profile   full|lite (defecto lite)
#   SOCKSDECK_ADM_KEY --adm-key   Clave de licencia ADM (opcional; modo gratuito si no se especifica)
#   SOCKSDECK_NO_KEY --no-key     Forzar modo gratuito sin licencia
#
# Sin clave de licencia = modo gratuito completo.
# Sin dominio = panel accesible por http://IP_DEL_VPS:PUERTO
# =============================================================================
set -Eeuo pipefail

# ── Valores por defecto (sobrescritos por variables de entorno o argumentos) ──
DOMAIN="${SOCKSDECK_DOMAIN:-}"
HTTP_PORT="${SOCKSDECK_HTTP_PORT:-8080}"
SOCKS_PORT="${SOCKSDECK_SOCKS_PORT:-1080}"
PROFILE="${SOCKSDECK_PROFILE:-lite}"
ADM_KEY="${SOCKSDECK_ADM_KEY:-}"
NON_INTERACTIVE=1

usage() {
  cat <<'EOF'
SocksDeck ADM — Instalador de un comando desde GitHub

Uso:
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash

Opciones (pueden ir como variable de entorno o como argumento --opcion=valor):

  SOCKSDECK_DOMAIN / --domain=FQDN
      Dominio público del panel. Si no se indica, el panel se sirve por
      http://IP_DEL_VPS:PUERTO (sin TLS, sin dominio).

  SOCKSDECK_HTTP_PORT / --http-port=PUERTO
      Puerto del panel web (defecto: 8080).

  SOCKSDECK_SOCKS_PORT / --socks-port=PUERTO
      Puerto SOCKS5 / HTTP CONNECT (defecto: 1080).

  SOCKSDECK_PROFILE / --profile=full|lite
      full  = 3proxy + Xray VLESS/REALITY + sing-box Shadowsocks 2022
      lite  = solo 3proxy (recomendado para VPS con pocos recursos)
      (defecto: lite)

  SOCKSDECK_ADM_KEY / --adm-key=KEY
      Clave de licencia ADM (formato ADM-XXXX-XXXX-XXXX).
      Si no se especifica, se instala en modo gratuito sin clave.

  SOCKSDECK_NO_KEY / --no-key
      Forzar modo gratuito sin licencia (ignora SOCKSDECK_ADM_KEY).

  --help / -h
      Mostrar esta ayuda.

Ejemplos:

  # Instalación gratuita rápida por IP (sin clave, sin dominio)
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | bash

  # Con dominio y clave de licencia
  SOCKSDECK_DOMAIN=panel.midominio.com SOCKSDECK_ADM_KEY=ADM-ABCD-EFGH-IJKL \
    bash <(curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh)

  # Perfil completo con puertos personalizados
  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh \
    | bash -s -- --profile full --http-port 8443 --socks-port 1080
EOF
}

# ── Parsear argumentos (acepta --opcion=valor y --opcion valor) ──
while (($#)); do
  case "$1" in
    --domain) [[ $# -ge 2 ]] || { echo "Falta valor para --domain"; exit 64; }; DOMAIN="$2"; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; shift ;;
    --http-port) [[ $# -ge 2 ]] || { echo "Falta valor para --http-port"; exit 64; }; HTTP_PORT="$2"; shift 2 ;;
    --http-port=*) HTTP_PORT="${1#*=}"; shift ;;
    --socks-port) [[ $# -ge 2 ]] || { echo "Falta valor para --socks-port"; exit 64; }; SOCKS_PORT="$2"; shift 2 ;;
    --socks-port=*) SOCKS_PORT="${1#*=}"; shift ;;
    --profile) [[ $# -ge 2 ]] || { echo "Falta valor para --profile"; exit 64; }; PROFILE="$2"; shift 2 ;;
    --profile=*) PROFILE="${1#*=}"; shift ;;
    --adm-key) [[ $# -ge 2 ]] || { echo "Falta valor para --adm-key"; exit 64; }; ADM_KEY="$2"; shift 2 ;;
    --adm-key=*) ADM_KEY="${1#*=}"; shift ;;
    --no-key) ADM_KEY=""; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Argumento desconocido: $1"; usage; exit 64 ;;
  esac
done

# ── Validar perfil ──
case "$PROFILE" in
  full|lite) ;;
  *) echo "Perfil inválido: $PROFILE (usa full o lite)"; exit 64 ;;
esac

# ── Validar puertos ──
for p in "$HTTP_PORT" "$SOCKS_PORT"; do
  [[ "$p" =~ ^[0-9]+$ ]] || { echo "Puerto inválido: $p"; exit 64; }
  (( p >= 1024 && p <= 65535 )) || { echo "Puerto fuera de rango: $p"; exit 64; }
done

# ── Verificar root ──
if [[ "$EUID" -ne 0 ]]; then
  echo "ERROR: Este script debe ejecutarse como root (usa sudo)."
  exit 77
fi

# ── Verificar dependencias básicas ──
for cmd in curl tar bash awk hostname; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "ERROR: Falta dependencia: $cmd"; exit 1; }
done

echo ""
echo "============================================================"
echo "  SocksDeck ADM — Instalación desde GitHub"
echo "============================================================"
echo ""
echo "  Modo:          $PROFILE"
echo "  Puerto HTTP:   $HTTP_PORT"
echo "  Puerto SOCKS5: $SOCKS_PORT"
echo "  Licencia:      ${ADM_KEY:-gratuita (sin clave)}"
echo ""

# ── Detectar IP del VPS ──
VPS_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
if [[ -z "$VPS_IP" || "$VPS_IP" == "0.0.0.0" ]]; then
  VPS_IP="$(hostname -i 2>/dev/null || echo '0.0.0.0')"
fi
echo "  IP del VPS:    $VPS_IP"
echo ""

# ── Descargar el repositorio desde GitHub ──
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "▶ Descargando SocksDeck desde GitHub..."
if ! curl -fsSL --retry 3 --retry-delay 3 --connect-timeout 30 --max-time 300 \
    -o "$TMP_DIR/socksdeck.tar.gz" \
    "https://github.com/K0dexPr0/SocksDeck-Platform/archive/refs/heads/main.tar.gz"; then
  echo "ERROR: No se pudo descargar el repositorio desde GitHub."
  exit 1
fi

echo "▮ Extrayendo..."
tar -xzf "$TMP_DIR/socksdeck.tar.gz" -C "$TMP_DIR"

REPO_DIR="$TMP_DIR/SocksDeck-Platform-main"

# Verificar que el instalador existe
INSTALLER="$REPO_DIR/deploy/installer/linux/install-standalone.sh"
if [[ ! -f "$INSTALLER" ]]; then
  echo "ERROR: El instalador no se encontró en el paquete descargado."
  exit 1
fi

echo "▮ Ejecutando instalador de SocksDeck..."
echo ""

# Construir argumentos para el instalador standalone
INSTALL_ARGS=(
  --domain "$DOMAIN"
  --ip "$VPS_IP"
  --http-port "$HTTP_PORT"
  --socks-port "$SOCKS_PORT"
  --profile "$PROFILE"
  --non-interactive
)

if [[ -n "$ADM_KEY" ]]; then
  INSTALL_ARGS+=(--adm-key "$ADM_KEY")
else
  INSTALL_ARGS+=(--no-key)
fi

bash "$INSTALLER" "${INSTALL_ARGS[@]}"

echo ""
echo "============================================================"
echo "  ¡Instalación completada!"
echo "============================================================"
echo ""
if [[ -z "$DOMAIN" ]]; then
  echo "  Panel web:  http://${VPS_IP}:${HTTP_PORT}"
else
  echo "  Panel web:  https://${DOMAIN}"
fi
echo "  SOCKS5:     ${VPS_IP}:${SOCKS_PORT}"
echo "  Menú ADM:   sudo socksdeck menu"
echo "  Estado:     sudo socksdeck status"
echo ""
echo "  Si no tienes clave de licencia, el panel está en modo gratuito."
echo "  Puedes agregar una clave después con: sudo socksdeck-adm"
echo ""