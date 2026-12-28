#!/usr/bin/python3
"""Root-only typed configuration executor for Xray VLESS/REALITY and sing-box SS2022."""
import base64
import grp
import json
import os
import re
import secrets
import stat
import subprocess
import sys
import tempfile
import uuid

MAX_REQUEST = 1024 * 1024
MAX_CLIENTS = 1000
XRAY_BIN = "/usr/local/bin/xray"
SINGBOX_BIN = "/usr/local/bin/sing-box"
SYSTEMCTL = "/usr/bin/systemctl"
XRAY_DIR = "/etc/socksdeck-xray"
XRAY_CONFIG = XRAY_DIR + "/config.json"
XRAY_MATERIAL = XRAY_DIR + "/reality-material.json"
SINGBOX_DIR = "/etc/socksdeck-sing-box"
SINGBOX_CONFIG = SINGBOX_DIR + "/config.json"
SINGBOX_SERVER_PASSWORD = SINGBOX_DIR + "/server-password"
XRAY_SERVICE = "socksdeck-xray.service"
SINGBOX_SERVICE = "socksdeck-sing-box.service"
XRAY_PORT = 8443
SINGBOX_PORT = 8388
XRAY_SERVER_NAME = "www.microsoft.com"
XRAY_TARGET = "www.microsoft.com:443"
CLIENT_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]{2,111}$")
BASE64_16 = re.compile(r"^[A-Za-z0-9+/]{22}==$")


def respond(payload):
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def ensure_directory(path, group_name):
    try:
        os.mkdir(path, 0o750)
    except FileExistsError:
        pass
    directory_fd = os.open(
        path,
        os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_NOFOLLOW", 0),
    )
    try:
        metadata = os.fstat(directory_fd)
        if (not stat.S_ISDIR(metadata.st_mode) or metadata.st_uid != 0 or
                metadata.st_mode & 0o022):
            raise PermissionError("engine_config_directory_must_be_root_owned_and_not_writable")
        os.fchown(directory_fd, 0, grp.getgrnam(group_name).gr_gid)
        os.fchmod(directory_fd, 0o750)
    finally:
        os.close(directory_fd)


def atomic_write(path, directory, group_name, content):
    ensure_directory(directory, group_name)
    group_id = grp.getgrnam(group_name).gr_gid
    descriptor, temporary = tempfile.mkstemp(prefix=".socksdeck-engine-", dir=directory)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.chown(temporary, 0, group_id)
        os.chmod(temporary, 0o640)
        os.replace(temporary, path)
        directory_fd = os.open(directory, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0))
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def atomic_write_secret(path, directory, content):
    ensure_directory(directory, "root")
    descriptor, temporary = tempfile.mkstemp(prefix=".socksdeck-secret-", dir=directory)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="\n") as stream:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.chown(temporary, 0, 0)
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def read_root_secret(path, expected_pattern):
    descriptor = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
    try:
        metadata = os.fstat(descriptor)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != 0 or metadata.st_mode & 0o077:
            raise PermissionError("engine_secret_file_permissions_invalid")
        with os.fdopen(descriptor, "r", encoding="utf-8") as stream:
            descriptor = -1
            value = stream.read(8192).strip()
    finally:
        if descriptor >= 0:
            os.close(descriptor)
    if not expected_pattern.fullmatch(value):
        raise PermissionError("engine_secret_file_invalid")
    return value


