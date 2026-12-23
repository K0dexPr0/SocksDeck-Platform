#!/usr/bin/env python3
"""Regression tests for the release archive validator."""
import io
import pathlib
import subprocess
import sys
import tarfile
import tempfile

validator = pathlib.Path(__file__).resolve().parents[2] / "deploy/installer/linux/verify-release-archive.py"


def make_archive(path: pathlib.Path, entries):
    with tarfile.open(path, "w:gz") as archive:
        for name, kind, size in entries:
            info = tarfile.TarInfo(name)
            info.size = size
            if kind == "file":
                archive.addfile(info, io.BytesIO(b"x" * size))
            elif kind == "dir":
                info.type = tarfile.DIRTYPE
                info.size = 0
                archive.addfile(info)
            elif kind == "symlink":
                info.type = tarfile.SYMTYPE
                info.linkname = "target"
                info.size = 0
                archive.addfile(info)
            elif kind == "hardlink":
                info.type = tarfile.LNKTYPE
                info.linkname = "target"
                info.size = 0
                archive.addfile(info)


def accepted(path: pathlib.Path, expected: bool):
    result = subprocess.run([sys.executable, str(validator), str(path)], capture_output=True, text=True)
    if (result.returncode == 0) != expected:
        raise AssertionError(f"{path.name}: expected accepted={expected}, exit={result.returncode}, stderr={result.stderr}")


with tempfile.TemporaryDirectory(prefix="socksdeck-archive-test-") as directory:
    root = pathlib.Path(directory)
    cases = [
        ("valid.tar.gz", [("package/", "dir", 0), ("package/app.dll", "file", 4)], True),
        ("traversal.tar.gz", [("../escape", "file", 1)], False),
        ("absolute.tar.gz", [("/etc/evil", "file", 1)], False),
        ("symlink.tar.gz", [("package/link", "symlink", 0)], False),
        ("hardlink.tar.gz", [("package/link", "hardlink", 0)], False),
        ("duplicate.tar.gz", [("package/file", "file", 1), ("package/file", "file", 1)], False),
        ("oversized.tar.gz", [("large.bin", "file", 8 * 1024 * 1024 * 1024 + 1)], False),
    ]
    for name, entries, expected in cases:
        archive = root / name
        make_archive(archive, entries)
        accepted(archive, expected)

print("SocksDeck release archive validation tests passed.")
