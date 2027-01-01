#!/usr/bin/env bash
# =============================================================================
# SocksDeck — Instalacion COMPLETA desatendida para VPS recien formateada
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/bootstrap.sh | sudo bash
#
#   o, dentro de un clon:   sudo bash setup-vps.sh
#
# Hace TODO en orden, de forma idempotente (se puede volver a ejecutar):
#   1. Paquetes base (Debian/Ubuntu; apt) + firewall persistente
#   2. Instala el motor Hiddify (install.sh oficial del repo, modo keyless)
#   3. Despliega el gestor SOCKS nativo (deploy-socks-manager.sh)
#   4. Espera a la API del panel y crea/actualiza el proxy SOCKS KodexDev
#   5. Abre el puerto SOCKS en iptables y lo persiste
#   6. Ejecuta `hiddify apply --no-gui` y espera al listener
#   7. Prueba autenticacion SOCKS5 real contra 127.0.0.1
#   8. Cura la visibilidad de la suscripcion (solo proxies SOCKS propios)
#   9. Imprime y guarda /root/SOCKSDECK-INFO.txt con enlaces y credenciales
#
# Variables opcionales:
#   SOCKS_PORT=10808 SOCKS_USER=JoelDLC SOCKS_PASS='TU_CLAVE'
#   Si SOCKS_PASS se omite, se reutiliza la clave existente en el VPS o se genera.
#   SOCKS_NAME="JoelDLC SOCKS5 10808"   VIS_PRESET=kodex   (kodex|custom|none)
# =============================================================================
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
CURRENT_JSON="$HIDDIFY_DIR/data/current.json"
SOCKS_PORT="${SOCKS_PORT:-10808}"
SOCKS_USER="${SOCKS_USER:-JoelDLC}"
SOCKS_PASS="${SOCKS_PASS:-}"
SOCKS_NAME="${SOCKS_NAME:-JoelDLC SOCKS5 ${SOCKS_PORT}}"
VIS_PRESET="${VIS_PRESET:-kodex}"
INFO_FILE="/root/SOCKSDECK-INFO.txt"
APPLY_LOG="/var/log/socksdeck-apply.log"

# No publicar claves por defecto en el repo: reutiliza la cuenta local o genera.
if [ -z "$SOCKS_PASS" ] && [ -f "$HIDDIFY_DIR/socks5_users.txt" ]; then
  SOCKS_PASS="$(awk -F: -v u="$SOCKS_USER" '$1 == u {print $2; exit}' "$HIDDIFY_DIR/socks5_users.txt" 2>/dev/null)"
fi
if [ -z "$SOCKS_PASS" ]; then
  if command -v openssl >/dev/null 2>&1; then
    SOCKS_PASS="SD$(openssl rand -hex 12)"
  else
    SOCKS_PASS="SD$(head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"
  fi
fi

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_B=$'\033[36m'; C_0=$'\033[0m'
step() { echo; echo "${C_B}==>${C_0} ${C_B}$*${C_0}"; }
ok()   { echo "${C_G}[OK]${C_0} $*"; }
info() { echo "${C_Y}[..]${C_0} $*"; }
warn() { echo "${C_Y}[AVISO]${C_0} $*"; }
err()  { echo "${C_R}[ERROR]${C_0} $*" >&2; }

[ "$(id -u)" -eq 0 ] || { err "Ejecuta como root:  sudo bash setup-vps.sh"; exit 77; }

# ── 1. Paquetes base ─────────────────────────────────────────────────────────
step "1/9 Paquetes base y firewall"
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a NEEDRESTART_SUSPEND=1

if command -v apt-get >/dev/null 2>&1; then
  if command -v debconf-set-selections >/dev/null 2>&1; then
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections
  fi
  apt-get update -qq || true
  apt-get install -y -qq --no-install-recommends \
    ca-certificates curl git jq whiptail python3 \
    iptables iproute2 netfilter-persistent iptables-persistent 2>/dev/null \
  || apt-get install -y -qq ca-certificates curl git jq whiptail python3 \
       iptables iproute2 netfilter-persistent iptables-persistent \
  || warn "Fallo parcial al instalar paquetes base; continuo (los criticos ya suelen estar)."
  ok "Paquetes base listos."
