#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Parche idempotente de SocksDeck para el validador de proxies de Hiddify-Panel.

Permite que un inbound SOCKS directo (TLS=none) use listen=0.0.0.0 y un puerto
numerico estatico en el Proxy Editor web, sin relajar el resto de validaciones.

Archivo objetivo (instalado por pip en el VPS):
  /opt/hiddify-manager/.venv313/lib/python3.*/site-packages/
      hiddifypanel/proxy_v3/custom_proxy_validate.py

Uso:
  python3 patch_panel_socks.py /ruta/a/custom_proxy_validate.py

El parche esta marcado con `socksdeck-socks-direct` y crea una copia .bak.
Solo biblioteca estandar (3.10-3.13).
"""
from __future__ import annotations

import datetime as _dt
import pathlib
import sys

MARK = "socksdeck-socks-direct"

# (descripcion, cadena exacta a buscar, reemplazo)
REPLACEMENTS = [
    (
        "listen_non_custom -> permite 0.0.0.0 en inbound socks",
        '        elif listen != "127.0.0.1":',
        '        elif listen != "127.0.0.1" and not re.search(r\'"protocol"\\s*:\\s*"socks"\', compiled_text or ""):  # '
        + MARK
        + "\n"
        '            # SocksDeck: SOCKS directo (tls=none) puede escuchar en 0.0.0.0',
    ),
    (
        "hardcoded_port (xray) -> permite puerto estatico en socks",
        '        if re.search(r\'"port"\\s*:\\s*\\d+\', text) and not has_port:',
        '        if re.search(r\'"port"\\s*:\\s*\\d+\', text) and not has_port and not re.search(r\'"protocol"\\s*:\\s*"socks"\', text or ""):  # '
        + MARK,
    ),
    (
        "hardcoded_port (hiddify-core) -> permite listen_port estatico en socks",
        '        if re.search(r\'"listen_port"\\s*:\\s*\\d+\', text) and not has_port:',
        '        if re.search(r\'"listen_port"\\s*:\\s*\\d+\', text) and not has_port and not re.search(r\'"protocol"\\s*:\\s*"socks"\', text or ""):  # '
        + MARK,
    ),
]


def patch_file(path: pathlib.Path) -> int:
    if not path.is_file():
        print(f"[XX] no existe: {path}")
        return 2
    text = path.read_text(encoding="utf-8", errors="replace")
    if MARK in text:
        print(f"[OK] ya estaba parcheado: {path}")
        return 0  # sin cambios

    original = text
    applied = 0
    for desc, old, new in REPLACEMENTS:
        count = text.count(old)
        if count == 0:
            print(f"[!!] patron no encontrado (¿version distinta?): {desc}")
            continue
        if count > 1:
            print(f"[!!] patron ambiguo x{count}, se omite: {desc}")
            continue
        text = text.replace(old, new, 1)
        applied += 1
        print(f"[OK] {desc}")

    if applied == 0:
        print("[XX] no se aplico ningun cambio; version de panel no compatible.")
        return 1

    backup = path.with_suffix(path.suffix + f".bak-socksdeck-{_dt.datetime.now():%Y%m%d%H%M%S}")
    backup.write_text(original, encoding="utf-8")
    path.write_text(text, encoding="utf-8")
    print(f"[OK] backup: {backup}")
    print(f"[OK] parche aplicado ({applied}/{len(REPLACEMENTS)}) en {path}")
    return 10  # cambio real: el wrapper reinicia el panel


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("uso: patch_panel_socks.py /ruta/a/custom_proxy_validate.py")
        raise SystemExit(64)
    raise SystemExit(patch_file(pathlib.Path(sys.argv[1])))
