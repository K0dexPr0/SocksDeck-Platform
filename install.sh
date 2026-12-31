#!/usr/bin/env bash
# =============================================================================
# SocksDeck Manager — Instalador de un comando
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/install.sh | sudo bash
#
# Utiliza el sistema oficial de descarga de Hiddify Manager (GPL-3.0):
#   - hiddify_installer.sh + utils.sh desde GitHub (hiddify/Hiddify-Manager)
#   - panel: paquete PyPI "hiddifypanel"
#   - servicios/config: hiddify-manager.zip de GitHub Releases
#
# Sin clave de licencia y sin VPS maestra: todo queda en ESTE servidor.
#
# Compatibilidad: el checkOS de Hiddify main solo acepta Ubuntu; este
# instalador parchea ese candado para permitir Debian 12/13 y Ubuntu.
# =============================================================================
set -Eeuo pipefail

UPSTREAM_REPO="hiddify/Hiddify-Manager"
INSTALL_DIR="/opt/hiddify-manager"
LINKS_JSON="${INSTALL_DIR}/data/current.json"

# ── Colores ───────────────────────────────────────────────────────────────────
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

# ── Canal → rama de scripts ───────────────────────────────────────────────────
CHANNEL="release"
for arg in "$@"; do
  case "$arg" in
    beta) CHANNEL="beta" ;;
    dev|develop) CHANNEL="dev" ;;
    release|stable) CHANNEL="release" ;;
  esac
done
case "$CHANNEL" in
  beta) REF="beta" ;;
  dev)  REF="dev" ;;
  *)    REF="main" ;;
esac
log "Canal: ${CHANNEL} (rama de scripts: ${REF})"

# ── Dependencias mínimas del propio instalador ────────────────────────────────
missing=()
for c in curl python3 jq; do
  command -v "$c" >/dev/null 2>&1 || missing+=("$c")
