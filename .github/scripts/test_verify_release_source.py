#!/usr/bin/env python3
"""Exercise release authorization with hostile or incomplete GitHub state."""

import importlib.util
import unittest
from pathlib import Path
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("release_source", Path(__file__).with_name("verify_release_source.py"))
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)

SHA = "a" * 40
REPO = "example/remote"


class ReleaseAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.responses = {
            f"repos/{REPO}/commits/v1.0.1": {"sha": SHA},
            f"repos/{REPO}": {"default_branch": "main"},
            f"repos/{REPO}/commits/main": {"sha": "b" * 40},
            f"repos/{REPO}/compare/{SHA}...{'b' * 40}": {"status": "ahead"},
            f"repos/{REPO}/releases?per_page=100": [[]],
            f"repos/{REPO}/actions/workflows/ci.yml/runs?head_sha={SHA}&per_page=100": [
                {
                    "workflow_runs": [
                        {
                            "id": 1,
                            "head_sha": SHA,
                            "head_branch": "main",
                            "path": ".github/workflows/ci.yml",
                            "event": "push",
                            "status": "completed",
                            "conclusion": "success",
                        }
                    ]
                }
            ],
            f"repos/{REPO}/actions/runs/1/jobs?per_page=100": [
                {"jobs": [{"name": "CI / Required", "status": "completed", "conclusion": "success"}]}
            ],
        }

    def authorize(self, ref="refs/tags/v1.0.1", *, verify_ci=True, verify_tag_alignment=True, tag="v1.0.1"):
        with patch.object(MODULE, "api", side_effect=lambda path, **kwargs: self.responses[path]):
            return MODULE.authorize(
                REPO,
                SHA,
                tag,
                ref,
                verify_ci=verify_ci,
                verify_tag_alignment=verify_tag_alignment,
                canonical_tag="v1.0.1",
            )

    def test_ci_is_not_a_publication_prerequisite_by_default(self):
        with patch.object(MODULE, "api") as api:
            self.assertIsNone(MODULE.authorize(REPO, SHA, "v1.0.1", "refs/heads/main"))
            api.assert_not_called()

    def test_opted_in_cancelled_ci_has_an_actionable_error(self):
        run = self.responses[f"repos/{REPO}/actions/workflows/ci.yml/runs?head_sha={SHA}&per_page=100"][0]["workflow_runs"][0]
        run["conclusion"] = "cancelled"
        with self.assertRaisesRegex(ValueError, "latest CI is cancelled.*disable verify_ci"):
            self.authorize()

    def test_exact_reviewed_successful_source_is_accepted(self):
        self.assertEqual(self.authorize(), 1)

    def test_strict_policy_rejects_branch_dispatch(self):
        with self.assertRaises(ValueError):
            self.authorize("refs/heads/main")

    def test_moved_tag_and_diverged_source_are_rejected(self):
        for path, value in (
            (f"repos/{REPO}/commits/v1.0.1", {"sha": "c" * 40}),
            (f"repos/{REPO}/compare/{SHA}...{'b' * 40}", {"status": "diverged"}),
        ):
            with self.subTest(path=path):
                original = self.responses[path]
                self.responses[path] = value
                with self.assertRaises(ValueError):
                    self.authorize()
                self.responses[path] = original

    def test_existing_release_does_not_block_a_rebuild(self):
        self.responses[f"repos/{REPO}/releases?per_page=100"] = [[], [{"tag_name": "v1.0.1", "draft": True}]]
        self.assertEqual(self.authorize(), 1)

    def test_relaxed_policy_accepts_branch_and_unaligned_tag(self):
        self.responses[f"repos/{REPO}/commits/v1.0.1"] = {"sha": "c" * 40}
        self.assertEqual(self.authorize("refs/heads/main", verify_tag_alignment=False), 1)
        self.assertEqual(self.authorize("refs/tags/v2.0.0", verify_tag_alignment=False, tag="v2.0.0"), 1)

    def test_strict_policy_rejects_version_mismatch(self):
        with self.assertRaisesRegex(ValueError, "component version"):
            self.authorize("refs/tags/v2.0.0", tag="v2.0.0")

    def test_ci_must_match_exact_default_branch_source_and_event(self):
        run = self.responses[f"repos/{REPO}/actions/workflows/ci.yml/runs?head_sha={SHA}&per_page=100"][0][
            "workflow_runs"
        ][0]
        for field, value in (
            ("head_sha", "c" * 40),
            ("head_branch", "feature"),
            ("event", "pull_request"),
            ("status", "in_progress"),
            ("conclusion", "cancelled"),
            ("path", ".github/workflows/other.yml"),
        ):
            with self.subTest(field=field):
                original = run[field]
                run[field] = value
                with self.assertRaises(ValueError):
                    self.authorize()
                run[field] = original

    def test_skipped_or_duplicate_required_job_is_rejected(self):
        jobs = self.responses[f"repos/{REPO}/actions/runs/1/jobs?per_page=100"][0]["jobs"]
        jobs[0]["conclusion"] = "skipped"
        with self.assertRaises(ValueError):
            self.authorize()
        jobs[0]["conclusion"] = "success"
        jobs.append(jobs[0].copy())
        with self.assertRaises(ValueError):
            self.authorize()


if __name__ == "__main__":
    unittest.main()
