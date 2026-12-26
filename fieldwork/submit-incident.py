"""Keep a blind Dispatch response and test its prevention query on a fresh shift."""
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def seed(value):
    require(re.fullmatch(r"[1-9][0-9]{0,5}", value), "Expected a seed from 1 through 999999")
    return int(value)


def run(sql, log):
    with log.open("wb") as output:
        result = subprocess.run(["./fieldwork/run.sh", "incidents", release, number, sql],
                                stdout=output, stderr=subprocess.STDOUT)
    require(result.returncode == 0, f"Unresolved shift. Review {log}")
    return log.read_text().splitlines()


require(len(sys.argv) >= 5, "Usage: submit-incident.py RELEASE SEED INPUT OUTPUT [EARLIER_SEED ...]")
_, release, number, source, destination, *earlier = sys.argv
seen = {seed(value) for value in [number, *earlier]}
os.umask(0o077)
folder = Path(destination)
folder.mkdir()
for name in ("response.md", "shift.sql", "prevention.sql"):
    data = (Path(source) / name).read_bytes()
    require(data.strip() and len(data) < 131072, f"Expected nonempty {name} under 128 KiB")
    (folder / name).write_bytes(data)

notes = (folder / "response.md").read_text()
parts = re.split(r"^## ", notes, flags=re.MULTILINE)[1:]
for title in ("Triage", "Containment", "Opening update", "Recovery", "Closing update", "Postmortem"):
    bodies = [part[len(title) + 1:] for part in parts if part.startswith(title + "\n")]
    require(len(bodies) == 1 and bodies[0].strip(), f"Supply one populated ## {title} section")

repair = folder / "shift.sql"
run(repair, folder / "first.log")
# One scalar boolean, in a fresh read-only transaction on each side of the repair.
query = (folder / "prevention.sql").read_text().strip().removesuffix(";")
check = f"""begin read only;
select (
{query}
) as healthy
\\gset
\\echo Prevention :healthy
rollback;
"""
combined = folder / "regression.sql"
combined.write_text(check + repair.read_text() + "\n" + check)
lines = run(combined, folder / "regression.log")
require([line for line in lines if line.startswith("Prevention ")] == ["Prevention f", "Prevention t"],
        "Expected false before repair and true after repair. Review regression.log")

# Exclude prior assignments and change the fault even when the fixture data changes.
while True:
    repeat = 1 + secrets.randbelow(999999)
    if repeat not in seen and repeat % 20 != int(number) % 20:
        break
(folder / "repeat.txt").write_text(f"{release} {repeat}\n")
print(f"Ready for human review. Blind repeat in {folder / 'repeat.txt'}")