done
if (( ${#missing[@]} > 0 )); then
  step "Instalando dependencias base: ${missing[*]}"
  export DEBIAN_FRONTEND=noninteractive
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq || true
    apt-get install -y -qq --no-install-recommends ca-certificates lsb-release "${missing[@]}" \
      || apt-get install -y -qq ca-certificates lsb-release "${missing[@]}" \
      || fail "No se pudieron instalar las dependencias base (${missing[*]})."
  else
    fail "Se requiere apt-get (Debian/Ubuntu). Instala manualmente: ${missing[*]}."
  fi
fi

# Evita diálogos de needrestart/reinicio de servicios bajo Debian 13
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export NEEDRESTART_SUSPEND=1
# Fuerza el modo sin whiptail del instalador de Hiddify (evita el dialogo
# modal "Installation Failed!" que bloquea una instalacion desatendida).
export NO_UI=true

# ── Swap automático para VPS con poca RAM ─────────────────────────────────────
ensure_swap() {
  local mem_mb swap_mb swapfile="/swapfile-socksdeck"
  mem_mb="$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
  swap_mb="$(awk '/SwapTotal/ {print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
  if (( mem_mb > 0 && mem_mb < 900 && swap_mb < 512 )); then
    warn "RAM ${mem_mb} MB (<1 GB). Se creará swap de respaldo de 2 GB."
    if [[ ! -f "$swapfile" ]]; then
      if command -v fallocate >/dev/null 2>&1; then
        fallocate -l 2G "$swapfile" 2>/dev/null || dd if=/dev/zero of="$swapfile" bs=1M count=2048 status=none
      else
        dd if=/dev/zero of="$swapfile" bs=1M count=2048 status=none
      fi
      chmod 600 "$swapfile"
      mkswap "$swapfile" >/dev/null 2>&1 || true
      swapon "$swapfile" 2>/dev/null || warn "No se pudo activar swap (¿contenedor?). Continúa; puede ir lento."
      grep -q "^${swapfile}[[:space:]]" /etc/fstab 2>/dev/null || echo "${swapfile} none swap sw 0 0" >> /etc/fstab
      ok "Swap configurado."
    fi
  fi
}
ensure_swap

# ── Utilidad: parchear el checkOS de Hiddify (solo acepta Ubuntu en main) ─────
patch_os_gate() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  if grep -q 'socksdeck-os-bypass' "$f" 2>/dev/null; then
    return 0
  fi
  # Inserta "return 0" justo después de abrir checkOS(), anulando el candado de distro.
  sed -i \
    -e 's/^function checkOS() {/function checkOS() { return 0; # socksdeck-os-bypass/' \
    -e 's/^checkOS() {/checkOS() { return 0; # socksdeck-os-bypass/' \
    "$f" 2>/dev/null || true
  if grep -q 'socksdeck-os-bypass' "$f" 2>/dev/null; then
    ok "Compatibilidad de SO aplicada en: ${f#/}"
  fi
}

# ── Parche HAProxy: el install.sh de Hiddify hardcodea performance/ubuntu ──────
# En Debian 13 (trixie) ese repo no existe (404) y falta haproxy-awslc.
# El repo equivalente performance/debian/ha34 trixie SI existe.
patch_haproxy_repo() {
  local f="${INSTALL_DIR}/services/haproxy/install.sh"
  [[ -f "$f" ]] || return 0
  grep -q 'socksdeck-haproxy-debian-fix' "$f" 2>/dev/null && return 0
  . /etc/os-release 2>/dev/null || true
  local flavor="ubuntu"
  if [[ "${ID:-}" == "debian" || ( "${ID:-}" != "ubuntu" && "${ID_LIKE:-}" == *"debian"* ) ]]; then
    flavor="debian"
  fi
  if [[ "$flavor" == "debian" ]]; then
    cp -a "$f" "${f}.bak-socksdeck" 2>/dev/null || true
    sed -i "s#performance/ubuntu/#performance/debian/#g" "$f"
    printf '\n# socksdeck-haproxy-debian-fix: use performance/debian on Debian\n' >> "$f"
    ok "Repo HAProxy corregido a performance/debian para este Debian."
  fi
}

# ── Descargar el instalador oficial (mismos archivos que download.sh) ─────────
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/socksdeck-installer.XXXXXX")"
cleanup() { [[ -n "${WORK_DIR:-}" && -d "$WORK_DIR" ]] && rm -rf "$WORK_DIR"; return 0; }
trap cleanup EXIT

RAW_BASE="https://raw.githubusercontent.com/${UPSTREAM_REPO}/refs/heads/${REF}/scripts/common"

step "Descargando el instalador oficial desde GitHub (${UPSTREAM_REPO} @ ${REF})"
curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 120 \
  "${RAW_BASE}/hiddify_installer.sh" -o "${WORK_DIR}/hiddify_installer.sh" \
  || fail "No se pudo descargar hiddify_installer.sh desde GitHub."
curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 30 --max-time 120 \
  "${RAW_BASE}/utils.sh" -o "${WORK_DIR}/utils.sh" \
  || fail "No se pudo descargar utils.sh desde GitHub."

# Parchear ANTES de ejecutar (el checkOS se invoca al arrancar)
patch_os_gate "${WORK_DIR}/utils.sh"
bash -n "${WORK_DIR}/hiddify_installer.sh" || fail "El instalador descargado tiene errores de sintaxis."
ok "Instalador oficial listo."

# ── Ejecutar el instalador oficial (panel PyPI + servicios del release) ───────
step "Instalando SocksDeck Manager / motor Hiddify (tarda varios minutos)"
printf '%s' "$C_DIM"
set +e
( cd "$WORK_DIR" && bash ./hiddify_installer.sh "$CHANNEL" --no-gui ) </dev/null
INSTALL_RC=$?
set -e
printf '%s' "$C_RESET"

# Parchear también la copia instalada (para menú/update/futuras ejecuciones)
patch_os_gate "${INSTALL_DIR}/scripts/common/utils.sh"
# Corregir el repo de HAProxy en Debian antes del reintento de servicios
patch_haproxy_repo

# El sed anterior solo corrige el archivo; el paquete haproxy-awslc no se
# reinstala solo en los reintentos (el paso de servicios ejecuta run.sh).
# Ejecutamos el reparador completo: escribe el repo Debian correcto, instala
# haproxy-awslc, valida haproxy.cfg y levanta hiddify-haproxy.
LOCAL_FIX="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)/scripts/fixes/fix-haproxy-debian.sh"
if [[ -f "$LOCAL_FIX" ]]; then
  step "Reparando HAProxy (repo/paquete) antes del reintento"
  bash "$LOCAL_FIX" || warn "El reparador HAProxy reporto errores; el reintento continuara."
fi

# ── Reparación / reintento de servicios si la primera pasada falló ───────────
# El instalador de servicios (scripts/install.sh) es re-ejecutable e idempotente.
if [[ $INSTALL_RC -ne 0 || ! -f "$LINKS_JSON" ]]; then
  if [[ -f "${INSTALL_DIR}/scripts/install.sh" ]]; then
    warn "La primera pasada terminó con código ${INSTALL_RC} o aún no generó configuración."
    step "Completando/reparando servicios con el instalador oficial (reintento)"
    patch_os_gate "${INSTALL_DIR}/scripts/common/utils.sh"
    printf '%s' "$C_DIM"
    set +e
    bash "${INSTALL_DIR}/scripts/install.sh" --no-gui </dev/null
    REPAIR_RC=$?
    set -e
    printf '%s' "$C_RESET"
    if [[ $REPAIR_RC -eq 0 ]]; then
      INSTALL_RC=0
      ok "La reparación completó la instalación."
    else
      warn "El reintento finalizó con código ${REPAIR_RC}."
    fi
  fi
fi

# ── Marca SocksDeck: wrapper del CLI ─────────────────────────────────────────
HIDDIFY_CLI="${INSTALL_DIR}/scripts/hiddify"
if [[ -f "$HIDDIFY_CLI" ]]; then
  cat > /usr/local/bin/socksdeck <<WRAPPER_EOF
#!/usr/bin/env bash
# Wrapper SocksDeck -> CLI del motor Hiddify Manager
exec bash "${HIDDIFY_CLI}" "\$@"
WRAPPER_EOF
  chmod 0755 /usr/local/bin/socksdeck
  cat > /etc/profile.d/socksdeck.sh <<'PROFILE_EOF'
# SocksDeck Manager — alias de compatibilidad con el motor Hiddify
alias socksdeck='hiddify'
PROFILE_EOF
  chmod 0644 /etc/profile.d/socksdeck.sh 2>/dev/null || true
  ok "Comando 'socksdeck' disponible (wrapper del CLI de Hiddify)."
fi

# ── Enlaces del panel ─────────────────────────────────────────────────────────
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
if (( ${#PANEL_LINKS[@]} > 0 )); then
  printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_GREEN" "$C_RESET"
  printf '%s║%s  %sSocksDeck Manager instalado correctamente%s                         %s║%s\n' "$C_GREEN" "$C_RESET" "$C_BOLD$C_GREEN" "$C_RESET" "$C_GREEN" "$C_RESET"
  printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_GREEN" "$C_RESET"
  printf '\n'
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
  printf '%s╔══════════════════════════════════════════════════════════════════════╗%s\n' "$C_AMBER" "$C_RESET"
  printf '%s║%s  %sInstalación incompleta o con servicios pendientes%s                  %s║%s\n' "$C_AMBER" "$C_RESET" "$C_BOLD$C_AMBER" "$C_RESET" "$C_AMBER" "$C_RESET"
  printf '%s╚══════════════════════════════════════════════════════════════════════╝%s\n' "$C_AMBER" "$C_RESET"
  printf '\n'
  warn "No se generaron enlaces de panel (current.json)."
  printf '  Revisa el error del servicio y los registros:\n'
  printf '    %s\n' "sudo socksdeck status"
  printf '    %s\n' "ls -t ${INSTALL_DIR}/log/ | head"
  printf '    %s\n' "journalctl -u hiddify-panel -n 120 --no-pager"
  printf '  Luego reintenta:  %s\n' "sudo bash ${INSTALL_DIR}/scripts/install.sh --no-gui"
  printf '\n'
  exit 1
fi

printf '  %sComandos útiles:%s\n' "$C_BOLD" "$C_RESET"
printf '    socksdeck admin            Enlaces y QR del panel\n'
printf '    socksdeck status           Estado de los servicios\n'
printf '    socksdeck                  Menú interactivo\n'
printf '    socksdeck reset-password   Restablecer contraseña del administrador\n'
printf '\n'
printf '  %sFirewall / security group:%s abre 80/TCP y 443/TCP (panel) y los puertos proxy que uses.\n' "$C_BOLD" "$C_RESET"
[[ -n "$SERVER_IP" ]] && printf '  IP pública detectada: %s%s%s\n' "$C_CYAN" "$SERVER_IP" "$C_RESET"
printf '\n'
printf '  %sNota:%s el motor y panel son Hiddify Manager (GPL-3.0) bajo la marca SocksDeck;\n' "$C_DIM" "$C_RESET"
printf '  la ruta secreta y el certificado autogenerado se gestionan con "socksdeck admin".\n'
printf '\n'