else
  warn "apt-get no disponible (¿RHEL/Fedora?). El instalador de Hiddify solo soporta Debian/Ubuntu."
fi

ensure_firewall_port() {
  local port="$1" proto
  command -v iptables >/dev/null 2>&1 || return 0
  [[ "$port" =~ ^[0-9]+$ ]] || return 0
  for proto in tcp udp; do
    if ! iptables -C INPUT -p "$proto" --dport "$port" -j ACCEPT >/dev/null 2>&1; then
      iptables -I INPUT 1 -p "$proto" --dport "$port" -j ACCEPT >/dev/null 2>&1 || true
    fi
  done
  if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1 || true
  elif command -v iptables-save >/dev/null 2>&1 && [ -d /etc/iptables ]; then
    iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
  fi
}

# ── 1b. Blindaje HAProxy en Debian/Ubuntu (evita el 404 de performance/ubuntu) ─
# El instalador de Hiddify hardcodea el repo "performance/ubuntu" incluso en
# Debian trixie, donde da 404 y falta haproxy-awslc. Preinstalamos el paquete
# correcto ANTES de lanzar el instalador: si haproxy-awslc >= 3.4.7 ya existe,
# el paso de HAProxy del instalador omite por completo el repo roto.
export NO_UI=true   # fuerza el modo sin dialogos whiptail del instalador
if [ -f "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" ]; then
  step "1b/9 Preparando HAProxy (repo correcto para este SO)"
  bash "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" --preinstall \
    || warn "No se pudo preinstalar haproxy-awslc; el instalador continuara y se repara luego."
fi

# ── 2. Motor Hiddify ─────────────────────────────────────────────────────────
step "2/9 Motor Hiddify / SocksDeck Panel"
if [ -f "$CURRENT_JSON" ]; then
  ok "Hiddify ya estaba instalado ($CURRENT_JSON existe); se conserva."
else
  if [ ! -f "$REPO_DIR/install.sh" ]; then
    err "Falta $REPO_DIR/install.sh. Clona el repo completo o usa bootstrap.sh."
    exit 1
  fi
  info "Instalando Hiddify (varios minutos; el instalador es oficial y sin clave)..."
  INSTALL_RC=0
  bash "$REPO_DIR/install.sh" </dev/null || INSTALL_RC=$?
  if [ "$INSTALL_RC" -ne 0 ] || [ ! -f "$CURRENT_JSON" ]; then
    if [ -f "$HIDDIFY_DIR/scripts/install.sh" ]; then
      warn "La primera pasada no completo (rc=$INSTALL_RC). Reintentando reparacion..."
      REPAIR_RC=0
      bash "$HIDDIFY_DIR/scripts/install.sh" --no-gui </dev/null || REPAIR_RC=$?
      if [ "$REPAIR_RC" -ne 0 ] || [ ! -f "$CURRENT_JSON" ]; then
        err "No se pudo completar Hiddify. Revisa:  journalctl -u hiddify-panel -n 120 --no-pager"
        exit 1
      fi
    else
      err "El instalador termino en error (rc=$INSTALL_RC) y no hay instalador de reparacion."
      exit 1
    fi
  fi
  ok "Hiddify instalado."
fi

# ── 3. Despliegue SocksDeck (gestor + cliente API + parche validador) ────────
step "3/9 Despliegue del gestor SOCKS SocksDeck"
if [ -f "$REPO_DIR/deploy/socks5/deploy-socks-manager.sh" ]; then
  bash "$REPO_DIR/deploy/socks5/deploy-socks-manager.sh" || \
    warn "deploy-socks-manager.sh reporto errores; continuo para intentar completar."
else
  err "No se encontro deploy/socks5/deploy-socks-manager.sh en $REPO_DIR"
  exit 1
fi

