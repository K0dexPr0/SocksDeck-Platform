#!/usr/bin/env python3
"""Create deterministic-per-file-mode gzip tarballs for SocksDeck Linux bundles."""
from __future__ import annotations

import argparse
import os
import tarfile
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--executable", action="append", default=[])
    args = parser.parse_args()

    source = args.source.resolve(strict=True)
    output = args.output.resolve()
    if not source.is_dir() or output == source or source in output.parents:
        parser.error("source must be a directory and output must be outside the source tree")

    executable = set(args.executable)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(output, "w:gz", format=tarfile.PAX_FORMAT) as archive:
        for path in sorted(source.rglob("*")):
            if path.is_symlink():
                raise SystemExit(f"refusing to package symbolic link: {path}")
            relative = path.relative_to(source).as_posix()
            info = archive.gettarinfo(str(path), arcname=relative)
            if path.is_dir():
                info.mode = 0o755
                archive.addfile(info)
            elif path.is_file():
                info.mode = 0o755 if relative in executable else 0o644
                with path.open("rb") as stream:
                    archive.addfile(info, stream)
            else:
                raise SystemExit(f"refusing unsupported filesystem entry: {path}")
    with tarfile.open(output, "r:gz") as archive:
        members = archive.getmembers()
        for name in executable:
            member = next((item for item in members if item.name == name), None)
            if member is None or not member.isfile() or member.mode & 0o111 == 0:
                raise SystemExit(f"executable mode verification failed: {name}")
    print(f"created={output} files={sum(item.isfile() for item in members)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
