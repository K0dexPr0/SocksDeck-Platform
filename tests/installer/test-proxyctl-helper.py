#!/usr/bin/env python3
import importlib.util
import os
import pathlib
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELPER = ROOT / "deploy" / "privileged" / "socksdeck-proxyctl-server.py"
SPEC = importlib.util.spec_from_file_location("socksdeck_proxyctl", HELPER)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)

VALID_HASH = "CR:$3$0123456789abcdef0123456789abcdef$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"


class ProxyCtlHelperTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = pathlib.Path(self.temp.name) / "etc" / "socksdeck-proxy"
        self.directory.mkdir(parents=True)
        MODULE.CONFIG_DIR = str(self.directory)
        MODULE.CONFIG_PATH = str(self.directory / "3proxy.cfg")
        MODULE.USERS_PATH = str(self.directory / "3proxy-users.cfg")
        MODULE.DUMMY_HASH_PATH = str(self.directory / ".proxy-dummy-hash")

    def tearDown(self):
        self.temp.cleanup()

    def test_hash_password_uses_fixed_executable_without_shell(self):
        completed = SimpleNamespace(returncode=0, stdout=VALID_HASH + "\n", stderr="")
        with mock.patch.object(MODULE.shutil, "which", return_value="/usr/bin/3proxy_crypt"), \
             mock.patch.object(MODULE.subprocess, "run", return_value=completed) as run:
            result = MODULE.hash_password("a-very-long-test-password-2026")
        self.assertEqual(result, VALID_HASH)
        args, kwargs = run.call_args
        self.assertEqual(args[0][0], "/usr/bin/3proxy_crypt")
        self.assertEqual(args[0][2], "a-very-long-test-password-2026")
        self.assertFalse(kwargs.get("shell", False))
        self.assertTrue(kwargs.get("close_fds"))

    def test_hash_password_rejects_short_and_control_passwords(self):
        with self.assertRaises(ValueError):
            MODULE.hash_password("short")
        with self.assertRaises(ValueError):
            MODULE.hash_password("valid-length-password\n-injected")

    def test_hash_output_must_match_3proxy_blake2b_format(self):
        completed = SimpleNamespace(returncode=0, stdout="not-a-valid-hash\n", stderr="")
        with mock.patch.object(MODULE.shutil, "which", return_value="/usr/bin/3proxy_crypt"), \
             mock.patch.object(MODULE.subprocess, "run", return_value=completed):
            with self.assertRaises(RuntimeError):
                MODULE.hash_password("a-very-long-test-password-2026")

    def test_config_generation_is_idempotent_and_never_contains_plaintext(self):
        request = {
            "operation": "apply-config",
            "socksPort": 1080,
            "httpPort": 3128,
            "users": [{"username": "tenant.client01", "passwordHash": VALID_HASH}],
        }
        with mock.patch.object(MODULE, "ensure_config_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE.run_systemctl, return_value=SimpleNamespace(returncode=0)) as systemctl:
            result = MODULE.apply_config(request)
            self.assertTrue(result["active"])
            self.assertTrue(result["changed"])
            first_calls = systemctl.call_count
            second = MODULE.apply_config(request)

        self.assertFalse(second["changed"])
        self.assertEqual(systemctl.call_count, first_calls + 1)  # status check only; no restart
        config = pathlib.Path(MODULE.CONFIG_PATH).read_text(encoding="utf-8")
        users = pathlib.Path(MODULE.USERS_PATH).read_text(encoding="utf-8")
        self.assertIn("socks -p1080", config)
        self.assertIn("proxy -p3128", config)
        self.assertIn("tenant.client01", users)
        self.assertIn(VALID_HASH, users)
        self.assertNotIn("a-very-long-test-password", users)

    def test_empty_user_list_uses_persistent_random_disabled_identity(self):
        request = {
            "operation": "apply-config",
            "socksPort": 1080,
            "httpPort": 3128,
            "users": [],
        }
        with mock.patch.object(MODULE, "ensure_config_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE, "get_dummy_hash", return_value=VALID_HASH):
            MODULE.apply_config(request)
        users = pathlib.Path(MODULE.USERS_PATH).read_text(encoding="utf-8")
        self.assertIn("socksdeck_disabled:CR:", users)
        self.assertNotIn("password", users.lower())

    def test_invalid_ports_and_hashes_are_rejected(self):
        request = {
            "operation": "apply-config",
            "socksPort": 80,
            "httpPort": 3128,
            "users": [],
        }
        with self.assertRaises(ValueError):
            MODULE.apply_config(request)

        request["socksPort"] = 1080
        request["httpPort"] = 1080
        with self.assertRaises(ValueError):
            MODULE.apply_config(request)
        request["httpPort"] = 3128
        request["users"] = [{"username": "tenant.client01", "passwordHash": "plaintext"}]
        with self.assertRaises(ValueError):
            MODULE.apply_config(request)

    def test_custom_listener_ports_are_applied(self):
        request = {
            "operation": "apply-config",
            "socksPort": 11080,
            "httpPort": 13128,
            "users": [],
        }
        with mock.patch.object(MODULE, "ensure_config_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE, "get_dummy_hash", return_value=VALID_HASH), \
             mock.patch.object(MODULE.run_systemctl, return_value=SimpleNamespace(returncode=0)):
            result = MODULE.apply_config(request)
        self.assertEqual(result["socksPort"], 11080)
        self.assertEqual(result["httpPort"], 13128)
        config = pathlib.Path(MODULE.CONFIG_PATH).read_text(encoding="utf-8")
        self.assertIn("socks -p11080", config)
        self.assertIn("proxy -p13128", config)

    def test_duplicate_or_malformed_usernames_are_rejected(self):
        with self.assertRaises(ValueError):
            MODULE.validate_users([
                {"username": "tenant.client01", "passwordHash": VALID_HASH},
                {"username": "tenant.client01", "passwordHash": VALID_HASH},
            ])
        with self.assertRaises(ValueError):
            MODULE.validate_users([{"username": "../root", "passwordHash": VALID_HASH}])

    def test_proxy_executor_unit_is_sandboxed_and_socket_is_group_scoped(self):
        socket_unit = (ROOT / "deploy" / "systemd" / "socksdeck-proxyctl.socket").read_text(encoding="utf-8")
        service_unit = (ROOT / "deploy" / "systemd" / "socksdeck-proxyctl@.service.example").read_text(encoding="utf-8")
        proxy_unit = (ROOT / "deploy" / "systemd" / "socksdeck-3proxy.service.example").read_text(encoding="utf-8")
        self.assertIn("SocketGroup=socksdeck-api", socket_unit)
        self.assertIn("SocketMode=0660", socket_unit)
        self.assertIn("NoNewPrivileges=true", service_unit)
        self.assertIn("ReadWritePaths=/etc/socksdeck-proxy", service_unit)
        self.assertIn("User=socksdeck-proxy", proxy_unit)
        self.assertIn("CapabilityBoundingSet=CAP_CHOWN", proxy_unit)
        self.assertIn("AmbientCapabilities=CAP_CHOWN", proxy_unit)
        self.assertIn("ReadOnlyPaths=/etc/socksdeck-proxy", proxy_unit)


if __name__ == "__main__":
    unittest.main()
