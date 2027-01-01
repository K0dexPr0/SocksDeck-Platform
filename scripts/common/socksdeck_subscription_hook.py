#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SocksDeck - Hook de suscripcion para forzar proxies extra en TODOS los formatos.

Lo invoca el parche idempotente de panel/user/user.py antes de devolver una
suscripcion. Lee lineas share (una por proxy) de:

    /opt/hiddify-manager/socksdeck_extra_links.txt

Formatos soportados:
  - sublink / sub64 / sub / all.txt : append de enlaces socks://...
  - hiddify-core / singbox JSON     : outbound SOCKS + entrada en Select/Auto
  - xray JSON                       : outbound SOCKS + balancer/observatory
  - clash YAML                      : proxy socks5 + entrada en grupos selectores

La plantilla puede usar {uuid} o {user_uuid}; se sustituye por el UUID del
usuario actual. Ejemplo nativo por-usuario:

    socks://{uuid}:h@207.246.117.82:10808#KodexDev-SOCKS

Solo biblioteca estandar; PyYAML se usa si esta disponible para Clash.
"""
from __future__ import annotations

import json
import sys
import urllib.parse
from pathlib import Path
from typing import Any

EXTRA_FILE = Path("/opt/hiddify-manager/socksdeck_extra_links.txt")
HIDDEN_FILE = Path("/opt/hiddify-manager/socksdeck_hidden_users.txt")
HOOK_NAME = "socksdeck_subscription_hook"


def _log(msg: str) -> None:
    try:
        print(f"[{HOOK_NAME}] {msg}", file=sys.stderr, flush=True)
    except Exception:
        pass


def _user_uuid(common: Any) -> str:
    try:
        if not isinstance(common, dict):
            return ""
        user = common.get("user")
        uuid = getattr(user, "uuid", None)
        if uuid:
            return str(uuid)
        if isinstance(user, dict):
            return str(user.get("uuid") or "")
        # Algunas vistas guardan la cuenta directamente.
        account = common.get("account")
        if account is not None:
            return str(getattr(account, "uuid", "") or "")
    except Exception:
        return ""
    return ""


def _user_name(common: Any) -> str:
    try:
        if not isinstance(common, dict):
            return ""
        user = common.get("user")
        name = getattr(user, "name", None)
        if name:
            return str(name)
        if isinstance(user, dict):
            return str(user.get("name") or "")
    except Exception:
        return ""
    return ""


def _is_hidden_for_user(common: Any) -> bool:
    """True si el UUID/nombre actual esta en socksdeck_hidden_users.txt."""
    if not HIDDEN_FILE.is_file():
        return False
    uuid = _user_uuid(common).strip().lower()
    name = _user_name(common).strip().casefold()
    try:
        tokens = [
            line.strip()
            for line in HIDDEN_FILE.read_text(encoding="utf-8", errors="replace").splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
    except Exception:
        return False
    for token in tokens:
        value = token.strip()
        if uuid and value.lower() == uuid:
            return True
        if name and value.casefold() == name:
            return True
    return False


def _extra_links(common: Any) -> list[str]:
    if not EXTRA_FILE.is_file():
        return []
    uuid = _user_uuid(common)
    links: list[str] = []
    try:
        raw_lines = EXTRA_FILE.read_text(encoding="utf-8", errors="replace").splitlines()
    except Exception as exc:
        _log(f"no se pudo leer {EXTRA_FILE}: {exc}")
        return []

    for raw in raw_lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if uuid:
            line = line.replace("{uuid}", uuid).replace("{user_uuid}", uuid)
        links.append(line)
    return links


def _parse_socks_link(link: str) -> dict[str, Any] | None:
    try:
        u = urllib.parse.urlsplit(link.strip())
        scheme = (u.scheme or "").lower()
        if scheme not in ("socks", "socks5", "socks5h"):
            return None
        host = u.hostname or ""
        if not host:
            return None
        try:
            port = int(u.port or 10808)
        except ValueError:
            port = 10808
        user = urllib.parse.unquote(u.username or "")
        password = urllib.parse.unquote(u.password or "")
        tag = urllib.parse.unquote(u.fragment or "").strip()
        if not tag:
            tag = f"KodexDev-SOCKS-{host}-{port}"
        return {
            "tag": tag,
            "host": host,
            "port": port,
            "user": user,
            "password": password,
            "link": link,
        }
    except Exception:
        return None


def _parse_specs(links: list[str]) -> list[dict[str, Any]]:
    specs: list[dict[str, Any]] = []
    seen: set[str] = set()
    for link in links:
        spec = _parse_socks_link(link)
        if not spec:
            continue
        base_tag = spec["tag"]
        tag = base_tag
        n = 2
        while tag in seen:
            tag = f"{base_tag}-{n}"
            n += 1
        spec["tag"] = tag
        seen.add(tag)
        specs.append(spec)
    return specs


def _append_sublink(text: str, links: list[str]) -> str:
    text = text or ""
    missing = [ln for ln in links if ln and ln not in text]
    if not missing:
        return text
    addition = "\n".join(missing)
    return text.rstrip("\r\n") + "\n" + addition + "\n"


def _unique_outbound_tag(existing: set[str], tag: str) -> str:
    if tag not in existing:
        return tag
    n = 2
    while f"{tag}-SD{n}" in existing:
        n += 1
    return f"{tag}-SD{n}"


def _add_to_group(group: dict[str, Any], tag: str) -> None:
    outbounds = group.setdefault("outbounds", [])
    if not isinstance(outbounds, list):
        outbounds = []
        group["outbounds"] = outbounds
    if tag in outbounds:
        return
    # Deja Auto/urltest primero cuando existe; el proxy manual queda inmediatamente
    # despues y visible en el selector principal.
    pos = 1 if outbounds and str(outbounds[0]).lower() in ("auto", "urltest", "best", "fastest") else 0
    outbounds.insert(pos, tag)


def _patch_singbox(text: str, specs: list[dict[str, Any]]) -> str:
    cfg = json.loads(text)
    if not isinstance(cfg, dict):
        return text
    outbounds = cfg.setdefault("outbounds", [])
    if not isinstance(outbounds, list):
        return text

    existing = {
        str(ob.get("tag"))
        for ob in outbounds
        if isinstance(ob, dict) and ob.get("tag") is not None
    }
    added_tags: list[str] = []

    for spec in specs:
        tag = _unique_outbound_tag(existing, spec["tag"])
        existing.add(tag)
        added_tags.append(tag)
        outbound: dict[str, Any] = {
            "type": "socks",
            "tag": tag,
            "server": spec["host"],
            "server_port": spec["port"],
            "version": "5",
        }
        if spec["user"]:
            outbound["username"] = spec["user"]
        if spec["password"]:
            outbound["password"] = spec["password"]
        outbounds.append(outbound)

    if not added_tags:
        return text

    for ob in outbounds:
        if not isinstance(ob, dict):
            continue
        ob_type = str(ob.get("type") or "").lower()
        if ob_type in ("selector", "urltest", "fallback", "loadbalance"):
            for tag in added_tags:
                _add_to_group(ob, tag)

    return json.dumps(cfg, ensure_ascii=False, indent=2)


def _patch_xray(text: str, specs: list[dict[str, Any]]) -> str:
    data = json.loads(text)
    configs = data if isinstance(data, list) else [data]
    changed = False

    for cfg in configs:
        if not isinstance(cfg, dict):
            continue
        outbounds = cfg.setdefault("outbounds", [])
        if not isinstance(outbounds, list):
            continue

        existing = {
            str(ob.get("tag"))
            for ob in outbounds
            if isinstance(ob, dict) and ob.get("tag") is not None
        }
        added_tags: list[str] = []

        for spec in specs:
            tag = _unique_outbound_tag(existing, spec["tag"])
            existing.add(tag)
            added_tags.append(tag)
            server: dict[str, Any] = {
                "address": spec["host"],
                "port": spec["port"],
            }
            if spec["user"]:
                server["users"] = [{"user": spec["user"], "pass": spec["password"]}]
            outbound = {
                "tag": tag,
                "protocol": "socks",
                "settings": {"servers": [server]},
                "streamSettings": {"network": "tcp", "security": "none"},
            }
            outbounds.append(outbound)
            changed = True

        if not added_tags:
            continue

        routing = cfg.get("routing")
        if isinstance(routing, dict):
            for balancer in routing.get("balancers") or []:
                if not isinstance(balancer, dict):
                    continue
                selector = balancer.setdefault("selector", [])
                if isinstance(selector, list):
                    for tag in added_tags:
                        if tag not in selector:
                            selector.append(tag)

        observatory = cfg.get("observatory")
        if isinstance(observatory, dict):
            subjects = observatory.setdefault("subjectSelector", [])
            if isinstance(subjects, list):
                for tag in added_tags:
                    if tag not in subjects:
                        subjects.append(tag)

    if not changed:
        return text
    return json.dumps(data, ensure_ascii=False, indent=2)


def _clash_proxy(spec: dict[str, Any]) -> dict[str, Any]:
    proxy: dict[str, Any] = {
        "name": spec["tag"],
        "type": "socks5",
        "server": spec["host"],
        "port": spec["port"],
        "udp": True,
    }
    if spec["user"]:
        proxy["username"] = spec["user"]
    if spec["password"]:
        proxy["password"] = spec["password"]
    return proxy


def _patch_clash(text: str, specs: list[dict[str, Any]]) -> str:
    try:
        import yaml  # type: ignore
    except Exception:
        return text

    cfg = yaml.safe_load(text)
    if not isinstance(cfg, dict):
        return text

    proxies = cfg.setdefault("proxies", [])
    if not isinstance(proxies, list):
        proxies = []
        cfg["proxies"] = proxies

    existing = {str(p.get("name")) for p in proxies if isinstance(p, dict)}
    added: list[str] = []
    for spec in specs:
        name = spec["tag"]
        n = 2
        while name in existing:
            name = f"{spec['tag']}-SD{n}"
            n += 1
        spec = dict(spec)
        spec["tag"] = name
        existing.add(name)
        added.append(name)
        proxies.append(_clash_proxy(spec))

    if not added:
        return text

    groups = cfg.get("proxy-groups")
    if isinstance(groups, list):
        for group in groups:
            if not isinstance(group, dict):
                continue
            gtype = str(group.get("type") or "").lower()
            gname = str(group.get("name") or "").lower()
            if gtype in ("select", "url-test", "fallback", "load-balance") or "select" in gname:
                options = group.setdefault("proxies", [])
                if isinstance(options, list):
                    for name in reversed(added):
                        if name not in options:
                            pos = 1 if options and str(options[0]).lower() in ("auto", "urltest") else 0
                            options.insert(pos, name)

    return yaml.safe_dump(cfg, allow_unicode=True, sort_keys=False, width=10000)


def apply_extra(core: str, text: str | None, common: Any = None) -> str:
    """Punto de entrada llamado por el parche de user.py."""
    if not text:
        return text or ""
    try:
        if _is_hidden_for_user(common):
            return text
        links = _extra_links(common)
        if not links:
            return text

        core_name = (core or "").lower()

        # El formato de enlaces se inyecta siempre, incluso si el renderizador
        # devolvio un bloque de error/placeholder.
        if core_name == "sublink":
            return _append_sublink(text, links)

        specs = _parse_specs(links)
        if not specs:
            # Si no son URLs SOCKS parseables, al menos conservalas en sublink.
            return text

        if core_name in ("hiddify-core", "singbox", "sing-box"):
            return _patch_singbox(text, specs)
        if core_name == "xray":
            return _patch_xray(text, specs)
        if core_name == "clash":
            return _patch_clash(text, specs)
        return text
    except Exception as exc:
        _log(f"apply_extra core={core!r} fallo: {type(exc).__name__}: {exc}")
        return text
