"""Compare the dispatch heap in a private base backup with its manifest."""
import hashlib
import json
import re
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def require(ok, detail):
    if not ok:
        raise SystemExit(detail)


def lsn(value):
    high, low = value.split("/")
    return int(high, 16) << 32 | int(low, 16)


backup = Path(sys.argv[1])
system, heap = sys.argv[2:]
require(re.fullmatch(r"base/[0-9]+/[0-9]+", heap), "unexpected heap path")
raw = (backup / "backup_manifest").read_bytes()
manifest = json.loads(raw)
require(manifest["PostgreSQL-Backup-Manifest-Version"] == 2, "unexpected format")
require(str(manifest["System-Identifier"]) == system, "wrong cluster")
body = raw[:raw.rstrip().rindex(b"\n") + 1]
require(hashlib.sha256(body).hexdigest() == manifest["Manifest-Checksum"], "bad manifest checksum")
wal, = manifest["WAL-Ranges"]
require(wal["Timeline"] == 1 and lsn(wal["Start-LSN"]) < lsn(wal["End-LSN"]), "bad WAL range")
print("Cluster", system, "WAL", wal, flush=True)
entry, = (item for item in manifest["Files"] if item.get("Path") == heap)
require(entry["Checksum-Algorithm"] == "SHA256", "unexpected file checksum")
print("Heap", entry, flush=True)


def compare(directory, valid):
    data = (directory / heap).read_bytes()
    require(len(data) == entry["Size"] > 0, "wrong heap size")
    digest = hashlib.sha256(data).hexdigest()
    require((digest == entry["Checksum"]) == valid, "unexpected digest comparison")
    print(heap, digest, "matches" if valid else "mismatch", flush=True)
    result = subprocess.run(["pg_verifybackup", directory], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    print(result.stdout, end="", flush=True)
    require((result.returncode == 0) == valid, "verifier disagreed")
    if not valid:
        require(any(heap in line and "checksum mismatch" in line for line in result.stdout.splitlines()),
                "missing verifier diagnostic")


compare(backup, True)
with tempfile.TemporaryDirectory() as work:
    damaged = shutil.copytree(backup, Path(work) / "damaged")
    with (damaged / heap).open("r+b") as file:
        first = file.read(1)[0]
        file.seek(0)
        file.write(bytes([first ^ 1]))
    compare(damaged, False)
