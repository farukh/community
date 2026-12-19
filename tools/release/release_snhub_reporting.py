"""Pinned snhub-only overlay. Preflight reads; -- input gates govern hosting writes."""
import base64
import hashlib
import io
import json
import os
import re
import stat
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path, PurePosixPath

import paramiko

SSH_HOST = "site117081.siteasp.net"
SSH_USER = "site117081_ciweb"
SSH_KEY = "AAAAC3NzaC1lZDI1NTE5AAAAIGXHt3StlKuaaewYkw6gJUy41XlfjSGxFLEkpNhJYvcm"
BASE_URL = "https://snhub.runasp.net"
LIVE_BASELINE = b"718262bcdea6bae5db060702b25decad49eca08c"
TARGET = b"d16c22ce1dd9b897d7c9bc8935a2046779bf29e9"
MARKER = "web/deployment-revision.txt"
OFFLINE = "app_offline.htm"
MAX_BYTES = 80 * 1024 * 1024


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verified_zip(data):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        entries = archive.infolist()
        require(len(entries) <= 500 and sum(x.file_size for x in entries) <= MAX_BYTES,
                "Archive exceeds the bounded overlay size")
        files = {}
        folded = set()
        for item in entries:
            name = item.filename
            if name.startswith("./"):
                name = name[2:]
            if item.is_dir():
                continue
            parts = name.split("/")
            require(not any(part in ("", ".", "..") for part in parts)
                    and ":" not in name and "\\" not in name
                    and not stat.S_ISLNK(item.external_attr >> 16)
                    and name.casefold() not in folded, "Unsafe or ambiguous archive entry")
            folded.add(name.casefold())
            files[name] = archive.read(item)
        return files


def load_overlay(api_path, web_path):
    api_outer = verified_zip(api_path.read_bytes())
    web_outer = verified_zip(web_path.read_bytes())
    require(set(api_outer) == {"snhub-api.zip"} and
            set(web_outer) == {"snhub-web.zip"}, "Unexpected CI artifact layout")
    api = verified_zip(api_outer["snhub-api.zip"])
    web = verified_zip(web_outer["snhub-web.zip"])
    require(set(api) == {"communityApi.dll"} and api["communityApi.dll"][:2] == b"MZ",
            "Expected a single managed API DLL")
    require("index.html" in web and "main.dart.js" in web, "Missing web assets")
    for path in web:
        require(not any(part.lower().startswith("appsettings") or
                        part.lower() in (OFFLINE, "web.config")
                        for part in path.split("/")), "Protected hosting file in web archive")
    js = web["main.dart.js"]
    require(BASE_URL.encode() in js and b"https://nhub.runasp.net" not in js
            and b"usama498.bsite.net" not in js
            and b'<base href="/web/">' in web["index.html"], "Invalid staging bundle")
    return {**api, **{"web/" + path: data for path, data in web.items()}, MARKER: TARGET}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def request(path, method="GET"):
    joiner = "&" if "?" in path else "?"
    req = urllib.request.Request(BASE_URL + path + joiner + "reportingCheck=" + str(time.time_ns()),
                                 headers={"Cache-Control": "no-cache", "Accept-Encoding": "identity"}, method=method)
    try:
        with urllib.request.build_opener(NoRedirect).open(req, timeout=12) as resp:
            return resp.status, resp.read(MAX_BYTES + 1)
    except urllib.error.HTTPError as error:
        return error.code, b""


def wait_until(label, predicate, attempts=10, pause=4):
    for _ in range(attempts):
        try:
            if predicate():
                return
        except (OSError, ValueError):
            pass
        time.sleep(pause)
    raise RuntimeError(label)


