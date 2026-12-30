#!/usr/bin/env bash
# =============================================================================
# SocksDeck Manager — Instalador de un comando
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash
#
# Este instalador utiliza el sistema oficial de descarga de Hiddify Manager
# (GPL-3.0): el motor, los servicios y el panel se descargan de GitHub y de
# PyPI (paquete oficial hiddifypanel). NO requiere clave de licencia y NO
# depende de ninguna VPS maestra: todo queda instalado en ESTE servidor.
#
#   - Repo motor:  https://github.com/hiddify/Hiddify-Manager
#   - Panel:       paquete PyPI "hiddifypanel" (publicado por Hiddify)
#   - Config/cores: GitHub Releases de Hiddify
#
# Tras instalar:
#   - CLI:          hiddify  (alias: socksdeck)
#   - Enlaces:      hiddify admin   (o ver /opt/hiddify-manager/data/current.json)
#   - Panel HTTP:   http://<IP_PUBLICA>/<RUTA_SECRETA>/admin/
#   - Puertos:      80/TCP y 443/TCP (HAProxy) + puertos de proxy
# =============================================================================
set -Eeuo pipefail

UPSTREAM_REPO="hiddify/Hiddify-Manager"
UPSTREAM_BOOTSTRAP="https://raw.githubusercontent.com/${UPSTREAM_REPO}/main/common/download.sh"
INSTALL_DIR="/opt/hiddify-manager"
LINKS_JSON="${INSTALL_DIR}/data/current.json"

# ── Colores (solo si hay terminal) ────────────────────────────────────────────
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_CYAN=$'\033[38;5;45m'; C_GREEN=$'\033[38;5;48m'
  C_AMBER=$'\033[38;5;214m'; C_RED=$'\033[38;5;197m'; C_WHITE=$'\033[38;5;255m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_CYAN=""; C_GREEN=""; C_AMBER=""; C_RED=""; C_WHITE=""
fi

log()  { printf '%s[%s]%s %s\n' "$C_CYAN" "$(date '+%H:%M:%S')" "$C_RESET" "$*"; }
step() { printf '\n%s▸%s %s%s%s\n' "$C_CYAN" "$C_RESET" "$C_BOLD" "$*" "$C_RESET"; }
ok()   { printf '%s✓%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$C_AMBER" "$C_RESET" "$*"; }
err()  { printf '%s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
fail() { err "$*"; exit 1; }

print_banner() {
  printf '\n'
  printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_CYAN" "$C_RESET"
  printf '%s║%s  %sSocksDeck Manager%s · Instalador                              %s║%s\n' "$C_CYAN" "$C_RESET" "$C_BOLD$C_WHITE" "$C_RESET" "$C_CYAN" "$C_RESET"
  printf '%s║%s  Motor Hiddify Manager (GPL-3.0) · Multi-usuario · +20 protocolos  %s║%s\n' "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
  printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_CYAN" "$C_RESET"
  printf '\n'
}

print_banner

# ── Root ──────────────────────────────────────────────────────────────────────
if [[ "$(id -u)" -ne 0 ]]; then
  err "Este instalador debe ejecutarse como root."
  printf '  Ejecuta:\n\n' >&2
  printf '  curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash\n\n' >&2
  exit 77
fi

# ── Canal (release | beta | dev) ──────────────────────────────────────────────
CHANNEL="release"
for arg in "$@"; do
  case "$arg" in
    beta) CHANNEL="beta" ;;
    dev|develop) CHANNEL="dev" ;;
    release|stable) CHANNEL="release" ;;
  esac
done
log "Canal de instalación: ${CHANNEL}"

# ── Dependencias mínimas para descargar el bootstrap ──────────────────────────
need_apt_update=0
if ! command -v curl >/dev/null 2>&1 || [[ ! -r /etc/ssl/certs/ca-certificates.crt ]]; then
  step "Instalando dependencias base (curl, ca-certificates)"
  export DEBIAN_FRONTEND=noninteractive
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq || true
    apt-get install -y -qq curl ca-certificates || fail "No se pudieron instalar curl/ca-certificates."
  else
    fail "Se requiere curl y un sistema Debian/Ubuntu (apt-get)."
  fi
