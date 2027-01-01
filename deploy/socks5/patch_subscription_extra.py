#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SocksDeck - Parche de suscripciones para proxies extra (KodexDev/SOCKS).

Parchea de forma idempotente `hiddifypanel/panel/user/user.py`:

1. Inserta un cargador minimo que llama a
   /opt/hiddify-manager/scripts/common/socksdeck_subscription_hook.py
2. En `links_imp`, tras renderizar el bloque "sublink", invoca el hook antes
   de codificar en base64. Esto cubre /sub/, /sub64/, /all.txt y la suscripcion
   automatica de v2rayNG/Hiddify.
3. En `_render_core_config`, antes de devolver el texto, invoca el hook para
   inyectar el/los proxy(s) en JSON sing-box/hiddify-core, Xray y Clash.

El hook lee:
    /opt/hiddify-manager/socksdeck_extra_links.txt
(una linea share por proxy; admite {uuid} para credenciales por-usuario).

Uso:
    python3 patch_subscription_extra.py [ruta/a/user.py ...]

Codigos de salida:
    0  todos los archivos ya estaban parcheados
    10 al menos un archivo fue parcheado (reiniciar hiddify-panel)
    1  no se encontro user.py o el parche genero sintaxis invalida
"""
from __future__ import annotations

import ast
import datetime as _dt
import glob as _glob
import pathlib
import re
import sys

HOOK_PATH = "/opt/hiddify-manager/scripts/common/socksdeck_subscription_hook.py"

MARK_FUNC = "SOCKSDECK_SUB_HOOK_LOADER"
MARK_LINKS = "SOCKSDECK_SUB_HOOK_LINKS"
MARK_CORE = "SOCKSDECK_SUB_HOOK_CORE"

LOADER_FUNC = '''
# ''' + MARK_FUNC + '''_START
def _socksdeck_apply_sub_hook(core, text, common=None):
    """Carga el hook externo de SocksDeck y aplica inyeccion de proxies."""
    try:
        import sys as _sd_sys
        import importlib.util as _sd_ilu
        _sd_mod = _sd_sys.modules.get("socksdeck_subscription_hook")
        if _sd_mod is None:
            _sd_spec = _sd_ilu.spec_from_file_location(
                "socksdeck_subscription_hook",
                "''' + HOOK_PATH + '''",
            )
            _sd_mod = _sd_ilu.module_from_spec(_sd_spec)
            _sd_sys.modules["socksdeck_subscription_hook"] = _sd_mod
            _sd_spec.loader.exec_module(_sd_mod)
        return _sd_mod.apply_extra(core, text, common)
    except Exception:
        return text
# ''' + MARK_FUNC + '''_END

'''

LINKS_CALL = '''            # ''' + MARK_LINKS + '''_START
            try:
                resp = _socksdeck_apply_sub_hook("sublink", resp, c)
            except Exception:
                pass
            # ''' + MARK_LINKS + '''_END
'''

CORE_CALL = '''        # ''' + MARK_CORE + '''_START
        try:
            text = _socksdeck_apply_sub_hook(core, text, common)
        except Exception:
            pass
        # ''' + MARK_CORE + '''_END
        return text
'''

LINKS_EXACT = '            resp = self._render_core_config("sublink", c, pretty=False)\n'
CORE_EXACT = "        return text\n"

LINKS_RE = re.compile(
    r'(?m)^(?P<indent>[ \t]*)resp = self\._render_core_config\("sublink", c, pretty=False\)[ \t]*\n'
)
CORE_RE = re.compile(r"(?m)^(?P<indent>[ \t]*)return text[ \t]*\n")
CLASS_RE = re.compile(r"(?m)^class UserView\s*\(")


def candidate_paths() -> list[pathlib.Path]:
    paths: list[pathlib.Path] = []

    # 1) El modulo que realmente importa el Python que ejecuta el parche.
    try:
        import importlib.util

        spec = importlib.util.find_spec("hiddifypanel")
        if spec and spec.submodule_search_locations:
            paths.append(
                pathlib.Path(list(spec.submodule_search_locations)[0])
                / "panel"
                / "user"
                / "user.py"
            )
    except Exception:
        pass

    # 2) Rutas habituales de la instalacion todo-en-uno de Hiddify.
    patterns = [
        "/opt/hiddify-manager/hiddifypanel/panel/user/user.py",
        "/opt/hiddify-manager/.venv313/lib/python3.*/site-packages/hiddifypanel/panel/user/user.py",
        "/opt/hiddify-manager/.venv/lib/python3.*/site-packages/hiddifypanel/panel/user/user.py",
        "/opt/hiddify-manager/venv/lib/python3.*/site-packages/hiddifypanel/panel/user/user.py",
        "/usr/local/lib/python3.*/dist-packages/hiddifypanel/panel/user/user.py",
        "/usr/lib/python3/dist-packages/hiddifypanel/panel/user/user.py",
    ]
    for pattern in patterns:
        for match in _glob.glob(pattern):
            paths.append(pathlib.Path(match))

    # Deduplicar conservando orden.
    out: list[pathlib.Path] = []
    seen: set[str] = set()
    for p in paths:
        try:
            rp = str(p.resolve())
        except Exception:
            rp = str(p)
        if rp in seen:
            continue
        seen.add(rp)
        out.append(p)
    return out


def _insert_loader(text: str) -> tuple[str, bool]:
    if MARK_FUNC in text:
        return text, False
    m = CLASS_RE.search(text)
    if not m:
        raise RuntimeError("no se encontro 'class UserView(' para insertar el cargador")
    pos = m.start()
    return text[:pos] + LOADER_FUNC + text[pos:], True


def _insert_links_call(text: str) -> tuple[str, bool]:
    if MARK_LINKS in text:
        return text, False
    if LINKS_EXACT in text:
        return text.replace(LINKS_EXACT, LINKS_EXACT + LINKS_CALL, 1), True

    m = LINKS_RE.search(text)
    if not m:
        raise RuntimeError("no se encontro la llamada sublink a _render_core_config")
    indent = m.group("indent")
    call = "\n".join(
        (line[12:] if line.startswith("            ") else line)
        for line in LINKS_CALL.splitlines()
    )
    # Reindentar al nivel real detectado.
    call = "\n".join((indent + line if line.strip() else line) for line in call.splitlines()) + "\n"
    return text[: m.end()] + call + text[m.end():], True


def _insert_core_call(text: str) -> tuple[str, bool]:
    if MARK_CORE in text:
        return text, False
    if CORE_EXACT in text:
        return text.replace(CORE_EXACT, CORE_CALL, 1), True

    matches = list(CORE_RE.finditer(text))
    if not matches:
        raise RuntimeError("no se encontro 'return text' en _render_core_config")
    m = matches[-1]
    indent = m.group("indent")
    block_lines = CORE_CALL.splitlines()
    # CORE_CALL ya tiene indentacion de 8 espacios; ajustar si el archivo usa otra.
    adjusted: list[str] = []
    for line in block_lines:
        if line.startswith("        "):
            adjusted.append(indent + line[8:])
        elif line.strip():
            adjusted.append(indent + line.lstrip())
        else:
            adjusted.append("")
    block = "\n".join(adjusted) + "\n"
    return text[: m.start()] + block + text[m.end():], True


def patch_file(path: pathlib.Path) -> int:
    if not path.is_file():
        print(f"[XX] no existe: {path}")
        return 1

    original = path.read_text(encoding="utf-8", errors="replace")
    text = original
    changed_any = False

    try:
        # Insertar las llamadas ANTES que el cargador: el cargador contiene su
        # propio `return text` y el reemplazo exacto podria apuntar a el.
        text, changed = _insert_core_call(text)
        changed_any |= changed
        text, changed = _insert_links_call(text)
        changed_any |= changed
        text, changed = _insert_loader(text)
        changed_any |= changed
    except Exception as exc:
        print(f"[XX] {path}: {exc}")
        return 1

    if not changed_any:
        print(f"[OK] ya parcheado: {path}")
        return 0

    try:
        ast.parse(text)
    except SyntaxError as exc:
        print(f"[XX] el parche genero Python invalido en {path}: {exc}")
        return 1

    stamp = _dt.datetime.now().strftime("%Y%m%d%H%M%S")
    backup = path.with_suffix(path.suffix + f".bak-sdsub-{stamp}")
    try:
        backup.write_text(original, encoding="utf-8")
        path.write_text(text, encoding="utf-8")
    except Exception as exc:
        print(f"[XX] no se pudo escribir {path}: {exc}")
        return 1

    print(f"[OK] parche aplicado: {path}")
    print(f"     backup: {backup}")
    return 10


def main(argv: list[str]) -> int:
    if len(argv) > 1:
        paths = [pathlib.Path(a) for a in argv[1:]]
    else:
        paths = candidate_paths()

    if not paths:
        print("[XX] No se encontro hiddifypanel/panel/user/user.py")
        print("     Pasa la ruta explicitamente: python3 patch_subscription_extra.py /ruta/user.py")
        return 1

    worst = 0
    for path in paths:
        rc = patch_file(path)
        if rc == 1:
            worst = 1
        elif rc == 10 and worst != 1:
            worst = 10
    return worst


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
