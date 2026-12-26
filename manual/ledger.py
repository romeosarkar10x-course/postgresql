"""Expand sparse course mappings against the pinned PostgreSQL inventories."""

import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
TABLES = {
    "": "id parent kind title source",
    ".objects": "id parent kind title detail source",
    ".variants": "id parent kind context text source",
}
COURSE = "id kind objective runner check_source strongest_check evidence next_review"
REVIEW = "version id evidence reviewer section prerequisites existing exercise status missing_skill"
STATES = ("missing", "explained", "guided", "passed", "blocked")
# Route chapters, appendices and utilities explicitly so new topics cannot silently
# inherit a broad part default. More specific anchors split cross-cutting topics.
SECTIONS = {
    2: ("tutorial-start admin install-binaries installation runtime runtime-config client-authentication "
        "user-manag managing-databases charset reference-client reference-server app-createdb app-createuser "
        "app-dropdb app-dropuser app-pgconfig app-pg-isready app-psql app-initdb app-pg-ctl app-postgres"),
    3: ("tutorial tutorial-sql tutorial-advanced sql sql-syntax ddl dml queries datatype functions typeconv "
        "information-schema sql-commands catalogs views errcodes-appendix datetime-appendix sql-keywords-appendix "
        "features limits"),
    4: "indexes textsearch indextypes",
    5: ("mvcc server-programming triggers event-triggers rules xplang plpgsql pltcl plperl plpython "
        "xfunc xproc xfunc-sql xfunc-volatility xfunc-pl"),
    6: "monitoring wal internals overview storage transactions app-pgcontroldata pgtestfsync pgwaldump",
    7: "performance-tips parallel-query jit geqo planner-stats-details pgbench pgtesttiming",
    8: "client-interfaces libpq largeobjects ecpg protocol app-ecpg",
    9: ("maintenance backup app-clusterdb app-pgamcheck app-pgbasebackup app-pgcombinebackup app-pgverifybackup "
        "app-reindexdb app-vacuumdb pgarchivecleanup app-pgchecksums app-pgresetwal app-pgwalsummary"),
    10: ("high-availability logical-replication logicaldecoding replication-origins app-pgreceivewal "
         "app-pgrecvlogical app-pgcreatesubscriber app-pgrewind protocol-replication protocol-logical-replication "
         "protocol-logicalrep-message-formats"),
    11: ("upgrading logical-replication-upgrade pgupgrade app-pgdump app-pg-dumpall app-pgrestore "
         "release appendix-obsolete"),
    12: "contrib contrib-prog external-projects",
    13: ("bug-reporting regress extend spi bgworker logicaldecoding-output-plugin archive-modules oauth-validators "
         "source nls plhandler fdwhandler tablesample-method custom-scan tableam indexam wal-for-extensions "
         "bki backup-manifest-format sourcerepo docguide acronyms glossary color"),
}
PRIMARY = {key: str(section) for section, keys in SECTIONS.items() for key in keys.split()}

