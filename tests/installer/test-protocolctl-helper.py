#!/usr/bin/env python3
import importlib.util
import json
import os
import pathlib
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELPER = ROOT / "deploy" / "privileged" / "socksdeck-protocolctl-server.py"
SPEC = importlib.util.spec_from_file_location("socksdeck_protocolctl", HELPER)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)

PRIVATE_KEY = "A" * 43
PUBLIC_KEY = "B" * 43
SHORT_ID = "0123456789abcdef"
SS_PASSWORD = "AAAAAAAAAAAAAAAAAAAAAA=="


class ProtocolCtlHelperTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.temp.name)
        MODULE.XRAY_DIR = str(root / "xray")
        MODULE.XRAY_CONFIG = str(root / "xray" / "config.json")
        MODULE.XRAY_MATERIAL = str(root / "xray" / "reality-material.json")
        MODULE.SINGBOX_DIR = str(root / "sing-box")
        MODULE.SINGBOX_CONFIG = str(root / "sing-box" / "config.json")
        MODULE.SINGBOX_SERVER_PASSWORD = str(root / "sing-box" / "server-password")
        pathlib.Path(MODULE.XRAY_DIR).mkdir()
        pathlib.Path(MODULE.SINGBOX_DIR).mkdir()

    def tearDown(self):
        self.temp.cleanup()

    def test_xray_client_validation_rejects_invalid_or_duplicate_ids(self):
        valid = {"id": "f0f0f0f0-1111-4222-8333-444444444444", "email": "tenant.client01"}
        self.assertEqual(len(MODULE.validate_xray_clients([valid])), 1)
        with self.assertRaises(ValueError):
            MODULE.validate_xray_clients([{"id": "not-a-uuid", "email": "tenant.client01"}])
        with self.assertRaises(ValueError):
            MODULE.validate_xray_clients([valid, valid])
        with self.assertRaises(ValueError):
            MODULE.validate_xray_clients([{"id": valid["id"], "email": "../root"}])

    def test_singbox_user_validation_requires_16_byte_base64_keys(self):
        valid = {"name": "tenant.client01", "password": SS_PASSWORD}
        self.assertEqual(MODULE.validate_singbox_users([valid]), [valid])
        with self.assertRaises(ValueError):
            MODULE.validate_singbox_users([{"name": "tenant.client01", "password": "plaintext"}])
        with self.assertRaises(ValueError):
            MODULE.validate_singbox_users([valid, valid])
        with self.assertRaises(ValueError):
            MODULE.validate_singbox_users([{"name": "../root", "password": SS_PASSWORD}])

    def test_xray_config_is_fixed_to_vless_reality_and_validated_before_activation(self):
        clients = [{"id": "f0f0f0f0-1111-4222-8333-444444444444", "email": "tenant.client01"}]
        material = {"privateKey": PRIVATE_KEY, "publicKey": PUBLIC_KEY, "shortId": SHORT_ID}
        with mock.patch.object(MODULE, "get_reality_material", return_value=material), \
             mock.patch.object(MODULE, "ensure_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE, "run_check") as check, \
             mock.patch.object(MODULE, "activate_service", return_value=True) as activate:
            result = MODULE.apply_xray({"operation": "apply-xray-vless", "clients": clients})

        config = json.loads(pathlib.Path(MODULE.XRAY_CONFIG).read_text(encoding="utf-8"))
        inbound = config["inbounds"][0]
        self.assertEqual(inbound["port"], 8443)
        self.assertEqual(inbound["protocol"], "vless")
        self.assertEqual(inbound["streamSettings"]["network"], "raw")
        self.assertEqual(inbound["streamSettings"]["security"], "reality")
        self.assertEqual(inbound["streamSettings"]["realitySettings"]["target"], "www.microsoft.com:443")
        self.assertEqual(inbound["streamSettings"]["realitySettings"]["privateKey"], PRIVATE_KEY)
        self.assertEqual(inbound["settings"]["clients"][0]["id"], clients[0]["id"])
        self.assertEqual(result["publicKey"], PUBLIC_KEY)
        self.assertEqual(result["shortId"], SHORT_ID)
        check.assert_called_once()
        activate.assert_called_once_with(MODULE.XRAY_SERVICE)

    def test_singbox_config_is_fixed_to_shadowsocks_2022(self):
        users = [{"name": "tenant.client01", "password": SS_PASSWORD}]
        server_password = "BBBBBBBBBBBBBBBBBBBBBB=="
        with mock.patch.object(MODULE, "get_singbox_server_password", return_value=server_password), \
             mock.patch.object(MODULE, "ensure_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE, "run_check") as check, \
             mock.patch.object(MODULE, "activate_service", return_value=True) as activate:
            result = MODULE.apply_singbox({"operation": "apply-singbox-shadowsocks", "users": users})

        config = json.loads(pathlib.Path(MODULE.SINGBOX_CONFIG).read_text(encoding="utf-8"))
        inbound = config["inbounds"][0]
        self.assertEqual(inbound["listen_port"], 8388)
        self.assertEqual(inbound["method"], "2022-blake3-aes-128-gcm")
        self.assertEqual(inbound["password"], server_password)
        self.assertEqual(inbound["users"], users)
        self.assertEqual(result["serverPassword"], server_password)
        check.assert_called_once()
        activate.assert_called_once_with(MODULE.SINGBOX_SERVICE)

    def test_xray_reality_key_generation_parses_official_cli_output(self):
        output = f"PrivateKey: {PRIVATE_KEY}\nPassword: {PUBLIC_KEY}\nHash32: ignored\n"
        completed = SimpleNamespace(returncode=0, stdout=output, stderr="")
        with mock.patch.object(MODULE, "ensure_directory"), \
             mock.patch.object(MODULE.subprocess, "run", return_value=completed) as run, \
             mock.patch.object(MODULE, "atomic_write_secret") as write_secret:
            material = MODULE.get_reality_material()
        self.assertEqual(material["privateKey"], PRIVATE_KEY)
        self.assertEqual(material["publicKey"], PUBLIC_KEY)
        self.assertEqual(len(material["shortId"]), 16)
        self.assertEqual(run.call_args.args[0], [MODULE.XRAY_BIN, "x25519"])
        write_secret.assert_called_once()

    def test_missing_reality_key_after_existing_config_fails_closed(self):
        pathlib.Path(MODULE.XRAY_CONFIG).write_text("{}", encoding="utf-8")
        with mock.patch.object(MODULE, "ensure_directory"), \
             mock.patch.object(MODULE.subprocess, "run") as run:
            with self.assertRaises(PermissionError):
                MODULE.get_reality_material()
        run.assert_not_called()

    def test_missing_shadowsocks_server_key_after_existing_config_fails_closed(self):
        pathlib.Path(MODULE.SINGBOX_CONFIG).write_text("{}", encoding="utf-8")
        with mock.patch.object(MODULE, "ensure_directory"):
            with self.assertRaises(PermissionError):
                MODULE.get_singbox_server_password()

    def test_executor_rejects_unrecognized_operations_and_request_fields(self):
        with self.assertRaises(ValueError):
            MODULE.apply_xray({"operation": "apply-xray-vless", "clients": [], "path": "/tmp/evil"})
        with self.assertRaises(ValueError):
            MODULE.apply_singbox({"operation": "apply-singbox-shadowsocks", "users": [], "service": "sshd"})
        with self.assertRaises(ValueError):
            MODULE.apply_xray({"operation": "apply-xray-vless", "clients": [], "port": 80})
        with self.assertRaises(ValueError):
            MODULE.apply_singbox({"operation": "apply-singbox-shadowsocks", "users": [], "port": 70000})

    def test_custom_ports_are_applied(self):
        clients = [{"id": "f0f0f0f0-1111-4222-8333-444444444444", "email": "tenant.client01"}]
        users = [{"name": "tenant.client01", "password": SS_PASSWORD}]
        material = {"privateKey": PRIVATE_KEY, "publicKey": PUBLIC_KEY, "shortId": SHORT_ID}
        server_password = "BBBBBBBBBBBBBBBBBBBBBB=="
        with mock.patch.object(MODULE, "get_reality_material", return_value=material), \
             mock.patch.object(MODULE, "get_singbox_server_password", return_value=server_password), \
             mock.patch.object(MODULE, "ensure_directory"), \
             mock.patch("grp.getgrnam", return_value=SimpleNamespace(gr_gid=os.getgid())), \
             mock.patch.object(MODULE.os, "chown"), \
             mock.patch.object(MODULE, "run_check"), \
             mock.patch.object(MODULE, "activate_service", return_value=True):
            xray_result = MODULE.apply_xray({"operation": "apply-xray-vless", "clients": clients, "port": 9443})
            singbox_result = MODULE.apply_singbox({"operation": "apply-singbox-shadowsocks", "users": users, "port": 9399})
        xray_config = json.loads(pathlib.Path(MODULE.XRAY_CONFIG).read_text(encoding="utf-8"))
        singbox_config = json.loads(pathlib.Path(MODULE.SINGBOX_CONFIG).read_text(encoding="utf-8"))
        self.assertEqual(xray_config["inbounds"][0]["port"], 9443)
        self.assertEqual(xray_result["port"], 9443)
        self.assertEqual(singbox_config["inbounds"][0]["listen_port"], 9399)
        self.assertEqual(singbox_result["port"], 9399)

    def test_systemd_protocol_executor_is_socket_scoped_and_sandboxed(self):
        socket_unit = (ROOT / "deploy" / "systemd" / "socksdeck-protocolctl.socket").read_text(encoding="utf-8")
        service_unit = (ROOT / "deploy" / "systemd" / "socksdeck-protocolctl@.service.example").read_text(encoding="utf-8")
        self.assertIn("SocketGroup=socksdeck-api", socket_unit)
        self.assertIn("SocketMode=0660", socket_unit)
        self.assertIn("NoNewPrivileges=true", service_unit)
        self.assertIn("ReadWritePaths=/etc/socksdeck-xray /etc/socksdeck-sing-box", service_unit)
        self.assertIn("CapabilityBoundingSet=CAP_CHOWN", service_unit)
        self.assertIn("AmbientCapabilities=CAP_CHOWN", service_unit)


if __name__ == "__main__":
    unittest.main()
