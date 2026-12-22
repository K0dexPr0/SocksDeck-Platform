#!/usr/bin/python3
"""Narrow root helper for SocksDeck's 3proxy password hashing and config reload."""
import grp
import json
import os
import re
import secrets
import shutil
import stat
import subprocess
import sys
import tempfile

MAX_REQUEST = 524288
MAX_USERS = 1000
CONFIG_DIR = "/etc/socksdeck-proxy"
CONFIG_PATH = CONFIG_DIR + "/3proxy.cfg"
USERS_PATH = CONFIG_DIR + "/3proxy-users.cfg"
DUMMY_HASH_PATH = CONFIG_DIR + "/.proxy-dummy-hash"
SYSTEMCTL = "/usr/bin/systemctl"
HASH_PATTERN = re.compile(r"^CR:\$3\$[a-f0-9]{32}\$[A-Za-z0-9+/=]{20,160}$")
USERNAME_PATTERN = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_.-]{2,95}$")
PASSWORD_PATTERN = re.compile(r"^[^\x00-\x1f\x7f]{16,128}$")


def respond(payload):
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def run_systemctl(*arguments):
    return subprocess.run(
        [SYSTEMCTL, *arguments], stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        timeout=25, check=False, close_fds=True,
        env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C"},
    )


def hash_password(password):
    if not isinstance(password, str) or not PASSWORD_PATTERN.fullmatch(password):
        raise ValueError("password_policy_rejected")
    crypt_tool = shutil.which("3proxy_crypt", path="/usr/sbin:/usr/bin:/sbin:/bin")
    if not crypt_tool:
        raise RuntimeError("3proxy_crypt_unavailable")
    salt = secrets.token_hex(16)
    completed = subprocess.run(
        [crypt_tool, salt, password], stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        timeout=10, check=False, close_fds=True,
        env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C"},
    )
    result = completed.stdout.strip()
    if completed.returncode != 0 or not HASH_PATTERN.fullmatch(result):
        raise RuntimeError("3proxy_password_hash_failed")
    return result


def validate_users(users):
    if not isinstance(users, list) or len(users) > MAX_USERS:
        raise ValueError("proxy_user_limit_exceeded")
    seen = set()
    normalized = []
    for item in users:
        if not isinstance(item, dict) or set(item) != {"username", "passwordHash"}:
            raise ValueError("invalid_proxy_user_shape")
        username = item["username"]
        password_hash = item["passwordHash"]
        if not isinstance(username, str) or not USERNAME_PATTERN.fullmatch(username):
            raise ValueError("invalid_proxy_username")
        if username in seen:
            raise ValueError("duplicate_proxy_username")
        if not isinstance(password_hash, str) or not HASH_PATTERN.fullmatch(password_hash):
            raise ValueError("invalid_proxy_password_hash")
        seen.add(username)
        normalized.append((username, password_hash))
    return normalized


def ensure_config_directory():
    try:
        os.mkdir(CONFIG_DIR, 0o750)
    except FileExistsError:
        pass
    directory_fd = os.open(
        CONFIG_DIR,
        os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0),
    )
    try:
        metadata = os.fstat(directory_fd)
        if (not stat.S_ISDIR(metadata.st_mode) or metadata.st_uid != 0 or
                metadata.st_mode & 0o022):
            raise PermissionError("proxy_config_directory_must_be_root_owned_and_not_writable")
        os.fchown(directory_fd, 0, grp.getgrnam("socksdeck-proxy").gr_gid)
        os.fchmod(directory_fd, 0o750)
    finally:
        os.close(directory_fd)


