import tempfile
import unittest
from pathlib import Path
from urllib.parse import urlsplit

import stage_play_internal as play


class Response:
    def __init__(self, value, status=200):
        self.value, self.status_code, self.content = value, status, bool(value)

    def json(self):
        return self.value


class FakePlay:
    def __init__(self, track="internal", releases=None, fail_commit=False):
        self.track, self.releases, self.fail_commit = track, releases or [], fail_commit
        self.calls, self.edit_count = [], 0

    def request(self, method, url, **kwargs):
        path = urlsplit(url).path
        self.calls.append((method, path, kwargs))
        if path.endswith(':commit') and self.fail_commit:
            return Response({"error": {"status": "FAILED_PRECONDITION", "message": "private",
                                       "details": [{"reason": "CHANGES_ALREADY_IN_REVIEW"}]}}, 400)
        if method == 'POST' and path.endswith('/edits'):
            self.edit_count += 1
            return Response({"id": str(self.edit_count)})
        if path.endswith('/tracks'):
            return Response({"tracks": [{"track": "production"}, {"track": self.track, "releases": self.releases}]})
        if method == 'PUT':
            self.releases = kwargs["json"]["releases"]
        if method == 'GET' and path.endswith('/tracks/' + self.track):
            return Response({"releases": self.releases})
        if method == 'POST' and path.endswith('/bundles'):
            return Response({"versionCode": 24})
        return Response({})


class InternalPlayTests(unittest.TestCase):
    def with_bundle(self, fake, **options):
        with tempfile.TemporaryDirectory() as folder:
            bundle = Path(folder) / "bundle.aab"
            bundle.write_bytes(b"fake")
            play.stage(fake, bundle, 24, **options)

    def test_preflight_does_not_upload_or_commit(self):
        fake = FakePlay("qa")
        play.stage(fake, preflight=True)
        self.assertEqual([method for method, _, _ in fake.calls], ["POST", "GET", "DELETE"])

    def test_publish_updates_only_internal_and_preserves_review(self):
        fake = FakePlay()
        self.with_bundle(fake, publish=True)
        updates = [(path, args["json"]) for method, path, args in fake.calls if method == "PUT"]
        self.assertEqual(len(updates), 1)
        self.assertTrue(updates[0][0].endswith("/tracks/internal"))
        self.assertEqual(updates[0][1]["releases"][0]["status"], "completed")
        commit = next(args for _, path, args in fake.calls if path.endswith(":commit"))
        self.assertEqual(commit["params"], {"changesInReviewBehavior": "ERROR_IF_IN_REVIEW"})

    def test_error_reports_step_and_reason_not_raw_message(self):
        with self.assertRaises(SystemExit) as result:
            self.with_bundle(FakePlay(fail_commit=True), publish=True)
        error = str(result.exception)
        self.assertIn("commit edit: HTTP 400", error)
        self.assertIn("CHANGES_ALREADY_IN_REVIEW", error)
        self.assertNotIn("private", error)

    def test_rerun_does_not_reupload_completed_version(self):
        fake = FakePlay(releases=[{"status": "completed", "versionCodes": ["24"]}])
        self.with_bundle(fake, publish=True)
        self.assertEqual([method for method, _, _ in fake.calls], ["POST", "GET", "DELETE"])

    def test_unfinished_release_is_not_replaced(self):
        fake = FakePlay(releases=[{"status": "draft", "versionCodes": ["23"]}])
        with self.assertRaisesRegex(SystemExit, "unfinished"):
            self.with_bundle(fake, publish=True)
        self.assertFalse(any(method == "PUT" for method, _, _ in fake.calls))


if __name__ == "__main__":
    unittest.main()