# ── 3b. Reparacion HAProxy (caja ya instalada / primer intento fallido) ───────
# Instala el paquete correcto, valida haproxy.cfg y levanta hiddify-haproxy.
# Es idempotente y no aborta el resto aunque HAProxy no quede (el panel tiene
# puerto directo 9000 y el SOCKS es Xray independiente).
if [ -f "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" ]; then
  step "3b/9 Verificando/reparando HAProxy del panel"
  bash "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" \
    || warn "HAProxy no quedo activo aun; el panel puede responder por el puerto directo 9000."
fi

# Python del venv de Hiddify (o el del sistema)
PY=""
for cand in "$HIDDIFY_DIR/.venv313/bin/python" "$HIDDIFY_DIR/.venv/bin/python" "$(command -v python3)"; do
  [ -x "$cand" ] && PY="$cand" && break
done
[ -z "$PY" ] && PY="python3"

PANEL_PY="$HIDDIFY_DIR/scripts/common/socks_panel.py"
[ -f "$PANEL_PY" ] || PANEL_PY="$REPO_DIR/scripts/common/socks_panel.py"
[ -f "$PANEL_PY" ] || { err "Falta socks_panel.py"; exit 1; }

# ── 4. Esperar API (autoconf: prueba 9000 directo, HAProxy y origen publico) ──
step "4/9 Esperando a la API del panel y creando el proxy SOCKS"
wait_panel_api() {
  local tries="$1" i
  for i in $(seq 1 "$tries"); do
    if "$PY" "$PANEL_PY" autoconf --write >/tmp/sd-autoconf.log 2>&1; then
      return 0
    fi
    if [ $((i % 5)) -eq 0 ]; then
      info "  ...esperando API del panel (intento $i/$tries)"
      tail -n 2 /tmp/sd-autoconf.log 2>/dev/null | sed 's/^/      /'
    else
      printf '.' >&2
    fi
    sleep 6
  done
  echo >&2
  return 1
}

HEALTH_OK=0
if wait_panel_api 30; then
  HEALTH_OK=1
  echo
  ok "API del panel operativa; acceso guardado en $HIDDIFY_DIR/socks_panel.conf"
  "$PY" "$PANEL_PY" health 2>&1 | sed 's/^/    /' || true
else
  echo
  warn "La API no respondio en el primer intento. Aplico remediacion (HAProxy + panel)..."
  bash "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" || true
  systemctl restart hiddify-panel 2>/dev/null || true
  sleep 10
  if wait_panel_api 25; then
    HEALTH_OK=1
    ok "API del panel operativa tras la remediacion."
    "$PY" "$PANEL_PY" health 2>&1 | sed 's/^/    /' || true
  else
    err "La API del panel no responde. Continuo con el apply (puede repararlo);"
    err "si el proxy no se crea, revisa: journalctl -u hiddify-panel -u hiddify-haproxy -n 80"
    sed 's/^/    /' /tmp/sd-autoconf.log 2>/dev/null | tail -n 6
  fi
fi

PROXY_OK=0
if [ "$HEALTH_OK" -eq 1 ]; then
  for attempt in 1 2 3; do
    info "Creando/actualizando proxy SOCKS (intento $attempt/3): puerto $SOCKS_PORT user=$SOCKS_USER"
    if "$PY" "$PANEL_PY" kodex-install \
         --port "$SOCKS_PORT" --user "$SOCKS_USER" --password "$SOCKS_PASS" \
         --name "$SOCKS_NAME" 2>&1 | tee /tmp/sd-kodex.log; then
      if grep -q "KODEX_CREADO\|KODEX_ACTUALIZADO" /tmp/sd-kodex.log; then PROXY_OK=1; break; fi
    fi
    sleep 8
  done
  [ "$PROXY_OK" -eq 1 ] && ok "Proxy SOCKS KodexDev guardado en el Panel." \
                        || warn "No se pudo crear el proxy por API (revisa /tmp/sd-kodex.log)."
fi

