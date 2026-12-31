#!/usr/bin/env bash
# =============================================================================
# SocksDeck - Optimizacion de memoria para VPS de RAM baja (0.4-1 GB)
#
# Crea/normaliza un swapfile GRANDE (2 GB por defecto) pero con swappiness BAJO
# (10) y vfs_cache_pressure=50: el kernel solo usa swap bajo presion real,
# evitando escrituras constantes que desgasten el SSD.
#
# Idempotente. No oculta el aviso del panel: da margen real para que
# panel + xray + hiddify-core (muchos inbounds x usuario) no mueran por OOM.
#
# Uso:  sudo bash optimize-memory.sh [MB]
# =============================================================================
set -u

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root (sudo)."; exit 77; }

TARGET_MB="${1:-${SWAP_MB:-2048}}"
SWAPFILE="${SWAPFILE:-/swapfile-socksdeck}"
SYSCTL_FILE="/etc/sysctl.d/99-socksdeck-memory.conf"

C_G=$'\033[32m'; C_Y=$'\033[33m'; C_C=$'\033[36m'; C_0=$'\033[0m'
ok()   { echo "${C_G}[OK]${C_0} $*"; }
info() { echo "${C_C}[..]${C_0} $*"; }
warn() { echo "${C_Y}[!]${C_0} $*"; }

echo "============================================================"
echo " SocksDeck · Optimizacion de memoria / swap"
echo "============================================================"

RAM_MB="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"
info "RAM fisica detectada: ${RAM_MB} MB"

# Espacio libre en la particion del swapfile (normalmente /).
FREE_MB="$(df -Pm "$(dirname "$SWAPFILE")" | awk 'NR==2{print $4}')"
info "Espacio libre en $(dirname "$SWAPFILE"): ${FREE_MB} MB"

# No crear un swap mayor que el disco disponible (deja 512 MB libres).
MAX_BY_DISK=$(( FREE_MB - 512 ))
if [ "$TARGET_MB" -gt "$MAX_BY_DISK" ] && [ "$MAX_BY_DISK" -ge 256 ]; then
  warn "Objetivo ${TARGET_MB} MB excede el disco; se usan ${MAX_BY_DISK} MB."
  TARGET_MB="$MAX_BY_DISK"
elif [ "$MAX_BY_DISK" -lt 256 ]; then
  TARGET_MB=256
  warn "Poco disco libre; swap minimo de 256 MB."
fi

# ── 1. Swap actual ───────────────────────────────────────────────────────────
CUR_SIZE=0
if swapon --show=NAME --noheadings 2>/dev/null | grep -q "^$SWAPFILE$"; then
  CUR_SIZE="$(awk '/^'"$SWAPFILE"'[[:space:]]/{print int($3/1024)}' /proc/swaps)"
  info "Swapfile activo: $SWAPFILE (${CUR_SIZE} MB)"
fi

if [ "$CUR_SIZE" -ge "$TARGET_MB" ]; then
  ok "El swap actual (${CUR_SIZE} MB) ya es >= ${TARGET_MB} MB; no se recrea."
else
  # Si existe pero es chico y esta activo, desactivarlo antes de recrear.
  if [ -f "$SWAPFILE" ] && swapon --show=NAME --noheadings 2>/dev/null | grep -q "^$SWAPFILE$"; then
    info "Desactivando swapfile anterior para redimensionar..."
    swapoff "$SWAPFILE" 2>/dev/null || true
  fi
  rm -f "$SWAPFILE" 2>/dev/null || true

  info "Creando swapfile de ${TARGET_MB} MB (esto tarda unos segundos)..."
  if command -v fallocate >/dev/null 2>&1; then
    fallocate -l "${TARGET_MB}M" "$SWAPFILE" 2>/dev/null \
      || dd if=/dev/zero of="$SWAPFILE" bs=1M count="$TARGET_MB" status=none
  else
    dd if=/dev/zero of="$SWAPFILE" bs=1M count="$TARGET_MB" status=none
  fi
  chmod 600 "$SWAPFILE"
  mkswap "$SWAPFILE" >/dev/null 2>&1
  swapon "$SWAPFILE"
  ok "Swapfile activado: $SWAPFILE (${TARGET_MB} MB)"

  # fstab idempotente.
  if ! grep -qE "^[^#]*${SWAPFILE}[[:space:]]" /etc/fstab 2>/dev/null; then
    echo "$SWAPFILE none swap sw 0 0" >> /etc/fstab
    ok "Entrada anadida a /etc/fstab."
  fi
fi

# ── 2. Swappiness BAJO (cuidado del SSD) + cache pressure ────────────────────
cat > "$SYSCTL_FILE" <<'EOF'
# SocksDeck: swap de emergencia grande pero poco agresivo (minimo desgaste SSD).
vm.swappiness = 10
vm.vfs_cache_pressure = 50
EOF
if command -v sysctl >/dev/null 2>&1; then
  sysctl -p "$SYSCTL_FILE" >/dev/null 2>&1 || sysctl -w vm.swappiness=10 vm.vfs_cache_pressure=50 >/dev/null 2>&1 || true
fi
ok "vm.swappiness=10 y vfs_cache_pressure=50 persistidos en $SYSCTL_FILE"

# ── 3. Resumen ───────────────────────────────────────────────────────────────
echo
echo "------------------------------------------------------------"
free -h 2>/dev/null || true
echo "------------------------------------------------------------"
echo "swappiness actual : $(cat /proc/sys/vm/swappiness 2>/dev/null)"
echo "swap activo       : $(swapon --show=NAME,SIZE --noheadings 2>/dev/null | tr '\n' ' ')"
echo
ok "Memoria optimizada. El panel/xray/core tienen margen de swap."
echo "   Recomendacion adicional del propio aviso: reduce protocolos/dominios"
echo "   activos en el Panel (cada protocolo crea inbounds por usuario) si"
echo "   quieres bajar el consumo base de RAM."
echo
