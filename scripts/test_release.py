"""Exercise release planning and artifact verification without building or publishing."""

import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import build_release


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def script(self, name, *args, **env):
        return subprocess.run(
            [sys.executable, Path(__file__).with_name(name).resolve(), *args],
            cwd=self.root, env={**os.environ, **env}, capture_output=True, text=True,
        )

    def test_plan(self):
        plan = self.root / "plan.json"
        env = {"RELEASE_PLAN": str(plan), "RELEASE_VERSION": "rehearsal"}
        result = self.script("package-release.py", "--plan", **env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            json.loads(plan.read_bytes()), [{"runner": "ubuntu-latest", "target": "distribution"}]
        )
        plan.unlink()
        env["RELEASE_VERSION"] = "v0.0.0-invalid"
        for args in ((), ("--tag", "rehearsal")):
            result = self.script("package-release.py", "--plan", *args, **env)
            self.assertIn("Expected tag", result.stderr)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(plan.exists())

    def test_clean_rebuild(self):
        output = self.root / "release-build"
        sibling = self.root / "release"
        sibling.mkdir()

        def install(prefixes):
            prefixes.mkdir()
            (prefixes / "binary").touch()

        with patch.object(build_release, "BUILD", output), patch.object(build_release, "build", install):
            build_release.build_release()
            stale = output / "stale"
            stale.touch()
            build_release.build_release()
            self.assertFalse(stale.exists())
            self.assertTrue(sibling.is_dir())
            self.assertTrue((output / "binary").exists())

    def test_bundle(self):
        asset = self.root / "distribution/example"
        asset.parent.mkdir()
        asset.write_bytes(b"tested")
        manifest = json.dumps({
            "version": "v1.0.0",
            "revision": "commit",
            "artifacts": [{
                "path": "distribution/example",
                "sha256": hashlib.sha256(asset.read_bytes()).hexdigest(),
            }],
        }).encode()
        (self.root / "manifest.json").write_bytes(manifest)
        env = {
            "RELEASE_VERSION": "v1.0.0",
            "RELEASE_REVISION": "commit",
            "MANIFEST_SHA256": hashlib.sha256(manifest).hexdigest(),
        }

        def check(**overrides):
            return self.script("check-bundle.py", ".", **{**env, **overrides}).returncode

        self.assertEqual(check(), 0)
        for key in env:
            with self.subTest(key=key):
                self.assertNotEqual(check(**{key: "wrong"}), 0)
        extra = asset.with_name("extra")
        extra.touch()
        self.assertNotEqual(check(), 0)
        extra.unlink()
        asset.write_bytes(b"modified")
        self.assertNotEqual(check(), 0)
        asset.unlink()
        self.assertNotEqual(check(), 0)


if __name__ == "__main__":
    unittest.main()
