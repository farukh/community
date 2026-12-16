"""Inspect, draft, or publish NeighborHub on the existing internal track only."""
import argparse
import json
import os
import re
from pathlib import Path

PACKAGE = "com.neighborhub1.app"
INTERNAL_TRACK_IDS = {"internal", "qa"}
HOST = "https://androidpublisher.googleapis.com"
API = f"{HOST}/androidpublisher/v3/applications/{PACKAGE}/edits"
UPLOAD = f"{HOST}/upload/androidpublisher/v3/applications/{PACKAGE}/edits"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"


def stage(session, bundle=None, version=None, *, preflight=False, publish=False):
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
    if preflight:
        try:
            tracks = request("list tracks", "GET", f"{path}/tracks").get("tracks", [])
            track = select_internal(tracks)
            unfinished = any(r.get("status") != "completed" for r in track.get("releases", []))
            print(f"Play authentication and internal track listing succeeded: {track['track']}. "
                  f"Unfinished internal release: {'yes' if unfinished else 'no'}.")
        finally:
            request("discard uncommitted preflight", "DELETE", path)
        return
    tracks = request("list tracks", "GET", f"{path}/tracks").get("tracks", [])
    internal = select_internal(tracks)
    track_id = internal["track"]
    if publish and any(r.get("status") == "completed" and str(version) in
                       map(str, r.get("versionCodes", [])) for r in internal.get("releases", [])):
        request("discard uncommitted edit", "DELETE", path)
        print(f"Version {version} is already completed on Internal Testing. No changes made.")
        return
    existing = request("list bundles", "GET", f"{path}/bundles").get("bundles", [])
    known = [int(info["versionCode"]) for info in existing]
    known.extend(int(code) for track in tracks for release in track.get("releases", [])
                 for code in release.get("versionCodes", []))
    if known and version <= max(known):
        raise SystemExit(f"Choose a version code above the highest code found on Play ({max(known)}).")
    if any(r.get("status") != "completed" for r in internal.get("releases", [])):
        raise SystemExit("An unfinished Internal Testing release already exists. Handle it in Play Console first.")
    with bundle.open("rb") as f:
        uploaded = request("upload bundle", "POST", f"{UPLOAD}/{edit}/bundles",
                           params={"uploadType": "media"},
                           headers={"Content-Type": "application/octet-stream"}, data=f)
    if int(uploaded["versionCode"]) != version:
        raise SystemExit("Uploaded version code does not match the requested release. Nothing was committed.")
    release = {"name": f"Internal test {version}", "versionCodes": [str(version)],
               "status": "completed" if publish else "draft"}
    releases = [release] if publish else [*internal.get("releases", []), release]
    request("set internal track", "PUT", f"{path}/tracks/{track_id}", json={
        "track": track_id, "releases": releases,
    })
    request("validate edit", "POST", f"{path}:validate")
    params = {"changesInReviewBehavior": "ERROR_IF_IN_REVIEW"}
    if not publish:
        params["changesNotSentForReview"] = "true"
    request("commit edit", "POST", f"{path}:commit", params=params)
    if not publish:
        print(f"Version {version} staged as an Internal Testing draft; no rollout requested.")
        return
    check = request("open verification edit", "POST", API, json={})["id"]
    verify_path = f"{API}/{check}"
    try:
        result = request("verify internal track", "GET", f"{verify_path}/tracks/{track_id}")
        if not any(r.get("status") == "completed" and str(version) in
                   map(str, r.get("versionCodes", [])) for r in result.get("releases", [])):
            raise SystemExit("Commit succeeded but Internal Testing release was not verified. Check Play before retrying.")
        print(f"Version {version} verified as completed on Internal Testing.")
    finally:
        request("discard uncommitted verification", "DELETE", verify_path)


def select_internal(tracks):
    options = [track for track in tracks if track.get("track") in INTERNAL_TRACK_IDS]
    if len(options) != 1:
        raise SystemExit("Could not identify exactly one existing Internal Testing track; no changes made.")
    return options[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--preflight", action="store_true")
    modes.add_argument("--publish", action="store_true")
    parser.add_argument("bundle", type=Path, nargs="?")
    parser.add_argument("version", type=int, nargs="?")
    args = parser.parse_args()
    if args.preflight:
        if args.bundle is not None or args.version is not None:
            parser.error("Preflight does not accept a bundle or version.")
    elif not (args.bundle and args.bundle.is_file() and
              args.version and 1 <= args.version <= 2_100_000_000):
        parser.error("Supply a valid AAB and Android version code.")
    if args.publish and (os.environ.get("BACKEND") != "monsterasp_staging" or
                         os.environ.get("PLAY_OVERVIEW_CLEAR") != "true"):
        parser.error("Publish requires verified staging scope and a clear Publishing overview.")
    if os.environ.get("GITHUB_REF") != "refs/heads/main":
        raise SystemExit("Play staging is restricted to reviewed main.")
    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2 import service_account
    try:
        info = json.loads(os.environ["PLAY_INTERNAL_SERVICE_ACCOUNT_JSON"])
        credentials = service_account.Credentials.from_service_account_info(info, scopes=[SCOPE])
    except (KeyError, TypeError, ValueError):
        raise SystemExit("Set a valid Play service account credential in GitHub Secrets.") from None
    with AuthorizedSession(credentials) as session:
        stage(session, args.bundle, args.version, preflight=args.preflight, publish=args.publish)


if __name__ == "__main__":
    main()
