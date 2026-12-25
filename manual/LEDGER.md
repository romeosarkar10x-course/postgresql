# Manual coverage

The [published counts](coverage.txt) show **0/14,711** independently passed entries on 17.12 and **0/14,975** on 18.7.
The [mappings](reviews.tsv) link all 571 [course objectives](../audit/course.tsv) to 440 core entries on 17.12 and 441
on 18.7. No learner passes were collected. Most manual entries still need teaching material and prerequisite review.

Run from the repository root with Python 3.9+.

```sh
python3 -B -m unittest discover manual
python3 manual/ledger.py check
python3 manual/ledger.py export > /tmp/manual-coverage.tsv
python3 manual/ledger.py diff 17.12 18.7 > /tmp/manual-changes.tsv
```

## Find a course objective

Search the space-separated `existing` column by whole ID. For example, to find the entries for `seat-reservation`, run
`awk -F '\t' '$7 ~ /(^| )seat-reservation( |$)/' manual/reviews.tsv`. The matching row gives the prerequisites, roadmap
section, primary exercise, teaching status and next skill to demonstrate for the manual topic. Consult the
[audit](../audit/README.md) for each individual objective's check and remaining review.

The links group tasks by a skill they exercise. For example, `payment-runs` uses two row numbers to identify runs while
`price-steps` compares a value with the preceding row using `lag`. Mixed tasks can link to several topics. Operational
reports over synthetic rows still need practice on a running system. A link may describe just one step of a project or
migration. The report counts each distinct course ID once per release regardless of how often it occurs.

On 2026-12-25, `./tests/verify.sh both` exercised the 529 non-lab app tasks on 17.12 and 18.7. It checked the version of
each server before running the app and verified saved progress after a restart. The replay checks the feedback on
decision and matching tasks. It does not execute each choice as SQL.

Two checks exposed differences on 18.7. [Planner desk](../server/observations.ts) now reads the decimal actual row
counts in text plans and still requires the same counts across plan modes.
[Supplier assignments](../content/programs/vendor-links.json5) recognizes both `foreign_key_violation` and
`restrict_violation` on parent deletion. It verifies that the item and its two assignments survive and rejects a
cascading delete.

