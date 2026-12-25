# The Night Market Ledger

A local RPG course for intermediate SQL users who want to build expertise in PostgreSQL. Investigate a merchant ledger
across 529 exercises in 12 skill areas and six independent projects. The course uses a real PostgreSQL 17 database,
execution plans, a resettable lab and a persistent casebook.

```sh
docker compose up -d --build
```

Open **http://127.0.0.1:8000** and take the opening quest, _Whose receipt is it?_ Use the UIDEX SQL tabs to run a
statement or selection, inspect results and compare plans. Switch between sessions A and B to keep a transaction open
while observing it from the other session. Run guided experiments one step at a time, record your findings in Notes,
then submit one statement. For the full syllabus, benchmarking and recovery exercises, and verification commands, see
the [course guide](README.md).

Follow the [four-step practice paths](README.md#practice-and-independent-retests) for worked examples, debugging and
blank-editor retests.

Search for [MariaDB migration](README.md#moving-from-mariadb) to repair five translated reports and try five independent
retests.

Select **matching** in any skill to practice distinctions. Select **program** for 14 Modeling, 13 Plans, ten
Transactions, ten Operations and two Writes scripts. Try _Dispatch around a busy clerk_ for a two-session challenge. In
**Reports**, look for _Measure recovery against the budget_ to practice interpreting incident data.

Filter by **Server programming** to choose among 30 multiple-choice cases, eight matching sets and 32 executable
assignments. Start with _Charge by started pallet_ in Programs.

For backups, point-in-time recovery, migrations under load, replication and failover, follow the
[production skills path](README.md#production-skills-path). Start with `./fieldwork/run.sh rescue` to recover a deleted
receipt while keeping newer writes.
