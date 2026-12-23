import json
import unittest
from unittest.mock import patch
from test_release_snhub_reporting import zipped
import release_snhub as r
from pathlib import Path
import tempfile
import os

class ReusableReleaseTests(unittest.TestCase):
    def test_migration_plan_matches_exact_prefix(self):
        a, b, c = ("20261012091005_InitialCreate", "20261215061236_CommunityServiceDirectory",
                   "20261219090000_OfficialUpdates")
        self.assertEqual(r.migration_plan([a,b,c], [a,b], [c]), [c])
        self.assertEqual(r.migration_plan([a,b], [a,b], []), [])
        for applied, reviewed in (([], [a,b,c]), ([a,c], [b]), ([a,b], []), ([a,b,c,"new"], [])):
            with self.assertRaises(RuntimeError):
                r.migration_plan([a,b,c], applied, reviewed)
        with self.assertRaises(RuntimeError):
            r.parse_ids(b+","+a)

    def test_health_requires_exact_fingerprint_and_ready(self):
        ids = ["20261012091005_InitialCreate"]
        with patch.object(r.r, "request", return_value=(200, json.dumps({"ready":True,"migrationFingerprint":r.fingerprint(ids)}).encode())):
            self.assertTrue(r.check_health(ids))
            self.assertFalse(r.check_health([]))
        with patch.object(r.r, "request", return_value=(404, b"")):
            self.assertTrue(r.check_health(ids, allow_bootstrap=True))
            self.assertFalse(r.check_health(ids))

    def test_artifact_source_attempt_and_assets(self):
        target = "a"*40
        api = zipped({"communityApi.dll":b"MZ fake", "communityApi.deps.json":b'{"libraries":{}}'})
        web = zipped({"index.html":b'<base href="/web/">',"main.dart.js":b'https://snhub.runasp.net'})
        manifest = {"source":target, "run":"123", "attempt":"1", "migrations":"20261012091005_InitialCreate",
                    "apiSha256":r.r.digest(api), "webSha256":r.r.digest(web)}
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ,{"GITHUB_RUN_ID":"123","GITHUB_RUN_ATTEMPT":"1"}):
            path = Path(tmp)/"package.zip"
            path.write_bytes(zipped({"api.zip":api,"web.zip":web,"manifest.json":json.dumps(manifest).encode()}))
            files, deps, ids = r.load_artifacts(path,target)
            self.assertEqual(files[r.r.MARKER],target.encode())
            self.assertEqual(r.dependencies(deps),set())
            self.assertEqual(len(ids),1)
            with self.assertRaises(RuntimeError):
                r.load_artifacts(path,"b"*40)
            manifest["attempt"] = "2"
            path.write_bytes(zipped({"api.zip":api,"web.zip":web,"manifest.json":json.dumps(manifest).encode()}))
            with self.assertRaises(RuntimeError):
                r.load_artifacts(path,target)

if __name__ == "__main__":
    unittest.main()
