"""One-release nhub-only SFTP deployment. Run only after verified backup/migrations."""
import base64
import hashlib
import io
import json
import os
import posixpath
import stat
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

import paramiko

HOST = "site115877.siteasp.net"
USER = "site115877_ciweb"
PUBLIC = "https://nhub.runasp.net"
KEY = "AAAAC3NzaC1lZDI1NTE5AAAAIGXHt3StlKuaaewYkw6gJUy41XlfjSGxFLEkpNhJYvcm"
BASELINE_REVISION = "3f307c7f68bd7d7e508160d4116b34ff2ba8a888/50278803866/1"
PACKAGE_REVISION = "28b65239bfde597391bd7eadda5c605ab70ada08"
MARKER = "NeighborHub release " + os.environ.get("GITHUB_RUN_ID", "local") + "\n"
PROTECTED = {"web.config", "app_offline.htm"}
EXPECTED_KEYS = {"dayBeforeMessage", "dayBeforeMinutes", "noDefaultBlockMessage",
                 "noDefaultBlockMinutes", "supplyDayMessage", "supplyDayMinutes"}

def sha(data):
    return hashlib.sha256(data).hexdigest()

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

def public(path, read=True):
    url = PUBLIC + path + ("&" if "?" in path else "?") + "verify=" + str(time.time_ns())
    req = urllib.request.Request(url, headers={"Cache-Control":"no-cache", "Accept-Encoding":"identity"})
    with urllib.request.build_opener(NoRedirect).open(req, timeout=25) as resp:
        assert resp.geturl() == url, "Unexpected redirect."
        return resp.read() if read else None

def status(path):
    try:
        public(path, read=False)
        return 200
    except urllib.error.HTTPError as err:
        return err.code

def get(sftp, path):
    # Pipelined reads avoid one network round trip for every 32 KiB block.
    buf = io.BytesIO()
    sftp.getfo(path, buf, prefetch=True, max_concurrent_prefetch_requests=32)
    return buf.getvalue()

def exists(sftp, path):
    try:
        sftp.lstat(path)
        return True
    except FileNotFoundError:
        return False

def put(sftp, path, data):
    parent = posixpath.dirname(path)
    if parent and parent != ".":
        current = ""
        for part in parent.split("/"):
            current = posixpath.join(current, part)
            if not exists(sftp, current):
                sftp.mkdir(current)
            assert stat.S_ISDIR(sftp.lstat(current).st_mode), "Not a directory: " + current
    if exists(sftp,path):
        assert stat.S_ISREG(sftp.lstat(path).st_mode), "Not a plain file: " + path
    for attempt in range(10):
        try:
            sftp.putfo(io.BytesIO(data), path, file_size=len(data), confirm=True)
            break
        except OSError as error:
            # IIS can return 503 before the old worker releases its DLL.
            message = str(error).lower()
            if path != "communityApi.dll" or "used by another process" not in message or attempt == 9:
                raise
            print("Waiting for IIS to release the verified production API file.", flush=True)
            time.sleep(5)
    assert sha(get(sftp,path)) == sha(data), "SFTP readback mismatch: " + path

def connect():
    assert os.environ.get("SFTP_PASSWORD"), "Missing scoped production password."
    client = paramiko.SSHClient()
    client.get_host_keys().add(HOST, "ssh-ed25519", paramiko.Ed25519Key(data=base64.b64decode(KEY)))
    client.set_missing_host_key_policy(paramiko.RejectPolicy())
    client.connect(HOST, port=22, username=USER, password=os.environ["SFTP_PASSWORD"],
                   look_for_keys=False, allow_agent=False, timeout=15, banner_timeout=15, auth_timeout=15)
    s = client.open_sftp()
    s.get_channel().settimeout(90)
    assert s.normalize(".") == "/", "Unexpected scoped root."
    assert {"web.config","appsettings.json","web","communityApi.dll"}.issubset(set(s.listdir("."))), "Wrong app root."
    return client, s

def package_files(package):
    files = {}
    for file in sorted(package.rglob("*")):
        if not file.is_file():
            continue
        assert not file.is_symlink()
        path = file.relative_to(package).as_posix()
        name = file.name.lower()
        assert name not in PROTECTED and not (name.startswith("appsettings") and name.endswith(".json")), "Protected file in package."
        if path.startswith("wwwroot/web/"):
            path = path.removeprefix("wwwroot/")
        else:
            assert not path.startswith("wwwroot/"), "Unexpected static layout."
        assert path not in files and all(part not in (".","..") for part in path.split("/"))
        files[path] = file
    assert "communityApi.dll" in files and "web/main.dart.js" in files
    assert files["web/deployment-revision.txt"].read_text() == PACKAGE_REVISION
    bundle = files["web/main.dart.js"].read_bytes()
    assert b"https://nhub.runasp.net" in bundle and b"snhub.runasp.net" not in bundle
    assert b'<base href="/web/">' in files["web/index.html"].read_bytes()
    return files

def current_live(s):
    remote = sha(get(s,"web/main.dart.js"))
    assert remote == sha(public("/web/main.dart.js")), "Physical root doesn't match live site."
    assert status("/api/water-supply/societies") == 200, "Existing API not healthy."
    return remote

