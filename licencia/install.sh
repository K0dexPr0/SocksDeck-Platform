#!/usr/bin/env bash
# =============================================================================
# ADM · install.sh — instalador del proyecto (oficina de licencias + panel + métodos)
# Uso: sudo bash install.sh [--key KEY] [--api URL]
# =============================================================================
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KEY=""
API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"

usage() {
  cat <<'EOF'
ADM SocksDeck install

Usage:
  sudo bash install.sh [--key KEY] [--api URL]

Options:
  --key KEY   ADM license key to store in /root/.adm/key.
              Format: ADM-XXXX-XXXX-XXXX (each X is A-Z or 0-9).
              Generate a real key with: bash licencia/new-key.sh
  --api URL   License office API base URL (default https://api.socksdeck-jdlc.online/v1)
  --help      Show this help
EOF
}

while (($#)); do
  case "$1" in
    --key) [[ $# -ge 2 ]] || { echo "falta valor para --key" >&2; exit 64; }; KEY="$2"; shift 2 ;;
    --api) [[ $# -ge 2 ]] || { echo "falta valor para --api" >&2; exit 64; }; API="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "argumento desconocido: $1" >&2; exit 64 ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || { echo "root requerido" >&2; exit 20; }

# 1) Estado de licencia
install -d -o root -g root -m 0700 /root/.adm
if [[ -n "$KEY" ]]; then
  printf '%s\n' "$KEY" > /root/.adm/key
  chmod 0600 /root/.adm/key
  printf '{"api":"%s","key":"%s","aplicada":"%s"}\n' \
    "$API" "$KEY" "$(date -u +%FT%TZ)" > /root/.adm/estado.json
  chmod 0600 /root/.adm/estado.json
fi

# 2) Árbol ADM en /root/adm
install -d -o root -g root -m 0700 /root/adm
for d in lib etc modules panel; do
  if [[ -e "$SCRIPT_DIR/$d" ]]; then cp -a "$SCRIPT_DIR/$d" /root/adm/; fi
done
install -d -o root -g root -m 0755 /etc/adm /var/log/adm
install -d -o root -g root -m 0700 /root/adm/estado

# 3) El menú del panel referencia modules/metodos relativo a panel/
if [[ -d /root/adm/modules/metodos && ! -e /root/adm/panel/modules/metodos ]]; then
  install -d -m 755 /root/adm/panel/modules
  cp -a /root/adm/modules/metodos /root/adm/panel/modules/
fi

# 4) Permisos de ejecución
chmod +x /root/adm/lib/*.sh 2>/dev/null || true
chmod +x /root/adm/modules/metodos/*.sh 2>/dev/null || true
chmod +x /root/adm/panel/modules/*.sh 2>/dev/null || true
chmod +x /root/adm/panel/bin/adm 2>/dev/null || true

# 5) Lanzador global adm
cat > /usr/local/bin/adm <<'EOF'
#!/usr/bin/env bash
exec bash /root/adm/panel/modules/metodos.sh
EOF
chmod 0755 /usr/local/bin/adm

# 6) Cron de los módulos de métodos (si existen)
if [[ -d /root/adm/modules/metodos ]]; then
  if [[ -f /root/adm/etc/cron.d/adm-met ]]; then
    install -D -m 0644 /root/adm/etc/cron.d/adm-met /etc/cron.d/adm-met
  else
    cat > /etc/cron.d/adm-met <<'EOF'
*/5 * * * * root bash /root/adm/modules/metodos/92-monitor.sh >/dev/null 2>&1
30 4 * * *  root bash /root/adm/modules/metodos/91-vencimientos.sh >/dev/null 2>&1
0 */6 * * * root bash /root/adm/modules/metodos/96-rotacion.sh >/dev/null 2>&1
0 3 * * *   root bash /root/adm/modules/metodos/93-backup.sh >/dev/null 2>&1
EOF
    chmod 0644 /etc/cron.d/adm-met
  fi
fi

echo "status=installed"
echo "adm_dir=/root/adm"
echo "panel_module=/root/adm/panel/modules/metodos.sh"
echo "license_api=$API"
if [[ -n "$KEY" ]]; then echo "license_key=stored"; else echo "license_key=missing"; fi