fi

# ── Swap automático para VPS con poca RAM (Hiddify recomienda ~1 GB) ──────────
ensure_swap() {
  local mem_mb swap_mb
  mem_mb="$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
  swap_mb="$(awk '/SwapTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
  if (( mem_mb > 0 && mem_mb < 900 && swap_mb < 512 )); then
    warn "RAM detectada: ${mem_mb} MB. Hiddify recomienda 1 GB; se creará swap de respaldo (2 GB)."
    local swapfile="/swapfile-socksdeck"
    if [[ ! -f "$swapfile" ]]; then
      if command -v fallocate >/dev/null 2>&1; then
        fallocate -l 2G "$swapfile" 2>/dev/null || dd if=/dev/zero of="$swapfile" bs=1M count=2048 status=none
      else
        dd if=/dev/zero of="$swapfile" bs=1M count=2048 status=none
      fi
      chmod 600 "$swapfile"
      mkswap "$swapfile" >/dev/null 2>&1 || true
      swapon "$swapfile" 2>/dev/null || warn "No se pudo activar swap (¿contenedor OpenVZ?). Continúa; puede ir lento."
      if ! grep -q "^${swapfile}[[:space:]]" /etc/fstab 2>/dev/null; then
        echo "${swapfile} none swap sw 0 0" >> /etc/fstab || true
      fi
      ok "Swap de respaldo configurado."
    fi
  fi
}
ensure_swap

# ── Descargar el bootstrap OFICIAL de Hiddify desde GitHub ────────────────────
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-bootstrap.XXXXXX")"
cleanup() { [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] && rm -rf "$WORK_DIR"; return 0; }
trap cleanup EXIT

BOOTSTRAP="${WORK_DIR}/download.sh"
step "Descargando el instalador oficial desde GitHub (${UPSTREAM_REPO})"
if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 120 \
      "${UPSTREAM_BOOTSTRAP}" -o "$BOOTSTRAP"; then
  fail "No se pudo descargar el instalador de Hiddify desde GitHub. Revisa la conectividad del VPS."
fi
# Verificación mínima de que es el script correcto (no una página de error)
grep -q "Hiddify-Manager" "$BOOTSTRAP" || fail "El bootstrap descargado no es válido."
ok "Bootstrap descargado."

# ── Ejecutar el instalador oficial (modo desatendido, logs visibles) ──────────
# --no-gui: instalación por pasos con salida de texto (funciona con curl|bash).
# stdin desde /dev/null para que ningún paso interactivo consuma el pipe.
step "Iniciando la instalación de SocksDeck Manager (esto tarda varios minutos)"
printf '%s\n' "$C_DIM"
set +e
bash "$BOOTSTRAP" "$CHANNEL" --no-gui </dev/null
INSTALL_RC=$?
set -e
printf '%s\n' "$C_RESET"

if [[ $INSTALL_RC -ne 0 ]]; then
  err "El instalador de Hiddify finalizó con código ${INSTALL_RC}."
  printf '\n' >&2
  printf '  Revisa el registro de instalación:\n' >&2
  printf '    %s\n' "ls -t ${INSTALL_DIR}/log/ 2>/dev/null | head; journalctl -u hiddify-panel --no-pager -n 80" >&2
  printf '  Puedes reintentar sin descargar de nuevo con:\n' >&2
  printf '    %s\n' "sudo bash ${INSTALL_DIR}/scripts/install.sh --no-gui" >&2
  exit "$INSTALL_RC"
fi

# ── Marca SocksDeck (seguro, no modifica el panel) ────────────────────────────
step "Aplicando marca SocksDeck (alias de CLI)"
HIDDIFY_CLI="${INSTALL_DIR}/scripts/hiddify"
if [[ -f "$HIDDIFY_CLI" ]]; then
  cat > /usr/local/bin/socksdeck <<WRAPPER_EOF
