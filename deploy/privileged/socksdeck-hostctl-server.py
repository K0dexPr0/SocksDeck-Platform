#!/usr/bin/python3
import json
import os
import re
import subprocess
import sys
import syslog

ALLOWLIST = "/etc/socksdeck/managed-services.allowlist"
SYSTEMCTL = "/usr/bin/systemctl"
MAX_REQUEST = 4096
MAX_DETAIL = 600
ALLOWED_OPERATIONS = {"status", "start", "stop", "restart"}
UNIT_PATTERN = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.@:-]*\.service$")


def respond(payload):
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def load_allowlist():
    with open(ALLOWLIST, "r", encoding="utf-8") as stream:
        return {
            line.strip()
            for line in stream
            if line.strip() and not line.lstrip().startswith("#")
        }


def run_systemctl(arguments):
    completed = subprocess.run(
        [SYSTEMCTL, *arguments],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=15,
        check=False,
        close_fds=True,
        env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C"},
    )
    return completed


def service_status(unit):
    result = run_systemctl([
        "show", "--no-pager",
        "--property=Id", "--property=LoadState",
        "--property=ActiveState", "--property=SubState",
        "--property=UnitFileState", unit,
    ])
    if result.returncode != 0:
        raise RuntimeError((result.stderr or "systemd_status_failed")[:MAX_DETAIL])
    values = {}
    for line in result.stdout.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            values[key] = value
    return {
        "service": unit,
        "loadState": values.get("LoadState", "unknown"),
        "activeState": values.get("ActiveState", "unknown"),
        "subState": values.get("SubState", "unknown"),
        "unitFileState": values.get("UnitFileState", "unknown"),
    }


def main():
    if os.geteuid() != 0:
        respond({"ok": False, "error": "root_executor_required"})
        return 77

    raw = sys.stdin.buffer.readline(MAX_REQUEST + 1)
    if not raw or len(raw) > MAX_REQUEST or not raw.endswith(b"\n"):
        respond({"ok": False, "error": "invalid_request_size"})
        return 64

    try:
        request = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        respond({"ok": False, "error": "invalid_request"})
        return 64

    if not isinstance(request, dict) or set(request) != {"operation", "service"}:
        respond({"ok": False, "error": "invalid_request_shape"})
        return 64

    operation = request.get("operation")
    unit = request.get("service")
    if operation not in ALLOWED_OPERATIONS:
        respond({"ok": False, "error": "operation_not_allowed"})
        return 64
    if not isinstance(unit, str) or not UNIT_PATTERN.fullmatch(unit):
        respond({"ok": False, "error": "invalid_service_name"})
        return 64

    try:
        allowed = load_allowlist()
    except OSError:
        respond({"ok": False, "error": "allowlist_unavailable"})
        return 78
    if unit not in allowed:
        respond({"ok": False, "error": "service_not_allowlisted"})
        return 77

    try:
        if operation != "status":
            changed = run_systemctl([operation, unit])
            if changed.returncode != 0:
                detail = (changed.stderr or "systemd_operation_failed")[:MAX_DETAIL]
                syslog.syslog(syslog.LOG_WARNING, f"socksdeck host service operation failed: {operation} {unit}")
                respond({"ok": False, "error": "service_operation_failed", "detail": detail})
                return 1
        status = service_status(unit)
        syslog.syslog(syslog.LOG_INFO, f"socksdeck host service operation: {operation} {unit}")
        respond({"ok": True, "operation": operation, "result": status})
        return 0
    except subprocess.TimeoutExpired:
        respond({"ok": False, "error": "systemd_operation_timeout"})
        return 124
    except (OSError, RuntimeError) as error:
        respond({"ok": False, "error": "systemd_unavailable", "detail": str(error)[:MAX_DETAIL]})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
