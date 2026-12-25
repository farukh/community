import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from test_release_snhub_reporting import zipped
import release_snhub_web as w


class WebOnlyReleaseTests(unittest.TestCase):
    def test_allowlist_rejects_backend_or_unreviewed_paths(self):
        w.validate_diff(["lib/features/home/home_screen.dart", "test/home_compact_test.dart",
                         ".github/workflows/deploy-snhub-web.yml", "tools/release/release_snhub_web.py",
                         "docs/campaign-preview-v1.md"])
        for path in ("communityApi/Program.cs", "communityApi/Migrations/New.cs",
                     ".github/workflows/deploy-snhub.yml", "tools/release/release_snhub.py",
                     "docs/other.md", "docs/campaign-preview-v1.md.exe",
                     "communityApi.Tests/ApiTests.cs"):
            with self.assertRaises(RuntimeError):
                w.validate_diff(["lib/main.dart", path])
        with self.assertRaises(RuntimeError):
            w.validate_diff([])

    def test_web_bundle_strictly_confined_to_web_and_staging(self):
        valid = {"index.html": b'<base href="/web/">',
                 "main.dart.js": b'https://snhub.runasp.net',
                 "assets/a": b"asset"}
        result = w.load_web(zipped(valid), "a"*40)
        self.assertTrue(all(path.startswith("web/") for path in result))
        self.assertEqual(result[w.r.MARKER], b"a"*40)
        for path in ("appsettings.json", "assets/web.config", "app_offline.htm", "deployment-revision.txt", "../api.dll"):
            with self.assertRaises(RuntimeError):
                w.load_web(zipped({**valid, path:b"bad"}), "a"*40)
        with self.assertRaises(RuntimeError):
            w.load_web(zipped({**valid, "main.dart.js":b"https://nhub.runasp.net"}), "a"*40)

    def test_rollback_restores_only_web_paths_and_verifies_baseline(self):
        baseline, source = "a"*40, "b"*40
        prior = {w.r.MARKER: baseline.encode(), "web/main.dart.js":b"old", "web/new":None}
        files = {w.r.MARKER: source.encode(), "web/main.dart.js":b"new", "web/new":b"file"}
        remote = {k:v for k,v in prior.items() if v is not None}
        class Sftp:
            def remove(self, path):
                remote.pop(path, None)
        def upload(sftp, path, data):
            self.assertTrue(path.startswith("web/"))
            remote[path] = data
        def wait(label, check, **kwargs):
            if label == "Web release did not verify":
                raise RuntimeError("simulated live verification failure")
            self.assertTrue(check())
        with tempfile.TemporaryDirectory() as tmp, \
             patch.object(w, "check_online"), \
             patch.object(w.r, "snapshot", side_effect=lambda sftp, paths: {p:remote.get(p) for p in paths}), \
             patch.object(w.r, "upload", side_effect=upload), \
             patch.object(w.r, "read_remote", side_effect=lambda sftp, path:remote[path]), \
             patch.object(w.r, "wait_until", side_effect=wait), \
             patch.object(w, "verify_live", side_effect=lambda js, sha, ids:
                          remote[w.r.MARKER] == sha.encode() and remote["web/main.dart.js"] == js):
            with self.assertRaisesRegex(RuntimeError, "simulated"):
                w.deploy(Sftp(), files, prior, Path(tmp)/"rollback", source, baseline, [])
            self.assertEqual(remote, {k:v for k,v in prior.items() if v is not None})
            self.assertTrue((Path(tmp)/"rollback/prior-web.zip").is_file())


if __name__ == "__main__":
    unittest.main()