# Starting skills are teaching suggestions. Keep them out of snapshot data and
# inherit from the manual hierarchy before applying any release-specific review.
STARTING_SKILLS = (
    ("postgres preface legalnotice biblio bookindex acronyms glossary appendixes",
     "identify the server version and open its matching manual"),
    ("tutorial tutorial-start install-binaries", "open a terminal and find a program on PATH"),
    ("tutorial-sql sql sql-syntax app-psql", "connect to a practice database and recognize the SQL prompt"),
    ("tutorial-advanced queries sql-select", "filter rows with WHERE and name output columns"),
    ("queries-with", "join two query results and distinguish UNION from UNION ALL"),
    ("ddl sql-createtable", "choose column types and identify a row key"),
    ("ddl-priv ddl-rowsecurity sql-grant sql-revoke", "identify the current role and the table owner"),
    ("ddl-partitioning", "define table constraints and filter on a range of keys"),
    ("dml sql-insert sql-update sql-delete sql-merge", "inspect column defaults and select the rows to change"),
    ("datatype datetime-appendix", "read a column definition and write typed literals"),
    ("functions", "evaluate expressions in SELECT and distinguish NULL from a value"),
    ("functions-aggregate functions-window", "group rows by key and order ties deterministically"),
    ("functions-json", "distinguish JSON objects, arrays, scalar values and SQL NULL"),
    ("typeconv catalog-pg-cast", "check expression types and write explicit casts"),
    ("indexes sql-createindex", "identify table keys and predicates in a query"),
    ("textsearch functions-textsearch", "match text in a WHERE clause and combine search conditions"),
    ("indextypes", "read an index definition and identify its access method"),
    ("information-schema catalogs views", "query schema-qualified tables and join metadata by identifier"),
    ("catalog-pg-proc catalog-pg-operator", "read argument and result types and distinguish overloaded signatures"),
    ("reference sql-commands sql-keywords-appendix", "read SQL syntax diagrams and quote identifiers"),
    ("errcodes-appendix", "capture a server error and locate its SQLSTATE"),
    ("features limits", "inspect the server version and describe a schema's types and sizes"),
    ("admin reference-client reference-server app-pg-isready",
     "identify the server host, port, database and connection role"),
    ("installation app-pgconfig", "use shell environment variables and locate compiler tools and libraries"),
    ("runtime app-initdb app-pg-ctl app-postgres", "identify the service account, data directory and listening port"),
    ("runtime-config sql-altersystem", "inspect active settings with SHOW and locate the configuration file"),
    ("client-authentication user-manag app-createuser app-dropuser",
     "distinguish operating system users from database roles and inspect role membership"),
    ("managing-databases app-createdb app-dropdb", "list databases, owners and active connections"),
    ("charset", "inspect server and client encodings and identify the database locale"),
    ("mvcc transactions sql-lock sql-set-transaction", "run BEGIN, COMMIT and ROLLBACK in separate sessions"),
    ("server-programming xfunc xproc xfunc-sql xfunc-pl xplang sql-createfunction sql-createprocedure",
     "write parameterized SQL and specify input and result types"),
    ("xfunc-volatility", "define a SQL function and identify which values it reads"),
    ("triggers functions-trigger", "write a function and trace row changes from INSERT, UPDATE and DELETE"),
    ("event-triggers functions-event-triggers", "trace schema changes from DDL and write a trigger function"),
    ("rules", "define a view and trace how its query reads base tables"),
    ("plpgsql", "define a SQL function and control a transaction"),
    ("pltcl", "write a Tcl procedure and declare SQL argument types"),
    ("plperl", "write a Perl subroutine and declare SQL argument types"),
    ("plpython", "write a Python function and declare SQL argument types"),
    ("monitoring", "identify backend sessions and query system views"),
    ("wal pgwaldump app-pgcontroldata", "relate commits to durable storage and locate cluster files"),
    ("internals overview", "trace a query from a client connection to a backend process"),
    ("storage", "identify a relation by OID and distinguish heap data from indexes"),
    ("pgtestfsync", "identify a scratch filesystem and time file writes"),
    ("performance-tips sql-explain", "write joins and identify available indexes and row counts"),
    ("parallel-query jit geqo planner-stats-details", "read EXPLAIN costs, row estimates and scan nodes"),
    ("pgbench pgtesttiming", "run timed shell commands and distinguish latency from throughput"),
    ("client-interfaces libpq ecpg app-ecpg", "compile a C program and connect to a database with psql"),
    ("largeobjects", "handle binary data and manage explicit transactions"),
    ("protocol", "trace a client connection and read length-prefixed binary messages"),
    ("maintenance sql-vacuum sql-analyze", "inspect table statistics and explain why updates leave old row versions"),
    ("app-clusterdb app-reindexdb app-vacuumdb", "list target tables and indexes and inspect active locks"),
    ("app-pgamcheck app-pgchecksums", "identify the target cluster and distinguish heap pages from index pages"),
    ("backup app-pgbasebackup", "locate cluster data and WAL and prepare a separate restore destination"),
    ("app-pgcombinebackup app-pgverifybackup backup-manifest-format",
     "identify a base backup, its manifest and the WAL needed for recovery"),
    ("pgarchivecleanup app-pgwalsummary", "read WAL filenames and identify recovery and retention boundaries"),
    ("app-pgresetwal", "inspect offline control data and rehearse restoring a backup on a disposable cluster"),
    ("high-availability app-pgreceivewal protocol-replication",
     "trace archived WAL from a primary to a recovering standby"),
    ("logical-replication app-pgcreatesubscriber sql-createpublication sql-createsubscription",
     "compare table definitions and identify keys for replicated changes"),
    ("logicaldecoding replication-origins app-pgrecvlogical protocol-logical-replication protocol-logicalrep-message-formats",
     "identify replication slots, transaction boundaries and WAL positions"),
    ("app-pgrewind", "identify a common timeline ancestor and verify a fallback base backup"),
    ("upgrading pgupgrade logical-replication-upgrade", "inventory cluster versions and extensions and test a restore"),
    ("app-pgdump app-pg-dumpall app-pgrestore", "list schema dependencies, object owners and target roles"),
    ("release appendix-obsolete", "compare server versions and locate affected features in an application"),
    ("contrib contrib-prog external-projects", "check installed packages and list available database extensions"),
    ("bug-reporting regress", "reduce a failure to repeatable commands and record expected and actual output"),
    ("extend spi bgworker plhandler", "build a C extension and identify backend memory and transaction lifetimes"),
    ("logicaldecoding-output-plugin archive-modules wal-for-extensions",
     "build a server module and trace WAL records across commits"),
    ("oauth-validators", "trace client authentication and build a loadable server module"),
    ("source sourcerepo docguide nls", "check out a source tree and run its build tools"),
    ("fdwhandler tablesample-method custom-scan tableam indexam",
     "read planner and executor nodes and follow C callback signatures"),
    ("bki", "query system catalogs and locate their declarations in the source tree"),
    ("color", "set shell environment variables and redirect diagnostic output"),
)
SUGGESTIONS = {key: skill for keys, skill in STARTING_SKILLS for key in keys.split()}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def rows(path, schema):
    fields = schema.split()
    with path.open(encoding="utf-8") as stream:
        require(stream.readline().rstrip("\n").split("\t") == fields, f"{path}: header")
        for number, line in enumerate(stream, 2):
            values = line.rstrip("\n").split("\t")
            require(len(values) == len(fields), f"{path}:{number}: fields")
            yield dict(zip(fields, values))


