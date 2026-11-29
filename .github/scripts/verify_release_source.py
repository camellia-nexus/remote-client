#!/usr/bin/env python3
"""Authorize an existing stable tag before any release build or publication."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path


def api(path: str, *, pages: bool = False):
    executable = shutil.which("gh")
    if executable is None:
        raise OSError("GitHub CLI is required")
    command = [executable, "api"]
    if pages:
        command += ["--paginate", "--slurp"]
    command.append(path)
    result = subprocess.run(command, check=True, capture_output=True, text=True)  # noqa: S603
    return json.loads(result.stdout)


def authorize(repository: str, revision: str, tag: str, ref: str) -> int:
    if not re.fullmatch(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", tag):
        raise ValueError("release tag must be stable vMAJOR.MINOR.PATCH")
    if ref != f"refs/tags/{tag}" or not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("dispatch must select the exact existing version tag")
    if api(f"repos/{repository}/commits/{tag}").get("sha") != revision:
        raise ValueError("release tag no longer identifies the checked-out source")

    branch = api(f"repos/{repository}")["default_branch"]
    default_revision = api(f"repos/{repository}/commits/{branch}")["sha"]
    comparison = api(f"repos/{repository}/compare/{revision}...{default_revision}")
    if comparison.get("status") not in {"ahead", "identical"}:
        raise ValueError("release source must be reachable from the default branch")
    releases = api(f"repos/{repository}/releases?per_page=100", pages=True)
    if any(release.get("tag_name") == tag for page in releases for release in page):
        raise ValueError("release already exists; never rebuild or replace its assets")

    runs = api(
        f"repos/{repository}/actions/workflows/ci.yml/runs?head_sha={revision}&per_page=100",
        pages=True,
    )
    candidates = [
        run
        for page in runs
        for run in page["workflow_runs"]
        if run.get("head_sha") == revision
        and run.get("head_branch") == branch
        and run.get("path") == ".github/workflows/ci.yml"
        and run.get("event") in {"push", "workflow_dispatch"}
        and run.get("status") == "completed"
        and run.get("conclusion") == "success"
    ]
    for run in sorted(candidates, key=lambda candidate: candidate["id"], reverse=True):
        jobs = api(f"repos/{repository}/actions/runs/{run['id']}/jobs?per_page=100", pages=True)
        required = [job for page in jobs for job in page["jobs"] if job.get("name") == "CI / Required"]
        if (
            len(required) == 1
            and required[0].get("status") == "completed"
            and required[0].get("conclusion") == "success"
        ):
            return run["id"]
    raise ValueError("no successful exact-source default-branch CI / Required run")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    arguments = parser.parse_args()
    try:
        revision = os.environ["GITHUB_SHA"]
        executable = shutil.which("git")
        if executable is None:
            raise OSError("Git is required")
        checkout = subprocess.run(  # noqa: S603 - resolved Git, fixed read-only arguments
            [executable, "rev-parse", "HEAD"], check=True, capture_output=True, text=True
        ).stdout.strip()
        if checkout != revision:
            raise ValueError("checkout must match the workflow source")
        run_id = authorize(os.environ["GITHUB_REPOSITORY"], revision, arguments.tag, os.environ["GITHUB_REF"])
        output = os.environ.get("GITHUB_OUTPUT")
        if output:
            with Path(output).open("a", encoding="utf-8") as stream:
                stream.write(f"ci_run_id={run_id}\n")
        print(f"Authorized {arguments.tag} at {revision}; CI run {run_id}")
    except (KeyError, ValueError, OSError, subprocess.CalledProcessError) as error:
        # Never echo API response bodies or token-bearing command environments.
        print(f"Release authorization failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
