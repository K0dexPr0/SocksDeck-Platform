#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SocksDeck <-> Hiddify Panel admin-API bridge.

Gestiona USUARIOS NATIVOS del panel (no inyeccion manual de xray.json) para que
aparezcan en la interfaz web y el panel les registre trafico, caducidad y limites.

Funciona en el VPS con solo la biblioteca estandar. Descubre el path secreto del
admin y la API key (uuid del admin) desde data/current.json, o por variables:
  SOCKS_PANEL_BASE   (ej. https://127.0.0.1)
  SOCKS_PANEL_SECRET (proxy_path admin, ej. kTy3... )
  SOCKS_PANEL_KEY    (uuid del admin)

Subcomandos:
  health
  list [--json]
  create  --name N [--days D] [--gb G] [--comment C]
  bulk    --prefix P --count N [--days D] [--gb G]
  import  --file F [--days D] [--gb G]
  renew   --uuid U --days D
  delete  --uuid U [--yes]
  export  [--csv /ruta] [--proxies /ruta]
  socks-endpoint
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import secrets
import socket
import ssl
import sys
import textwrap
import time
import urllib.error
import urllib.request
from pathlib import Path

HIDDIFY_DIR = Path(os.environ.get("HIDDIFY_DIR", "/opt/hiddify-manager"))
CURRENT_JSON = HIDDIFY_DIR / "data" / "current.json"
CONF_FILE = HIDDIFY_DIR / "socks_panel.conf"
EXPORT_CSV = Path("/root/socks_panel_users.csv")
EXPORT_PROXIES = Path("/root/proxies_socks5_export.txt")
GENERATED_DIR = HIDDIFY_DIR / "generated"

# El panel corre detras de HAProxy con certificado autofirmado en el acceso local.
_SSL = ssl._create_unverified_context()  # noqa: SLF001


# ── Descubrimiento de credenciales ────────────────────────────────────────────
def _read_conf() -> dict[str, str]:
    out: dict[str, str] = {}
    if CONF_FILE.is_file():
        for line in CONF_FILE.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip().strip('"').strip("'")
    return out


def discover() -> tuple[str, str, str]:
    """Devuelve (base_url, secret, api_key)."""
    conf = _read_conf()
    base = os.environ.get("SOCKS_PANEL_BASE") or conf.get("SOCKS_PANEL_BASE") or "https://127.0.0.1"
    secret = os.environ.get("SOCKS_PANEL_SECRET") or conf.get("SOCKS_PANEL_SECRET") or ""
    key = os.environ.get("SOCKS_PANEL_KEY") or conf.get("SOCKS_PANEL_KEY") or ""

    if (not secret or not key) and CURRENT_JSON.is_file():
        try:
            data = json.loads(CURRENT_JSON.read_text(encoding="utf-8", errors="replace"))
            links = data.get("admin_links") or data.get("panel_links") or []
            blob = " ".join(links) if isinstance(links, list) else str(links)
            m = re.search(r"/([A-Za-z0-9_\-]{4,})/([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})/?", blob)
            if m:
                secret = secret or m.group(1)
                key = key or m.group(2)
            # a veces el api key es el uuid del admin en otro campo
            key = key or str(data.get("admin_uuid") or data.get("uuid") or "")
        except Exception:
            pass

    # No abortar aqui: los argumentos CLI pueden aportar secret/key (o usarse en tests).
    return base.rstrip("/"), secret, key


# ── Cliente HTTP ──────────────────────────────────────────────────────────────
class Panel:
    def __init__(self, base: str, secret: str, key: str):
        self.base, self.secret, self.key = base, secret, key

    def _url(self, path: str) -> str:
        return f"{self.base}/{self.secret}/api/v2/admin{path}"

    def call(self, method: str, path: str, body: dict | None = None, timeout: int = 60):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(
            self._url(path), data=data, method=method,
            headers={
                "Hiddify-API-Key": self.key,
                "Accept": "application/json",
                "Content-Type": "application/json",
                "User-Agent": "socks-manager/2.0",
            })
        try:
            with urllib.request.urlopen(req, context=_SSL, timeout=timeout) as r:
                raw = r.read().decode("utf-8", "replace")
                return r.status, (json.loads(raw) if raw.strip() else None)
        except urllib.error.HTTPError as e:
            raw = e.read().decode("utf-8", "replace")
            try:
                detail = json.loads(raw)
            except Exception:
                detail = raw[:500]
            raise RuntimeError(f"API {method} {path} -> {e.code}: {detail}") from None
        except urllib.error.URLError as e:
            # Reintento contra el origen publico de current.json si es localhost
            if "127.0.0.1" in self.base:
                alt = _public_origin()
                if alt:
                    self.base = alt.rstrip("/")
                    return self.call(method, path, body, timeout)
            raise RuntimeError(f"No se puede conectar al panel ({self.base}): {e}") from None


def _public_origin() -> str | None:
    try:
        data = json.loads(CURRENT_JSON.read_text(encoding="utf-8", errors="replace"))
        links = data.get("admin_links") or data.get("panel_links") or []
        for link in links if isinstance(links, list) else []:
            m = re.match(r"https?://[^/]+", str(link))
            if m and "127.0.0.1" not in m.group(0):
                return m.group(0)
    except Exception:
        return None
    return None


# ── Utilidades de fecha / formato ──────────────────────────────────────────────
def parse_date(s: str | None) -> dt.date | None:
    if not s:
        return None
    try:
        return dt.datetime.strptime(str(s)[:10], "%Y-%m-%d").date()
    except Exception:
        return None


def user_expiry(u: dict) -> dt.date | None:
    start = parse_date(u.get("start_date"))
    days = u.get("package_days")
    if start and isinstance(days, (int, float)):
        return start + dt.timedelta(days=int(days))
    return None


def days_left(u: dict) -> int | None:
    exp = user_expiry(u)
    if not exp:
        return None
    return (exp - dt.date.today()).days


def fmt_gb(v) -> str:
    try:
        return f"{float(v or 0):.2f}"
    except Exception:
        return "0"


def short(uuid: str) -> str:
    return (uuid or "")[:8]


# ── Operaciones ────────────────────────────────────────────────────────────────
def cmd_health(p: Panel, _a) -> int:
    st, me = p.call("GET", "/me/")
    print(f"OK panel={p.base} admin={me.get('name')} role={me.get('mode')} uuid={me.get('uuid')}")
    return 0


def cmd_list(p: Panel, a) -> int:
    _, users = p.call("GET", "/user/")
    users = users or []
    if getattr(a, "json", False):
        print(json.dumps(users, ensure_ascii=False, indent=2))
        return 0
    print("=" * 60)
    print(" USUARIOS · TRAFICO · CADUCIDAD")
    print("=" * 60)
    for u in users:
        dl = days_left(u)
        if not u.get("enable", True) or (dl is not None and dl < 0):
            state = "EXPIRADO" if (dl is not None and dl < 0) else "DESHABILITADO"
        else:
            state = "ACTIVO"
        exp = user_expiry(u)
        print()
        print(f"* {u.get('name')}   [{state}]")
        print(f"    UUID   : {u.get('uuid')}")
        print(f"    Dias   : {('∞' if dl is None else dl)}   "
              f"Expira: {exp.isoformat() if exp else '-'}")
        print(f"    Consumo: {fmt_gb(u.get('current_usage_GB'))} / "
              f"{fmt_gb(u.get('usage_limit_GB'))} GB")
        print(f"    Online : {str(u.get('last_online') or '-')[:19]}")
    print()
    print("-" * 60)
    print(f"Total: {len(users)}")
    return 0


def _create_one(p: Panel, name: str, days: int, gb: float, comment: str = "") -> dict:
    payload = {"name": name, "package_days": int(days), "usage_limit_GB": float(gb)}
    if comment:
        payload["comment"] = comment
    _, u = p.call("POST", "/user/", payload)
    return u


def cmd_create(p: Panel, a) -> int:
    u = _create_one(p, a.name, a.days, a.gb, a.comment or "")
    exp = user_expiry(u)
    print(f"CREADO name={u.get('name')} uuid={u.get('uuid')} expira={exp} dias={a.days} gb={a.gb}")
    return 0


def cmd_bulk(p: Panel, a) -> int:
    made = []
    for i in range(1, a.count + 1):
        name = f"{a.prefix}{i:03d}"
        try:
            u = _create_one(p, name, a.days, a.gb, f"bulk {a.prefix}")
            made.append(u)
            print(f"[{i}/{a.count}] {name} {u.get('uuid')}")
        except Exception as e:
            print(f"[{i}/{a.count}] ERROR {name}: {e}", file=sys.stderr)
    print(f"Generados {len(made)}/{a.count}")
    return 0 if made else 1


def _parse_import_line(line: str, default_days: int, default_gb: float):
    """name | name:days | name:days:gb | user:pass:YYYY-MM-DD (formato legado)."""
    parts = line.split(":")
    if len(parts) >= 3 and re.match(r"^\d{4}-\d{2}-\d{2}$", parts[-1].strip()):
        name = parts[0].strip()
        end = parse_date(parts[-1].strip())
        days = max(1, (end - dt.date.today()).days) if end else default_days
        return name, days, default_gb
    name = parts[0].strip()
    days = int(parts[1]) if len(parts) > 1 and parts[1].strip().isdigit() else default_days
    gb = float(parts[2]) if len(parts) > 2 and re.match(r"^\d+(\.\d+)?$", parts[2].strip()) else default_gb
    return name, days, gb


def cmd_import(p: Panel, a) -> int:
    path = Path(a.file)
    if not path.is_file():
        print(f"archivo no existe: {path}", file=sys.stderr)
        return 2
    ok = fail = 0
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        try:
            name, days, gb = _parse_import_line(line, a.days, a.gb)
            if not name:
                continue
            u = _create_one(p, name, days, gb, "import")
            ok += 1
            print(f"OK {name} {u.get('uuid')} ({days}d/{gb}GB)")
        except Exception as e:
            fail += 1
            print(f"ERROR '{line[:40]}': {e}", file=sys.stderr)
    print(f"Importados={ok} fallidos={fail}")
    return 0 if ok else 1


def cmd_renew(p: Panel, a) -> int:
    _, users = p.call("GET", "/user/")
    u = next((x for x in (users or []) if x.get("uuid") == a.uuid or x.get("uuid", "").startswith(a.uuid)), None)
    if not u:
        print("usuario no encontrado", file=sys.stderr)
        return 2
    current_exp = user_expiry(u) or dt.date.today()
    base = max(current_exp, dt.date.today())
    new_exp = base + dt.timedelta(days=a.days)
    total_days = max(1, (new_exp - dt.date.today()).days)
    _, updated = p.call("PATCH", f"/user/{u['uuid']}/", {
        "start_date": dt.date.today().isoformat(),
        "package_days": total_days,
    })
    print(f"RENOVADO {u.get('name')} {u.get('uuid')} nueva_expiracion={new_exp}")
    return 0


def cmd_delete(p: Panel, a) -> int:
    if not a.yes:
        print("usa --yes para confirmar", file=sys.stderr)
        return 2
    _, users = p.call("GET", "/user/")
    u = next((x for x in (users or []) if x.get("uuid") == a.uuid or x.get("uuid", "").startswith(a.uuid)), None)
    if not u:
        print("usuario no encontrado", file=sys.stderr)
        return 2
    p.call("DELETE", f"/user/{u['uuid']}/")
    print(f"ELIMINADO {u.get('name')} {u.get('uuid')}")
    return 0


def _scan_socks_inbounds() -> list[dict]:
    found = []
    for cfg_name in ("hiddify-core.json", "xray.json"):
        f = GENERATED_DIR / cfg_name
        if not f.is_file():
            continue
        try:
            cfg = json.loads(f.read_text(encoding="utf-8", errors="replace"))
        except Exception:
            continue
        for ib in cfg.get("inbounds", []) or []:
            proto = str(ib.get("protocol") or ib.get("type") or "").lower()
            if proto == "socks":
                found.append({
                    "file": cfg_name,
                    "tag": ib.get("tag"),
                    "listen": ib.get("listen"),
                    "port": ib.get("port"),
                    "settings": ib.get("settings", {}),
                })
    return found


def cmd_pick(p: Panel, _a) -> int:
    """Lineas TSV uuid<TAB>etiqueta para construir menus whiptail."""
    _, users = p.call("GET", "/user/")
    for u in users or []:
        dl = days_left(u)
        state = "EXP" if (dl is not None and dl < 0) else ("off" if not u.get("enable", True) else "ok")
        label = f"{u.get('name')} | {state} | {dl if dl is not None else '∞'}d | {fmt_gb(u.get('current_usage_GB'))}GB"
        print(f"{u.get('uuid')}\t{label}")
    return 0


def cmd_socks_enable(p: Panel, _a) -> int:
    """Activa el switch nativo socks_enable del panel (idempotente)."""
    _, cur = p.call("GET", "/protocols/")
    items = (cur or {}).get("items", [])
    socks = next((i for i in items if i.get("key") == "socks_enable"), None)
    if socks and socks.get("enabled"):
        print("socks_enable ya estaba activo")
        return 0
    _, res = p.call("PUT", "/protocols/", {"values": {"socks_enable": True}})
    print("socks_enable activado; restart_mode=", (res or {}).get("restart_mode"))
    return 0


def cmd_socks_endpoint(p: Panel, _a) -> int:
    inbound = _scan_socks_inbounds()
    print(json.dumps(inbound, ensure_ascii=False, indent=2))
    if not inbound:
        print("# No se encontro inbound SOCKS en generated/. Revisa que socks_enable=true y aplica config.", file=sys.stderr)
        return 1
    return 0


def cmd_export(p: Panel, a) -> int:
    _, users = p.call("GET", "/user/")
    users = [u for u in (users or []) if u.get("enable", True)]
    # CSV completo
    csv_path = Path(a.csv)
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    import csv
    with csv_path.open("w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["name", "uuid", "expiry", "days_left", "usage_GB", "limit_GB", "enable"])
        for u in users:
            w.writerow([u.get("name"), u.get("uuid"), user_expiry(u), days_left(u),
                        f"{float(u.get('current_usage_GB') or 0):.3f}",
                        f"{float(u.get('usage_limit_GB') or 0):.1f}", u.get("enable")])
    print(f"CSV: {csv_path} ({len(users)} usuarios)")

    # Mejor esfuerzo de lineas IP:PUERTO:UUID:PASS para el inbound SOCKS del panel
    inbounds = _scan_socks_inbounds()
    pub_ip = _public_ip()
    lines = []
    for ib in inbounds:
        port = ib.get("port")
        settings = ib.get("settings") or {}
        accounts = settings.get("accounts") or settings.get("users") or []
        # mapa uuid -> password si el inbound las trae
        pw_by_user = {}
        for acc in accounts:
            if isinstance(acc, dict):
                pw_by_user[str(acc.get("user") or acc.get("username"))] = acc.get("pass") or acc.get("password") or ""
        for u in users:
            uuid = u.get("uuid")
            pw = pw_by_user.get(uuid, "")
            lines.append(f"{pub_ip}:{port}:{uuid}:{pw}")
    if lines:
        proxies_path = Path(a.proxies)
        proxies_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        print(f"PROXIES: {proxies_path} ({len(lines)} lineas)")
    else:
        print("# Export SOCKS IP:PUERTO:USER:PASS omitido: no se detecto inbound SOCKS publico con cuentas.")
        print("# El CSV incluye UUIDs; usa los enlaces de suscripcion del panel para cada usuario.")
    return 0


def _public_ip() -> str:
    import urllib.request as _u
    for url in ("https://api.ipify.org", "https://ifconfig.me/ip"):
        try:
            return _u.urlopen(url, timeout=8).read().decode().strip()
        except Exception:
            continue
    return "SERVER_IP"


# ── KodexDev: proxies SOCKS directos como Custom Proxies del Panel ─────────────
KODEX_TAG_PREFIX = "socks-direct-"


def kodex_template(user: str, password: str) -> str:
    # Las credenciales se insertan como JSON valido (escapa comillas/barras).
    account = json.dumps({"user": user, "pass": password}, ensure_ascii=False)
    return (
        "{\n"
        '  "tag": "{{ ctx.proxy.tag }}",\n'
        '  "listen": "0.0.0.0",\n'
        '  "port": {{ ctx.proxy.tcp_port }},\n'
        '  "protocol": "socks",\n'
        '  "settings": {\n'
        '    "auth": "password",\n'
        f'    "accounts": [ {account} ],\n'
        '    "udp": true\n'
        "  }\n"
        "}"
    )


def _custom_proxies(p: "Panel") -> list[dict]:
    _, items = p.call("GET", "/custom-proxies/?full=1")
    return items or []


def _kodex_payload(a) -> dict:
    port = int(a.port)
    host = (getattr(a, "host", "") or "").strip() or _public_ip()
    # Plantilla de CLIENTE (suscripcion): enlace socks estatico con las MISMAS
    # credenciales de la cuenta del inbound. Sin esto Hiddify genera una plantilla
    # VLESS por defecto y el proxy no aparece/navega en la suscripcion.
    sublink_tpl = (
        f"socks://{a.user}:{a.password}@{host}:{port}"
        f"#KodexDev-SOCKS-{port}\n"
    )
    return {
        "name": a.name or f"KodexDev SOCKS {port}",
        "slug": f"kodexdev-socks-{port}",
        "mode": "ip",
        "proto": "socks",
        "transport": "tcp",
        "tls_layer": "http",
        "enable": True,
        "server_config": {
            "core": "xray",
            "tag": f"{KODEX_TAG_PREFIX}{port}",
            "inbound_tcp_ports": [port],
            "inbound_udp_ports": [port],
            "tcp_udp": "both",
            "direct_port_access": True,
            "inbound_template": kodex_template(a.user, a.password),
        },
        "client_config": {
            "core_configs": [
                {
                    "core": "sublink",
                    "slug": "client-sublink",
                    "is_builtin": False,
                    "override": True,
                    "outbounds_template": sublink_tpl,
                }
            ]
        },
    }


def _find_kodex(existing: list[dict], port: int) -> dict | None:
    tag = f"{KODEX_TAG_PREFIX}{port}"
    # 1) Coincidencia exacta por slug/tag/puerto
    for it in existing:
        if str(it.get("proto", "")).lower() != "socks":
            continue
        sc = it.get("server_config") or {}
        tpl = sc.get("inbound_template") or ""
        ports = sc.get("inbound_tcp_ports") or []
        if (
            str(it.get("slug", "")).lower() == f"kodexdev-socks-{port}"
            or tag in tpl
            or port in ports
        ):
            return it
    # 2) Adoptar cualquier proxy SOCKS KodexDev creado a mano (p.ej. id 119)
    for it in existing:
        if str(it.get("proto", "")).lower() == "socks" and "kodexdev" in str(it.get("name", "")).lower():
            return it
    return None


def cmd_kodex_install(p: "Panel", a) -> int:
    if not getattr(a, "password", None):
        a.password = "SD" + secrets.token_hex(12)
    payload = _kodex_payload(a)
    existing = _custom_proxies(p)
    target = _find_kodex(existing, int(a.port))
    if target:
        p.call("PATCH", f"/custom-proxies/{target['id']}/", payload)
        print(f"KODEX_ACTUALIZADO id={target['id']} puerto={a.port} user={a.user} pass={'*' * len(a.password)}")
    else:
        _, created = p.call("POST", "/custom-proxies/", payload)
        print(f"KODEX_CREADO id={created.get('id')} puerto={a.port} user={a.user} pass={'*' * len(a.password)}")
    print("El proxy ya aparece en Panel > Proxies. Aplica la configuracion para abrir el listener.")
    return 0


def cmd_kodex_list(p: "Panel", _a) -> int:
    items = [x for x in _custom_proxies(p) if str(x.get("proto", "")).lower() == "socks"]
    if not items:
        print("(sin proxies SOCKS personalizados)")
        return 0
    print(f"{'ID':<5}{'ON':<5}{'MODO':<28}{'PUERTOS':<14}NOMBRE")
    for x in items:
        sc = x.get("server_config") or {}
        ports = ",".join(map(str, sc.get("inbound_tcp_ports") or [])) or "-"
        print(f"{x.get('id'):<5}{str(x.get('enable')):<5}{str(x.get('mode')):<28}{ports:<14}{x.get('name')}")
    return 0


def cmd_kodex_delete(p: "Panel", a) -> int:
    if not a.yes:
        print("requiere --yes", file=sys.stderr)
        return 2
    p.call("DELETE", f"/custom-proxies/{a.id}/")
    print(f"KODEX_ELIMINADO id={a.id}")
    return 0


# ── Datos de conexion de proxies SOCKS (enlaces, QR, config manual) ───────────
def _proxy_endpoint(x: dict, pub_ip: str) -> tuple[str, int | None]:
    sc = x.get("server_config") or {}
    port = None
    ports = sc.get("inbound_tcp_ports") or []
    if ports:
        try:
            port = int(ports[0])
        except Exception:
            port = None
    tpl = sc.get("inbound_template") or ""
    if port is None:
        m = re.search(r'"port"\s*:\s*(\d+)', tpl)
        if m:
            port = int(m.group(1))
    # Proxy en modo IP directo: el host es el servidor.
    host = pub_ip
    return host, port


def _proxy_accounts(x: dict) -> list[tuple[str, str]]:
    """Extrae pares (user, pass) del inbound_template (o de settings)."""
    sc = x.get("server_config") or {}
    tpl = sc.get("inbound_template") or ""
    accounts: list[tuple[str, str]] = []
    for m in re.finditer(
        r'\{\s*"user"\s*:\s*"((?:[^"\\]|\\.)*)"\s*,\s*"pass"\s*:\s*"((?:[^"\\]|\\.)*)"',
        tpl,
    ):
        accounts.append((_json_unescape(m.group(1)), _json_unescape(m.group(2))))
    if not accounts:
        # Algunas plantillas usan username/password o settings.accounts.
        for m in re.finditer(
            r'"(?:username|user)"\s*:\s*"((?:[^"\\]|\\.)*)"[^}]*?"(?:password|pass)"\s*:\s*"((?:[^"\\]|\\.)*)"',
            tpl,
        ):
            accounts.append((_json_unescape(m.group(1)), _json_unescape(m.group(2))))
    if not accounts:
        settings = sc.get("settings") or {}
        for a in settings.get("accounts") or []:
            if isinstance(a, dict):
                accounts.append((str(a.get("user") or a.get("username") or ""),
                                 str(a.get("pass") or a.get("password") or "")))
    # Quitar duplicados preservando orden.
    seen = set(); uniq = []
    for u, pw in accounts:
        if (u, pw) not in seen and u:
            seen.add((u, pw)); uniq.append((u, pw))
    return uniq


def _json_unescape(s: str) -> str:
    try:
        return json.loads(f'"{s}"')
    except Exception:
        return s.replace('\\"', '"').replace("\\\\", "\\")


def _q(s: str) -> str:
    from urllib.parse import quote
    return quote(str(s or ""), safe="")


def _link_variants(host: str, port: int, user: str, pw: str, name: str) -> dict:
    """Todas las formas utiles de un proxy SOCKS.

    - raw5/raw : esquemas crudos con user:pass (apps que los aceptan).
    - b64      : formato share estandar socks://BASE64(user:pass)@host:port
                 (v2rayN / Hiddify / la mayoria de apps de importacion).
    - *_name   : variantes con fragmento #nombre (opcional).
    """
    import base64 as _b64
    ui, pi = _q(user), _q(pw)
    nm = _q(name or f"socks-{port}")
    cred_b64 = _b64.b64encode(f"{user}:{pw}".encode()).decode().strip()
    raw5 = f"socks5://{ui}:{pi}@{host}:{port}"
    raw = f"socks://{ui}:{pi}@{host}:{port}"
    b64 = f"socks://{cred_b64}@{host}:{port}"
    return {
        "raw5": raw5,
        "raw": raw,
        "b64": b64,
        "raw5_name": f"{raw5}#{nm}",
        "b64_name": f"{b64}#{nm}",
    }


def _socks_link(host: str, port: int, user: str, pw: str, name: str) -> str:
    # Compatibilidad: enlace crudo socks5 con nombre.
    return _link_variants(host, port, user, pw, name)["raw5_name"]


def _osc52_copy(text: str) -> None:
    """Copia al portapapeles del terminal remoto->local (OSC 52).

    Lo soportan muchos clientes SSH (incluidos varios moviles). Si el cliente
    no lo implementa, la secuencia se ignora y el usuario puede copiar a mano.
    """
    import base64 as _b64
    try:
        payload = _b64.b64encode(text.encode("utf-8")).decode("ascii")
        sys.stdout.write(f"\x1b]52;c;{payload}\x07")
        sys.stdout.flush()
    except Exception:
        pass


def _save_links_file(pid, blocks: list[str]) -> str:
    try:
        d = Path("/root/socks_links")
        d.mkdir(parents=True, exist_ok=True)
        f = d / f"proxy-{pid}.txt"
        f.write_text("\n\n".join(blocks) + "\n", encoding="utf-8")
        latest = Path("/root/socks_links.txt")
        with latest.open("a", encoding="utf-8") as fh:
            fh.write("\n\n".join(blocks) + "\n")
        return str(f)
    except Exception:
        return ""


def _socks_rows(p: "Panel") -> list[dict]:
    pub = _public_ip()
    rows = []
    for x in _custom_proxies(p):
        if str(x.get("proto", "")).lower() != "socks":
            continue
        host, port = _proxy_endpoint(x, pub)
        accs = _proxy_accounts(x)
        rows.append({"id": x.get("id"), "name": x.get("name") or f"socks-{port}",
                     "host": host, "port": port, "accounts": accs,
                     "enable": x.get("enable")})
    return rows


def cmd_kodex_menu(p: "Panel", _a) -> int:
    """TSV: id<TAB>name<TAB>host<TAB>port<TAB>ncuentas<TAB>user (para whiptail)."""
    rows = _socks_rows(p)
    if not rows:
        print("")
        return 0
    for r in rows:
        user = r["accounts"][0][0] if r["accounts"] else ""
        print(f"{r['id']}\t{str(r['name'])[:24]}\t{r['host']}\t{r['port']}\t"
              f"{len(r['accounts'])}\t{user}")
    return 0


def _find_row(rows: list[dict], pid: int) -> dict | None:
    return next((r for r in rows if int(r["id"]) == pid), None)


def _proxy_or_error(p: "Panel", pid: int):
    rows = _socks_rows(p)
    r = _find_row(rows, pid)
    if not r:
        print(f"Proxy {pid} no encontrado (o no es SOCKS).", file=sys.stderr)
        return None
    return r


def cmd_kodex_links(p: "Panel", a) -> int:
    """Pantalla de copia movil: enlaces de UNA linea, config manual y OSC52."""
    r = _proxy_or_error(p, int(a.id))
    if r is None:
        return 2
    if not r["accounts"]:
        print("(la plantilla no expone usuario/clave; revisa el Proxy en el panel)")
        return 1

    blocks: list[str] = []
    first_canonical = ""
    print("=" * 64)
    print(f" PROXY SOCKS · {r['name']}  (ID {r['id']})")
    print("=" * 64)
    print(f" Host/Servidor : {r['host']}")
    print(f" Puerto        : {r['port']}   UDP: si")
    for i, (u, pw) in enumerate(r["accounts"], 1):
        v = _link_variants(r["host"], r["port"], u, pw, r["name"])
        if i == 1:
            first_canonical = v["b64"]
        block = (
            f"Cuenta {i}\n"
            f"Usuario    : {u}\n"
            f"Contrasena : {pw}\n"
            f"[1] Importar apps (socks:// Base64, RECOMENDADO):\n{v['b64']}\n"
            f"[2] SOCKS5 crudo:\n{v['raw5']}\n"
            f"[3] SOCKS crudo:\n{v['raw']}\n"
            f"[4] Con nombre (solo si la app lo pide):\n{v['b64_name']}"
        )
        blocks.append(block)
        print()
        print(f"--- Cuenta {i} · {u} ---")
        print("Usuario    :", u)
        print("Contrasena :", pw)
        print()
        print("[1] RECOMENDADO para Hiddify/v2ray (socks:// + Base64):")
        print(v["b64"])
        print()
        print("[2] SOCKS5 crudo (apps que aceptan user:pass):")
        print(v["raw5"])
        print()
        print("[3] SOCKS crudo:")
        print(v["raw"])
        print()
        print("[4] Con etiqueta #nombre:")
        print(v["b64_name"])

    print()
    print("-" * 64)
    print(" CONFIGURACION MANUAL (formulario Manual de la app)")
    print("   Tipo/Protocolo : SOCKS5 (o SOCKS v5)")
    print(f"   Servidor/Host  : {r['host']}")
    print(f"   Puerto         : {r['port']}")
    u0, pw0 = r["accounts"][0]
    print(f"   Usuario        : {u0}")
    print(f"   Contrasena     : {pw0}")
    print("   UDP / DNS remoto: activalo si la app lo permite.")
    print("-" * 64)
    print(" En el movil: manten pulsada la linea del enlace para copiarla.")
    print(" El enlace [1] tambien se envio al portapapeles (si el cliente SSH")
    print(" lo permite); pegalo directo en Hiddify > + > Portapapeles.")

    path = _save_links_file(r["id"], blocks)
    if path:
        print(f" Copia guardada en: {path}")

    # Copia automatica del enlace canonico al portapapeles remoto->local.
    if first_canonical and not getattr(a, "no_clip", False):
        _osc52_copy(first_canonical)
    return 0


def cmd_kodex_detail(p: "Panel", a) -> int:
    # Reutiliza la pantalla de enlaces (informe completo y copiable).
    return cmd_kodex_links(p, a)


def cmd_kodex_qr(p: "Panel", a) -> int:
    import shutil
    r = _proxy_or_error(p, int(a.id))
    if r is None or not r["accounts"]:
        print("No hay cuentas/enlace QR para este proxy.", file=sys.stderr)
        return 2
    idx = max(0, int(getattr(a, "account", 1) or 1) - 1)
    idx = min(idx, len(r["accounts"]) - 1)
    u, pw = r["accounts"][idx]
    v = _link_variants(r["host"], r["port"], u, pw, r["name"])
    variant = getattr(a, "variant", "b64") or "b64"
    link = {"b64": v["b64"], "raw5": v["raw5"], "raw": v["raw"],
            "named": v["b64_name"]}.get(variant, v["b64"])
    label = {"b64": "socks:// Base64 (recomendado)", "raw5": "socks5:// crudo",
             "raw": "socks:// crudo", "named": "con nombre"}.get(variant, variant)
    print(f"QR · {r['name']} · Cuenta {idx + 1} · formato: {label}")
    print(link)
    print()
    if shutil.which("qrencode"):
        import subprocess
        try:
            # -m 2 margen minimo; UTF8 = un caracter por modulo (compacto).
            out = subprocess.run(["qrencode", "-t", "UTF8", "-m", "2", link],
                                 capture_output=True, text=True, timeout=20)
            qr = out.stdout or out.stderr
            # No envolver ni recortar el QR.
            print(qr)
        except Exception as e:  # noqa: BLE001
            print(f"(no se pudo generar QR: {e})")
            print("Instala qrencode:  apt-get install -y qrencode")
    else:
        print("(qrencode no instalado; instala con: apt-get install -y qrencode)")
    print()
    print("Si la app no lee el QR, usa la opcion 'Enlaces y datos' y copia [1],")
    print("o el formulario Manual con host/puerto/usuario/clave.")
    return 0


# ── Enlace de administracion del Panel Hiddify ────────────────────────────────
def cmd_admin_links(p: "Panel", a) -> int:
    """Imprime los enlaces admin (IP/dominios) de current.json y copia el principal."""
    links: list[str] = []
    try:
        data = json.loads(CURRENT_JSON.read_text(encoding="utf-8", errors="replace"))
        for k in ("panel_links", "admin_links"):
            for u in data.get(k) or []:
                if u and u not in links:
                    links.append(u)
    except Exception as e:  # noqa: BLE001
        print(f"(no se pudo leer {CURRENT_JSON}: {e})", file=sys.stderr)
    # Fallback: construir con secret/key descubiertos.
    if not links and p.secret and p.key:
        ip = _public_ip()
        for base in (f"http://{ip}", f"https://{ip}", f"https://{ip}.sslip.io"):
            links.append(f"{base}/{p.secret}/{p.key}/")
    if not links:
        print("No hay enlaces admin disponibles. Ejecuta: sudo hiddify admin", file=sys.stderr)
        return 2
    print("=" * 66)
    print(" ENLACE(S) DE ADMINISTRACION DEL PANEL HIDDIFY")
    print("=" * 66)
    for i, u in enumerate(links, 1):
        print(f"[{i}] {u}")
    print("-" * 66)
    print("Abre el enlace en el navegador. El primero se envio al portapapeles")
    print("del telefono (OSC52) si el cliente SSH lo permite.")
    if not getattr(a, "no_clip", False):
        _osc52_copy(links[0])
    # Guardar copia limpia.
    try:
        f = Path("/root/panel_admin_links.txt")
        f.write_text("\n".join(links) + "\n", encoding="utf-8")
        print(f"Copia guardada en: {f}")
    except Exception:
        pass
    return 0


# ── Edicion / caducidad / estadisticas de proxies SOCKS ───────────────────────
PROXY_META = HIDDIFY_DIR / "socksdeck_proxy_meta.json"


def _load_meta() -> dict:
    try:
        return json.loads(PROXY_META.read_text(encoding="utf-8"))
    except Exception:
        return {}


def _save_meta(meta: dict) -> None:
    try:
        PROXY_META.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    except Exception as e:  # noqa: BLE001
        print(f"AVISO: no se pudo guardar {PROXY_META}: {e}", file=sys.stderr)


def _proxy_clean_payload(x: dict, *, name=None, enable=None, ports=None,
                         tpl=None, slug=None) -> dict:
    sc = x.get("server_config") or {}
    port0 = (sc.get("inbound_tcp_ports") or [None])[0]
    return {
        "name": name if name is not None else x.get("name"),
        "slug": slug if slug is not None else x.get("slug"),
        "mode": x.get("mode") or "ip",
        "proto": x.get("proto") or "socks",
        "transport": x.get("transport") or "tcp",
        "tls_layer": x.get("tls_layer") or "http",
        "enable": bool(enable if enable is not None else x.get("enable", True)),
        "server_config": {
            "core": sc.get("core") or "xray",
            "tag": sc.get("tag") or f"socks-direct-{port0}",
            "inbound_tcp_ports": ports if ports is not None else sc.get("inbound_tcp_ports"),
            "inbound_udp_ports": ports if ports is not None else sc.get("inbound_udp_ports"),
            "tcp_udp": sc.get("tcp_udp") or "both",
            "direct_port_access": sc.get("direct_port_access", True),
            "inbound_template": tpl if tpl is not None else sc.get("inbound_template"),
        },
    }


def _set_template_accounts(tpl: str, user: str, pw: str) -> str:
    acc = json.dumps([{"user": user, "pass": pw}], ensure_ascii=False)
    new_tpl, n = re.subn(
        r'("accounts"\s*:\s*)\[[^\]]*\]',
        lambda m: m.group(1) + acc, tpl, count=1, flags=re.S)
    if n == 0:
        # Insertar accounts dentro de settings si no existia.
        new_tpl = re.sub(r'("settings"\s*:\s*\{)',
                         r'\1"accounts": ' + acc + ",", tpl, count=1)
    return new_tpl


def cmd_kodex_edit(p: "Panel", a) -> int:
    items = _custom_proxies(p)
    x = next((q for q in items if int(q.get("id") or -1) == int(a.id)), None)
    if not x:
        print(f"Proxy {a.id} no encontrado.", file=sys.stderr)
        return 2
    sc = x.get("server_config") or {}
    tpl = sc.get("inbound_template") or ""
    ports = list(sc.get("inbound_tcp_ports") or [])
    old_port = ports[0] if ports else None
    name = a.name if a.name else x.get("name")
    enable = x.get("enable", True)
    if a.enable:
        enable = True
    if a.disable:
        enable = False

    new_port = int(a.port) if a.port else old_port
    if a.port:
        ports = [new_port]
        # El template usa {{ ctx.proxy.tcp_port }}; si quedo un puerto duro, moverlo.
        tpl = re.sub(r'("port"\s*:\s*)\d+', r'\1{{ ctx.proxy.tcp_port }}', tpl)
        tpl = tpl.replace(f"socks-direct-{old_port}", f"socks-direct-{new_port}")
        # Mantener coherente el tag del inbound con el puerto.
        if isinstance(sc, dict):
            sc["tag"] = f"socks-direct-{new_port}"
    if a.user or a.password:
        # Descubrir credenciales actuales para reemplazar solo lo pedido.
        accs = _proxy_accounts(x)
        cu, cpw = accs[0] if accs else ("", "")
        nu = a.user or cu
        npw = a.password or cpw
        tpl = _set_template_accounts(tpl, nu, npw)

    slug = x.get("slug")
    if a.port and slug and str(old_port) in str(slug):
        slug = re.sub(r"\d+", str(new_port), str(slug))

    payload = _proxy_clean_payload(x, name=name, enable=enable, ports=ports,
                                   tpl=tpl, slug=slug)
    p.call("PATCH", f"/custom-proxies/{a.id}/", payload)

    # Caducidad (meta local).
    meta = _load_meta()
    m = meta.get(str(a.id), {})
    if a.expiry_days is not None:
        d = dt.date.today() + dt.timedelta(days=int(a.expiry_days))
        m["expiry"] = d.isoformat()
    if a.expiry_date:
        m["expiry"] = a.expiry_date
    if a.expiry_clear:
        m.pop("expiry", None)
    m["name"] = name
    m["port"] = new_port
    meta[str(a.id)] = m
    _save_meta(meta)

    exp = m.get("expiry")
    left = ""
    if exp:
        try:
            left = f" (caduca {exp}, {(dt.date.fromisoformat(exp) - dt.date.today()).days} dias)"
        except Exception:
            left = f" (caduca {exp})"
    print(f"KODEX_EDITADO id={a.id} puerto={new_port} enable={enable} nombre={name}{left}")
    print("Aplica la configuracion (opcion 9/16) para que el puerto/cambios surtan efecto en Xray.")
    return 0


def cmd_kodex_stats(p: "Panel", a) -> int:
    import subprocess
    items = _custom_proxies(p)
    x = next((q for q in items if int(q.get("id") or -1) == int(a.id)), None)
    if not x:
        print(f"Proxy {a.id} no encontrado.", file=sys.stderr)
        return 2
    sc = x.get("server_config") or {}
    port = (sc.get("inbound_tcp_ports") or [None])[0]
    meta = _load_meta().get(str(a.id), {})
    exp = meta.get("expiry")
    print("=" * 60)
    print(f" ESTADO PROXY #{a.id} · {x.get('name')}")
    print("=" * 60)
    print(f"Activo en panel : {x.get('enable')}")
    print(f"Puerto          : {port}")
    print(f"Modo/Proto      : {x.get('mode')}/{x.get('proto')}")
    if exp:
        try:
            dl = (dt.date.fromisoformat(exp) - dt.date.today()).days
            print(f"Caducidad       : {exp}  ({dl} dias restantes)")
        except Exception:
            print(f"Caducidad       : {exp}")
    else:
        print("Caducidad       : sin fecha")
    # Conexiones establecidas al puerto (consumo en vivo aproximado).
    conns = "?"
    if port:
        try:
            out = subprocess.run(
                ["ss", "-tnH", "state", "established", f"( sport = :{int(port)} )"],
                capture_output=True, text=True, timeout=8)
            conns = str(len([ln for ln in out.stdout.splitlines() if ln.strip()]))
        except Exception:
            try:
                out = subprocess.run(["ss", "-tn"], capture_output=True, text=True, timeout=8)
                conns = str(sum(1 for ln in out.stdout.splitlines()
                                if f":{port} " in ln and "ESTAB" in ln.upper()))
            except Exception:
                conns = "no disponible"
    print(f"Conexiones activas al puerto: {conns}")
    # Trafico acumulado del panel si el objeto lo expone.
    for k in ("traffic", "usage", "current_usage_GB", "usage_GB", "download", "upload"):
        if k in x and x.get(k) not in (None, "", 0):
            print(f"{k:18}: {x.get(k)}")
    print("-" * 60)
    print("Nota: el trafico por cuenta SOCKS estatica no lo mide Hiddify por")
    print("usuario; el contador de conexiones es en vivo. Para trafico/caducidad")
    print("por usuario usa las opciones 1-7 (usuarios nativos del panel).")
    return 0


def cmd_kodex_reconcile(p: "Panel", _a) -> int:
    """Desactiva proxies cuya caducidad (meta local) ya vencio. Para cron."""
    meta = _load_meta()
    today = dt.date.today()
    changed = 0
    for pid, m in list(meta.items()):
        exp = m.get("expiry")
        if not exp:
            continue
        try:
            end = dt.date.fromisoformat(exp)
        except Exception:
            continue
        if end < today and m.get("disabled") is not True:
            try:
                a = argparse.Namespace(id=int(pid), port=None, name=None,
                                       user=None, password=None, enable=False,
                                       disable=True, expiry_days=None,
                                       expiry_date=None, expiry_clear=False)
                cmd_kodex_edit(p, a)
                m["disabled"] = True
                meta[pid] = m
                changed += 1
                print(f"EXPIRADO proxy {pid} ({exp}) -> desactivado")
            except Exception as e:  # noqa: BLE001
                print(f"ERROR desactivando {pid}: {e}", file=sys.stderr)
    if changed:
        _save_meta(meta)
    print(f"reconcile: {changed} proxy(s) expirado(s)")
    return 0


NATIVE_USERS_FILE = HIDDIFY_DIR / "socks5_native_users.txt"


def cmd_sync_socks_users(p: "Panel", a) -> int:
    """Escribe las cuentas SOCKS nativas (uuid:h) de los usuarios activos.

    El inyector SOCKS lee este archivo ademas de socks5_users.txt y construye
    el inbound con TODAS las cuentas del panel (password 'h', el formato que
    usa Hiddify en sus plantillas SOCKS). Asi cada suscripcion por usuario usa
    su propio UUID y el trafico queda atribuido/monitoreado.
    Formato por linea:  <uuid>:h:<YYYY-MM-DD|2099-12-31>
    """
    _, users = p.call("GET", "/user/")
    users = users or []
    lines = [
        "# Generado por SocksDeck (sync-socks-users). No editar a mano.",
        "# Formato: uuid:password_h:fecha_expiracion",
    ]
    kept = 0
    for u in users:
        if not u.get("enable", True):
            continue
        exp = user_expiry(u)
        if exp is not None and exp < dt.date.today():
            continue  # vencido
        expiry = exp.isoformat() if exp else "2099-12-31"
        uuid = str(u.get("uuid") or "").strip()
        if not uuid:
            continue
        lines.append(f"{uuid}:h:{expiry}")
        kept += 1
    tmp = NATIVE_USERS_FILE.with_suffix(".tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.replace(tmp, NATIVE_USERS_FILE)
    try:
        os.chmod(NATIVE_USERS_FILE, 0o600)
    except Exception:
        pass
    print(f"SYNC_SOCKS_USERS: {kept} cuentas nativas -> {NATIVE_USERS_FILE}")
    return 0


HIDDEN_USERS_FILE = HIDDIFY_DIR / "socksdeck_hidden_users.txt"


def _read_hidden_user_lines() -> list[str]:
    if not HIDDEN_USERS_FILE.is_file():
        return []
    out: list[str] = []
    for line in HIDDEN_USERS_FILE.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line)
    return out


def _resolve_panel_user(p: "Panel", ref: str) -> dict | None:
    try:
        _, users = p.call("GET", "/user/")
    except Exception:
        return None
    ref = (ref or "").strip()
    for u in users or []:
        uuid = str(u.get("uuid") or "")
        name = str(u.get("name") or "")
        if uuid.lower() == ref.lower() or name.casefold() == ref.casefold():
            return u
    return None


def cmd_extra_hide(p: "Panel", a) -> int:
    """Oculta los proxies extra/Kodex de la suscripcion de un usuario."""
    ref = (a.user or "").strip()
    if not ref:
        print("Falta --user NOMBRE_O_UUID", file=sys.stderr)
        return 2
    u = _resolve_panel_user(p, ref)
    ident = str(u.get("uuid") if u else ref)
    lines = _read_hidden_user_lines()
    if any(x.lower() == ident.lower() for x in lines):
        print(f"Ya estaba oculto: {ident}")
    else:
        if not HIDDEN_USERS_FILE.is_file():
            HIDDEN_USERS_FILE.write_text(
                "# Usuarios (UUID o nombre) que NO reciben proxies extra/Kodex.\n"
                "# Una entrada por linea. Los UUID son estables aunque cambie el nombre.\n",
                encoding="utf-8",
            )
        with HIDDEN_USERS_FILE.open("a", encoding="utf-8") as fh:
            fh.write(ident + "\n")
        try:
            os.chmod(HIDDEN_USERS_FILE, 0o644)
        except Exception:
            pass
        label = (u or {}).get("name", ref)
        print(f"OCULTO: {label} -> {ident}")
    print("Archivo:", HIDDEN_USERS_FILE)
    return 0


def cmd_extra_unhide(p: "Panel", a) -> int:
    """Vuelve a mostrar los proxies extra/Kodex a un usuario."""
    ref = (a.user or "").strip()
    u = _resolve_panel_user(p, ref)
    aliases = {ref.lower()}
    if u:
        aliases.add(str(u.get("uuid") or "").lower())
        aliases.add(str(u.get("name") or "").lower())
    lines = _read_hidden_user_lines()
    kept = [x for x in lines if x.lower() not in aliases]
    removed = len(lines) - len(kept)
    HIDDEN_USERS_FILE.write_text("\n".join(kept) + ("\n" if kept else ""), encoding="utf-8")
    print(f"VISIBLE de nuevo: {ref} ({removed} entrada(s) eliminada(s))")
    return 0


def cmd_extra_hidden(p: "Panel", _a) -> int:
    lines = _read_hidden_user_lines()
    if not lines:
        print("No hay usuarios ocultos para los proxies extra/Kodex.")
        return 0
    _, users = p.call("GET", "/user/")
    by_uuid = {str(u.get("uuid")): u for u in users or []}
    print("Usuarios que NO reciben Kodex/extra:")
    for ident in lines:
        u = by_uuid.get(ident)
        name = (u or {}).get("name")
        print(f"  - {ident}" + (f"  ({name})" if name else ""))
    return 0


def cmd_domain_detail(p: "Panel", a) -> int:
    doms = _all_domains(p)
    d = next((x for x in doms if int(x.get("id") or -1) == int(a.id)), None)
    if not d:
        print(f"Dominio {a.id} no encontrado.", file=sys.stderr)
        return 2
    t = d.get("tls") or {}
    needs = bool(t.get("needs_valid"))
    ips, here, _src = _domain_dns(p, d)
    print("=" * 66)
    print(f" DOMINIO #{d.get('id')} · {d.get('domain')}")
    print("=" * 66)
    print(f"Tipo : {d.get('mode')}/{d.get('fake_mode')}"
          + ("  (senuelo REALITY/decoy)" if not needs else ""))
    ip_s = ", ".join(ips[:6]) if ips else "sin resolucion"
    if here is True:
        print(f"DNS  : OK  {ip_s}  (este servidor)")
    elif here is False:
        print(f"DNS  : NO  {ip_s}  (no apunta al VPS)")
    else:
        print(f"DNS  : ?   {ip_s}")
    print(f"TLS  : {t.get('status') or '-'}")
    print(f"Emisor: {t.get('issuer') or t.get('ca') or '-'}")
    print(f"Emitido: {str(t.get('issued_at') or '-')[:19]}")
    print(f"Vence : {str(t.get('expires_at') or '-')[:10]}")
    print(f"Auto  : {'si' if t.get('auto_renew') else 'no'}   Job: {_job_state(t) or '-'}")
    if t.get("error"):
        _print_wrapped("Error:", t["error"], width=64)
    return 0


# ── Visibilidad de proxies en la suscripcion (custom_proxy_ids por dominio) ────
def _domains(p: "Panel") -> list[dict]:
    _, data = p.call("GET", "/domains-page/")
    if isinstance(data, dict):
        return data.get("domains") or []
    return data or []


def _proxies(p: "Panel") -> list[dict]:
    _, items = p.call("GET", "/custom-proxies/")
    return items or []


def cmd_vis_domains(p: "Panel", a) -> int:
    doms = _domains(p)
    if getattr(a, "tsv", False):
        for d in doms:
            ids = d.get("custom_proxy_ids") or []
            print(f"{d.get('id')}\t{d.get('domain')} ({d.get('mode')}/{d.get('fake_mode')}, {len(ids)} proxies)")
        return 0
    print(f"{'ID':<4}{'DOMINIO':<34}{'MODO':<10}{'FAKE':<10}{'#PROXIES':>9}")
    print("-" * 72)
    for d in doms:
        ids = d.get("custom_proxy_ids") or []
        print(f"{d.get('id'):<4}{str(d.get('domain'))[:34]:<34}{str(d.get('mode')):<10}{str(d.get('fake_mode')):<10}{len(ids):>9}")
    return 0


def cmd_vis_proxies(p: "Panel", a) -> int:
    items = _proxies(p)
    if not getattr(a, "all", False):
        # Por defecto solo los personalizados/no-builtin y los SOCKS
        items = [x for x in items if (not x.get("is_builtin")) or str(x.get("proto", "")).lower() == "socks"]
    print(f"{'ID':<5}{'ON':<5}{'TIPO':<10}{'MODO':<26}{'NOMBRE'}")
    print("-" * 80)
    for x in items:
        kind = "builtin" if x.get("is_builtin") else "custom"
        print(f"{x.get('id'):<5}{str(x.get('enable')):<5}{kind:<10}{str(x.get('mode')):<26}{x.get('name')}")
    print(f"\n({len(items)} proxies mostrados)")
    return 0


def _reset_cache(p: "Panel") -> None:
    for method in ("POST", "GET"):
        try:
            p.call(method, "/reset-cache/")
            print("Cache de suscripciones reiniciada.")
            return
        except Exception:
            continue
    print("AVISO: no se pudo reiniciar la cache automaticamente (los cambios tardan unos minutos).")


def cmd_vis_set(p: "Panel", a) -> int:
    ids = [int(x) for x in (a.ids or "").split(",") if x.strip().isdigit()]
    p.call("PATCH", f"/domains-page/{a.domain}/", {"custom_proxy_ids": ids})
    print(f"Dominio {a.domain}: custom_proxy_ids = {ids if ids else 'TODOS (lista vacia)'}")
    if not getattr(a, "no_cache", False):
        _reset_cache(p)
    return 0


def cmd_vis_preset(p: "Panel", a) -> int:
    proxies = _proxies(p)
    if a.preset == "all":
        ids: list[int] = []
    elif a.preset == "custom":
        ids = [int(x["id"]) for x in proxies if not x.get("is_builtin")]
    elif a.preset == "kodex":
        ids = [int(x["id"]) for x in proxies
               if str(x.get("proto", "")).lower() == "socks"
               and ("kodexdev" in str(x.get("name", "")).lower() or not x.get("is_builtin"))]
    else:
        raise SystemExit("preset invalido")
    # Quitar duplicados preservando orden
    ids = list(dict.fromkeys(ids))
    p.call("PATCH", f"/domains-page/{a.domain}/", {"custom_proxy_ids": ids})
    label = {"all": "TODOS", "custom": "solo personalizados", "kodex": "solo SOCKS/KodexDev"}[a.preset]
    print(f"Dominio {a.domain} -> preset {label}: {ids if ids else '[] (todos los proxies)'}")
    _reset_cache(p)
    return 0


def cmd_vis_auto(p: "Panel", a) -> int:
    """Curado automatico y SEGURO: aplica el preset a todos los dominios
    compatibles (o a uno dado). Nunca envia una lista vacia por accidente:
    si el preset no produce IDs, no modifica ningun dominio."""
    proxies = _proxies(p)
    if a.preset == "custom":
        ids = [int(x["id"]) for x in proxies if not x.get("is_builtin")]
    else:  # kodex (por defecto): solo SOCKS personalizados / KodexDev
        ids = [int(x["id"]) for x in proxies
               if str(x.get("proto", "")).lower() == "socks"
               and (not x.get("is_builtin")
                    or "kodex" in str(x.get("name", "")).lower()
                    or "joeldlc" in str(x.get("name", "")).lower())]
    ids = list(dict.fromkeys(ids))
    if not ids:
        print("VIS-AUTO OMITIDO: el preset no encontro proxies objetivo; no se cambio ningun "
              "dominio (una lista vacia significa 'mostrar TODOS los builtin').")
        return 0

    target_has_ip = any(str(x.get("mode", "")).lower() == "ip"
                        for x in proxies if int(x.get("id") or -1) in ids)
    doms = _domains(p)
    if a.domain:
        doms = [d for d in doms if int(d.get("id") or -1) == int(a.domain)]
        if not doms:
            print(f"dominio {a.domain} no encontrado", file=sys.stderr)
            return 2

    patched: list[tuple] = []
    skipped: list[tuple] = []
    for d in doms:
        did = d.get("id")
        mode = str(d.get("mode", "")).lower()
        fake = str(d.get("fake_mode", "")).lower()
        # Los proxies de modo IP solo se aceptan en dominios direct/relay + fake valid.
        if target_has_ip and not (mode in ("direct", "relay") and fake == "valid"):
            skipped.append((did, d.get("domain"), f"{mode}/{fake} no acepta proxies IP"))
            print(f"  - omitido dominio {did} {d.get('domain')}: {mode}/{fake} no acepta proxies IP")
            continue
        try:
            p.call("PATCH", f"/domains-page/{did}/", {"custom_proxy_ids": ids})
            patched.append((did, d.get("domain")))
            print(f"  [OK] dominio {did} {d.get('domain')} -> custom_proxy_ids={ids}")
        except Exception as e:  # noqa: BLE001
            skipped.append((did, d.get("domain"), str(e)[:140]))
            print(f"  [XX] dominio {did} {d.get('domain')}: {e}")

    if patched and not getattr(a, "no_cache", False):
        _reset_cache(p)
    print(f"VIS-AUTO resumen: {len(patched)} dominio(s) curados, {len(skipped)} omitido(s); "
          f"preset={a.preset} ids={ids}")
    for did, dom, why in skipped:
        print(f"  - omitido {did} {dom}: {why}")
    return 0


def _probe_base(base: str, secret: str, key: str, timeout: int = 8) -> bool:
    """Sonda directa e independiente (sin el fallback de Panel.call) para autoconf."""
    url = f"{base.rstrip('/')}/{secret}/api/v2/admin/me/"
    req = urllib.request.Request(url, headers={
        "Hiddify-API-Key": key, "Accept": "application/json",
        "User-Agent": "socks-autoconf/2.1"})
    try:
        with urllib.request.urlopen(req, context=_SSL, timeout=timeout) as r:
            return 200 <= r.status < 300
    except Exception:
        return False


def cmd_autoconf(p: "Panel", a) -> int:
    """Elige una base del panel que responda (incluido el puerto directo 9000,
    que no depende de HAProxy) y opcionalmente escribe socks_panel.conf."""
    secret, key = p.secret, p.key
    if not secret or not key:
        print("AUTOCONF FAIL: faltan secret/key (¿existe data/current.json?)", file=sys.stderr)
        return 2

    bases: list[str] = []

    def add(b: str | None) -> None:
        if b and b.rstrip("/") not in bases:
            bases.append(b.rstrip("/"))

    # 1) Panel directo (granian :9000): funciona aunque HAProxy este caido.
    add("http://127.0.0.1:9000")
    add("https://127.0.0.1")
    add("http://127.0.0.1")
    # 2) Origenes publicados en current.json
    try:
        data = json.loads(CURRENT_JSON.read_text(encoding="utf-8", errors="replace"))
        for k in ("panel_links", "admin_links"):
            for link in data.get(k) or []:
                m = re.match(r"https?://[^/]+", str(link))
                if m:
                    add(m.group(0))
    except Exception:
        pass
    # 3) IP publica (HTTP y HTTPS, con y sin sslip)
    ip = _public_ip()
    if ip and ip != "SERVER_IP":
        add(f"http://{ip}")
        add(f"https://{ip}")
        add(f"https://{ip}.sslip.io")

    working = ""
    last = ""
    for b in bases:
        if _probe_base(b, secret, key):
            working = b
            break
        last = b

    if not working:
        print(f"AUTOCONF FAIL: ninguna de las {len(bases)} bases respondio "
              f"(ultima {last}). Revisa: systemctl status hiddify-panel hiddify-haproxy",
              file=sys.stderr)
        return 1

    print(f"AUTOCONF OK base={working}")
    if getattr(a, "write", False):
        try:
            CONF_FILE.write_text(
                f"SOCKS_PANEL_BASE={working}\n"
                f"SOCKS_PANEL_SECRET={secret}\n"
                f"SOCKS_PANEL_KEY={key}\n",
                encoding="utf-8")
            try:
                os.chmod(CONF_FILE, 0o600)
            except Exception:
                pass
            print(f"CONF ESCRITA {CONF_FILE}")
        except Exception as e:  # noqa: BLE001
            print(f"AVISO: no se pudo escribir {CONF_FILE}: {e}", file=sys.stderr)
    return 0


# ── Dominios y certificados TLS (ACME) ────────────────────────────────────────
def _all_domains(p: "Panel") -> list[dict]:
    _, data = p.call("GET", "/domains-page/")
    if isinstance(data, dict):
        return data.get("domains") or []
    return data or []


def _domain_dns(p: "Panel", d: dict) -> tuple[list[str], bool | None, str]:
    """(ips, apunta_al_servidor?, origen). Usa la API del panel y cae a DNS local."""
    did = d.get("id")
    try:
        _, r = p.call("GET", f"/domains-page/{did}/ips/", timeout=15)
        ips = [str(x.get("ip")) for x in (r or {}).get("ips", []) if x.get("ip")]
        if ips:
            mine = any(x.get("is_server_ip") for x in (r or {}).get("ips", []))
            return ips, bool(mine), "panel"
    except Exception:
        pass
    host = str(d.get("domain") or "").strip()
    if not host:
        return [], None, "vacio"
    try:
        ips = sorted({ai[4][0] for ai in socket.getaddrinfo(host, None, proto=socket.IPPROTO_TCP)})
    except Exception:
        return [], None, "dns-error"
    pub = _public_ip()
    here = (pub in ips) if pub and pub != "SERVER_IP" else None
    return ips, here, "dns"


def _job_state(t: dict) -> str:
    j = (t or {}).get("job") or {}
    return str(j.get("state") or j.get("status") or "").lower() if isinstance(j, dict) else ""


def _print_wrapped(prefix: str, text: str, width: int = 66) -> None:
    """Imprime un parrafo con la primera linea prefijada y el resto alineado."""
    cont = " " * (len(prefix) + 1)
    body_w = max(24, width - len(prefix) - 1)
    chunks = textwrap.wrap(str(text), width=body_w) or [""]
    print(prefix + " " + chunks[0])
    for c in chunks[1:]:
        print(cont + c)


def cmd_domains_check(p: "Panel", _a) -> int:
    doms = _all_domains(p)
    pub = _public_ip()
    valid_n = err_n = dns_n = 0
    print("=" * 70)
    print(" VERIFICACION DE DOMINIOS Y DNS")
    print(f" IP publica del servidor: {pub}")
    print("=" * 70)
    for d in doms:
        t = d.get("tls") or {}
        needs = bool(t.get("needs_valid"))
        ips, here, _src = _domain_dns(p, d)
        status = str(t.get("status") or "-")
        err = t.get("error") or ""
        host = str(d.get("domain") or "")
        issuer = str(t.get("issuer") or t.get("ca") or "-")
        exp = str(t.get("expires_at") or "-")[:10]
        job = _job_state(t)
        print()
        print(f"[{d.get('id')}] {host}")
        kind = f"{d.get('mode')}/{d.get('fake_mode')}"
        if not needs:
            print(f"    Tipo : {kind}  (dominio senuelo REALITY/decoy)")
        else:
            print(f"    Tipo : {kind}")
        ip_s = ", ".join(ips[:4]) if ips else "sin resolucion"
        if here is True:
            print(f"    DNS  : OK  {ip_s}  (este servidor)")
        elif here is False:
            print(f"    DNS  : NO  {ip_s}  (no apunta al VPS)")
            if needs:
                dns_n += 1
        else:
            print(f"    DNS  : ?   {ip_s}")
        print(f"    TLS  : {status}")
        print(f"    Emisor: {issuer}")
        print(f"    Vence: {exp}")
        if needs and status == "valid":
            valid_n += 1
        if job in ("running", "pending", "queued"):
            print(f"    Job  : {job} (emision en curso)")
        if err and needs:
            err_n += 1
            _print_wrapped("    ACME :", err, width=64)
        elif err and not needs:
            _print_wrapped("    Nota :", "error ACME del dominio senuelo (ruido del panel, no afecta).", width=64)
        if here is False and needs:
            print("    Guia : si usas Cloudflare (nube naranja) el reto HTTP-01 puede")
            print("           pasar por el; si falla, pon el A en DNS-only (nube gris).")
    print()
    print("-" * 70)
    print(f"Resumen: {len(doms)} dominios | {valid_n} certs validos | "
          f"{dns_n} DNS externo | {err_n} errores ACME")
    print("TLS valid = CA real; self_signed = autofirmado (Not secure).")
    return 0


def cmd_certs_list(p: "Panel", _a) -> int:
    doms = _all_domains(p)
    print("=" * 70)
    print(" CERTIFICADOS TLS")
    print("=" * 70)
    for d in doms:
        t = d.get("tls") or {}
        job = _job_state(t) or "-"
        print()
        print(f"[{d.get('id')}] {d.get('domain')}")
        print(f"    Estado : {t.get('status') or '-'}   "
              f"Auto-renovacion: {'si' if t.get('auto_renew') else 'no'}   Job: {job}")
        print(f"    Emisor : {t.get('issuer') or t.get('ca') or '-'}")
        print(f"    Emitido: {str(t.get('issued_at') or '-')[:19]}   "
              f"Vence: {str(t.get('expires_at') or '-')[:10]}")
        if t.get("error") and t.get("needs_valid"):
            _print_wrapped("    Error :", t["error"], width=66)
        elif t.get("error"):
            print("    Nota  : error ACME de dominio senuelo (no requiere cert).")
    certdir = HIDDIFY_DIR / "data" / "cert"
    print()
    print("-" * 70)
    print(f"Directorio: {certdir}")
    if certdir.is_dir():
        for f in sorted(certdir.iterdir()):
            if f.is_file() and f.suffix.lower() in (".crt", ".pem", ".key"):
                print(f"  {f.name[:46]:<46} {f.stat().st_size:>8} B")
    else:
        print("  (directorio no existe)")
    return 0


def cmd_cert_issue(p: "Panel", a) -> int:
    doms = _all_domains(p)
    targets: list[dict] = []
    if str(a.domain).lower() == "all":
        for d in doms:
            t = d.get("tls") or {}
            host = str(d.get("domain") or "")
            if not t.get("needs_valid"):
                print(f"[OMIT] {host or d.get('id')}: no necesita certificado real "
                      f"(modo {d.get('mode')}/{d.get('fake_mode')}, REALITY/decoy)")
                continue
            if "*" in host:
                print(f"[OMIT] {host}: wildcard (se valida por DNS/CDN)")
                continue
            if re.fullmatch(r"\d{1,3}(?:\.\d{1,3}){3}", host):
                print(f"[OMIT] {host}: IP directa (usa certificado autofirmado; "
                      f"el nombre .sslip.io es el que puede emitir CA)")
                continue
            # Filtro DNS: un dominio tras Cloudflare/CDN resuelve a IPs del CDN
            # (no a este VPS) y el reto HTTP-01 puede atravesar el proxy, asi que
            # NO se omite: solo se avisa. Un DNS que directamente no resuelve si
            # se omite porque la CA no podra validar.
            _ips, here, _src = _domain_dns(p, d)
            if not _ips:
                print(f"[OMIT] {host}: el DNS no resuelve; crea/corrige el registro A y reintenta.")
                continue
            if here is False:
                print(f"[AVISO] {host}: resuelve a {', '.join(_ips[:3])} (no directamente al VPS). "
                      f"Puede ser Cloudflare/CDN; se intenta emitir. Si falla el reto, pon el A en "
                      f"DNS-only (nube gris) o usa el modo DNS-01 de Cloudflare.")
            targets.append(d)
    else:
        try:
            did = int(a.domain)
        except ValueError:
            print("--domain debe ser 'all' o un ID numerico", file=sys.stderr)
            return 2
        targets = [d for d in doms if int(d.get("id") or -1) == did]
        if not targets:
            print(f"dominio {did} no encontrado", file=sys.stderr)
            return 2

    if not targets:
        print("No hay dominios elegibles para emitir certificado.")
        return 0

    bad = 0
    for d in targets:
        did, host = d.get("id"), d.get("domain")
        print(f"==> Solicitando certificado para {host} (id {did}) ...")
        try:
            _, cur = p.call("POST", f"/domains-page/{did}/certificate/", {}, timeout=30)
        except Exception as e:  # noqa: BLE001
            print(f"    ERROR al solicitar: {str(e)[:220]}")
            bad += 1
            continue
        if not getattr(a, "wait", False):
            print("    solicitud enviada (sin --wait).")
            continue

        deadline = time.time() + max(30, int(a.timeout))
        final = cur or {}
        while time.time() < deadline:
            time.sleep(4)
            try:
                _, final = p.call("GET", f"/domains-page/{did}/certificate/", timeout=20)
            except Exception:
                continue
            st = _job_state(final)
            if st in ("done", "failed", "error", "success"):
                break
            if str(final.get("status")) == "valid" and st not in ("running", "pending", "queued"):
                break

        status = final.get("status")
        issuer = final.get("issuer") or final.get("ca") or ""
        err = final.get("error") or ""
        job = final.get("job") if isinstance(final.get("job"), dict) else {}
        jerr = (job or {}).get("error") or ""
        if str(status) == "valid" or _job_state(final) == "done":
            print(f"    OK: status={status} issuer={issuer} expira={final.get('expires_at')}")
        else:
            bad += 1
            print(f"    FALLO: status={status} job={_job_state(final)} "
                  f"error={str(err or jerr)[:240]}")
            print("    Sugerencia: verifica puerto 80 abierto y HAProxy activo "
                  "(menu -> Reparar certificados).")

    print(f"Resumen emision: {len(targets) - bad} correcto(s), {bad} fallo(s).")
    return 1 if bad else 0


def main() -> int:
    ap = argparse.ArgumentParser(prog="socks_panel")
    ap.add_argument("--base"); ap.add_argument("--secret"); ap.add_argument("--key")
    sub = ap.add_subparsers(dest="cmd", required=True)

    sub.add_parser("health")
    ls = sub.add_parser("list"); ls.add_argument("--json", action="store_true")

    c = sub.add_parser("create")
    c.add_argument("--name", required=True); c.add_argument("--days", type=int, default=30)
    c.add_argument("--gb", type=float, default=100000.0); c.add_argument("--comment", default="")

    b = sub.add_parser("bulk")
    b.add_argument("--prefix", default="user"); b.add_argument("--count", type=int, default=10)
    b.add_argument("--days", type=int, default=30); b.add_argument("--gb", type=float, default=100000.0)

    i = sub.add_parser("import"); i.add_argument("--file", required=True)
    i.add_argument("--days", type=int, default=30); i.add_argument("--gb", type=float, default=100000.0)

    r = sub.add_parser("renew"); r.add_argument("--uuid", required=True); r.add_argument("--days", type=int, required=True)
    d = sub.add_parser("delete"); d.add_argument("--uuid", required=True); d.add_argument("--yes", action="store_true")

    sub.add_parser("socks-endpoint")
    sub.add_parser("socks-enable")
    sub.add_parser("pick")
    ki = sub.add_parser("kodex-install")
    ki.add_argument("--port", type=int, default=10808)
    ki.add_argument("--user", default="JoelDLC")
    ki.add_argument("--password", default=None, help="Si se omite, se genera una clave aleatoria")
    ki.add_argument("--name", default="")
    sub.add_parser("kodex-list")
    sub.add_parser("kodex-menu")
    kdet = sub.add_parser("kodex-detail")
    kdet.add_argument("--id", type=int, required=True)
    kl = sub.add_parser("kodex-links")
    kl.add_argument("--id", type=int, required=True)
    kl.add_argument("--no-clip", action="store_true")
    kqr = sub.add_parser("kodex-qr")
    kqr.add_argument("--id", type=int, required=True)
    kqr.add_argument("--account", type=int, default=1)
    kqr.add_argument("--variant", choices=["b64", "raw5", "raw", "named"], default="b64")
    ke = sub.add_parser("kodex-edit")
    ke.add_argument("--id", type=int, required=True)
    ke.add_argument("--port", type=int)
    ke.add_argument("--name")
    ke.add_argument("--user")
    ke.add_argument("--password")
    ke.add_argument("--enable", action="store_true")
    ke.add_argument("--disable", action="store_true")
    ke.add_argument("--expiry-days", type=int, dest="expiry_days")
    ke.add_argument("--expiry-date", dest="expiry_date")
    ke.add_argument("--expiry-clear", action="store_true", dest="expiry_clear")
    ks = sub.add_parser("kodex-stats")
    ks.add_argument("--id", type=int, required=True)
    sub.add_parser("kodex-reconcile")
    sub.add_parser("sync-socks-users")
    eh = sub.add_parser("extra-hide")
    eh.add_argument("--user", required=True, help="UUID o nombre de usuario del panel")
    eu = sub.add_parser("extra-unhide")
    eu.add_argument("--user", required=True, help="UUID o nombre de usuario del panel")
    sub.add_parser("extra-hidden")
    al = sub.add_parser("admin-links")
    al.add_argument("--no-clip", action="store_true", dest="no_clip")
    kd = sub.add_parser("kodex-delete")
    kd.add_argument("--id", type=int, required=True)
    kd.add_argument("--yes", action="store_true")
    dd = sub.add_parser("domain-detail")
    dd.add_argument("--id", type=int, required=True)

    vd = sub.add_parser("vis-domains"); vd.add_argument("--tsv", action="store_true")
    vp = sub.add_parser("vis-proxies"); vp.add_argument("--all", action="store_true")
    vs = sub.add_parser("vis-set")
    vs.add_argument("--domain", type=int, required=True)
    vs.add_argument("--ids", default="")
    vs.add_argument("--no-cache", action="store_true")
    vpr = sub.add_parser("vis-preset")
    vpr.add_argument("--domain", type=int, required=True)
    vpr.add_argument("--preset", choices=["all", "custom", "kodex"], required=True)
    va = sub.add_parser("vis-auto")
    va.add_argument("--preset", choices=["kodex", "custom"], default="kodex")
    va.add_argument("--domain", type=int, default=0)
    va.add_argument("--no-cache", action="store_true")
    ac = sub.add_parser("autoconf")
    ac.add_argument("--write", action="store_true")

    sub.add_parser("domains-check")
    sub.add_parser("certs-list")
    ci = sub.add_parser("cert-issue")
    ci.add_argument("--domain", default="all")
    ci.add_argument("--wait", action="store_true")
    ci.add_argument("--timeout", type=int, default=150)
    ci.add_argument("--ignore-dns", action="store_true")

    e = sub.add_parser("export")
    e.add_argument("--csv", default=str(EXPORT_CSV)); e.add_argument("--proxies", default=str(EXPORT_PROXIES))

    a = ap.parse_args()
    base, secret, key = discover()
    base = a.base or base; secret = a.secret or secret; key = a.key or key
    if not secret or not key:
        raise SystemExit(
            "Faltan SOCKS_PANEL_SECRET/SOCKS_PANEL_KEY.\n"
            f"En el VPS se autodescubren de {CURRENT_JSON}; o define {CONF_FILE}; "
            "o pasa --secret/--key. Ver: sudo hiddify admin"
        )
    panel = Panel(base, secret, key)

    handlers = {
        "health": cmd_health, "list": cmd_list, "create": cmd_create, "bulk": cmd_bulk,
        "import": cmd_import, "renew": cmd_renew, "delete": cmd_delete,
        "socks-endpoint": cmd_socks_endpoint, "socks-enable": cmd_socks_enable,
        "pick": cmd_pick, "export": cmd_export,
        "kodex-install": cmd_kodex_install, "kodex-list": cmd_kodex_list,
        "kodex-delete": cmd_kodex_delete, "kodex-menu": cmd_kodex_menu,
        "kodex-detail": cmd_kodex_detail, "kodex-links": cmd_kodex_links,
        "kodex-qr": cmd_kodex_qr, "kodex-edit": cmd_kodex_edit,
        "kodex-stats": cmd_kodex_stats, "kodex-reconcile": cmd_kodex_reconcile,
        "sync-socks-users": cmd_sync_socks_users,
        "extra-hide": cmd_extra_hide, "extra-unhide": cmd_extra_unhide,
        "extra-hidden": cmd_extra_hidden,
        "admin-links": cmd_admin_links,
        "domain-detail": cmd_domain_detail,
        "vis-domains": cmd_vis_domains, "vis-proxies": cmd_vis_proxies,
        "vis-set": cmd_vis_set, "vis-preset": cmd_vis_preset,
        "vis-auto": cmd_vis_auto, "autoconf": cmd_autoconf,
        "domains-check": cmd_domains_check, "certs-list": cmd_certs_list,
        "cert-issue": cmd_cert_issue,
    }
    return handlers[a.cmd](panel, a)


if __name__ == "__main__":
    raise SystemExit(main())
