"""Guarded staging-only upgrade for sponsor artwork."""
import base64, concurrent.futures, hashlib, io, json, os, stat, sys, time
import urllib.error, urllib.request
from pathlib import Path, PurePosixPath
import paramiko

HOST = "site117081.siteasp.net"
USER = "site117081_ciweb"
BASE = "https://snhub.runasp.net"
HOST_KEY = "AAAAC3NzaC1lZDI1NTE5AAAAIGXHt3StlKuaaewYkw6gJUy41XlfjSGxFLEkpNhJYvcm"
BASELINE = b"5e6e820187461df51d08f448674dd96deba36605/50437695652"
REVISION = os.environ["GITHUB_SHA"].encode()
OFFLINE = b"Staging sponsor upgrade " + REVISION
pkg = Path(sys.argv[1])
files = {}
for f in pkg.rglob("*"):
    assert not f.is_symlink(), "Invalid package link"
    if not f.is_file():
        continue
    p = f.relative_to(pkg).as_posix()
    assert not p.startswith("wwwroot/") and all(part not in (".","..") for part in PurePosixPath(p).parts)
    assert f.name.lower() != "app_offline.htm"
    assert p == "communityApi.dll" or p.startswith("web/")
    files[p] = f
assert len(files) > 30 and "communityApi.dll" in files
assert files["web/deployment-revision.txt"].read_bytes() == REVISION
js = files["web/main.dart.js"].read_bytes()
assert b"https://snhub.runasp.net" in js and b"https://nhub.runasp.net" not in js
assert b'<base href="/web/">' in files["web/index.html"].read_bytes()

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

def request(path):
    url = BASE + path + "?restore=" + str(time.time_ns())
    req = urllib.request.Request(url, headers={"Cache-Control":"no-cache","Accept-Encoding":"identity"})
    try:
        with urllib.request.build_opener(NoRedirect).open(req, timeout=20) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as err:
        return err.code, b""

def digest(data):
    return hashlib.sha256(data).digest()

if request("/web/deployment-revision.txt") != (200, BASELINE):
    raise RuntimeError("Refusing to replace unknown staging baseline.")
assert os.environ.get("SFTP_PASSWORD"), "Missing staging credential"
with paramiko.SSHClient() as client:
    client.get_host_keys().add(HOST,"ssh-ed25519",paramiko.Ed25519Key(data=base64.b64decode(HOST_KEY)))
    client.set_missing_host_key_policy(paramiko.RejectPolicy())
    client.connect(HOST,port=22,username=USER,password=os.environ["SFTP_PASSWORD"],
                   look_for_keys=False,allow_agent=False,timeout=20,auth_timeout=20,banner_timeout=20)
    with client.open_sftp() as s:
        s.get_channel().settimeout(120)
        assert s.normalize(".") == "/", "Unexpected scoped SFTP directory"
        def read(p):
            data = io.BytesIO()
            s.getfo(p, data, prefetch=True, max_concurrent_prefetch_requests=32)
            return data.getvalue()
        assert read("web/deployment-revision.txt") == BASELINE
        assert stat.S_ISREG(s.lstat("communityApi.dll").st_mode)
        def get_stat(p):
            try:
                return s.lstat(p)
            except FileNotFoundError:
                return None
        assert get_stat("app_offline.htm") is None, "Unexpected existing offline marker"
        dirs = {"."}
        prior = {}
        changed = {}
        ordered = sorted(files, key=lambda p: (p == "web/index.html", p == "communityApi.dll", p))
        for path in ordered:
            for parent in reversed(PurePosixPath(path).parents):
                d = str(parent)
                if d not in dirs:
                    status = get_stat(d)
                    assert status is None or stat.S_ISDIR(status.st_mode)
                    dirs.add(d)
            status = get_stat(path)
            assert status is None or stat.S_ISREG(status.st_mode)
            before = read(path) if status else None
            after = files[path].read_bytes()
            if before != after:
                prior[path] = before
                changed[path] = after
        print(f"Staging baseline verified; backed up {len(prior)} changed file targets.",flush=True)
        def put(path, data):
            for parent in reversed(PurePosixPath(path).parents):
                d = str(parent)
                if get_stat(d) is None:
                    s.mkdir(d)
                assert stat.S_ISDIR(s.lstat(d).st_mode)
            s.putfo(io.BytesIO(data),path,file_size=len(data),confirm=True)
            assert digest(read(path)) == digest(data), "SFTP readback mismatch: " + path
        with s.open("app_offline.htm", "wx") as marker:
            marker.write(OFFLINE)
        written = []
        try:
            for path, data in changed.items():
                written.append(path)
                put(path, data)
            assert read("app_offline.htm") == OFFLINE
            s.remove("app_offline.htm")
        except Exception:
            # Restore only the files touched by this run. Keep the marker if rollback fails.
            for path in reversed(written):
                if prior[path] is None:
                    if get_stat(path) is not None:
                        s.remove(path)
                else:
                    put(path, prior[path])
            if read("app_offline.htm") == OFFLINE:
                s.remove("app_offline.htm")
            raise
        print(f"Replaced and verified {len(changed)} changed staging files.", flush=True)

expected = {"dayBeforeMessage","dayBeforeMinutes","noDefaultBlockMessage",
            "noDefaultBlockMinutes","supplyDayMessage","supplyDayMinutes"}
checks = {
    "/web/": lambda code, body: code == 200 and b'<base href="/web/">' in body,
    "/web/deployment-revision.txt": lambda code, body: code == 200 and body == REVISION,
    "/web/main.dart.js": lambda code, body: code == 200 and digest(body)==digest(js),
    "/api/official-updates": lambda code, body: code == 200 and isinstance(json.loads(body),list),
    "/api/water-supply/reminder-settings": lambda code, body: code == 200 and expected.issubset(json.loads(body)),
    "/api/water-supply/societies": lambda code, body: code == 200 and bool(json.loads(body)),
    "/api/promotions/active-v11": lambda code, body: code == 200 and "homeSponsors" in json.loads(body),
    "/api/admin/promotions/1/home-creative": lambda code, body: code == 401,
    "/api/official-updates/admin": lambda code, body: code == 401,
    "/appsettings.json": lambda code, body: code in (403,404),
}
def check(item):
    path, validator = item
    try:
        code, body = request(path)
        return path, code, validator(code,body)
    except (OSError, ValueError):
        return path, "unavailable", False

with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
    for attempt in range(1,13):
        results = list(pool.map(check,checks.items()))
        for path, code, success in results:
            print(f"{path}: {code}, {'PASS' if success else 'FAIL'}",flush=True)
        if all(x[2] for x in results):
            break
        time.sleep(10)
    else:
        raise SystemExit("Uploaded, but final staging smoke test failed. Check printed endpoints before retrying.")
print("Verified exact staging web files, guarded API, protected config, promotions, and Official Updates.")
