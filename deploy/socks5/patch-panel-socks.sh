#!/bin/bash
# =============================================================================
# SocksDeck - Parche en caliente del validador SOCKS del Panel (Tarea A)
#
# Permite en el Proxy Editor web un inbound SOCKS directo (TLS=none) con
# listen=0.0.0.0 y puerto estatico, sin relajar el resto de validaciones.
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/deploy/socks5/patch-panel-socks.sh | sudo bash
#
# Idempotente. Tras actualizar Hiddify Panel (pip) hay que volver a ejecutarlo.
# =============================================================================
set -u

HIDDIFY_DIR="${HIDDIFY_DIR:-/opt/hiddify-manager}"
FILES_BASE="${FILES_BASE:-https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main}"
REL_PY="deploy/socks5/patch_panel_socks.py"

[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root (sudo)." >&2; exit 77; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /tmp)"
PY_PATCH=""
if [ -f "$SCRIPT_DIR/patch_panel_socks.py" ]; then
  PY_PATCH="$SCRIPT_DIR/patch_panel_socks.py"
else
  PY_PATCH="$(mktemp /tmp/patch_panel_socks.XXXXXX.py)"
  curl -fsSL --retry 3 "$FILES_BASE/$REL_PY" -o "$PY_PATCH" || { echo "No se pudo descargar patch_panel_socks.py" >&2; exit 1; }
fi

# Localizar custom_proxy_validate.py dentro del venv (python3.X) o del sistema
TARGET=""
for cand in \
  "$HIDDIFY_DIR"/.venv313/lib/python3.*/site-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  "$HIDDIFY_DIR"/.venv/lib/python3.*/site-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  /usr/lib/python3/dist-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py \
  /usr/local/lib/python3.*/dist-packages/hiddifypanel/proxy_v3/custom_proxy_validate.py ; do
  for f in $cand; do [ -f "$f" ] && TARGET="$f" && break 2; done
done

if [ -z "$TARGET" ]; then
  # Preguntar al propio Python del venv donde esta el paquete
  for PY in "$HIDDIFY_DIR/.venv313/bin/python" "$HIDDIFY_DIR/.venv/bin/python" python3; do
    command -v "$PY" >/dev/null 2>&1 || [ -x "$PY" ] || continue
    TARGET="$("$PY" - <<'PYLOC' 2>/dev/null
import importlib.util, pathlib
spec = importlib.util.find_spec("hiddifypanel")
if spec and spec.submodule_search_locations:
    p = pathlib.Path(list(spec.submodule_search_locations)[0]) / "proxy_v3" / "custom_proxy_validate.py"
    print(p if p.is_file() else "")
PYLOC
)"
    [ -n "$TARGET" ] && break
  done
fi

[ -n "$TARGET" ] && [ -f "$TARGET" ] || { echo "No se encontro custom_proxy_validate.py (¿panel instalado?)." >&2; exit 1; }
echo "Objetivo: $TARGET"

PYBIN="python3"
[ -x "$HIDDIFY_DIR/.venv313/bin/python" ] && PYBIN="$HIDDIFY_DIR/.venv313/bin/python"
"$PYBIN" "$PY_PATCH" "$TARGET" || exit $?

# Reiniciar el panel para que cargue el modulo parcheado
if command -v systemctl >/dev/null 2>&1; then
  systemctl restart hiddify-panel 2>/dev/null \
    && echo "[OK] hiddify-panel reiniciado." \
    || echo "[!] Reinicia el panel manualmente: systemctl restart hiddify-panel"
fi

echo
echo "Listo. En el Proxy Editor, un inbound SOCKS con TLS=none ya puede usar"
echo "listen 0.0.0.0 y puerto estatico. El inbound SOCKS multi-usuario gestionado"
echo "por 'socks-manager' se inyecta aparte en xray.json (tag socks5-direct-in)."