def local(root, name):
    path = (root / name).resolve()
    require(not Path(name).is_absolute() and path.is_relative_to(root)
            and path.is_file() and path.stat().st_size, f"missing or invalid file {name}")
    return path


def course(root):
    result = {}
    for row in rows(root / "audit/course.tsv", COURSE):
        key = row["id"]
        require(all(row.values()) and key not in result, f"invalid course ID {key}")
        for field in ("runner", "check_source"):
            local(root, row[field])
        result[key] = row
    return result


def inventory(folder, version):
    entries = {}
    structure = set()
    for suffix, schema in TABLES.items():
        for row in rows(folder / f"{version}{suffix}.tsv", schema):
            key, parent, kind = row["id"], row["parent"], row["kind"]
            require(key and key not in entries and kind and row["source"], f"invalid entry {key}")
            if key == "postgres":
                require(not suffix and not parent and row["title"] == f"PostgreSQL {version} Documentation",
                        f"invalid root {version}")
                section, area = "1", "front"
            else:
                require(parent in structure, f"{key}: missing parent {parent}")
                section, area = entries[parent]["section"], entries[parent]["area"]
                if parent == "postgres":
                    area = key if kind == "part" else ("back" if key in ("bookindex", "biblio") else "front")
            if not suffix:
                if kind in ("chapter", "appendix", "reference", "client", "server"):
                    require(key in PRIMARY, f"{version}: missing roadmap section for {key}")
                structure.add(key)
            scope = {"form": "form", "alternative": "candidate", "platform": "candidate"}.get(kind, "core")
            entries[key] = dict(row, section=PRIMARY.get(key, section), area=area, scope=scope)
    require("postgres" in entries, f"missing inventory {version}")
    return entries


