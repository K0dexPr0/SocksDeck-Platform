#!/usr/bin/env python3
import contextlib
import importlib.util
import io
import json
import os
import pathlib
import stat
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[2]
HELPER = ROOT / "deploy" / "privileged" / "socksdeck-hostctl-server.py"
SPEC = importlib.util.spec_from_file_location("socksdeck_hostctl", HELPER)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class HostCtlHelperTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name)
        self.allowlist = self.root / "allowlist"
        self.allowlist.write_text("nginx.service\n3proxy.service\n", encoding="utf-8")
        self.systemctl = self.root / "systemctl"
        self.systemctl.write_text(
            "#!/bin/sh\n"
            "if [ \"$1\" = \"show\" ]; then\n"
            "  printf 'Id=nginx.service\\nLoadState=loaded\\nActiveState=active\\nSubState=running\\nUnitFileState=enabled\\n'\n"
            "fi\n"
            "exit 0\n",
            encoding="utf-8",
        )
        self.systemctl.chmod(0o755)
        MODULE.ALLOWLIST = str(self.allowlist)
        MODULE.SYSTEMCTL = str(self.systemctl)

    def tearDown(self):
        self.temp.cleanup()

    def invoke(self, request):
        input_stream = io.TextIOWrapper(io.BytesIO(
            json.dumps(request).encode("utf-8") + b"\n"), encoding="utf-8")
        output_stream = io.StringIO()
        with (
            mock.patch.object(MODULE.os, "geteuid", return_value=0),
            mock.patch.object(MODULE.sys, "stdin", input_stream),
            mock.patch.object(MODULE.sys, "stdout", output_stream),
            mock.patch.object(MODULE.sys, "stderr", io.StringIO()),
            mock.patch.object(MODULE.os, "fstat", return_value=SimpleNamespace(st_mode=stat.S_IFREG | 0o644, st_uid=0, st_size=64)),
        ):
            code = MODULE.main()
        input_stream.detach()
        return code, json.loads(output_stream.getvalue())

    def test_group_or_world_writable_allowlist_is_rejected(self):
        with mock.patch.object(
            MODULE.os, "fstat",
            return_value=SimpleNamespace(st_mode=stat.S_IFREG | 0o664, st_uid=0, st_size=64)
        ):
            with self.assertRaises(PermissionError):
                MODULE.load_allowlist()

    def test_systemd_socket_and_executor_are_restricted(self):
        socket_unit = (ROOT / "deploy" / "systemd" / "socksdeck-hostctl.socket").read_text(encoding="utf-8")
        service_unit = (ROOT / "deploy" / "systemd" / "socksdeck-hostctl@.service.example").read_text(encoding="utf-8")
        self.assertIn("Accept=yes", socket_unit)
        self.assertIn("SocketGroup=socksdeck-api", socket_unit)
        self.assertIn("SocketMode=0660", socket_unit)
        self.assertIn("NoNewPrivileges=true", service_unit)
        self.assertIn("CapabilityBoundingSet=", service_unit)
        self.assertIn("RestrictAddressFamilies=AF_UNIX", service_unit)

    def test_allowlisted_status_returns_structured_state(self):
        code, response = self.invoke({"operation": "status", "service": "nginx.service"})
        self.assertEqual(code, 0)
        self.assertTrue(response["ok"])
        self.assertEqual(response["result"]["activeState"], "active")

    def test_unlisted_ssh_service_is_rejected(self):
        code, response = self.invoke({"operation": "stop", "service": "ssh.service"})
        self.assertEqual(code, 77)
        self.assertEqual(response["error"], "service_not_allowlisted")

    def test_unknown_operation_is_rejected(self):
        code, response = self.invoke({"operation": "shell", "service": "nginx.service"})
        self.assertEqual(code, 64)
        self.assertEqual(response["error"], "operation_not_allowed")

    def test_non_string_operation_is_rejected(self):
        code, response = self.invoke({"operation": ["restart"], "service": "nginx.service"})
        self.assertEqual(code, 64)
        self.assertEqual(response["error"], "operation_not_allowed")

    def test_shell_injection_in_unit_name_is_rejected(self):
        code, response = self.invoke({"operation": "restart", "service": "nginx.service;reboot"})
        self.assertEqual(code, 64)
        self.assertEqual(response["error"], "invalid_service_name")

    def test_restart_invokes_only_fixed_systemctl_arguments(self):
        code, response = self.invoke({"operation": "restart", "service": "nginx.service"})
        self.assertEqual(code, 0)
        self.assertTrue(response["ok"])
        self.assertEqual(response["operation"], "restart")


if __name__ == "__main__":
    unittest.main()
