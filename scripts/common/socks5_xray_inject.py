#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
SocksDeck SOCKS5 direct inbound injector for Hiddify Xray.

Single source of truth used by:
  - services/xray/pre-start.sh   (injects before every Xray start)
  - scripts/socks-manager.sh     (apply/validate action)
  - scripts/common/socks5-cron.sh (hourly expiration reconciliation)

It reads:
  - <dir>/socks5_users.txt   lines:  user:password:YYYY-MM-DD | ilimitado
  - <dir>/socks5_port.conf   one integer port (default 10808)

and idempotently maintains ONE managed Xray inbound (tag: socks5-direct-in)
listening on 0.0.0.0:<port> with password auth + UDP, inside
/opt/hiddify-manager/generated/xray.json.

Exit codes:
  0  success, no material config change (or nothing to do)
  2  success, xray.json changed (caller may validate/restart)
  1  error

Only the Python standard library is used (3.10 - 3.13).
"""

from __future__ import annotations

import argparse
import copy
import datetime as _dt
import json
import os
import sys
import tempfile
from pathlib import Path

MANAGED_TAG = "socks5-direct-in"
DEFAULT_PORT = 10808
MIN_PORT = 1024
MAX_PORT = 65535

DEFAULT_DIR = Path("/opt/hiddify-manager")
DEFAULT_XRAY = DEFAULT_DIR / "generated" / "xray.json"
DEFAULT_USERS = DEFAULT_DIR / "socks5_users.txt"
DEFAULT_NATIVE_USERS = DEFAULT_DIR / "socks5_native_users.txt"
DEFAULT_PORT_FILE = DEFAULT_DIR / "socks5_port.conf"

UNLIMITED_TOKENS = {"ilimitado", "limitless", "unlimited", "never", "forever", "none", ""}


def log(msg: str) -> None:
    print(f"[socks5-inject] {msg}", file=sys.stderr)


def parse_port(path: Path) -> int:
    try:
        raw = path.read_text(encoding="utf-8", errors="replace").strip().splitlines()[0].strip()
        port = int(raw)
        if MIN_PORT <= port <= MAX_PORT:
            return port
        log(f"port out of range ({port}); using {DEFAULT_PORT}")
    except FileNotFoundError:
        pass
    except Exception as exc:  # noqa: BLE001
        log(f"invalid port file: {exc}; using {DEFAULT_PORT}")
    return DEFAULT_PORT


def _expiry_active(expiry: str, today: _dt.date) -> bool:
    exp = (expiry or "").strip().lower()
    if exp in UNLIMITED_TOKENS:
        return True
    try:
        end = _dt.datetime.strptime(exp, "%Y-%m-%d").date()
    except ValueError:
        # Unparseable date: do not lock the user out silently; treat as unlimited
        # but surface it on stderr.
        log(f"unparseable expiry '{expiry}', treating as unlimited")
        return True
    return end >= today


def parse_users(path: Path) -> list[dict[str, str]]:
    """Return active accounts as [{'user': ..., 'pass': ...}]."""
    accounts: list[dict[str, str]] = []
    if not path.is_file():
        return accounts
    today = _dt.date.today()
    for lineno, raw in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        # user : password : expiry   (password may itself contain ':')
        try:
            user, rest = line.split(":", 1)
            password, expiry = rest.rsplit(":", 1)
        except ValueError:
            log(f"line {lineno}: malformed (expected user:pass:date), skipped")
            continue
        user = user.strip()
        password = password.strip()
        expiry = expiry.strip()
        if not user or not password:
            log(f"line {lineno}: empty user/pass, skipped")
            continue
        if not _expiry_active(expiry, today):
            continue
        accounts.append({"user": user, "pass": password})
    return accounts


def build_inbound(port: int, accounts: list[dict[str, str]]) -> dict:
    return {
        "tag": MANAGED_TAG,
        "listen": "0.0.0.0",
        "port": port,
        "protocol": "socks",
        "settings": {
            "auth": "password",
            "udp": True,
            "accounts": accounts,
        },
        "sniffing": {
            "enabled": True,
            "destOverride": ["http", "tls", "quic"],
        },
    }


def canonical(obj) -> str:
    return json.dumps(obj, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def merge_accounts(*lists: list[dict[str, str]]) -> list[dict[str, str]]:
    """Combina listas de cuentas (user/pass) sin duplicar usuarios.

    La primera lista tiene prioridad sobre las siguientes si el usuario choca.
    """
    seen: set[str] = set()
    out: list[dict[str, str]] = []
    for accounts in lists:
        for a in accounts:
            u = str(a.get("user", ""))
            if not u or u in seen:
                continue
            seen.add(u)
            out.append({"user": u, "pass": str(a.get("pass", ""))})
    return out


def inject(xray_path: Path, users_path: Path, port_file: Path,
           native_users_path: Path | None = None) -> int:
    if not xray_path.is_file():
        # During early boot the panel may not have generated xray.json yet.
        # Never block Xray start from the pre-start hook.
        log(f"{xray_path} not found; nothing to inject")
        return 0

    try:
        original_text = xray_path.read_text(encoding="utf-8", errors="replace")
        original = json.loads(original_text)
    except Exception as exc:  # noqa: BLE001
        log(f"cannot parse {xray_path}: {exc}")
        return 1

    cfg = copy.deepcopy(original)
    inbounds = cfg.setdefault("inbounds", [])
    if not isinstance(inbounds, list):
        log("xray.json 'inbounds' is not a list; aborting")
        return 1

    port = parse_port(port_file)
    static_accounts = parse_users(users_path)
    native_accounts = parse_users(native_users_path) if native_users_path else []
    # Las cuentas estaticas (JoelDLC) tienen prioridad; las nativas uuid:h se suman.
    accounts = merge_accounts(static_accounts, native_accounts)

    # Remove every previously managed inbound (tag is unique) AND any other
    # SOCKS inbound already bound to the same port (e.g. a panel-managed one),
    # so Xray never fails with "address already in use" on the static port.
    def _ib_port(ib):
        try:
            return int(ib.get("port"))
        except (TypeError, ValueError):
            return None

    inbounds[:] = [
        ib for ib in inbounds
        if not (
            isinstance(ib, dict)
            and (
                ib.get("tag") == MANAGED_TAG
                or (
                    str(ib.get("protocol", "")).lower() == "socks"
                    and _ib_port(ib) == port
                )
            )
        )
    ]

    if accounts:
        inbounds.append(build_inbound(port, accounts))
        log(f"managing {len(accounts)} active SOCKS5 account(s) on 0.0.0.0:{port}")
    else:
        log("no active SOCKS5 accounts; managed inbound removed (port closed)")

    if canonical(original) == canonical(cfg):
        return 0

    # Atomic write in the same directory (keeps os.replace on one filesystem).
    xray_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".xray.json.", suffix=".tmp", dir=str(xray_path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(cfg, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        os.replace(tmp_name, xray_path)
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise

    return 2


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Inject managed SOCKS5 inbound into xray.json")
    ap.add_argument("--xray-json", type=Path, default=DEFAULT_XRAY)
    ap.add_argument("--users", type=Path, default=DEFAULT_USERS)
    ap.add_argument("--native-users", type=Path, default=DEFAULT_NATIVE_USERS)
    ap.add_argument("--port-file", type=Path, default=DEFAULT_PORT_FILE)
    ap.add_argument("--check", action="store_true", help="parse inputs and report; do not write")
    ap.add_argument("--print-inbound", action="store_true", help="print the inbound that would be written")
    args = ap.parse_args(argv)

    if args.print_inbound:
        port = parse_port(args.port_file)
        accounts = parse_users(args.users)
        print(json.dumps(build_inbound(port, accounts), indent=2, ensure_ascii=False))
        return 0

    if args.check:
        port = parse_port(args.port_file)
        accounts = parse_users(args.users)
        print(f"port={port} active_accounts={len(accounts)}")
        if args.xray_json.is_file():
            json.loads(args.xray_json.read_text(encoding="utf-8", errors="replace"))
            print("xray.json: valid JSON")
        else:
            print(f"xray.json: missing ({args.xray_json})")
        return 0

    try:
        return inject(args.xray_json, args.users, args.port_file, args.native_users)
    except Exception as exc:  # noqa: BLE001
        log(f"injection failed: {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