def fingerprint(version, entry, review, course_rows, root):
    files = {row[field] for row in course_rows for field in ("runner", "check_source")}
    if "fieldwork/authentication.sh" in files:
        files.update(("fieldwork/operations.md", "fieldwork/providers.md", "fieldwork/provider.pl",
                      "fieldwork/ledger-pam", "fieldwork/pam.pl", "fieldwork/cluster.sh",
                      "fieldwork/gss.md", "fieldwork/gss.sh", "fieldwork/gss.sha256", "tests/gss.sh",
                      "fieldwork/single.sh", "fieldwork/offline.sh", "tests/authentication.sh"))
        if version == "18.7":
            files.update(("fieldwork/oauth.sh", "fieldwork/oauth.cjs", "fieldwork/build-source.sh",
                          "fieldwork/build-pgxs.sh", "manual/SHA256SUMS", "tests/oauth.sh"))
            files.update(str(p.relative_to(root)) for p in (root / "fieldwork/oauth").glob("*") if p.is_file())
    if "fieldwork/capstone.sh" in files:
        files.update(("fieldwork/capstone.md", "fieldwork/capstone.cjs", "fieldwork/grade-capstone.cjs",
                      "tests/capstone-grade.cjs", "fieldwork/cluster.sh",
                      "fieldwork/single.sh", "fieldwork/offline.sh", "tests/capstone.sh"))
    if "fieldwork/incidents.sh" in files:
        files.update(("fieldwork/incidents.md", "fieldwork/cluster.sh", "fieldwork/single.sh",
                      "fieldwork/offline.sh", "fieldwork/replay-incident.sh",
                      "fieldwork/submit-incident.py", "tests/incidents.sh"))
    if "fieldwork/upstream.sh" in files:
        files.update(("fieldwork/upstream.md", "tests/upstream.sh", "manual/SHA256SUMS",
                      "fieldwork/build-source.sh", "fieldwork/build-pgxs.sh"))
    if "fieldwork/executor.sh" in files:
        files.update(("fieldwork/executor.md", "fieldwork/executor.py", "fieldwork/executor.gdb",
                      "fieldwork/build-source.sh", "fieldwork/build-pgxs.sh", "manual/SHA256SUMS", "tests/executor.sh"))
    if "fieldwork/internals.sh" in files:
        files.update(("fieldwork/internals.md", "fieldwork/manifest.py", "fieldwork/build-source.sh",
                      "fieldwork/build-pgxs.sh", "tests/internals.sh"))
    for lab in ("pgxs", "modules", "callbacks"):
        if f"fieldwork/{lab}.sh" in files:
            files.update((f"fieldwork/{lab}.md", "fieldwork/build-source.sh", "fieldwork/build-pgxs.sh",
                          "fieldwork/cluster.sh", "fieldwork/single.sh", "fieldwork/offline.sh", f"tests/{lab}.sh"))
            files.update(str(p.relative_to(root)) for p in (root / "fieldwork" / lab).rglob("*") if p.is_file())
    if "fieldwork/series.sh" in files:
        files.update(("fieldwork/series.md", "fieldwork/series.sha256", "fieldwork/cluster.sh",
                      "fieldwork/single.sh", "fieldwork/offline.sh", "tests/series.sh"))
    if "fieldwork/fdw.sh" in files:
        files.update(("fieldwork/fdw.md", "fieldwork/cluster.sh", "fieldwork/single.sh",
                      "fieldwork/offline.sh", "tests/fdw.sh"))
    if "fieldwork/spatial.sh" in files:
        files.update(("fieldwork/spatial.md", "fieldwork/spatial.sha256", "fieldwork/cluster.sh",
                      "fieldwork/single.sh", "fieldwork/offline.sh", "tests/spatial.sh"))
    if "fieldwork/bundled.sh" in files:
        files.update(("fieldwork/bundled.md", "fieldwork/cluster.sh", "fieldwork/single.sh", "tests/bundled.sh"))
    if "fieldwork/managed.sh" in files:
        files.update(("fieldwork/managed.md", "fieldwork/cluster.sh", "fieldwork/single.sh", "tests/managed.sh"))
    if "fieldwork/patch.sh" in files:
        files.update(("fieldwork/patch.cjs", "fieldwork/patch.sha256", "fieldwork/compare.Dockerfile",
                      "fieldwork/single.sh", "tests/patch.sh"))
    if "fieldwork/cutover.sh" in files:
        files.update(("fieldwork/compare.Dockerfile", "fieldwork/single.sh", "tests/cutover.sh"))
    if "fieldwork/patroni.sh" in files:
        files.update(("fieldwork/patroni.py", "fieldwork/patroni.sha256"))
    for lab in ("reference", "types", "functions", "locale", "portability"):
        if f"fieldwork/{lab}.sh" in files:
            files.update(str(p.relative_to(root)) for p in (root / "fieldwork" / lab).glob("*.case"))
    hashes = {name: sha256(local(root, name).read_bytes()).hexdigest() for name in files}
    mapping = {k: review[k] for k in ("section", "prerequisites", "existing", "exercise")}
    data = [version, entry, mapping, course_rows, hashes]
    return sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()