#!/usr/bin/env bash
# Wrapper SocksDeck -> CLI del motor Hiddify Manager
exec bash "${HIDDIFY_CLI}" "\$@"
WRAPPER_EOF
  chmod 0755 /usr/local/bin/socksdeck
  ok "Comando 'socksdeck' disponible (wrapper del CLI de Hiddify)."
fi
cat > /etc/profile.d/socksdeck.sh <<'PROFILE_EOF'
# SocksDeck Manager — alias de compatibilidad con el motor Hiddify
alias socksdeck='hiddify'
PROFILE_EOF
chmod 0644 /etc/profile.d/socksdeck.sh 2>/dev/null || true

# ── Enlaces de acceso al panel ───────────────────────────────────────────────
step "Obteniendo los enlaces de acceso al panel"
PANEL_LINKS=()
if [[ -f "$LINKS_JSON" ]]; then
  if command -v jq >/dev/null 2>&1; then
    mapfile -t PANEL_LINKS < <(jq -r '.panel_links[]? // empty' "$LINKS_JSON" 2>/dev/null | awk '!seen[$0]++')
  else
    mapfile -t PANEL_LINKS < <(python3 - "$LINKS_JSON" <<'PY' 2>/dev/null
import json,sys
try:
    d=json.load(open(sys.argv[1], encoding="utf-8"))
    for u in d.get("panel_links", []):
        if u: print(u)
except Exception:
    pass
PY
)
  fi
fi

SERVER_IP="$(curl -4 -fsS --max-time 8 https://api.ipify.org 2>/dev/null || true)"

printf '\n'
printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_GREEN" "$C_RESET"
printf '%s║%s  %sSocksDeck Manager instalado correctamente%s                         %s║%s\n' "$C_GREEN" "$C_RESET" "$C_BOLD$C_GREEN" "$C_RESET" "$C_GREEN" "$C_RESET"
printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_GREEN" "$C_RESET"
printf '\n'

if (( ${#PANEL_LINKS[@]} > 0 )); then
  printf '  %sEnlaces del panel (ábrelos en el navegador):%s\n' "$C_BOLD" "$C_RESET"
  for link in "${PANEL_LINKS[@]}"; do
    case "$link" in
      https://*) printf '    %s%s%s\n' "$C_GREEN" "$link" "$C_RESET" ;;
      http://*)  printf '    %s%s%s  %s(http, sin TLS)%s\n' "$C_AMBER" "$link" "$C_RESET" "$C_DIM" "$C_RESET" ;;
      *)         printf '    %s\n' "$link" ;;
    esac
  done
  printf '\n'
else
  warn "No se pudieron leer los enlaces automáticamente."
  printf '  Ejecuta en el VPS:  %shiddify admin%s  (o: %ssocksdeck admin%s)\n' "$C_BOLD" "$C_RESET" "$C_BOLD" "$C_RESET"
  [[ -n "$SERVER_IP" ]] && printf '  O prueba:  %shttp://%s/%s\n' "$C_BOLD" "$SERVER_IP" "$C_RESET"
  printf '\n'
fi

printf '  %sComandos útiles:%s\n' "$C_BOLD" "$C_RESET"
printf '    socksdeck admin     Muestra los enlaces y QR del panel\n'
printf '    socksdeck status    Estado de los servicios\n'
printf '    socksdeck menu      Menú interactivo de administración\n'
printf '    socksdeck reset-password   Restablece la contraseña del administrador\n'
printf '\n'
printf '  %sFirewall / security group:%s abre 80/TCP y 443/TCP (panel) y los puertos de proxy que uses.\n' "$C_BOLD" "$C_RESET"
[[ -n "$SERVER_IP" ]] && printf '  IP pública detectada: %s%s%s\n' "$C_CYAN" "$SERVER_IP" "$C_RESET"
printf '\n'
printf '  %sNota:%s el panel y el motor son Hiddify Manager (GPL-3.0) renombrados como SocksDeck;\n' "$C_DIM" "$C_RESET"
printf '  la ruta secreta del panel y el certificado autogenerado se gestionan con "socksdeck admin".\n'
printf '\n'