def snapshot(sftp, files):
    prior = {}
    for name in files:
        for parent in PurePosixPath(name).parents:
            if str(parent) == ".":
                continue
            try:
                check = sftp.lstat(str(parent))
            except FileNotFoundError:
                continue
            require(stat.S_ISDIR(check.st_mode), "Unexpected non-directory staging path")
        try:
            entry = sftp.lstat(name)
        except FileNotFoundError:
            prior[name] = None
            continue
        require(stat.S_ISREG(entry.st_mode) and entry.st_size <= MAX_BYTES,
                "Unexpected staging file layout")
        prior[name] = read_remote(sftp, name)
    return prior


def read_remote(sftp, path):
    output = io.BytesIO()
    sftp.getfo(path, output, prefetch=True, max_concurrent_prefetch_requests=16)
    return output.getvalue()


def upload(sftp, name, data):
    for parent in reversed(PurePosixPath(name).parents):
        if str(parent) == ".":
            continue
        try:
            entry = sftp.lstat(str(parent))
        except FileNotFoundError:
            sftp.mkdir(str(parent))
            entry = sftp.lstat(str(parent))
        require(stat.S_ISDIR(entry.st_mode), "Staging parent is no longer a directory")
    sftp.putfo(io.BytesIO(data), name, file_size=len(data), confirm=True)
    require(digest(read_remote(sftp, name)) == digest(data), "SFTP readback mismatch: " + name)


def smoke(expected_js):
    expected = {"dayBeforeMessage", "dayBeforeMinutes", "noDefaultBlockMessage", "noDefaultBlockMinutes",
                "supplyDayMessage", "supplyDayMinutes"}
    checks = {
        "/web/": lambda status, body: status == 200 and b'<base href="/web/">' in body,
        "/" + MARKER: lambda status, body: status == 200 and body == TARGET,
        "/web/main.dart.js": lambda status, body: status == 200 and digest(body) == digest(expected_js),
        "/api/official-updates": lambda status, body: status == 200 and isinstance(json.loads(body), list),
        "/api/water-supply/reminder-settings": lambda status, body: status == 200 and expected <= set(json.loads(body)),
        "/api/water-supply/societies": lambda status, body: status == 200 and bool(json.loads(body)),
        "/api/promotions/active-v11?includeCreative=true": lambda status, body: status == 200
            and "homeSponsors" in json.loads(body),
        "/api/admin/promotions/1/home-stats": lambda status, body: status == 401,
        "/api/official-updates/admin": lambda status, body: status == 401,
        "/appsettings.json": lambda status, body: status in (403, 404),
        "/appsettings.Production.json": lambda status, body: status in (403, 404),
    }
    all_good = True
    for route, validate in checks.items():
        try:
            status, body = request(route, "HEAD" if route.startswith("/appsettings") else "GET")
            ok = validate(status, body)
        except (OSError, ValueError):
            status, ok = "unavailable", False
        print(f"{route}: {status}, {'PASS' if ok else 'FAIL'}", flush=True)
        all_good &= ok
    return all_good


