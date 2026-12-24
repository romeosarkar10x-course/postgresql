# The Night Market Ledger

A local RPG course for intermediate SQL users who want to build expertise in PostgreSQL. Investigate a merchant ledger
across 448 exercises in 12 skill areas and six independent projects. The course uses a real PostgreSQL 17 database,
execution plans, a resettable lab and a persistent casebook.

```sh
docker compose up -d --build
```

Open **http://127.0.0.1:8000** and take the opening quest, _Whose receipt is it?_ Use the UIDEX SQL tabs to run a
statement or selection, inspect results and compare plans. Switch between sessions A and B to keep a transaction open
while observing it from the other session. Run guided experiments one step at a time, record your findings in Notes,
then submit one statement. For the full syllabus, benchmarking and recovery exercises, and verification commands, see
the [course guide](README.md).

Filter by **Server programming** to choose among 30 multiple-choice cases, eight matching sets and 30 executable
assignments. Start with _Charge by started pallet_ in Programs.

For backups, point-in-time recovery, migrations under load, replication and failover, follow the
[production skills path](README.md#production-skills-path). Start with `./fieldwork/run.sh rescue` to recover a deleted
receipt while keeping newer writes.