def atomic_write(path, content):
    ensure_config_directory()
    group_id = grp.getgrnam("socksdeck-proxy").gr_gid
    descriptor, temporary = tempfile.mkstemp(prefix=".socksdeck-proxy-", dir=CONFIG_DIR)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.chown(temporary, 0, group_id)
        os.chmod(temporary, 0o640)
        os.replace(temporary, path)
        directory_fd = os.open(CONFIG_DIR, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def get_dummy_hash():
    ensure_config_directory()
    try:
        descriptor = os.open(DUMMY_HASH_PATH, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
        try:
            metadata = os.fstat(descriptor)
            if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != 0 or metadata.st_mode & 0o077:
                raise PermissionError("dummy_hash_file_permissions_invalid")
            with os.fdopen(descriptor, "r", encoding="utf-8") as stream:
                descriptor = -1
                value = stream.read(512).strip()
        finally:
            if descriptor >= 0:
                os.close(descriptor)
        if not HASH_PATTERN.fullmatch(value):
            raise PermissionError("dummy_hash_file_invalid")
        return value
    except FileNotFoundError:
        value = hash_password(secrets.token_urlsafe(48))
        descriptor, temporary = tempfile.mkstemp(prefix=".socksdeck-dummy-", dir=CONFIG_DIR)
        try:
            with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
                stream.write(value + "\n")
                stream.flush()
                os.fsync(stream.fileno())
            os.chown(temporary, 0, 0)
            os.chmod(temporary, 0o600)
            os.replace(temporary, DUMMY_HASH_PATH)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
        return value


def read_existing():
    try:
        with open(CONFIG_PATH, "r", encoding="utf-8") as stream:
            config = stream.read(131072)
        with open(USERS_PATH, "r", encoding="utf-8") as stream:
            users = stream.read(262144)
        return config, users
    except FileNotFoundError:
        return None, None


def apply_config(request):
    if set(request) != {"operation", "socksPort", "httpPort", "users"}:
        raise ValueError("invalid_apply_config_shape")
    socks_port = request["socksPort"]
    http_port = request["httpPort"]
    if (not isinstance(socks_port, int) or isinstance(socks_port, bool) or
            not 1024 <= socks_port <= 65535 or
            not isinstance(http_port, int) or isinstance(http_port, bool) or
            not 1024 <= http_port <= 65535 or
            socks_port != 1080 or http_port != 3128):
        raise ValueError("invalid_proxy_listener_ports")

    users = validate_users(request["users"])
    ensure_config_directory()
    previous_config, previous_users = read_existing()

    # Keep one random, undisclosed credential when no tenant accounts exist.
    # Its hash is stored root-only and remains stable across reconciliations.
    if not users:
        users = [("socksdeck_disabled", get_dummy_hash())]

    user_entries = " ".join(
        '"' + username + ":" + password_hash + '"'
        for username, password_hash in users
    )
    users_content = user_entries + "\n"
    config_content = (
        "maxconn 2048\n"
        "nscache 65536\n"
        "timeouts 1 5 30 60 180 1800 15 60\n"
        "users $/etc/socksdeck-proxy/3proxy-users.cfg\n"
        "auth strong\n"
        "allow *\n"
        f"socks -p{socks_port} -i0.0.0.0\n"
        "flush\n"
        "allow *\n"
        f"proxy -p{http_port} -i0.0.0.0\n"
        "flush\n"
    )

    if previous_config == config_content and previous_users == users_content:
        active = run_systemctl("is-active", "--quiet", "socksdeck-3proxy.service").returncode == 0
        return {
            "active": active,
            "socksPort": socks_port,
            "httpPort": http_port,
            "configuredUsers": len(request["users"]),
            "service": "socksdeck-3proxy.service",
            "changed": False,
        }

    try:
        atomic_write(USERS_PATH, users_content)
        atomic_write(CONFIG_PATH, config_content)
        active = run_systemctl("is-active", "--quiet", "socksdeck-3proxy.service").returncode == 0
        operation = "restart" if active else "start"
        started = run_systemctl(operation, "socksdeck-3proxy.service")
        if started.returncode != 0:
            raise RuntimeError("3proxy_service_start_failed")
        status = run_systemctl("is-active", "--quiet", "socksdeck-3proxy.service")
        if status.returncode != 0:
            raise RuntimeError("3proxy_service_not_active")
    except Exception:
        if previous_config is None or previous_users is None:
            for path in (CONFIG_PATH, USERS_PATH):
                try:
                    os.unlink(path)
                except FileNotFoundError:
                    pass
            run_systemctl("stop", "socksdeck-3proxy.service")
        else:
            atomic_write(USERS_PATH, previous_users)
            atomic_write(CONFIG_PATH, previous_config)
            run_systemctl("restart", "socksdeck-3proxy.service")
        raise

    return {
        "active": True,
        "socksPort": socks_port,
        "httpPort": http_port,
        "configuredUsers": len(request["users"]),
        "service": "socksdeck-3proxy.service",
        "changed": True,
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
    if not isinstance(request, dict) or not isinstance(request.get("operation"), str):
        respond({"ok": False, "error": "invalid_request_shape"})
        return 64
    try:
        if request["operation"] == "hash-password":
            if set(request) != {"operation", "password"}:
                raise ValueError("invalid_hash_request_shape")
            respond({"ok": True, "passwordHash": hash_password(request["password"])})
            return 0
        if request["operation"] == "apply-config":
            respond({"ok": True, "result": apply_config(request)})
            return 0
        respond({"ok": False, "error": "operation_not_allowed"})
        return 64
    except ValueError as error:
        respond({"ok": False, "error": str(error)[:120]})
        return 64
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        respond({"ok": False, "error": str(error)[:120] or "proxy_executor_failed"})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
