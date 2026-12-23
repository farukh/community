"""Reusable, staging-only same-run artifact deployment; no production credentials."""
import base64
import hashlib
import json
import os
import re
import sys
from pathlib import Path
import release_snhub_reporting as r

HEALTH = "/api/staging/deployment-health"
SHA = re.compile(r"[0-9a-f]{40}")
MIGRATION = re.compile(r"\d{14}_[A-Za-z0-9_]+")
BACKUP = re.compile(r"db86872[_A-Za-z0-9.\-]{4,150}\.bak")


def fingerprint(ids):
    return hashlib.sha256("\n".join(ids).encode()).hexdigest()


def parse_ids(raw):
    ids = raw.split(",") if raw else []
    r.require(all(MIGRATION.fullmatch(v) for v in ids) and ids == sorted(set(ids)),
              "Migration IDs must be unique, ordered, comma-separated, and exact")
    return ids


def migration_plan(expected, applied, reviewed):
    r.require(bool(expected) and expected[:len(applied)] == applied and bool(applied),
              "Live migration history is not a nonempty prefix of exact source; stop and investigate")
    pending = expected[len(applied):]
    r.require(reviewed == pending, "Pending migrations do not match the reviewed migration IDs")
    return pending


def load_artifacts(package, expected_sha):
    outer = r.verified_zip(package.read_bytes())
    r.require(set(outer) == {"api.zip", "web.zip", "manifest.json"}, "Unexpected artifacts")
    manifest = json.loads(outer["manifest.json"])
    r.require(manifest["source"] == expected_sha and manifest["run"] == os.environ["GITHUB_RUN_ID"]
              and manifest["attempt"] == os.environ["GITHUB_RUN_ATTEMPT"], "Wrong source or attempt")
    r.require(r.digest(outer["api.zip"]) == manifest["apiSha256"] and
              r.digest(outer["web.zip"]) == manifest["webSha256"], "Artifact hash mismatch")
    api = r.verified_zip(outer["api.zip"])
    web = r.verified_zip(outer["web.zip"])
    r.require(set(api) == {"communityApi.dll", "communityApi.deps.json"} and
              api["communityApi.dll"][:2] == b"MZ", "Invalid API artifact")
    r.require("index.html" in web and "main.dart.js" in web, "Web bundle incomplete")
    for path in web:
        r.require(not any(part.lower().startswith("appsettings") or
                          part.lower() in (r.OFFLINE, "web.config") for part in path.split("/")),
                  "Protected hosting file in web artifact")
    js = web["main.dart.js"]
    r.require(r.BASE_URL.encode() in js and b"https://nhub.runasp.net" not in js
              and b"usama498.bsite.net" not in js and b'<base href="/web/">' in web["index.html"],
              "Invalid staging-only web bundle")
    r.require(r.MARKER not in api and "deployment-revision.txt" not in web, "Artifact marker collision")
    return {"communityApi.dll": api["communityApi.dll"],
            **{"web/" + name: data for name, data in web.items()},
            r.MARKER: expected_sha.encode()}, json.loads(api["communityApi.deps.json"]), parse_ids(manifest["migrations"])


def dependencies(manifest):
    return set(name for name, meta in manifest["libraries"].items() if meta.get("type") != "project")


def check_health(expected_ids, *, allow_bootstrap=False):
    status, body = r.request(HEALTH)
    if allow_bootstrap and status == 404:
        print("Legacy staging API has no health endpoint: relying on manually read migration inventory.")
        return True
    try:
        health = json.loads(body)
        return status == 200 and health.get("ready") is True and health.get("migrationFingerprint") == fingerprint(expected_ids)
    except (ValueError, TypeError):
        return False


def main():
    sha, baseline = os.environ["SOURCE_SHA"], os.environ["LIVE_BASELINE"]
    r.require(SHA.fullmatch(sha) and SHA.fullmatch(baseline) and sha != baseline, "Invalid source/baseline")
    r.require(sha == os.environ["GITHUB_SHA"], "Workflow run is not exact reviewed commit")
    r.TARGET, r.LIVE_BASELINE = sha.encode(), baseline.encode()
    publish = os.environ["INPUT_PUBLISH"] == "true"
    files, deps, expected = load_artifacts(Path(sys.argv[1]), sha)
    applied, reviewed = parse_ids(os.environ.get("INPUT_APPLIED", "")), parse_ids(os.environ.get("INPUT_REVIEWED", ""))
    pending = migration_plan(expected, applied, reviewed)
    r.require(any("OfficialUpdate" in m for m in expected), "Official Updates migration missing in source")
    print("Reviewed pending migrations:", ", ".join(pending) or "(none)")
    if publish:
        r.require(BACKUP.fullmatch(os.environ.get("INPUT_BACKUP", "")) and
                  os.environ.get("INPUT_BACKUP_CONFIRMED") == "true" and
                  os.environ.get("INPUT_ADDITIVE") == "true",
                  "Publishing requires fresh staging backup and backward-compatible migration review")
    r.require(r.request("/"+r.MARKER) == (200, r.LIVE_BASELINE), "Unexpected live staging baseline")
    for endpoint in ("/api/official-updates", "/api/water-supply/societies", "/api/water-supply/reminder-settings"):
        r.require(r.request(endpoint)[0] == 200, "Staging health preflight failed")
    r.require(check_health(applied, allow_bootstrap=True), "Live schema fingerprint differs from supplied inventory")
    original_smoke = r.smoke
    r.smoke = lambda expected_js: original_smoke(expected_js) and check_health(expected)
    with r.paramiko.SSHClient() as client:
        client.get_host_keys().add(r.SSH_HOST, "ssh-ed25519",
            r.paramiko.Ed25519Key(data=base64.b64decode(r.SSH_KEY)))
        client.set_missing_host_key_policy(r.paramiko.RejectPolicy())
        client.connect(r.SSH_HOST, port=22, username=r.SSH_USER, password=os.environ["SFTP_PASSWORD"],
                       allow_agent=False, look_for_keys=False, timeout=20, auth_timeout=20, banner_timeout=20)
        with client.open_sftp() as sftp:
            sftp.get_channel().settimeout(75)
            r.require(sftp.normalize(".") == "/", "Unexpected staging root")
            try:
                sftp.lstat(r.OFFLINE)
            except FileNotFoundError:
                pass
            else:
                raise RuntimeError("Staging already offline")
            prior = r.snapshot(sftp, files)
            r.require(prior[r.MARKER] == r.LIVE_BASELINE and prior["communityApi.dll"] is not None
                      and prior["web/main.dart.js"] is not None, "Unexpected staging file baseline")
            r.require(r.digest(r.request("/web/main.dart.js")[1]) == r.digest(prior["web/main.dart.js"]),
                      "Live JS differs from SFTP baseline")
            deployed_deps = json.loads(r.read_remote(sftp, "communityApi.deps.json"))
            r.require(dependencies(deployed_deps) == dependencies(deps),
                      "API dependency set changed; DLL-only overlay is unsafe")
            print("Staging preflight passed; verified scoped root, reviewed migration plan and existing dependencies.")
            if publish:
                r.deploy(sftp, files, prior, Path(sys.argv[2]))
                print("Verified schema fingerprint, live JS hash and guarded staging API.")
            else:
                print("Read-only preflight: no writes.")


if __name__ == "__main__":
    main()
