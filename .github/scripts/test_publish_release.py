#!/usr/bin/env python3
"""Exercise publication with a local GitHub CLI double, without network writes."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

MOCK_GH = r"""#!/usr/bin/env python3
import json, os, shutil, sys
from pathlib import Path
root = Path(os.environ['MOCK_RELEASE_ROOT'])
args = sys.argv[1:]
with (root / 'calls.jsonl').open('a') as stream:
    stream.write(json.dumps(args) + '\n')
remote = root / 'remote'
if args[:2] == ['attestation', 'verify']:
    sys.exit(1 if os.environ.get('FAIL_ATTESTATION') == 'true' else 0)
if args[:2] == ['release', 'view']:
    sys.exit(0 if (root / 'exists').exists() else 1)
if args[:2] in (['release', 'create'], ['release', 'upload']):
    if args[1] == 'upload' and '--clobber' not in args:
        sys.exit(1)
    for argument in args[3:]:
        path = Path(argument)
        if path.is_file():
            shutil.copyfile(path, remote / path.name)
            if args[1] == 'upload' and os.environ.get('FAIL_UPLOAD') == 'true':
                sys.exit(2)
    (root / 'exists').touch()
elif args[:2] == ['release', 'download']:
    destination = Path(args[args.index('--dir') + 1])
    for path in remote.iterdir():
        shutil.copyfile(path, destination / path.name)
    if os.environ.get('CORRUPT_DOWNLOAD') == 'true':
        (destination / 'package.tar.gz').write_bytes(b'corrupted')
elif args[:2] == ['release', 'delete-asset']:
    (remote / args[3]).unlink()
elif args[:2] != ['release', 'edit']:
    raise SystemExit('Unexpected gh call: ' + repr(args))
"""


class ReleasePublisherTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.assets = self.root / "assets"
        self.remote = self.root / "remote"
        self.assets.mkdir()
        self.remote.mkdir()
        (self.root / "gh").write_text(MOCK_GH)
        (self.root / "gh").chmod(0o755)
        (self.assets / "package.tar.gz").write_bytes(b"new package")
        digest = hashlib.sha256(b"new package").hexdigest()
        (self.assets / "SHA256SUMS").write_text(f"{digest}  package.tar.gz\n")
        self.environment = {
            **os.environ,
            "PATH": f"{self.root}{os.pathsep}{os.environ['PATH']}",
            "TAG_NAME": "v1.2.3",
            "GITHUB_SHA": "a" * 40,
            "GITHUB_REPOSITORY": "example/remote",
            "MOCK_RELEASE_ROOT": str(self.root),
            "VERIFY_TAG_ALIGNMENT": "false",
            "VERIFY_GITHUB_ATTESTATIONS": "true",
            "FAIL_ATTESTATION": "false",
            "FAIL_UPLOAD": "false",
            "CORRUPT_DOWNLOAD": "false",
        }

    def run_publish(self):
        script = Path(__file__).with_name("publish-release.sh")
        executable = shutil.which("bash")
        if executable is None:
            self.fail("Bash is required to test the release publisher")
        return subprocess.run(  # noqa: S603 - local test script and isolated CLI double
            [executable, str(script), str(self.assets)],
            env=self.environment,
            capture_output=True,
            text=True,
            check=False,
        )

    def calls(self):
        path = self.root / "calls.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def existing_release(self):
        (self.root / "exists").touch()
        (self.remote / "package.tar.gz").write_bytes(b"old package")
        (self.remote / "obsolete.zip").write_bytes(b"old asset")

    def test_create_draft_without_requiring_an_existing_tag(self):
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        create = next(call for call in calls if call[:2] == ["release", "create"])
        self.assertNotIn("--verify-tag", create)
        self.assertIn("--draft", create)
        self.assertIn("a" * 40, create)
        self.assertEqual(calls[-1][:2], ["release", "edit"])
        self.assertIn("--draft=false", calls[-1])

    def test_existing_release_is_overwritten_and_obsolete_assets_are_removed(self):
        self.existing_release()
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.remote / "package.tar.gz").read_bytes(), b"new package")
        self.assertEqual({path.name for path in self.remote.iterdir()}, {"package.tar.gz", "SHA256SUMS"})
        calls = self.calls()
        self.assertFalse(any(call[:2] == ["release", "create"] for call in calls))
        upload = next(index for index, call in enumerate(calls) if call[:2] == ["release", "upload"])
        delete = next(index for index, call in enumerate(calls) if call[:2] == ["release", "delete-asset"])
        download = next(index for index, call in enumerate(calls) if call[:2] == ["release", "download"])
        self.assertIn("--clobber", calls[upload])
        self.assertLess(upload, download)
        self.assertLess(download, delete)
        self.assertTrue(all(call[:2] != ["attestation", "verify"] for call in calls[upload:]))

    def test_corrupt_readback_does_not_publish_or_remove_old_assets(self):
        self.existing_release()
        self.environment["CORRUPT_DOWNLOAD"] = "true"
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertTrue((self.remote / "obsolete.zip").exists())
        self.assertFalse(any(call[:2] == ["release", "edit"] for call in self.calls()))

    def test_interrupted_upload_can_be_retried(self):
        self.existing_release()
        self.environment["FAIL_UPLOAD"] = "true"
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertTrue((self.remote / "obsolete.zip").exists())
        self.assertFalse(any(call[:2] == ["release", "edit"] for call in self.calls()))
        self.environment["FAIL_UPLOAD"] = "false"
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.remote / "package.tar.gz").read_bytes(), b"new package")
        self.assertFalse((self.remote / "obsolete.zip").exists())

    def test_bad_local_checksums_do_not_modify_existing_release(self):
        self.existing_release()
        (self.assets / "package.tar.gz").write_bytes(b"bad local package")
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertEqual(self.calls(), [])
        self.assertEqual((self.remote / "package.tar.gz").read_bytes(), b"old package")

    def test_private_release_publishes_after_checksum_readback_without_github_attestation(self):
        self.environment["VERIFY_GITHUB_ATTESTATIONS"] = "false"
        self.environment["FAIL_ATTESTATION"] = "true"
        result = self.run_publish()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        self.assertTrue(all(call[0] == "release" for call in calls))
        self.assertTrue(any(call[:2] == ["release", "download"] for call in calls))
        self.assertEqual(calls[-1][:2], ["release", "edit"])

    def test_bad_attestation_does_not_modify_existing_release(self):
        self.existing_release()
        self.environment["FAIL_ATTESTATION"] = "true"
        self.assertNotEqual(self.run_publish().returncode, 0)
        self.assertFalse(any(call[0] == "release" for call in self.calls()))
        self.assertEqual((self.remote / "package.tar.gz").read_bytes(), b"old package")



if __name__ == "__main__":
    unittest.main()
