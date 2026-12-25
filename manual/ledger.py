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
        for key, entry in entries.items():
            row = dict.fromkeys(REVIEW.split(), "")
            row.update(version=version, id=key, section=entry["section"], status="missing",
                       prerequisites="unassessed", missing_skill="Assess " + (entry.get("title") or key))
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
    exclusions = validate_exclusions(inventories, rows(folder / "exclusions.tsv", "version id present_in source reason"))
    courses = course(root)
    ledger = list(expand(root, inventories, courses, rows(folder / "reviews.tsv", REVIEW)))
    validate_mappings(courses, ledger)
    return inventories, ledger, exclusions


def report(inventories, ledger, exclusions):
    expected = {(v, key) for v in inventories for key in inventories[v]}
    actual = {(row["version"], row["id"]) for row in ledger}
    require(actual == expected and len(ledger) == len(expected), "missing or duplicate ledger entry")
    output = ["PostgreSQL manual coverage (python3 manual/ledger.py report)", ""]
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
        output.append("")
    for (v, key), item in exclusions.items():
        output.append(f"{v} lacks {key} (see {item['present_in']} {item['source']}) — {item['reason']}")
    return "\n".join(output) + "\n"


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
    parser.add_argument("action", choices=("check", "report", "export", "diff"))
    parser.add_argument("versions", nargs="*")
    args = parser.parse_args()
    inventories, ledger, exclusions = load()
    if args.action == "diff":
        require(len(args.versions) == 2 and set(args.versions) <= inventories.keys(), "diff OLD NEW")
        a, b = args.versions
        by_id = [{r["id"]: r for r in ledger if r["version"] == v} for v in (a, b)]
        emit(changes(inventories[a], inventories[b], *by_id))
        return
    require(not args.versions, "versions only supported for diff")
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