def deploy(sftp, files, prior, rollback_path):
    changed = sorted((name for name in files if prior[name] != files[name]),
                     key=lambda name: (name == MARKER, name == "communityApi.dll", name))
    present = {name: prior[name] for name in changed if prior[name] is not None}
    missing = [name for name in changed if name not in present]
    rollback_path.mkdir(parents=True)
    with zipfile.ZipFile(rollback_path / "prior-files.zip", "x", zipfile.ZIP_DEFLATED) as archive:
        for name, data in present.items():
            archive.writestr(name, data)
        archive.writestr("rollback-manifest.json", json.dumps({
            "baseline": LIVE_BASELINE.decode(), "target": TARGET.decode(),
            "deleteOnlyIfWrittenByThisRun": missing,
            "priorSha256": {name: digest(data) for name, data in present.items()},
        }))
    owner = ("NeighborHub staging reporting " + os.environ["GITHUB_RUN_ID"]).encode()
    written = []
    offline = False

    def lock():
        nonlocal offline
        with sftp.open(OFFLINE, "wx") as marker:
            marker.write(owner)
        offline = True
        wait_until("IIS did not go offline; refusing to replace the DLL",
                   lambda: request("/api/official-updates")[0] == 503)
        time.sleep(3)

    def unlock():
        nonlocal offline
        require(read_remote(sftp, OFFLINE) == owner, "Offline-marker ownership changed")
        sftp.remove(OFFLINE)
        offline = False

    try:
        lock()
        for name in changed:
            written.append(name)
            upload(sftp, name, files[name])
        unlock()
        wait_until("Live staging smoke checks failed", lambda: smoke(files["web/main.dart.js"]),
                   attempts=5, pause=5)
    except Exception:
        if written:
            if not offline:
                require(read_remote(sftp, MARKER) == TARGET,
                        "Staging changed unexpectedly; use rollback artifact after inspection")
                lock()
            require(read_remote(sftp, OFFLINE) == owner, "Lost ownership; automatic rollback stopped")
            for name in reversed(written):
                if name in present:
                    upload(sftp, name, present[name])
                else:
                    try:
                        sftp.remove(name)
                    except FileNotFoundError:
                        pass
        if offline:
            unlock()
        if written:
            wait_until("Rollback files restored but baseline health not confirmed",
                       lambda: request("/" + MARKER) == (200, LIVE_BASELINE)
                       and digest(request("/web/main.dart.js")[1]) == digest(prior["web/main.dart.js"])
                       and request("/api/official-updates")[0] == 200
                       and request("/api/water-supply/societies")[0] == 200)
            print("Verified staging rollback; additive table was not removed.", flush=True)
        raise
    print("Verified the exact snhub web overlay and guarded API health.", flush=True)


def main():
    overlay = load_overlay(Path(sys.argv[1]), Path(sys.argv[2]))
    publish = os.environ.get("INPUT_PUBLISH") == "true"
    if publish:
        require(os.environ.get("INPUT_CONFIRMED_MIGRATIONS") == "true"
                and re.fullmatch(r"db86872[_A-Za-z0-9.\-]{4,150}\.bak", os.environ.get("INPUT_BACKUP", "")),
                "Publishing requires confirmation of staging migration history and a fresh db86872 backup")
    require(request("/" + MARKER) == (200, LIVE_BASELINE), "Unknown live staging baseline")
    for path in ("/api/official-updates", "/api/water-supply/societies"):
        require(request(path)[0] == 200, "Staging is not healthy before release")
    with paramiko.SSHClient() as client:
        client.get_host_keys().add(SSH_HOST, "ssh-ed25519",
                                    paramiko.Ed25519Key(data=base64.b64decode(SSH_KEY)))
        client.set_missing_host_key_policy(paramiko.RejectPolicy())
        client.connect(SSH_HOST, port=22, username=SSH_USER, password=os.environ["SFTP_PASSWORD"],
                       allow_agent=False, look_for_keys=False, timeout=20, auth_timeout=20, banner_timeout=20)
        with client.open_sftp() as sftp:
            sftp.get_channel().settimeout(75)
            require(sftp.normalize(".") == "/", "Unexpected scoped SFTP root")
            try:
                sftp.lstat(OFFLINE)
            except FileNotFoundError:
                pass
            else:
                raise RuntimeError("Staging already has an offline marker")
            prior = snapshot(sftp, overlay)
            require(prior[MARKER] == LIVE_BASELINE and prior["communityApi.dll"] is not None
                    and prior["web/main.dart.js"] is not None, "Unexpected staged file baseline")
            require(digest(request("/web/main.dart.js")[1]) == digest(prior["web/main.dart.js"]),
                    "Live JS differs from staged baseline")
            count = sum(prior[name] != overlay[name] for name in overlay)
            print(f"Read-only staging preflight passed; {count} files differ.", flush=True)
            if publish:
                deploy(sftp, overlay, prior, Path(sys.argv[3]))
            else:
                print("No hosting or database changes made.", flush=True)


if __name__ == "__main__":
    main()
