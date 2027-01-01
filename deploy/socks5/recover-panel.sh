#!/usr/bin/env bash
# =============================================================================
# SocksDeck - Recuperacion del panel Hiddify (MariaDB + Redis + Panel)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/recover-panel.sh | sudo bash
#
# Sintoma que resuelve:
#   sqlalchemy ... Can't connect to local server through socket
#   '/run/mysqld/mysqld.sock' (2)  y/o  Redis Connection refused 127.0.0.1:6379
#   => el panel carga pero la suscripcion da "profile has no usable outbound"
#      o la API responde errores. El proxy SOCKS (xray:10808) y la sub :8880
#      son independientes y NO se tocan.
# =============================================================================
set -u

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_C=$'\033[36m'; C_0=$'\033[0m'
ok()   { echo "${C_G}[OK]${C_0} $*"; }
info() { echo "${C_C}[..]${C_0} $*"; }
warn() { echo "${C_Y}[!]${C_0} $*"; }
err()  { echo "${C_R}[XX]${C_0} $*" >&2; }

[ "$(id -u)" -eq 0 ] || { err "Ejecuta como root (sudo)."; exit 77; }

echo "============================================================"
echo " SocksDeck · Recuperacion de Panel (BD + Redis + Panel)"
echo "============================================================"

# ── 1. Memoria / swap (evita que el OOM mate MariaDB/Redis) ──────────────────
info "Memoria actual:"
free -h | sed 's/^/    /'

if ! swapon --show 2>/dev/null | grep -q .; then
  SW=/swapfile-socksdeck
  if [ ! -f "$SW" ]; then
    info "Creando swap de 2 GB (la VPS tiene poca RAM)..."
    if command -v fallocate >/dev/null 2>&1; then
      fallocate -l 2G "$SW" 2>/dev/null || dd if=/dev/zero of="$SW" bs=1M count=2048 status=none
    else
      dd if=/dev/zero of="$SW" bs=1M count=2048 status=none
    fi
    chmod 600 "$SW"
    mkswap "$SW" >/dev/null 2>&1
  fi
  swapon "$SW" 2>/dev/null || true
  grep -q "$SW" /etc/fstab 2>/dev/null || echo "$SW none swap sw 0 0" >> /etc/fstab
  ok "Swap activado."
else
  ok "Swap ya activo:"; swapon --show | sed 's/^/    /'
fi

# ── 2. Arrancar MariaDB/MySQL ────────────────────────────────────────────────
start_db() {
  # Hiddify gestiona su propia unidad hiddify-mysql; las distro mariadb/mysql
  # pueden estar enmascaradas o reportar "failed" aunque el proceso hijo viva.
  for svc in hiddify-mysql socksdeck-mysql mariadb mysql; do
    if systemctl list-unit-files 2>/dev/null | grep -q "^${svc}\.service"; then
      systemctl start "$svc" 2>/dev/null && { echo "$svc"; return 0; }
    fi
  done
  # intento directo por si systemd falla
  mkdir -p /run/mysqld && chown mysql:mysql /run/mysqld 2>/dev/null || true
  ( mysqld_safe --skip-grant-tables=0 >/tmp/mysqld-boot.log 2>&1 & ) 2>/dev/null || true
  return 1
}

DB_SVC=""; DB_SVC="$(start_db || true)"
info "Esperando a la base de datos..."
for i in $(seq 1 20); do
  if mysqladmin ping --silent 2>/dev/null || mysql -e "SELECT 1" >/dev/null 2>&1; then
    ok "MariaDB/MySQL responde."; DB_UP=1; break
  fi
  sleep 3
done
DB_UP="${DB_UP:-0}"

if [ "$DB_UP" != "1" ]; then
  err "La base de datos no arranco. Ultimas lineas del servicio:"
  systemctl status mariadb --no-pager -l 2>/dev/null | tail -22 | sed 's/^/    /'
  echo "    --- journal mariadb ---"
  journalctl -u mariadb -n 25 --no-pager 2>/dev/null | tail -25 | sed 's/^/    /'
  warn "Si ves 'No space left' libera disco; si ves OOM, el swap debe estar activo."
  warn "Pega esta salida para diagnostico. El proxy SOCKS sigue funcionando."
fi

