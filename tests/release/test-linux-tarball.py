from __future__ import annotations

import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
PACKAGER = ROOT / "tools" / "release" / "create-linux-tarball.py"


def run(*arguments: str, expect_success: bool = True) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        [sys.executable, str(PACKAGER), *arguments],
        text=True,
        capture_output=True,
        check=False,
    )
    if expect_success and result.returncode != 0:
        raise AssertionError(result.stderr or result.stdout)
    if not expect_success and result.returncode == 0:
        raise AssertionError("packager unexpectedly accepted an invalid input")
    return result


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="socksdeck-tar-test-") as temporary:
        root = Path(temporary)
        source = root / "payload"
        (source / "deploy").mkdir(parents=True)
        (source / "SocksDeck.Agent").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        (source / "deploy" / "settings.json").write_text("{}\n", encoding="utf-8")
        archive_path = root / "agent.tar.gz"

        run("--source", str(source), "--output", str(archive_path),
            "--executable", "SocksDeck.Agent")

        with tarfile.open(archive_path, "r:gz") as archive:
            executable = archive.getmember("SocksDeck.Agent")
            data_file = archive.getmember("deploy/settings.json")
            assert executable.isfile() and executable.mode & 0o111
            assert data_file.isfile() and data_file.mode == 0o644

        run("--source", str(source), "--output", str(source / "nested.tar.gz"),
            expect_success=False)

        symlink = source / "deploy" / "linked-settings.json"
        try:
            symlink.symlink_to(source / "deploy" / "settings.json")
        except (OSError, NotImplementedError):
            pass
        else:
            run("--source", str(source), "--output", str(root / "symlink.tar.gz"),
                expect_success=False)

    print("SocksDeck Linux release tarball tests passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