def get_reality_material():
    ensure_directory(XRAY_DIR, "socksdeck-xray")
    try:
        descriptor = os.open(XRAY_MATERIAL, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
        try:
            metadata = os.fstat(descriptor)
            if not stat.S_ISREG(metadata.st_mode) or metadata.st_uid != 0 or metadata.st_mode & 0o077:
                raise PermissionError("xray_reality_material_permissions_invalid")
            with os.fdopen(descriptor, "r", encoding="utf-8") as stream:
                descriptor = -1
                material = json.load(stream)
        finally:
            if descriptor >= 0:
                os.close(descriptor)
        if not all(isinstance(material.get(key), str) for key in ("privateKey", "publicKey", "shortId")):
            raise PermissionError("xray_reality_material_invalid")
        if not re.fullmatch(r"[A-Za-z0-9_-]{40,64}", material["privateKey"]):
            raise PermissionError("xray_reality_private_key_invalid")
        if not re.fullmatch(r"[A-Za-z0-9_-]{40,64}", material["publicKey"]):
            raise PermissionError("xray_reality_public_key_invalid")
        if not re.fullmatch(r"[a-f0-9]{16}", material["shortId"]):
            raise PermissionError("xray_reality_short_id_invalid")
        return material
    except FileNotFoundError:
        if os.path.exists(XRAY_CONFIG):
            raise PermissionError("xray_reality_material_missing_restore_backup")
        completed = subprocess.run(
            [XRAY_BIN, "x25519"], stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            timeout=20, check=False, close_fds=True,
            env={"PATH": "/usr/local/bin:/usr/bin:/bin", "LANG": "C"},
        )
        if completed.returncode != 0:
            raise RuntimeError("xray_x25519_key_generation_failed")
        private_match = re.search(r"(?im)^\s*Private\s*Key\s*:\s*([A-Za-z0-9_-]{40,64})\s*$", completed.stdout)
        public_match = re.search(r"(?im)^\s*(?:Password|Public\s*Key)\s*:\s*([A-Za-z0-9_-]{40,64})\s*$", completed.stdout)
        if not private_match or not public_match:
            raise RuntimeError("xray_x25519_output_format_unrecognized")
        material = {
            "privateKey": private_match.group(1),
            "publicKey": public_match.group(1),
            "shortId": secrets.token_hex(8),
        }
        atomic_write_secret(
            XRAY_MATERIAL, XRAY_DIR,
            json.dumps(material, separators=(",", ":")) + "\n",
        )
        return material


def get_singbox_server_password():
    ensure_directory(SINGBOX_DIR, "socksdeck-sing-box")
    try:
        return read_root_secret(SINGBOX_SERVER_PASSWORD, BASE64_16)
    except FileNotFoundError:
        if os.path.exists(SINGBOX_CONFIG):
            raise PermissionError("singbox_server_password_missing_restore_backup")
        value = base64.b64encode(secrets.token_bytes(16)).decode("ascii")
        atomic_write_secret(SINGBOX_SERVER_PASSWORD, SINGBOX_DIR, value + "\n")
        return value


def run_check(command):
    completed = subprocess.run(
        command, stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        timeout=30, check=False, close_fds=True,
        env={"PATH": "/usr/local/bin:/usr/bin:/bin", "LANG": "C"},
    )
    if completed.returncode != 0:
        raise RuntimeError("engine_config_validation_failed")
    return completed


def activate_service(service):
    active = subprocess.run(
        [SYSTEMCTL, "is-active", "--quiet", service],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, timeout=15, check=False,
    ).returncode == 0
    operation = "restart" if active else "start"
    completed = subprocess.run(
        [SYSTEMCTL, operation, service], stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        timeout=30, check=False, close_fds=True,
        env={"PATH": "/usr/sbin:/usr/bin:/sbin:/bin", "LANG": "C"},
    )
    if completed.returncode != 0:
        raise RuntimeError("engine_service_activation_failed")
    active_after = subprocess.run(
        [SYSTEMCTL, "is-active", "--quiet", service],
        stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, timeout=15, check=False,
    ).returncode == 0
    if not active_after:
        raise RuntimeError("engine_service_not_active")
    return True


def validate_xray_clients(clients):
    if not isinstance(clients, list) or len(clients) > MAX_CLIENTS:
        raise ValueError("xray_client_limit_exceeded")
    result = []
    seen = set()
    for item in clients:
        if not isinstance(item, dict) or set(item) != {"id", "email"}:
            raise ValueError("invalid_xray_client_shape")
        try:
            client_id = str(uuid.UUID(item["id"]))
        except (ValueError, TypeError, AttributeError):
            raise ValueError("invalid_xray_client_uuid")
        email = item["email"]
        if not isinstance(email, str) or not CLIENT_NAME.fullmatch(email):
            raise ValueError("invalid_xray_client_name")
        if client_id in seen:
            raise ValueError("duplicate_xray_client_uuid")
        seen.add(client_id)
        result.append({"id": client_id, "email": email, "flow": "xtls-rprx-vision"})
    return result


def validate_listener_port(value, default, error):
    if value is None:
        return default
    if not isinstance(value, int) or isinstance(value, bool) or not 1024 <= value <= 65535:
        raise ValueError(error)
    return value


def apply_xray(request):
    if set(request) not in ({"operation", "clients"}, {"operation", "clients", "port"}):
        raise ValueError("invalid_xray_request_shape")
    port = validate_listener_port(request.get("port"), XRAY_PORT, "invalid_xray_listener_port")
    clients = validate_xray_clients(request["clients"])
    material = get_reality_material()
    config = {
        "log": {"loglevel": "warning"},
        "inbounds": [{
            "listen": "0.0.0.0",
            "port": port,
            "protocol": "vless",
            "settings": {"clients": clients, "decryption": "none"},
            "streamSettings": {
                "network": "raw",
                "security": "reality",
                "realitySettings": {
                    "show": False,
                    "target": XRAY_TARGET,
                    "xver": 0,
                    "serverNames": [XRAY_SERVER_NAME],
                    "privateKey": material["privateKey"],
                    "shortIds": [material["shortId"]],
                },
            },
        }],
        "outbounds": [{"protocol": "freedom", "tag": "direct"}],
    }
    config_text = json.dumps(config, separators=(",", ":"), sort_keys=True) + "\n"
    previous = None
    try:
        with open(XRAY_CONFIG, "r", encoding="utf-8") as stream:
            previous = stream.read(512 * 1024)
    except FileNotFoundError:
        pass
    if previous == config_text:
        active = subprocess.run(
            [SYSTEMCTL, "is-active", "--quiet", XRAY_SERVICE],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, timeout=15, check=False,
        ).returncode == 0
        return {
            "active": active, "changed": False, "port": port,
            "configuredClients": len(clients), "publicKey": material["publicKey"],
            "shortId": material["shortId"], "serverName": XRAY_SERVER_NAME,
        }

    ensure_directory(XRAY_DIR, "socksdeck-xray")
    descriptor, temporary = tempfile.mkstemp(prefix=".xray-config-", dir=XRAY_DIR)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(config_text)
            stream.flush()
            os.fsync(stream.fileno())
        os.chown(temporary, 0, grp.getgrnam("socksdeck-xray").gr_gid)
        os.chmod(temporary, 0o640)
        run_check([XRAY_BIN, "run", "-test", "-config", temporary])
        os.replace(temporary, XRAY_CONFIG)
        try:
            active = activate_service(XRAY_SERVICE)
        except Exception:
            if previous is None:
                try:
                    os.unlink(XRAY_CONFIG)
                except FileNotFoundError:
                    pass
                subprocess.run([SYSTEMCTL, "stop", XRAY_SERVICE], check=False, timeout=20)
            else:
                atomic_write(XRAY_CONFIG, XRAY_DIR, "socksdeck-xray", previous)
                subprocess.run([SYSTEMCTL, "restart", XRAY_SERVICE], check=False, timeout=30)
            raise
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)

    return {
        "active": active, "changed": True, "port": port,
        "configuredClients": len(clients), "publicKey": material["publicKey"],
        "shortId": material["shortId"], "serverName": XRAY_SERVER_NAME,
    }