def prepare(s, files, backup):
    assert not exists(s,"app_offline.htm"), "Site already offline."
    before = current_live(s)
    assert get(s, "web/deployment-revision.txt").decode() == BASELINE_REVISION
    assert public("/web/deployment-revision.txt").decode() == BASELINE_REVISION
    backup.mkdir()
    change = {}
    print("Preparing rollback for", len(files), "package files.", flush=True)
    for index, (path, src) in enumerate(files.items(), 1):
        if index == 1 or index % 20 == 0:
            print(f"Backup progress: {index}/{len(files)} files", flush=True)
        old = get(s,path) if exists(s,path) else None
        new = src.read_bytes()
        if old is not None and sha(old) == sha(new):
            continue
        change[path] = {"old": sha(old) if old is not None else None, "new": sha(new)}
        if old is not None:
            dest = backup / "files" / path
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(old)
    assert "web/deployment-revision.txt" in change, "This release is already present."
    (backup/"manifest.json").write_text(json.dumps({"before_web":before,"changes":change}, indent=2))
    print("Verified matching physical root; backed up changed files:",len(change),flush=True)

def offline(s):
    assert not exists(s,"app_offline.htm"), "Another operation has put site offline."
    put(s,"app_offline.htm",MARKER.encode())
    for _ in range(12):
        if status("/api/water-supply/societies") == 503:
            return
        time.sleep(3)
    raise RuntimeError("IIS did not return a maintenance response; no app files changed.")

def remove_own_marker(s):
    if exists(s,"app_offline.htm"):
        assert get(s,"app_offline.htm") == MARKER.encode(), "Maintenance marker belongs to another operation."
        s.remove("app_offline.htm")

def verify_live(files):
    for attempt in range(12):
        try:
            assert public("/web/deployment-revision.txt").decode() == PACKAGE_REVISION
            assert sha(public("/web/main.dart.js")) == sha(files["web/main.dart.js"].read_bytes())
            assert EXPECTED_KEYS.issubset(json.loads(public("/api/water-supply/reminder-settings")))
            assert status("/api/water-supply/societies") == 200
            assert status("/api/admin/promotions/1/home-creative") == 401
            assert status("/api/official-updates") == 404
            old_app = json.loads(public("/api/promotions/active-v11"))
            web = json.loads(public("/api/promotions/active-v11?includeCreative=true"))
            assert isinstance(web["homeSponsors"], list)
            assert all(not row.get("homeImage") for row in old_app["homeSponsors"])
            assert all("showVisitingCard" in row for row in web["homeSponsors"])
            assert status("/appsettings.json") in (403,404)
            assert status("/appsettings.Production.json") in (403,404)
            print("Verified exact live revision, bundle hash, sponsor and water APIs, config blocking.",flush=True)
            return
        except (AssertionError, OSError, ValueError, urllib.error.HTTPError):
            time.sleep(5)
    raise RuntimeError("New release failed independent live checks.")

def deploy(s, files, backup):
    manifest=json.loads((backup/"manifest.json").read_text())
    change=manifest["changes"]
    assert current_live(s)==manifest["before_web"], "Web changed since backup."
    assert not exists(s,"app_offline.htm")
    print("Revalidating", len(change), "changed files before maintenance.", flush=True)
    for index, (path, hashes) in enumerate(change.items(), 1):
        if index == 1 or index % 20 == 0:
            print(f"Revalidation progress: {index}/{len(change)} files", flush=True)
        old=sha(get(s,path)) if exists(s,path) else None
        assert old==hashes["old"] and sha(files[path].read_bytes())==hashes["new"], "Package or site drift."
    attempted=[]
    try:
        offline(s)
        time.sleep(8)
        for index, path in enumerate(change, 1):
            if index == 1 or index % 20 == 0:
                print(f"Upload progress: {index}/{len(change)} files", flush=True)
            attempted.append(path)
            put(s,path,files[path].read_bytes())
        remove_own_marker(s)
        verify_live(files)
    except BaseException:
        print("Deploy failed; restoring attempted files without changing database.",flush=True)
        if attempted and not exists(s,"app_offline.htm"):
            offline(s)
        for path in reversed(attempted):
            if change[path]["old"] is None:
                if exists(s,path): s.remove(path)
            else:
                old=(backup/"files"/path).read_bytes()
                assert sha(old)==change[path]["old"]
                put(s,path,old)
        remove_own_marker(s)
        if attempted:
            for _ in range(12):
                try:
                    if current_live(s)==manifest["before_web"]:
                        print("Original binary/static files restored and live baseline verified.",flush=True)
                        break
                except Exception:
                    pass
                time.sleep(5)
            else:
                print("Restored files but old site health not verified. Database was not reverted.",flush=True)
        raise

if __name__ == "__main__":
    assert len(sys.argv)==4 and sys.argv[1] in ("prepare","deploy")
    mode, package, backup = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
    files=package_files(package)
    client,s=connect()
    try:
        (prepare if mode=="prepare" else deploy)(s,files,backup)
    finally:
        s.close()
        client.close()