def validate_pass(root, row):
    path = local(root, row["evidence"])
    require(path.is_relative_to(root / "audit/passes") and path.suffix == ".json",
            f"{row['id']}: expected audit/passes/*.json")
    proof = json.loads(path.read_text(encoding="utf-8"))
    require(isinstance(proof, dict), f"{path}: expected object")
    for field in ("id", "version", "exercise", "reviewer", "fingerprint"):
        require(proof.get(field) == row[field], f"{path}: reopen {row['id']} ({field}), rerun {row['test']}")
    require(proof.get("independent") is True and proof.get("verdict") == "passed", f"{path}: verdict")
    for field in ("learner", "explanation", "result"):
        require(isinstance(proof.get(field), str) and proof[field].strip(), f"{path}: {field}")
    require(proof["learner"].strip().casefold() != row["reviewer"].strip().casefold(), f"{path}: self-review")
    require(isinstance(proof.get("artifact"), str), f"{path}: expected artifact path")
    artifact = local(root, proof["artifact"])
    require(artifact != path and artifact.is_relative_to(root / "audit/passes")
            and sha256(artifact.read_bytes()).hexdigest() == proof.get("sha256"), f"{path}: artifact")


def expand(root, inventories, courses, reviews):
    overrides = {}
    for review in reviews:
        version, key = review["version"], review["id"]
        pair = version, key
        require(pair not in overrides and key in inventories.get(version, {}), f"duplicate or unknown {pair}")
        require(review["section"] in map(str, range(1, 16)), f"{pair}: section")
        require(review["prerequisites"].strip() and review["status"] in STATES, f"{pair}: status or prerequisites")
        ids = review["existing"].split()
        require(len(set(ids)) == len(ids) and set(ids) <= courses.keys(), f"{pair}: course IDs")
        require(not review["exercise"] or review["exercise"] in ids, f"{pair}: exercise")
        if review["status"] in ("explained", "guided", "passed"):
            require(review["exercise"], f"{pair}: missing exercise")
        if review["status"] == "passed":
            require(review["reviewer"].strip() and review["evidence"] and not review["missing_skill"],
                    f"{pair}: incomplete pass")
        else:
            require(review["missing_skill"].strip(), f"{pair}: missing skill")
            if review["evidence"]:
                local(root, review["evidence"])
        overrides[pair] = review

    for version, entries in inventories.items():
        skills = {}
        for key, entry in entries.items():
            # inventory() guarantees parents precede their children.
            skills[key] = SUGGESTIONS[key] if key in SUGGESTIONS else skills[entry["parent"]]
            row = dict.fromkeys(REVIEW.split(), "")
            row.update(version=version, id=key, section=entry["section"], status="missing",
                       prerequisites="Suggested: " + skills[key],
                       missing_skill="Assess " + (entry.get("title") or key))
            row.update(overrides.get((version, key), {}))
            mapped = [courses[i] for i in row["existing"].split()]
            row.update(scope=entry["scope"], area=entry["area"], source=entry["source"],
                       test=" | ".join(r["runner"] + " + " + r["check_source"] for r in mapped),
                       fingerprint=fingerprint(version, entry, row, mapped, root))
            if row["status"] == "passed":
                require(row["scope"] == "core", f"{key}: review-only")
                validate_pass(root, row)
            yield row


