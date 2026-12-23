#!/usr/bin/env python3
"""Regression tests for the release archive validator."""
import importlib.util
import io
import pathlib
import tarfile
import tempfile

validator = pathlib.Path(__file__).resolve().parents[2] / "deploy/installer/linux/verify-release-archive.py"
spec = importlib.util.spec_from_file_location("verify_release_archive", validator)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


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


def assert_accepted(path: pathlib.Path, expected: bool, **limits):
    try:
        module.validate_archive(path, **limits)
        accepted = True
    except (OSError, tarfile.TarError, ValueError):
        accepted = False
    if accepted != expected:
        raise AssertionError(f"{path.name}: expected accepted={expected}, got {accepted}")


with tempfile.TemporaryDirectory(prefix="socksdeck-archive-test-") as directory:
    root = pathlib.Path(directory)
    cases = [
        ("valid.tar.gz", [(".", "dir", 0), ("package/", "dir", 0), ("package/app.dll", "file", 4)], True, {}),
        ("traversal.tar.gz", [("../escape", "file", 1)], False, {}),
        ("absolute.tar.gz", [("/etc/evil", "file", 1)], False, {}),
        ("symlink.tar.gz", [("package/link", "symlink", 0)], False, {}),
        ("hardlink.tar.gz", [("package/link", "hardlink", 0)], False, {}),
        ("duplicate.tar.gz", [("package/file", "file", 1), ("package/file", "file", 1)], False, {}),
        ("file-parent-first.tar.gz", [("package", "file", 1), ("package/child", "file", 1)], False, {}),
        ("file-parent-last.tar.gz", [("package/child", "file", 1), ("package", "file", 1)], False, {}),
        ("oversized.tar.gz", [("large.bin", "file", 5)], False, {"max_uncompressed_bytes": 4}),
        ("compressed-limit.tar.gz", [("small.bin", "file", 1)], False, {"max_compressed_bytes": 1}),
        ("too-many.tar.gz", [("one", "file", 1), ("two", "file", 1)], False, {"max_members": 1}),
    ]
    for name, entries, expected, limits in cases:
        archive = root / name
        make_archive(archive, entries)
        assert_accepted(archive, expected, **limits)

print("SocksDeck release archive validation tests passed.")
