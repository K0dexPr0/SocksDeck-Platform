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
MAX_UNCOMPRESSED_BYTES = 2 * 1024 * 1024 * 1024
MAX_COMPRESSED_BYTES = 1024 * 1024 * 1024


def validate_archive(
    archive_path: str | pathlib.Path,
    *,
    max_members: int = MAX_MEMBERS,
    max_uncompressed_bytes: int = MAX_UNCOMPRESSED_BYTES,
    max_compressed_bytes: int = MAX_COMPRESSED_BYTES,
) -> None:
    if pathlib.Path(archive_path).stat().st_size > max_compressed_bytes:
        raise ValueError("archive exceeds the compressed size limit")
    seen: dict[str, str] = {}
    total_size = 0
    with tarfile.open(archive_path, "r:gz") as archive:
        for index, member in enumerate(archive, start=1):
            if index > max_members:
                raise ValueError("archive contains too many entries")
            path = pathlib.PurePosixPath(member.name)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError(f"unsafe archive path: {member.name!r}")
            normalized = str(path)
            if member.name == "" or normalized in seen:
                raise ValueError(f"empty or duplicate archive path: {member.name!r}")
            if not (member.isfile() or member.isdir()):
                raise ValueError(f"unsupported archive entry type: {member.name!r}")
            if normalized in ("", ".") and not member.isdir():
                raise ValueError("archive root entry must be a directory")
            for parent in path.parents:
                parent_name = str(parent)
                if parent_name in seen and seen[parent_name] == "file":
                    raise ValueError(f"archive file is used as a parent directory: {parent_name!r}")
            if member.isfile() and any(existing.startswith(normalized + "/") for existing in seen):
                raise ValueError(f"archive file conflicts with an existing child path: {normalized!r}")
            seen[normalized] = "file" if member.isfile() else "dir"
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
