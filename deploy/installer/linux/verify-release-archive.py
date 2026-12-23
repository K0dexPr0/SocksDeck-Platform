#!/usr/bin/env python3
"""Validate a SocksDeck release tarball before extraction.

Only regular files and directories are accepted. This deliberately rejects
links and special files so extraction cannot escape the private staging root.
"""
from __future__ import annotations

import pathlib
import sys
import tarfile

MAX_MEMBERS = 100_000
MAX_UNCOMPRESSED_BYTES = 8 * 1024 * 1024 * 1024


def validate_archive(
    archive_path: str | pathlib.Path,
    *,
    max_members: int = MAX_MEMBERS,
    max_uncompressed_bytes: int = MAX_UNCOMPRESSED_BYTES,
) -> None:
    seen: set[str] = set()
    total_size = 0
    with tarfile.open(archive_path, "r:gz") as archive:
        for index, member in enumerate(archive, start=1):
            if index > max_members:
                raise ValueError("archive contains too many entries")
            path = pathlib.PurePosixPath(member.name)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError(f"unsafe archive path: {member.name!r}")
            normalized = str(path)
            if normalized in ("", ".") or normalized in seen:
                raise ValueError(f"empty or duplicate archive path: {member.name!r}")
            seen.add(normalized)
            if not (member.isfile() or member.isdir()):
                raise ValueError(f"unsupported archive entry type: {member.name!r}")
            if member.size < 0:
                raise ValueError(f"invalid archive entry size: {member.name!r}")
            total_size += member.size
            if total_size > max_uncompressed_bytes:
                raise ValueError(
                    f"archive exceeds the {max_uncompressed_bytes} byte uncompressed size limit"
                )
    if not seen:
        raise ValueError("archive is empty")


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: verify-release-archive.py PACKAGE.tar.gz", file=sys.stderr)
        return 2
    try:
        validate_archive(sys.argv[1])
    except (OSError, tarfile.TarError, ValueError) as error:
        print(f"release archive rejected: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