# ── 5. Firewall ──────────────────────────────────────────────────────────────
step "5/9 Abriendo puerto $SOCKS_PORT TCP/UDP en el firewall del SO"
ensure_firewall_port "$SOCKS_PORT"
ok "Regla de firewall aplicada y persistida (si iptables esta disponible)."

# ── 6. hiddify apply ──────────────────────────────────────────────────────────
step "6/9 Aplicando configuracion del Panel (hiddify apply; tarda unos minutos)"
HIDDIFY_CMD=()
if command -v hiddify >/dev/null 2>&1; then
  HIDDIFY_CMD=(hiddify)
elif [ -x "$HIDDIFY_DIR/scripts/hiddify" ]; then
  HIDDIFY_CMD=("$HIDDIFY_DIR/scripts/hiddify")
elif [ -f "$HIDDIFY_DIR/scripts/hiddify" ]; then
  HIDDIFY_CMD=(bash "$HIDDIFY_DIR/scripts/hiddify")
elif [ -x "$HIDDIFY_DIR/hiddify.sh" ]; then
  HIDDIFY_CMD=("$HIDDIFY_DIR/hiddify.sh")
fi

run_apply() {
  local rc=0
  if [ "${#HIDDIFY_CMD[@]}" -gt 0 ]; then
    "${HIDDIFY_CMD[@]}" apply --no-gui >>"$APPLY_LOG" 2>&1 || rc=$?
  else
    systemctl restart hiddify-panel hiddify-xray hiddify-haproxy 2>/dev/null || true
  fi
  return "$rc"
}

wait_listen() {
  local i
  for i in $(seq 1 40); do
    if ss -tln 2>/dev/null | grep -q ":$SOCKS_PORT[[:space:]]"; then return 0; fi
    sleep 3
  done
  return 1
}

if [ "${#HIDDIFY_CMD[@]}" -gt 0 ]; then
  : > "$APPLY_LOG"
  APPLY_RC=0
  run_apply || APPLY_RC=$?
  tail -n 25 "$APPLY_LOG" 2>/dev/null | sed 's/^/    /'
  if [ "$APPLY_RC" -eq 0 ]; then ok "Configuracion aplicada."; else
    warn "hiddify apply devolvio rc=$APPLY_RC (log: $APPLY_LOG)."
  fi
else
  warn "No se encontro el CLI hiddify; reiniciando servicios basicos."
fi

# El apply regenera y reinicia HAProxy; si el paquete faltaba o el servicio
# falla, ejecutamos el reparador una vez mas (deja panel UI y suscripcion vivos).
if ! systemctl is-active --quiet hiddify-haproxy 2>/dev/null; then
  warn "hiddify-haproxy inactivo tras el apply; ejecutando reparador HAProxy..."
  bash "$REPO_DIR/scripts/fixes/fix-haproxy-debian.sh" || true
fi

# ── 7. Listener + prueba SOCKS real ──────────────────────────────────────────
step "7/9 Verificando listener y autenticacion SOCKS5"
LISTEN_OK=0
wait_listen && LISTEN_OK=1

# Un segundo apply de rescate si el listener no aparece (configuracion aun no renderizada).
if [ "$LISTEN_OK" -ne 1 ] && [ "${#HIDDIFY_CMD[@]}" -gt 0 ]; then
  warn "Listener no detectado; ejecutando un segundo 'hiddify apply' de rescate..."
  APPLY_RC2=0
  run_apply || APPLY_RC2=$?
  tail -n 15 "$APPLY_LOG" 2>/dev/null | sed 's/^/    /'
  wait_listen && LISTEN_OK=1
fi
if [ "$LISTEN_OK" -eq 1 ]; then ok "Hay un proceso escuchando en el puerto $SOCKS_PORT."; else
  warn "Aun no hay listener en $SOCKS_PORT. Diagnostico rapido:"
  ss -tlnp 2>/dev/null | grep -E "10808|socks|xray" | sed 's/^/    /' || true
  if [ -x "$HIDDIFY_DIR/services/xray/bin/xray" ] && [ -f "$HIDDIFY_DIR/generated/xray.json" ]; then
    "$HIDDIFY_DIR/services/xray/bin/xray" run -test -c "$HIDDIFY_DIR/generated/xray.json" 2>&1 | tail -n 6 | sed 's/^/    /' || true
  fi
