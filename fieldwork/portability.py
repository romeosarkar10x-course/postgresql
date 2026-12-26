"""Compare a single SQLite query with a disposable PostgreSQL reference."""

from contextlib import closing
from pathlib import Path
import sqlite3
import subprocess
import sys

CASES = Path(__file__).with_suffix("")


def case(name):
    return (CASES / f"{name}.case").read_text(encoding="utf-8")


def authorize(action, table, function, database, source):
    if action == sqlite3.SQLITE_SELECT:
        return sqlite3.SQLITE_OK
    if action == sqlite3.SQLITE_READ and table in ("shipment", "charge"):
        return sqlite3.SQLITE_OK
    if action == sqlite3.SQLITE_FUNCTION and function in (
        "coalesce", "ifnull", "sum", "max", "min", "count", "row_number", "rank", "dense_rank", "date"
    ):
        return sqlite3.SQLITE_OK
    return sqlite3.SQLITE_DENY


def probes(db):
    print("SQLite", sqlite3.sqlite_version)
    for probe in ("keyword", "limit"):
        db.execute(case(probe))
        print("SQLite", probe, "accepted")
    try:
        db.execute(case("syntax"))
    except sqlite3.OperationalError as error:
        if "syntax error" not in str(error):
            raise
        print("SQLite syntax", error)
    else:
        sys.exit("Expected SQLite to reject DISTINCT ON")
    if db.execute(case("behavior")).fetchall() != [(None,)]:
        sys.exit("Expected SQLite date to return NULL")
    print("SQLite behavior NULL")


def compare(db, site, answer, report, phase):
    expected = []
    for line in report.splitlines():
        dock, shipment, cents = line.split("|")
        expected.append((dock, int(shipment), int(cents)))
    db.executescript(case("setup"))
    if site == "depot":
        db.executescript(case("depot"))
    if phase == "retest":
        db.executescript(case("retest"))
    db.execute("PRAGMA temp_store=MEMORY")
    db.execute("PRAGMA hard_heap_limit=67108864")
    db.execute("PRAGMA query_only=ON")
    db.setlimit(sqlite3.SQLITE_LIMIT_LENGTH, 65536)
    db.setlimit(sqlite3.SQLITE_LIMIT_COLUMN, 64)
    db.set_authorizer(authorize)
    budget = iter(range(1000))
    db.set_progress_handler(lambda: next(budget, None) is None, 1000)
    rows = db.execute(answer).fetchmany(len(expected) + 1)
    print("PostgreSQL rows", expected)
    print("SQLite rows", rows)
    if rows != expected or any(type(n) is not int for _, *nums in rows for n in nums):
        sys.exit(f"Report mismatch on {phase}")


def main():
    if len(sys.argv) != 4 or sys.argv[2] not in ("harbour", "depot") or not Path(sys.argv[3]).is_file():
        sys.exit("Usage: portability RELEASE harbour|depot FILE")
    release, site, path = sys.argv[1:]
    with open(path, "rb") as source:
        answer = source.read(131072)
    if len(answer) == 131072:
        sys.exit("Query too large")
    reference = subprocess.run(
        ["sh", "fieldwork/single.sh", "portability", release, site], text=True, stdout=subprocess.PIPE
    )
    if reference.returncode:
        sys.exit(reference.returncode)
    initial, retest = reference.stdout.split("retest\n")
    with closing(sqlite3.connect(":memory:")) as db:
        probes(db)
    for phase, report in (("initial", initial), ("retest", retest)):
        with closing(sqlite3.connect(":memory:")) as db:
            compare(db, site, answer.decode("utf-8"), report, phase)
    print(f"Verified {release} {site} portability.")


if __name__ == "__main__":
    try:
        main()
    except (sqlite3.Error, UnicodeError) as error:
        sys.exit(f"Rejected SQLite query: {error}")
