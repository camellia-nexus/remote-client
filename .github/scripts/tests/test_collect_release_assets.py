from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

SPEC = importlib.util.spec_from_file_location(
    "release_assets", Path(__file__).parents[1] / "collect_release_assets.py"
)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class ReleaseAssetTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "downloaded"
        for platform in MODULE.PLATFORMS:
            directory = self.source / f"client-packages-{platform}"
            directory.mkdir(parents=True)
            (directory / f"{platform}.zip").write_bytes(b"package")
            if platform != "web":
                (directory / f"native-signing-{platform}.json").write_text(
                    json.dumps({"platform": platform, "mode": "unsigned"})
                )

    def test_complete_release_includes_all_files_in_checksums(self):
        destination = self.root / "release"
        MODULE.collect(self.source, destination, {"version": "1.0.1"})
        checksums = (destination / "SHA256SUMS").read_text().splitlines()
        self.assertEqual(len(checksums), len(list(destination.iterdir())) - 1)
        metadata = json.loads((destination / "release-metadata.json").read_text())
        self.assertEqual(set(metadata["native_signing"]), {"linux", "windows", "macos", "android"})

    def test_duplicate_name_cannot_silently_replace_a_package(self):
        (self.source / "client-packages-windows/linux.zip").write_bytes(b"other package")
        with self.assertRaisesRegex(ValueError, "duplicate"):
            MODULE.collect(self.source, self.root / "release", {})


if __name__ == "__main__":
    unittest.main()
