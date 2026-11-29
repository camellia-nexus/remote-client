#!/usr/bin/env python3
"""Collect one complete release without silently replacing duplicate assets."""

import hashlib
import json
import os
import shutil
from pathlib import Path

PLATFORMS = ("linux", "windows", "macos", "android", "web")


def collect(source: Path, destination: Path, metadata: dict) -> None:
    destination.mkdir()
    signing = {}
    for platform in PLATFORMS:
        directory = source / f"client-packages-{platform}"
        if not directory.is_dir() or directory.is_symlink():
            raise ValueError(f"missing platform artifacts: {platform}")
        files = list(directory.iterdir())
        if not files:
            raise ValueError(f"empty platform artifacts: {platform}")
        for artifact in files:
            if artifact.is_symlink() or not artifact.is_file() or artifact.stat().st_size == 0:
                raise ValueError(f"invalid release artifact: {artifact.name}")
            target = destination / artifact.name
            if target.exists() or artifact.name in {"SHA256SUMS", "release-metadata.json"}:
                raise ValueError(f"duplicate or reserved release asset name: {artifact.name}")
            shutil.copyfile(artifact, target)
        if platform != "web":
            signing[platform] = json.loads((directory / f"native-signing-{platform}.json").read_text())
    metadata["native_signing"] = signing
    (destination / "release-metadata.json").write_text(json.dumps(metadata, sort_keys=True, indent=2) + "\n")
    checksums = []
    for artifact in sorted(destination.iterdir()):
        with artifact.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        checksums.append(f"{digest}  {artifact.name}\n")
    (destination / "SHA256SUMS").write_text("".join(checksums))


if __name__ == "__main__":
    collect(
        Path("downloaded-artifacts"),
        Path("release-assets"),
        {
            "version": os.environ["VERSION"],
            "source_commit": os.environ["GITHUB_SHA"],
            "ci_run_id": os.environ.get("CI_RUN_ID") or None,
            "release_run_id": os.environ.get("GITHUB_RUN_ID"),
        },
    )
