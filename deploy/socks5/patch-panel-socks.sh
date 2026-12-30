#!/bin/bash
# =============================================================================
# SocksDeck - Parche persistente del validador SOCKS de Hiddify Panel.
#
# Idempotente. Pensado para ejecutarse:
#   - una vez por el instalador,
#   - por /etc/cron.d/socks-panel-patch (repara tras actualizar el panel por pip),
#   - o manualmente.
#
# Salidas del parche Python: 0 ya-parcheado (sin reinicio), 10 parche aplicado
# (reinicia hiddify-panel), otros = error (no reinicia).
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /tmp)"
PATCH_PY="$SCRIPT_DIR/patch_panel_socks.py"

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root (sudo)." >&2; exit 77; }
[ -f "$PATCH_PY" ] || { echo "Falta $PATCH_PY" >&2; exit 1; }

# Localizar custom_proxy_validate.py dentro del venv (python3.X) o del sistema
TARGET=""
for cand in \
  "$HIDDIFY_DIR"/.venv313/lib/python3.*/site-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  "$HIDDIFY_DIR"/.venv/lib/python3.*/site-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  /usr/local/lib/python3.*/dist-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  /usr/lib/python3/dist-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py ; do
  # shellcheck disable=SC2086
  for f in $cand; do [ -f "$f" ] && TARGET="$f" && break 2; done
done

PYBIN="python3"
[ -x "$HIDDIFY_DIR/.venv313/bin/python" ] && PYBIN="$HIDDIFY_DIR/.venv313/bin/python"
[ -x "$HIDDIFY_DIR/.venv/bin/python" ] && PYBIN="$HIDDIFY_DIR/.venv/bin/python"

if [ -z "$TARGET" ]; then
  # Via import del propio panel
  TARGET="$("$PYBIN" - <<'PYLOC' 2>/dev/null
import importlib.util, pathlib
spec = importlib.util.find_spec("hiddifypanel")
if spec and spec.submodule_search_locations:
    p = pathlib.Path(list(spec.submodule_search_locations)[0]) / "proxy_v3" / "custom_proxy_validate.py"
    print(p if p.is_file() else "")
PYLOC
)"
fi

[ -n "$TARGET" ] && [ -f "$TARGET" ] || { echo "No se encontro custom_proxy_validate.py (¿panel instalado?)." >&2; exit 1; }

"$PYBIN" "$PATCH_PY" "$TARGET"
rc=$?

if [ "$rc" -eq 10 ]; then
  echo "[socks-panel-patch] Parche nuevo aplicado; reiniciando hiddify-panel..."
  systemctl restart hiddify-panel 2>/dev/null \
    && echo "[socks-panel-patch] hiddify-panel reiniciado." \
    || echo "[socks-panel-patch] AVISO: no se pudo reiniciar hiddify-panel; hazlo manualmente."
elif [ "$rc" -eq 0 ]; then
  echo "[socks-panel-patch] El validador ya estaba parcheado."
else
  echo "[socks-panel-patch] El parche devolvio codigo $rc (posible version nueva del panel)." >&2
fi
exit 0