def validate_exclusions(inventories, items):
    exclusions = {}
    for item in items:
        v, key, other = item["version"], item["id"], item["present_in"]
        require((v, key) not in exclusions and v in inventories and key not in inventories[v]
                and key in inventories.get(other, {}) and inventories[other][key]["source"] == item["source"]
                and item["reason"].strip(), f"unsupported exclusion {v} {key}")
        exclusions[v, key] = item
    return exclusions


def mapped_courses(ledger, version):
    return {task for row in ledger if row["version"] == version and row["scope"] == "core"
            for task in row["existing"].split()}


def validate_mappings(courses, ledger):
    # New snapshots start unmapped until the release review is complete.
    for version in ("17.12", "18.7"):
        missing = courses.keys() - mapped_courses(ledger, version)
        require(not missing, f"{version}: unmapped objectives: {', '.join(sorted(missing))}")


def load(root=ROOT):
    folder = root / "manual"
    versions = [line.split()[1][len("postgresql-"):-len(".tar.bz2")]
                for line in (folder / "SHA256SUMS").read_text().splitlines()]
    require(versions and len(set(versions)) == len(versions), "invalid releases")
    expected = {v + suffix + ".tsv" for v in versions for suffix in TABLES}
    require(expected == {p.name for p in folder.glob("[0-9]*.tsv")}, "missing or unregistered snapshots")
    inventories = {v: inventory(folder, v) for v in versions}
    stale = set(PRIMARY).difference(*inventories.values())
    require(not stale, f"unknown roadmap anchors: {', '.join(sorted(stale))}")
    missing = PRIMARY.keys() - SUGGESTIONS.keys()
    require(not missing, f"missing starting skills: {', '.join(sorted(missing))}")
    stale = set(SUGGESTIONS).difference(*inventories.values())
    require(not stale, f"unknown prerequisite anchors: {', '.join(sorted(stale))}")
    exclusions = validate_exclusions(inventories, rows(folder / "exclusions.tsv", "version id present_in source reason"))
    courses = course(root)
    ledger = list(expand(root, inventories, courses, rows(folder / "reviews.tsv", REVIEW)))
    validate_mappings(courses, ledger)
    return inventories, ledger, exclusions


def gaps(ledger, version):
    return (row for row in ledger if row["version"] == version and row["scope"] == "core"
            and row["status"] != "passed")