fi

probe_socks() {
  "$PY" - "$SOCKS_PORT" "$SOCKS_USER" "$SOCKS_PASS" <<'PYPROBE'
import socket, struct, sys
port, user, pwd = int(sys.argv[1]), sys.argv[2], sys.argv[3]
s = socket.socket(); s.settimeout(8)
try:
    s.connect(("127.0.0.1", port))
    s.sendall(b"\x05\x01\x02")
    r = s.recv(2)
    if len(r) < 2 or r[1] != 0x02:
        print("FAIL: el servidor no ofrece autenticacion usuario/clave"); sys.exit(1)
    ub, pb = user.encode(), pwd.encode()
    s.sendall(b"\x01" + bytes([len(ub)]) + ub + bytes([len(pb)]) + pb)
    r = s.recv(2)
    if len(r) < 2 or r[1] != 0:
        print(f"FAIL: credenciales rechazadas (codigo {r[1] if len(r)>1 else '?'})"); sys.exit(1)
    host = b"api.ipify.org"
    s.sendall(b"\x05\x01\x00\x03" + bytes([len(host)]) + host + struct.pack(">H", 80))
    rep = s.recv(4)
    if len(rep) < 2 or rep[1] != 0:
        print(f"FAIL: SOCKS connect rechazado (rep={rep[1] if len(rep)>1 else '?'})"); sys.exit(1)
    s.sendall(b"GET / HTTP/1.0\r\nHost: api.ipify.org\r\n\r\n")
    data = s.recv(4096)
    body = data.split(b"\r\n\r\n", 1)[-1].decode(errors="replace").strip()
    print(f"OK: autenticacion correcta y salida SOCKS = {body}")
except Exception as e:
    print(f"FAIL: {type(e).__name__}: {e}"); sys.exit(1)
finally:
    s.close()
PYPROBE
}

SOCKS_OK=0
if [ "$LISTEN_OK" -eq 1 ]; then
  for i in 1 2 3; do
    PROBE_OUT="$(probe_socks 2>&1)" && { SOCKS_OK=1; break; }
    sleep 5
  done
  if [ "$SOCKS_OK" -eq 1 ]; then ok "$PROBE_OUT"; else warn "Prueba SOCKS: $PROBE_OUT"; fi
else
  warn "Omito prueba SOCKS (no hay listener). Si el apply fallo, corrige y re-ejecuta: sudo bash $REPO_DIR/setup-vps.sh"
fi

# ── 8. Visibilidad de suscripcion ────────────────────────────────────────────
step "8/9 Curando visibilidad de proxies en la suscripcion ($VIS_PRESET)"
if [ "$VIS_PRESET" = "none" ]; then
  info "VIS_PRESET=none; no se modifica la suscripcion."
elif [ "$PROXY_OK" -ne 1 ]; then
  warn "Se omite el curado automatico porque el proxy no se creo correctamente"
  warn "(evita dejar una lista vacia, lo que en Hiddify significa 'mostrar todos')."
else
  "$PY" "$PANEL_PY" vis-auto --preset "$VIS_PRESET" 2>&1 | sed 's/^/    /' \
    || warn "No se pudo aplicar vis-auto; hazlo manualmente con: sudo socks-manager -> 12"
fi

# ── 8b. Emitir certificados TLS reales (dominios que apuntan al VPS) ──────────
# Fuerza ACME (Let's Encrypt/ZeroSSL) via API; el propio cliente filtra los
# dominios cuyo DNS no apunta al servidor para no provocar fallos/backoff.
step "8b/9 Certificados TLS de los dominios"
"$PY" -u "$PANEL_PY" cert-issue --domain all --wait --timeout 110 2>&1 | sed 's/^/    /' \
  || warn "La emision de certificados quedo pendiente. En el menu: 15 Emitir o 16 Reparar."

