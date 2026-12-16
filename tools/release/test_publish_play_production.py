import io
import unittest
from urllib.parse import urlsplit
import publish_play_production as app


class Response:
    def __init__(self, data, status=200):
        self.data, self.status_code, self.content = data, status, bool(data)

    def json(self):
        return self.data


class FakePlay:
    def __init__(self, production="completed", tested=24, fail_commit=False):
        self.releases = [{"status": production, "versionCodes": ["21"]}]
        self.tested, self.fail_commit = tested, fail_commit
        self.calls = []
        self.edits = 0

    def request(self, method, url, **kwargs):
        path = urlsplit(url).path
        self.calls.append((method, path, kwargs))
        if path.endswith("/edits") and method == "POST":
            self.edits += 1
            return Response({"id": str(self.edits)})
        if path.endswith("/tracks"):
            return Response({"tracks": [{"track": "internal", "releases": [
                {"status": "completed", "versionCodes": [str(self.tested)]}]},
                {"track": "production", "releases": self.releases}]})
        if path.endswith("/tracks/production"):
            if method == "PUT":
                self.releases = kwargs["json"]["releases"]
            return Response({"releases": self.releases})
        if path.endswith("/bundles") and method == "POST":
            return Response({"versionCode": 25})
        if path.endswith(":commit") and self.fail_commit:
            return Response({"error": {"message": "raw-private-value", "status": "FAILED_PRECONDITION",
                                       "details": [{"reason": "CHANGES_ALREADY_IN_REVIEW"}]}}, 400)
        return Response({})


class FakeBundle:
    def open(self, mode):
        return io.BytesIO(b"fake")


class ProductionTests(unittest.TestCase):
    def test_publishes_only_production_with_prior_fallback(self):
        client = FakePlay()
        app.publish(client, FakeBundle(), 24, 25)
        writes = [(p, k["json"]) for m, p, k in client.calls if m == "PUT"]
        self.assertEqual(len(writes), 1)
        self.assertTrue(writes[0][0].endswith("/tracks/production"))
        self.assertEqual(writes[0][1]["releases"][0]["versionCodes"], ["21"])
        self.assertEqual(writes[0][1]["releases"][1]["userFraction"], 0.10)
        commits = [k["params"] for _, p, k in client.calls if p.endswith(":commit")]
        self.assertEqual(commits, [{"changesInReviewBehavior": "ERROR_IF_IN_REVIEW"}])
        self.assertEqual(client.edits, 2)

    def test_blocks_wrong_test_build_and_existing_rollout(self):
        for fake in (FakePlay(tested=23), FakePlay(production="inProgress")):
            with self.assertRaises(SystemExit):
                app.publish(fake, FakeBundle(), 24, 25)
            self.assertFalse(any(p.endswith("/bundles") and m == "POST" for m, p, _ in fake.calls))

    def test_commit_error_is_sanitized_and_not_retried(self):
        fake = FakePlay(fail_commit=True)
        with self.assertRaisesRegex(SystemExit, r"commit edit: HTTP 400 .*CHANGES_ALREADY_IN_REVIEW") as error:
            app.publish(fake, FakeBundle(), 24, 25)
        self.assertNotIn("raw-private-value", str(error.exception))
        self.assertEqual(fake.edits, 1)

    def test_reused_version_cannot_upload_again(self):
        fake = FakePlay()
        with self.assertRaisesRegex(SystemExit, "new version"):
            app.publish(fake, FakeBundle(), 24, 24)
        self.assertFalse(any(p.endswith("/bundles") and m == "POST" for m, p, _ in fake.calls))