def report(inventories, ledger, exclusions):
    expected = {(v, key) for v in inventories for key in inventories[v]}
    actual = {(row["version"], row["id"]) for row in ledger}
    require(actual == expected and len(ledger) == len(expected), "missing or duplicate ledger entry")
    output = ["PostgreSQL manual coverage (python3 manual/ledger.py report)",
              "Only reviewed independent passes count. Assess capstone readiness separately (fieldwork/capstone.md).",
              "Review all version exclusions before claiming complete coverage (manual/LEDGER.md).", ""]
    for v, entries in inventories.items():
        counts = Counter()
        scopes = Counter()
        linked = 0
        for row in ledger:
            if row["version"] != v:
                continue
            scopes[row["scope"]] += 1
            if row["scope"] == "core":
                if row["existing"]:
                    linked += 1
                for group in ("total", row["area"], "#" + row["section"]):
                    counts[group, row["status"]] += 1
        digest = sha256(json.dumps(entries, sort_keys=True).encode()).hexdigest()
        output.extend([f"{v}  inventory SHA-256 {digest}",
                       f"{len(mapped_courses(ledger, v))} distinct course objectives linked to {linked} core entries",
                       f"{len(entries)} rows including {scopes['form']} forms and {scopes['candidate']} prose candidates outside counts",
                       "group                  passed/applicable     missing   explained      guided     blocked"])
        areas = dict.fromkeys(e["area"] for e in entries.values())
        for group in ["total", *areas, *(f"#{i}" for i in range(1, 16))]:
            total = sum(counts[group, s] for s in STATES)
            passed = counts[group, "passed"]
            output.append(f"{group:22} {passed:6}/{total:<8}" +
                          "".join(f"{counts[group, s]:12}" for s in STATES if s != "passed"))
        pending = list(gaps(ledger, v))
        output.extend(["", f"{len(pending)} unresolved core entries (python3 manual/ledger.py gaps {v})",
                       f"{sum(not row['existing'] for row in pending)} without an objective link",
                       "Mapped gaps below guided level and all blocked entries"])
        for row in pending:
            if row["status"] == "blocked" or (row["existing"] and row["status"] != "guided"):
                output.append(f"  {row['status']} {row['id']} — {row['missing_skill']}")
        absent = [item for (version, key), item in exclusions.items() if version == v]
        output.append(f"Recorded version exclusions for {v} — {len(absent)}")
        for item in absent:
            output.append(f"  {item['id']} (see {item['present_in']} {item['source']}) — {item['reason']}")
        output.append("")
    return "\n".join(output)


def changes(before, after, old_rows, new_rows):
    for key in sorted(before.keys() | after.keys()):
        old, new = old_rows.get(key, {}), new_rows.get(key, {})
        if key not in before:
            action = "added"
        elif key not in after:
            action = "removed"
        elif before[key] != after[key]:
            action = "changed"
        elif not (old.get("test") or new.get("test")):
            continue
        else:
            action = "retest"
        tests = sorted({r["test"] for r in (old, new) if r.get("test")})
        yield dict(action=action, id=key, existing=" ".join(sorted(set(
            (old.get("existing", "") + " " + new.get("existing", "")).split()))),
            rerun=" | ".join(tests) or "unmapped")


def emit(records):
    for i, row in enumerate(records):
        if i == 0:
            print(*row, sep="\t")
        print(*row.values(), sep="\t")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "report", "export", "gaps", "diff"))
    parser.add_argument("versions", nargs="*")
    args = parser.parse_args()
    inventories, ledger, exclusions = load()
    if args.action == "diff":
        require(len(args.versions) == 2 and set(args.versions) <= inventories.keys(), "diff OLD NEW")
        a, b = args.versions
        by_id = [{r["id"]: r for r in ledger if r["version"] == v} for v in (a, b)]
        emit(changes(inventories[a], inventories[b], *by_id))
        return
    if args.action == "gaps":
        require(len(args.versions) == 1 and args.versions[0] in inventories, "gaps VERSION")
        emit(gaps(ledger, args.versions[0]))
        return
    require(not args.versions, "versions only supported for diff and gaps")
    if args.action == "export":
        emit(ledger)
    elif args.action == "report":
        print(report(inventories, ledger, exclusions), end="")
    else:
        require(report(inventories, ledger, exclusions) == (ROOT / "manual/coverage.txt").read_text(encoding="utf-8"),
                "stale coverage.txt — review inventory diff and rerun affected tests")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
