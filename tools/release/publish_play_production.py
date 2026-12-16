"""Production-only Play edit. Run only inside the protected release job."""
import argparse
import os
import re
from pathlib import Path

PACKAGE = "com.neighborhub1.app"
HOST = "https://androidpublisher.googleapis.com"
API = f"{HOST}/androidpublisher/v3/applications/{PACKAGE}/edits"
UPLOAD = f"{HOST}/upload/androidpublisher/v3/applications/{PACKAGE}/edits"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"
TRACK = "production"
FRACTION = 0.10


def publish(session, bundle, tested, version):
    def request(step, method, endpoint, **kwargs):
        try:
            response = session.request(method, endpoint, timeout=(15, 180),
                                       allow_redirects=False, **kwargs)
        except Exception:
            raise SystemExit(f"Play API {step}: transport failure. Check Play state before retrying.") from None
        if not 200 <= response.status_code < 300:
            try:
                error = response.json().get("error", {})
                codes = [error.get("status")]
                codes += [item.get("reason") for field in ("errors", "details")
                          for item in error.get(field, []) if isinstance(item, dict)]
                safe = ", ".join(dict.fromkeys(code for code in codes
                    if isinstance(code, str) and re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,79}", code)))
            except (ValueError, TypeError, AttributeError):
                safe = ""
            raise SystemExit(f"Play API {step}: HTTP {response.status_code}"
                             + (f" ({safe})" if safe else ""))
        return response.json() if response.content else {}


    edit = request("create edit", "POST", API, json={})["id"]
    path = f"{API}/{edit}"
    tracks = request("list tracks", "GET", f"{path}/tracks").get("tracks", [])
    internal = [t for t in tracks if t.get("track") in {"internal", "qa"}]
    if len(internal) != 1 or not any(
        r.get("status") == "completed" and str(tested) in map(str, r.get("versionCodes", []))
        for r in internal[0].get("releases", [])
    ):
        raise SystemExit("The phone-tested version is not completed on Internal Testing.")
    production = [t for t in tracks if t.get("track") == TRACK]
    releases = production[0].get("releases", []) if len(production) == 1 else []
    if len(releases) != 1 or releases[0].get("status") != "completed":
        raise SystemExit("Production does not have exactly one completed release and no pending rollout.")
    known = [int(v) for t in tracks for r in t.get("releases", []) for v in r.get("versionCodes", [])]
    known.extend(int(b["versionCode"]) for b in
                 request("list bundles", "GET", f"{path}/bundles").get("bundles", []))
    if version <= max(known, default=tested):
        raise SystemExit("Choose a new version above every known Play version. Verify Play before retrying.")
    with bundle.open("rb") as stream:
        uploaded = request("upload production bundle", "POST", f"{UPLOAD}/{edit}/bundles",
                           params={"uploadType": "media"},
                           headers={"Content-Type": "application/octet-stream"}, data=stream)
    if uploaded.get("versionCode") != version:
        raise SystemExit("Bundle version mismatch; no release was committed.")
    release = {"name": f"Production {version}", "versionCodes": [str(version)],
               "status": "inProgress", "userFraction": FRACTION}
    request("set production track", "PUT", f"{path}/tracks/{TRACK}",
            json={"track": TRACK, "releases": [*releases, release]})
    request("validate edit", "POST", f"{path}:validate")
    request("commit edit", "POST", f"{path}:commit",
            params={"changesInReviewBehavior": "ERROR_IF_IN_REVIEW"})
    print("Play edit committed. If verification fails, inspect Play before retrying.")
    verify_edit = request("open verification edit", "POST", API, json={})["id"]
    verify = f"{API}/{verify_edit}"
    try:
        track = request("read production track", "GET", f"{verify}/tracks/{TRACK}")
        if not any(str(version) in map(str, r.get("versionCodes", []))
                   and r.get("status") == "inProgress" and r.get("userFraction") == FRACTION
                   for r in track.get("releases", [])):
            raise SystemExit("Committed edit not verified on the track. Do not retry blindly.")
    finally:
        request("discard read-back edit", "DELETE", verify)
    print(f"Play API verified version {version} configured for a 10% Production rollout.")
    print("Check Publishing overview to confirm review and live availability.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("tested", type=int)
    parser.add_argument("version", type=int)
    args = parser.parse_args()
    if (os.environ.get("GITHUB_REF") != "refs/heads/main"
            or os.environ.get("GITHUB_REPOSITORY_ID") != "1375466867"
            or not os.environ.get("GOOGLE_APPLICATION_CREDENTIALS")):
        parser.error("Use the reviewed, protected keyless Production workflow.")
    if not args.bundle.is_file() or not 1 <= args.tested < args.version <= 2_100_000_000:
        parser.error("Provide the Production bundle and a new version higher than the tested version.")
    import google.auth
    from google.auth.transport.requests import AuthorizedSession
    credentials, _ = google.auth.default(scopes=[SCOPE])
    with AuthorizedSession(credentials, max_refresh_attempts=0) as session:
        publish(session, args.bundle, args.tested, args.version)


if __name__ == "__main__":
    main()