# ── 3. Arrancar Redis (unidad propia de Hiddify o distro) ────────────────────
for svc in hiddify-redis socksdeck-redis redis-server redis; do
  if systemctl list-unit-files 2>/dev/null | grep -q "^${svc}\.service"; then
    systemctl start "$svc" 2>/dev/null || true
  fi
done
info "Esperando a Redis..."
REDIS_UP=0
for i in $(seq 1 15); do
  PING="$(redis-cli ping 2>/dev/null || true)"
  # PONG = sin clave; NOAUTH/LOADING = el servicio ya esta arriba (solo requiere auth/carga)
  if echo "$PING" | grep -qE "PONG|NOAUTH|LOADING"; then
    ok "Redis esta activo (${PING:-respuesta})."; REDIS_UP=1; break
  fi
  # si el puerto 6379 ya escucha, darlo por bueno
  if ss -ltn 2>/dev/null | grep -q ':6379'; then ok "Redis escuchando en 6379."; REDIS_UP=1; break; fi
  sleep 2
done
[ "$REDIS_UP" != "1" ] && warn "Redis no respondio; revisa: systemctl status hiddify-redis --no-pager -l | tail -20"

# ── 4. Reiniciar panel y core para que reconecten ────────────────────────────
info "Reiniciando hiddify-panel ..."
systemctl restart hiddify-panel 2>/dev/null || systemctl restart socksdeck-panel 2>/dev/null || true
sleep 12
systemctl restart hiddify-core 2>/dev/null || true

for i in $(seq 1 15); do
  st="$(systemctl is-active hiddify-panel 2>/dev/null || true)"
  [ "$st" = "active" ] && { ok "hiddify-panel activo."; break; }
  sleep 4
done
echo "    Estados:"
for s in hiddify-mysql mariadb mysql hiddify-redis redis-server redis \
         hiddify-panel hiddify-core hiddify-xray hiddify-haproxy; do
  printf '      %-18s %s\n' "$s" "$(systemctl is-active "$s" 2>/dev/null || echo n/a)"
done

# ── 4b. Regenerar configuracion/suscripciones (opcional, por defecto SI) ──────
# Tras una caida de BD/Redis, un apply reconstruye xray/haproxy y las plantillas
# de suscripcion. Ejecuta con APPLY=0 para omitirlo.
if [ "${APPLY:-1}" = "1" ]; then
  echo
  info "Regenerando configuracion del panel (hiddify apply --no-gui), tarda unos minutos..."
  if command -v hiddify >/dev/null 2>&1; then
    hiddify apply --no-gui >/tmp/socksdeck-apply-recover.log 2>&1 \
      && ok "Apply completado." \
      || warn "Apply termino con avisos; revisa /tmp/socksdeck-apply-recover.log"
  elif [ -x /opt/hiddify-manager/scripts/hiddify ]; then
    bash /opt/hiddify-manager/scripts/hiddify apply --no-gui >/tmp/socksdeck-apply-recover.log 2>&1 || true
  fi
  systemctl restart hiddify-panel 2>/dev/null || true
  sleep 8
fi

# ── 5. Verificacion local del panel ──────────────────────────────────────────
CODE="$(curl -sk -o /dev/null -w '%{http_code}' --max-time 15 https://127.0.0.1/ 2>/dev/null || echo 000)"
info "Panel local https://127.0.0.1/ -> HTTP $CODE (200/302/401 indican servicio vivo)."

# ── 6. Recordatorios ─────────────────────────────────────────────────────────
echo
echo "============================================================"
if [ "$DB_UP" = "1" ]; then
  ok "Recuperacion completada. Espera ~30 s y refresca la suscripcion en la app."
  echo "  - Panel web: usa el enlace admin de /opt/hiddify-manager/data/current.json"
  echo "  - Suscripcion de usuario: Panel -> Usuarios -> copiar enlace (vuelve a copiarlo,"
  echo "    no reuses el guardado en la app si cambio el path)."
  echo "  - Proxy SOCKS independiente: 207.246.117.82:10808 (JoelDLC) y sub :8880."
  echo "  - Si la suscripcion nativa tarda, ejecuta: sudo hiddify apply --no-gui"
else
  err "La BD no quedo arriba; revisa el bloque de diagnostico de arriba."
fi
echo "============================================================"
exit 0