# ── 9. Resumen final ─────────────────────────────────────────────────────────
step "9/9 Resumen"
PUB_IP="$(curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null \
          || curl -4 -fsS --max-time 10 https://ifconfig.me/ip 2>/dev/null || echo "IP_DEL_VPS")"

PANEL_LINKS="$("$PY" - <<'PYLINKS' 2>/dev/null
import json
try:
    d = json.load(open("/opt/hiddify-manager/data/current.json", encoding="utf-8"))
    links = list(d.get("panel_links") or []) + list(d.get("admin_links") or [])
    seen = set()
    for u in links:
        if u and u not in seen:
            seen.add(u); print(u)
except Exception:
    pass
PYLINKS
)"

SOCKS_URI="socks://${SOCKS_USER}:${SOCKS_PASS}@${PUB_IP}:${SOCKS_PORT}#JoelDLC-SOCKS5-${SOCKS_PORT}"

{
  echo "======================================================================"
  echo "  SOCKSDeck - Instalacion completada: $(date '+%Y-%m-%d %H:%M:%S')"
  echo "======================================================================"
  echo
  echo "IP publica: $PUB_IP"
  echo "Puerto SOCKS: $SOCKS_PORT (TCP/UDP, 0.0.0.0)"
  echo "Usuario / Contrasena SOCKS: $SOCKS_USER / $SOCKS_PASS"
  echo
  echo "Enlace SOCKS directo (importar en Hiddify / cualquier cliente):"
  echo "  $SOCKS_URI"
  echo
  echo "Prueba desde el VPS:"
  echo "  curl -s --socks5-hostname ${SOCKS_USER}:${SOCKS_PASS}@127.0.0.1:${SOCKS_PORT} https://api.ipify.org"
  echo
  echo "Enlaces del Panel (abrelos en el navegador; ruta secreta incluida):"
  if [ -n "$PANEL_LINKS" ]; then
    echo "$PANEL_LINKS" | sed 's/^/  /'
  else
    echo "  (no se pudieron leer de current.json; ejecuta: sudo socksdeck admin)"
  fi
  echo
  echo "Gestion:"
  echo "  sudo socks-manager        Menu: usuarios, export CSV, proxy KodexDev,"
  echo "                            visibilidad de suscripcion (opcion 12), estado."
  echo "  sudo socksdeck admin      Enlaces y QR del panel"
  echo "  sudo socksdeck status     Estado de servicios"
  echo
  echo "Export de usuarios/proxies (menu opcion 6):"
  echo "  /root/socks_panel_users.csv"
  echo "  /root/proxies_socks5_export.txt   (IP:PUERTO:USER:PASS)"
  echo
  if [ "$SOCKS_OK" -ne 1 ]; then
    echo "ATENCION: la prueba SOCKS local no paso."
    echo "  - Revisa el log: $APPLY_LOG"
    echo "  - Xray test: $HIDDIFY_DIR/services/xray/bin/xray run -test -c $HIDDIFY_DIR/generated/xray.json"
    echo "  - Si el VPS esta en la nube (Vultr/DigitalOcean/Hetzner/AWS), abre tambien"
    echo "    TCP/UDP $SOCKS_PORT en el firewall/security group de la nube."
    echo "  - Re-ejecuta este script tras corregir:  sudo bash $REPO_DIR/setup-vps.sh"
    echo
  fi
  echo "Suscripcion en la app Hiddify:"
  echo "  Actualiza la suscripcion (o vuelve a importar el enlace del panel)."
  echo "  Con el curado automatico, el enlace del dominio IP principal muestra solo"
  echo "  el proxy SOCKS propio; para mostrar/ocultar otros: sudo socks-manager -> 12."
  echo
} | tee "$INFO_FILE"

ok "Resumen guardado en $INFO_FILE"
echo
echo "${C_G}Listo.${C_0} Si tu VPS tiene firewall en la nube, abre el puerto ${SOCKS_PORT} TCP/UDP."
exit 0
