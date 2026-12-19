"""Offline release checks. No staging or network access is required."""
import hashlib
import io
import os
import stat
import sys
import tempfile
import types
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

sys.modules.setdefault("paramiko", types.ModuleType("paramiko"))
import release_snhub_reporting as release


def zipped(items):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_STORED) as archive:
        for name, data in items.items():
            archive.writestr(name, data)
    return buffer.getvalue()


class FakeSftp:
    def __init__(self, remote):
        self.remote = dict(remote)
        self.dirs = {"web"}

    def open(self, path, mode):
        if mode != "wx" or path in self.remote:
            raise RuntimeError("Expected exclusive offline marker")

        class Marker(io.BytesIO):
            def close(inner):
                self.remote[path] = inner.getvalue()
                super().close()

        return Marker()

    def getfo(self, path, buffer, **kwargs):
        if path not in self.remote:
            raise FileNotFoundError(path)
        buffer.write(self.remote[path])

    def putfo(self, buffer, path, **kwargs):
        self.remote[path] = buffer.read()

    def lstat(self, path):
        if path in self.dirs:
            return types.SimpleNamespace(st_mode=stat.S_IFDIR)
        if path in self.remote:
            return types.SimpleNamespace(st_mode=stat.S_IFREG, st_size=len(self.remote[path]))
        raise FileNotFoundError(path)

    def mkdir(self, path):
        self.dirs.add(path)

    def remove(self, path):
        if path not in self.remote:
            raise FileNotFoundError(path)
        del self.remote[path]


class ReleaseTests(unittest.TestCase):
    def test_artifact_allowlist(self):
        with tempfile.TemporaryDirectory() as folder:
            api = Path(folder) / "api.zip"
            web = Path(folder) / "web.zip"
            api.write_bytes(zipped({"snhub-api.zip": zipped({"communityApi.dll": b"MZ fake"})}))
            assets = {"index.html": b'<base href="/web/">',
                      "main.dart.js": b'https://snhub.runasp.net'}
            web.write_bytes(zipped({"snhub-web.zip": zipped(assets)}))
            self.assertEqual(set(release.load_overlay(api, web)),
                             {"communityApi.dll", "web/index.html", "web/main.dart.js", release.MARKER})
            for bad in ("../communityApi.dll", "appsettings.Production.json", "main.dart.JS"):
                web.write_bytes(zipped({"snhub-web.zip": zipped({**assets, bad: b"test"})}))
                with self.assertRaises(RuntimeError):
                    release.load_overlay(api, web)

    def test_failed_live_verification_rolls_back_and_releases_only_owned_marker(self):
        old = {"communityApi.dll": b"prior dll", "web/main.dart.js": b"prior web",
               release.MARKER: release.LIVE_BASELINE}
        files = {"communityApi.dll": b"changed dll", "web/main.dart.js": b"changed web",
                 release.MARKER: release.TARGET, "web/new.js": b"new file"}
        remote = FakeSftp(old)

        def get(path):
            if release.OFFLINE in remote.remote:
                return 503, b""
            if path == "/" + release.MARKER:
                return 200, remote.remote[release.MARKER]
            if path == "/web/main.dart.js":
                return 200, remote.remote["web/main.dart.js"]
            return 200, b"[]"

        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {"GITHUB_RUN_ID": "123"}), \
                patch.object(release, "request", side_effect=get), \
                patch.object(release, "smoke", return_value=False), \
                patch.object(release.time, "sleep"):
            rollback = Path(folder) / "rollback"
            with self.assertRaisesRegex(RuntimeError, "smoke"):
                release.deploy(remote, files, release.snapshot(remote, files), rollback)
            self.assertEqual(remote.remote, old)
            with zipfile.ZipFile(rollback / "prior-files.zip") as archived:
                self.assertEqual(archived.read("communityApi.dll"), b"prior dll")
                self.assertIn(hashlib.sha256(old["web/main.dart.js"]).hexdigest().encode(),
                              archived.read("rollback-manifest.json"))

    def test_no_dll_upload_until_iis_offline(self):
        old = {"communityApi.dll": b"prior dll", "web/main.dart.js": b"prior web",
               release.MARKER: release.LIVE_BASELINE}
        remote = FakeSftp(old)
        files = {**old, "communityApi.dll": b"changed dll"}
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {"GITHUB_RUN_ID": "123"}), \
                patch.object(release, "request", return_value=(200, b"[]")), \
                patch.object(release.time, "sleep"):
            with self.assertRaisesRegex(RuntimeError, "offline"):
                release.deploy(remote, files, release.snapshot(remote, files), Path(folder) / "rollback")
        self.assertEqual(remote.remote, old)


if __name__ == "__main__":
    unittest.main()