def validate_singbox_users(users):
    if not isinstance(users, list) or len(users) > MAX_CLIENTS:
        raise ValueError("singbox_client_limit_exceeded")
    result = []
    seen = set()
    for item in users:
        if not isinstance(item, dict) or set(item) != {"name", "password"}:
            raise ValueError("invalid_singbox_user_shape")
        name = item["name"]
        password = item["password"]
        if not isinstance(name, str) or not CLIENT_NAME.fullmatch(name):
            raise ValueError("invalid_singbox_username")
        if name in seen:
            raise ValueError("duplicate_singbox_username")
        if not isinstance(password, str) or not BASE64_16.fullmatch(password):
            raise ValueError("invalid_singbox_user_password")
        try:
            if len(base64.b64decode(password, validate=True)) != 16:
                raise ValueError("invalid_singbox_user_password")
        except Exception:
            raise ValueError("invalid_singbox_user_password")
        seen.add(name)
        result.append({"name": name, "password": password})
    return result


def apply_singbox(request):
    if set(request) not in ({"operation", "users"}, {"operation", "users", "port"}):
        raise ValueError("invalid_singbox_request_shape")
    port = validate_listener_port(request.get("port"), SINGBOX_PORT, "invalid_singbox_listener_port")
    users = validate_singbox_users(request["users"])
    server_password = get_singbox_server_password()
    config = {
        "log": {"level": "warn"},
        "inbounds": [{
            "type": "shadowsocks",
            "tag": "socksdeck-shadowsocks",
            "listen": "0.0.0.0",
            "listen_port": port,
            "method": "2022-blake3-aes-128-gcm",
            "password": server_password,
            "users": users,
        }],
        "outbounds": [{"type": "direct", "tag": "direct"}],
        "route": {"final": "direct"},
    }
    config_text = json.dumps(config, separators=(",", ":"), sort_keys=True) + "\n"
    previous = None
    try:
        with open(SINGBOX_CONFIG, "r", encoding="utf-8") as stream:
            previous = stream.read(512 * 1024)
    except FileNotFoundError:
        pass
    if previous == config_text:
        active = subprocess.run(
            [SYSTEMCTL, "is-active", "--quiet", SINGBOX_SERVICE],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, timeout=15, check=False,
        ).returncode == 0
        return {
            "active": active, "changed": False, "port": port,
            "configuredClients": len(users), "serverPassword": server_password,
        }

    ensure_directory(SINGBOX_DIR, "socksdeck-sing-box")
    descriptor, temporary = tempfile.mkstemp(prefix=".singbox-config-", dir=SINGBOX_DIR)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(config_text)
            stream.flush()
            os.fsync(stream.fileno())
        os.chown(temporary, 0, grp.getgrnam("socksdeck-sing-box").gr_gid)
        os.chmod(temporary, 0o640)
        run_check([SINGBOX_BIN, "check", "-c", temporary])
        os.replace(temporary, SINGBOX_CONFIG)
        try:
            active = activate_service(SINGBOX_SERVICE)
        except Exception:
            if previous is None:
                try:
                    os.unlink(SINGBOX_CONFIG)
                except FileNotFoundError:
                    pass
                subprocess.run([SYSTEMCTL, "stop", SINGBOX_SERVICE], check=False, timeout=20)
            else:
                atomic_write(SINGBOX_CONFIG, SINGBOX_DIR, "socksdeck-sing-box", previous)
                subprocess.run([SYSTEMCTL, "restart", SINGBOX_SERVICE], check=False, timeout=30)
            raise
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)

    return {
        "active": active, "changed": True, "port": port,
        "configuredClients": len(users), "serverPassword": server_password,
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
        if request["operation"] == "apply-xray-vless":
            respond({"ok": True, "result": apply_xray(request)})
            return 0
        if request["operation"] == "apply-singbox-shadowsocks":
            respond({"ok": True, "result": apply_singbox(request)})
            return 0
        respond({"ok": False, "error": "operation_not_allowed"})
        return 64
    except ValueError as error:
        respond({"ok": False, "error": str(error)[:120]})
        return 64
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        respond({"ok": False, "error": str(error)[:120] or "protocol_engine_executor_failed"})
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