For 18.7, the initial review found guided material for 154 entries and decision explanations for 25. The `optional-code`
question explicitly asks about PostgreSQL 17 and remains unverified for 18.7. Six other guided entries come from earlier
migration and comparison drills. Four guided entries cover
[cluster initialization](../fieldwork/operations.md#initialize-a-cluster) on both releases. Five more on each release
cover [settings precedence](../fieldwork/operations.md#trace-settings-across-a-restart). The
[psql lab](../fieldwork/operations.md#script-a-transfer-with-psql) guides five entries, including the client overview
previously linked only to a rollback question. The [utility lab](../fieldwork/utilities.md) covers the other 34 Part VI
applications on each pin. It adds 32 guided entries on 17.12, including a local pg_dump exercise that leaves migration
compatibility open. It adds 29 on 18.7. The [five-role lab](../fieldwork/operations.md#separate-five-roles) adds guided
membership, logging and schema path checks on both pins and verifies row security on 18.7. The
[authentication lab](../fieldwork/operations.md#authenticate-local-clients) adds six entries and moves ordered
authentication rules from explained to guided on each pin. The [provider exercise](../fieldwork/providers.md) adds six
guided entries and four explained designs on both releases, plus one explained OAuth design on 18.7. The
[source build](../fieldwork/operations.md#build-postgresql-from-source) adds three guided entries on each pin for Make,
installation paths and shared libraries. The [package lab](../fieldwork/operations.md#install-postgresql-packages) adds
a guided entry for binary installation on each release.

The [order design lab](../fieldwork/orders.md) adds guided checks for NOT NULL, range constraints and SET CONSTRAINTS on
both releases. It moves identity and dependency tracking from explained to guided. Both releases now exercise NULLS NOT
DISTINCT through this lab, moving that entry from explained on 17.12 and missing on 18.7 to guided. Two-client runs on
both releases also test exclusion conflicts and a volatile function that locks a line before reading its refund sum at
Read Committed.

The [table lab](../fieldwork/tables.md) adds five guided entries on each release for pg_class, inheritance, declarative
partitioning, foreign data and CREATE FOREIGN TABLE. It also exercises temporary and unlogged behavior under the
existing CREATE TABLE parameters entry.

The [partition lab](../fieldwork/partitions.md) adds four guided entries on each release for pg_partitioned_table,
maintenance, ATTACH and DETACH. Comparing actual scans with pruning disabled and enabled moves pruning from explained to
guided. Concurrent retention and pruning with runtime parameters remain open.

The [view lab](../fieldwork/views.md) adds three guided entries per release for updating views, CREATE MATERIALIZED VIEW
and DROP VIEW. It also exercises dependency tracking, nested check options and refresh with a reader holding a snapshot.

The [SQL reference lab](../fieldwork/reference.md) adds eleven guided entries per release for SELECT, VALUES, INSERT,
UPDATE, DECLARE, FETCH, MOVE, CLOSE, COPY, identifiers and precedence. DELETE and MERGE already had guided exercises.
Transaction control adds ten more entries and moves COMMIT and RELEASE SAVEPOINT from explained to guided. SET
TRANSACTION, SET CONSTRAINTS and ROLLBACK TO SAVEPOINT already had guided exercises. Session checks add nine guided
entries for prepared statements, EXPLAIN, settings, DISCARD and UNLISTEN. They move LISTEN from explained to guided and
exercise NOTIFY across two connections. Relational DDL adds 17 guided entries per release. ALTER TABLE, CREATE SEQUENCE,
CREATE VIEW, DROP VIEW, CREATE MATERIALIZED VIEW and REFRESH MATERIALIZED VIEW already had guided exercises. Types,
casts, routines and anonymous blocks add 19 guided entries per release. CREATE DOMAIN and CALL already had guided
exercises. Triggers, rules, policies, roles, grants, ownership and session identities add 26 guided entries per release.
CREATE TRIGGER and ALTER DEFAULT PRIVILEGES already had guided exercises. Foreign data, publication membership and
offline subscription definitions add 18 guided entries per release. CREATE FOREIGN TABLE already had a guided exercise.
Collations, conversions and text search configurations, dictionaries, parsers and templates add 18 guided entries per
release. Statistics, databases, tablespaces, large objects and maintenance add 15 guided entries per release. ALTER
SYSTEM already had a guided settings exercise. Extensions, languages, operators, operator classes and families, access
methods, transforms and LOAD add 20 guided entries per release. The [case files](../fieldwork/reference) match 182 of
183 command IDs per pin by filename stem. Changing a case invalidates fingerprints for entries linked to the reference
lab.

Eight entries still need their primary project, rehearsal, terminal or source material reviewed on 18.7. Secondary links
do not change these statuses. Neither a mapping nor a scripted run adds a pass. The checker requires every audited ID to
reach a core entry in both reviewed releases.

## Counting

Each [snapshot](README.md) contributes one row per exact version and ID. Each structural entry, object except a `form`,
synopsis and reference term counts once. These are inventory entries and may teach related skills. The export also
retains overlapping forms and candidate alternative or platform passages as review aids outside both numerator and
denominator. A pass on a parent never propagates to its children. Each report splits the same denominator twice, by
manual part (including front and back matter) and by primary [roadmap](../TODO.md) section. Zero applicable entries
gives 0/0. Section assignments are provisional.

[Section defaults](ledger.py) explicitly cover every chapter, appendix, reference division and Part VI utility.
Subtopics, objects and variants inherit the nearest assignment, with §1 reserved for general inventory work. For
example, system catalogs and views fall under schema inspection in §3, while catalog declarations belong to §13. The
logical decoding chapter defaults to §10 and its output plugin section to §13. Utilities follow their main exercise,
including pgbench in §7, pg_combinebackup in §9 and pg_rewind in §10. An individual review overrides only its own row.
The psql overview and its scripting lab both use §2.

When adding snapshots, assign new chapters, appendices, reference divisions and utilities in `SECTIONS`. Each anchor
must exist in at least one registered snapshot. The pinned 18.7 inventory adds OAuth validator modules in §13 and a
logical replication upgrade section in §11, both absent from 17.12.

[Exclusions](exclusions.tsv) document specific absences across releases. Give the exact ID, affected release, comparison
release, matching source from that release and reason. Resolve sources as in the [inventory](README.md). No existing
entry may be removed from the denominator, even when blocked. Inspect removed or renamed IDs manually before
interpreting absence as a version restriction.

### Optional third-party dependencies

Track these [roadmap](../TODO.md) tasks separately. No external installations or passes are assumed. Entries about
external projects in Appendix H still count as manual material. Bundled modules such as hstore remain in scope.

| Section | Optional dependency           | Pending skill                                   |
| ------- | ----------------------------- | ----------------------------------------------- |
| 8       | PgBouncer                     | Compare pooling modes and session state         |
| 10      | Patroni and a consensus store | Fence and rejoin a former primary               |
| 12      | PostGIS                       | Verify spatial distances and coordinate systems |
| 12      | pgvector                      | Compare nearest-neighbor results                |

## Review an entry

Rows without an explicit review start at `missing`. Their `prerequisites` field begins with `Suggested: ` and gives a
starting skill inherited from the nearest manual topic in `STARTING_SKILLS` in [ledger.py](ledger.py). For example,
pg_combinebackup options assume familiarity with a base backup, its manifest and recovery WAL. The same suggestion
applies to related reference terms and candidate passages. When adding a roadmap anchor, supply a starting skill too.
Check these suggestions against the individual topic before recording a review. They confer no teaching or pass credit.

A review replaces the suggestion only for its exact version and ID. Children keep their own inherited suggestions. Empty
exercise, test, evidence or reviewer fields mean no record yet. Add at most one tab-separated override per exact version
and ID in [reviews.tsv](reviews.tsv). Give prerequisite skills, a section number, space-separated
[course IDs](../audit/course.tsv) in `existing`, a primary ID in `exercise`, and the remaining skill or blocker. The
export joins each ID to its runner and check source in order. Use [audit instructions](../audit/README.md) to run them.
A link can identify related material from a different release.

- `missing` includes unverified mappings and gaps in teaching.
- `explained` indicates an explanation. `guided` indicates a related exercise or walkthrough. Neither asserts a passing
  test on this release.
- `blocked` requires the reason in `missing_skill`.
- `passed` requires a reviewed independent attempt on this exact release. Clear the gap, name the reviewer and set
  `evidence` to a repository-relative JSON path under `audit/passes/`.

Use a JSON object with matching `version`, `id`, `exercise`, `reviewer` and exported `fingerprint`, a distinct
pseudonymous `learner`, boolean `independent` set to true, `verdict` set to `passed`, a written `explanation` and
`result`, and the repository-relative `artifact` path under `audit/passes/` with its lowercase hex `sha256`. Retain a
sanitized attempt with the evidence required in §1. A reviewer must verify identity, independence, relevance, release
and replay. The checker verifies record consistency and files only.

## Update a release

1. Keep the previous snapshots and mappings while adding the [new pinned inventory](README.md) and checksum. Run
   `diff OLD NEW` for each minor and before adopting a major. The 17.12 to 18.7 comparison gives 716 additions, 393
   removals, 507 changed rows (including numbering and anchor changes) and 427 unchanged mapped rows to retest. Check
   prose and release notes separately.
2. Review changes and unmapped rows. The diff lists old and new checks and includes unchanged mapped IDs as `retest`.
   Rerun the affected checks using the audit instructions and review test results before adding new records. The tool
   does not execute labs. New versions always start missing. Never copy passes between releases.
3. For same-release corrections the checker rejects stale pass fingerprints when row data, mapping, linked audit rows,
   runners or check sources change. Reopen the review as missing, clear the evidence link, record the gap and rerun the
   checks. Also reopen manually for behavior changes outside these inputs, including fixture or dependency changes. Once
   every objective has been mapped on a new release, include it in `validate_mappings` and its release tests.
4. Review the export, then regenerate with `python3 manual/ledger.py report > manual/coverage.txt`. Inspect the diff and
   rerun the offline suite and the [course audit checks](../audit/README.md). The published inventory digests and
   offline counts catch snapshot drift. Revalidate against the pinned manuals before accepting new baselines.
