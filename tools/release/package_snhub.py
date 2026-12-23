"""Create a same-run immutable staging package and record its SHA."""
import hashlib
import json
import os
import re
import sys
import zipfile
from pathlib import Path

repo = Path.cwd()
root = Path(sys.argv[1])
ids = []
for path in (repo / "communityApi/Migrations").glob("*.cs"):
    ids.extend(re.findall(r'\[Migration\("([0-9]{14}_[A-Za-z0-9_]+)"\)\]', path.read_text(encoding="utf-8-sig")))
assert ids and len(ids) == len(set(ids)), "Missing or ambiguous migrations"
manifest = {"source": os.environ["GITHUB_SHA"], "run": os.environ["GITHUB_RUN_ID"],
            "attempt": os.environ["GITHUB_RUN_ATTEMPT"], "migrations": ",".join(sorted(ids)),
            "apiSha256": hashlib.sha256((root/"api.zip").read_bytes()).hexdigest(),
            "webSha256": hashlib.sha256((root/"web.zip").read_bytes()).hexdigest()}
package = root / "staging-package.zip"
with zipfile.ZipFile(package, "x", zipfile.ZIP_DEFLATED) as z:
    z.write(root/"api.zip", "api.zip")
    z.write(root/"web.zip", "web.zip")
    z.writestr("manifest.json", json.dumps(manifest))
with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
    f.write("package_sha="+hashlib.sha256(package.read_bytes()).hexdigest()+"\n")
print("Migration manifest:", manifest["migrations"])
