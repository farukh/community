"""One-time staging-only empty-root recovery."""
import base64, concurrent.futures, hashlib, io, json, os, stat, sys, time
import urllib.error, urllib.request
from pathlib import Path, PurePosixPath
import paramiko

HOST = "site117081.siteasp.net"
USER = "site117081_ciweb"
BASE = "https://snhub.runasp.net"
HOST_KEY = "AAAAC3NzaC1lZDI1NTE5AAAAIGXHt3StlKuaaewYkw6gJUy41XlfjSGxFLEkpNhJYvcm"
REVISION = b"5e6e820187461df51d08f448674dd96deba36605/50437695652"
OFFLINE = b"Official Updates staging recovery in progress."
pkg = Path(sys.argv[1])
files = {}
for f in pkg.rglob("*"):
    assert not f.is_symlink(), "Invalid package link"
    if not f.is_file():
        continue
    p = f.relative_to(pkg).as_posix()
    assert not p.startswith("wwwroot/") and all(part not in (".","..") for part in PurePosixPath(p).parts)
    assert f.name.lower() != "app_offline.htm"
    assert not f.name.lower().startswith("appsettings") or p == "appsettings.json"
    files[p] = f
assert len(files) > 50 and "communityApi.dll" in files
assert files["web/deployment-revision.txt"].read_bytes() == REVISION
assert set(json.loads(files["appsettings.json"].read_bytes())) == {"Logging","AllowedHosts"}
xml = files["web.config"].read_bytes()
assert b"<hiddenSegments>" in xml and b"communityApi.dll" in xml
assert b"ConnectionStrings" not in xml and b"<environmentVariables" not in xml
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

if request("/web/")[0] not in (403,404,500,502,503):
    raise RuntimeError("Refusing empty-root recovery: staging web is already serving content.")
assert os.environ.get("SFTP_PASSWORD"), "Missing staging credential"
with paramiko.SSHClient() as client:
    client.get_host_keys().add(HOST,"ssh-ed25519",paramiko.Ed25519Key(data=base64.b64decode(HOST_KEY)))
    client.set_missing_host_key_policy(paramiko.RejectPolicy())
    client.connect(HOST,port=22,username=USER,password=os.environ["SFTP_PASSWORD"],
                   look_for_keys=False,allow_agent=False,timeout=20,auth_timeout=20,banner_timeout=20)
    with client.open_sftp() as s:
        s.get_channel().settimeout(120)
        assert s.normalize(".") == "/", "Unexpected scoped SFTP directory"
        dirs = {"."}
        def inspect(path):
            for entry in s.listdir_attr(path):
                item = str(PurePosixPath(path) / entry.filename)
                assert stat.S_ISDIR(entry.st_mode), "Staging root contains a file; no files changed"
                dirs.add(item)
                inspect(item)
        inspect(".")
        print("Verified empty, staging-only SFTP root; no existing files to overwrite.",flush=True)
        def put(path, data):
            for parent in reversed(PurePosixPath(path).parents):
                d = str(parent)
                if d not in dirs:
                    s.mkdir(d)
                    assert stat.S_ISDIR(s.lstat(d).st_mode)
                    dirs.add(d)
            s.putfo(io.BytesIO(data),path,file_size=len(data),confirm=True)
            buf = io.BytesIO()
            s.getfo(path,buf,prefetch=True,max_concurrent_prefetch_requests=32)
            assert digest(buf.getvalue()) == digest(data), "SFTP readback mismatch: " + path
        put("app_offline.htm",OFFLINE)
        ordered = sorted(files, key=lambda p: (p=="web.config",p))
        for index, path in enumerate(ordered,1):
            put(path,files[path].read_bytes())
            if index == 1 or index % 20 == 0 or index == len(ordered):
                print(f"Uploaded and verified {index}/{len(ordered)} staging files.",flush=True)
        with s.open("app_offline.htm","rb") as marker:
            assert marker.read() == OFFLINE
        s.remove("app_offline.htm")

expected = {"dayBeforeMessage","dayBeforeMinutes","noDefaultBlockMessage",
            "noDefaultBlockMinutes","supplyDayMessage","supplyDayMinutes"}
checks = {
    "/web/": lambda code, body: code == 200 and b'<base href="/web/">' in body,
    "/web/deployment-revision.txt": lambda code, body: code == 200 and body == REVISION,
    "/web/main.dart.js": lambda code, body: code == 200 and digest(body)==digest(js),
    "/api/official-updates": lambda code, body: code == 200 and json.loads(body)==[],
    "/api/water-supply/reminder-settings": lambda code, body: code == 200 and expected.issubset(json.loads(body)),
    "/api/water-supply/societies": lambda code, body: code == 200 and bool(json.loads(body)),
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
print("Verified exact staging web files, guarded API, protected config, and Official Updates endpoints.")
