"""Guarded snhub static web-only release. Never changes the API or DB."""
import base64
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path
import release_snhub_reporting as r
from release_snhub import SHA, check_health

ALLOWED_PREFIXES = ("lib/", "test/", "assets/", "web/")
ALLOWED_FILES = {
    "pubspec.yaml", "pubspec.lock",
    # This exact Markdown file documents the campaign web/native UI; no broad docs allowance.
    "docs/campaign-preview-v1.md",
    ".github/workflows/deploy-snhub-web.yml",
    "tools/release/release_snhub_web.py",
    "tools/release/test_release_snhub_web.py",
}


def validate_diff(paths):
    r.require(bool(paths) and all(path in ALLOWED_FILES or path.startswith(ALLOWED_PREFIXES)
                                  for path in paths), "Non-web changes require the full staging release")


def git(*args):
    return subprocess.check_output(["git", *args])


def verify_revision(source, baseline):
    r.require(SHA.fullmatch(source) and SHA.fullmatch(baseline) and source != baseline
              and source == os.environ["GITHUB_SHA"] and git("rev-parse", "HEAD").decode().strip() == source,
              "Unexpected source or baseline")
    subprocess.run(["git", "merge-base", "--is-ancestor", baseline, source], check=True)
    paths = git("diff", "--name-only", "--no-renames", "-z", baseline, source).decode().split("\x00")
    validate_diff([path for path in paths if path])
    ids = []
    for path in Path("communityApi/Migrations").glob("*.cs"):
        ids.extend(re.findall(r'\[Migration\("([0-9]{14}_[A-Za-z0-9_]+)"\)\]', path.read_text(encoding="utf-8-sig")))
    r.require(ids and len(ids) == len(set(ids)), "Missing or ambiguous migrations")
    return sorted(ids)


def load_web(data, sha):
    web = r.verified_zip(data)
    r.require("index.html" in web and "main.dart.js" in web, "Web bundle incomplete")
    for path in web:
        r.require(not any(part.lower().startswith("appsettings") or
                          part.lower() in (r.OFFLINE, "web.config", "deployment-revision.txt")
                          for part in path.split("/")), "Protected hosting or marker file in web archive")
    js = web["main.dart.js"]
    r.require(r.BASE_URL.encode() in js and b"https://nhub.runasp.net" not in js
              and b"usama498.bsite.net" not in js and b'<base href="/web/">' in web["index.html"],
              "Not a staging web bundle")
    return {**{"web/" + name: content for name, content in web.items()}, r.MARKER: sha.encode()}


def check_online(sftp):
    r.require(sftp.normalize(".") == "/", "Unexpected staging root")
    try:
        sftp.lstat(r.OFFLINE)
    except FileNotFoundError:
        return
    raise RuntimeError("Staging is offline; refuse web-only publish")


def verify_live(js, sha, ids):
    r.TARGET = sha.encode()
    return r.smoke(js) and check_health(ids)


def deploy(sftp, files, prior, rollback, source, baseline, ids):
    # Assets first, entry point and public revision last. No IIS offline marker.
    last = {"web/flutter_bootstrap.js": 1, "web/index.html": 2, r.MARKER: 3}
    changed = sorted((p for p in files if files[p] != prior[p]), key=lambda p: (last.get(p, 0), p))
    present = {p: prior[p] for p in changed if prior[p] is not None}
    missing = [p for p in changed if p not in present]
    rollback.mkdir(parents=True)
    with zipfile.ZipFile(rollback / "prior-web.zip", "x", zipfile.ZIP_DEFLATED) as z:
        for path, data in present.items():
            z.writestr(path, data)
        z.writestr("rollback-manifest.json", json.dumps({
            "baseline": baseline, "target": source,
            "deleteOnlyIfWrittenByThisRun": missing,
            "priorSha256": {path: r.digest(data) for path, data in present.items()},
        }))
    written = []
    try:
        check_online(sftp)
        for path in changed:
            r.require(r.snapshot(sftp, {path: files[path]})[path] == prior[path],
                      "Concurrent staging file change: " + path)
            written.append(path)
            r.upload(sftp, path, files[path])
        r.wait_until("Web release did not verify", lambda: verify_live(files["web/main.dart.js"], source, ids),
                     attempts=5, pause=5)
    except Exception:
        if written:
            check_online(sftp)
            marker = r.read_remote(sftp, r.MARKER)
            r.require(marker in (baseline.encode(), source.encode()), "Unexpected revision; use rollback snapshot")
            # Restore entry point and revision last, not while assets are still being restored.
            for path in sorted(written, key=lambda p: (last.get(p, 0), p)):
                if path in present:
                    r.upload(sftp, path, present[path])
                else:
                    try:
                        sftp.remove(path)
                    except FileNotFoundError:
                        pass
            r.wait_until("Rollback live verification failed",
                         lambda: verify_live(prior["web/main.dart.js"], baseline, ids))
            print("Verified web-only rollback; API not changed.")
        raise


def main():
    source, baseline = os.environ["SOURCE_SHA"], os.environ["LIVE_BASELINE"]
    ids = verify_revision(source, baseline)
    files = load_web(Path(sys.argv[1]).read_bytes(), source)
    r.require(r.request("/" + r.MARKER) == (200, baseline.encode()), "Unexpected public staging baseline")
    with r.paramiko.SSHClient() as client:
        client.get_host_keys().add(r.SSH_HOST, "ssh-ed25519",
            r.paramiko.Ed25519Key(data=base64.b64decode(r.SSH_KEY)))
        client.set_missing_host_key_policy(r.paramiko.RejectPolicy())
        client.connect(r.SSH_HOST, port=22, username=r.SSH_USER, password=os.environ["SFTP_PASSWORD"],
                       allow_agent=False, look_for_keys=False, timeout=20, auth_timeout=20, banner_timeout=20)
        with client.open_sftp() as sftp:
            sftp.get_channel().settimeout(75)
            check_online(sftp)
            prior = r.snapshot(sftp, files)
            r.require(prior[r.MARKER] == baseline.encode() and prior["web/main.dart.js"] is not None,
                      "Unexpected SFTP baseline")
            r.require(verify_live(prior["web/main.dart.js"], baseline, ids), "Live API/schema or JS differs from baseline")
            print("Web-only preflight passed: exact source, unchanged backend, scoped root, live schema and JS.")
            if os.environ["INPUT_PUBLISH"] == "true":
                deploy(sftp, files, prior, Path(sys.argv[2]), source, baseline, ids)
                print("Verified web-only release; no API or DB writes.")
            else:
                print("Read-only preflight: no writes.")


if __name__ == "__main__":
    main()
