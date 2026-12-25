# PostgreSQL roadmap handoff

As of 2026-12-26 the [roadmap](TODO.md) has 11 of 71 engineering tasks complete, 60 remaining, 571 objectives and 530
exercises. No learner reviews or independent passes have been recorded. Defer learner assessment until course
development is complete.

## Continue the SQL reference work

1. Continue [§3](TODO.md#3-close-sql-data-modeling-and-portability-gaps). The
   [SQL reference lab](fieldwork/reference.md) checks SELECT, VALUES, INSERT, UPDATE, DELETE, MERGE, DECLARE, FETCH,
   MOVE, CLOSE, COPY, 15 transaction control commands, 11 commands for prepared statements, EXPLAIN, settings and
   notifications, 23 commands for relational DDL and related operations and 21 for types, casts, routines and anonymous
   blocks. Both pins also check 28 commands for triggers, rules, policies, roles, privileges, ownership and session
   identities. Foreign data, schema import, publications and offline subscription definitions add 19 commands.
   Collations, conversions and text search configurations, dictionaries, parsers and templates add 18 commands.
   Statistics, databases, tablespaces, large objects, ALTER SYSTEM and maintenance add 16 commands. Extensions,
   languages, operators, operator classes and families, access methods, transforms and LOAD add 20 commands. The suite
   covers 182 of 183 commands per release. Continue with SECURITY LABEL, the last remaining command. Keep the SQL
   reference box open until the inventory and listed topics are covered.
2. Match each new `fieldwork/reference/*.case` filename stem to its manual ID and map both releases in
   `manual/reviews.tsv`. Check exact results and expected SQLSTATEs with `sh tests/reference.sh`. Regenerate with
   `node tests/course-audit.ts` and follow the [ledger checks](manual/LEDGER.md). Verify counts before updating
   documentation. Run `pnpm test`, `pnpm lint`, `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).
3. Continue §1 evidence checks throughout. §2 still needs isolated GSSAPI, PAM, SSPI, BSD authentication and OAuth
   fixtures.

## Last verified work

Commits `fa6f17f` and `dba0d87` covered order modeling, dependencies and competing writes. `cfc70f6` covered table
visibility, foreign writes and restart durability. `7aca096` covered partition routing, attachment and pruning.
`ee827c6` covered view updates, concurrent refresh and dependency rollback. `a31a679` added SELECT and VALUES. `f87c10b`
covered data-changing CTEs, upserts and MERGE. `313c70df` covered cursors and COPY. `dad3b2d` covered transaction
boundaries, savepoints, constraint timing, competing locks and two-phase commit. `8012795` covered prepared statements,
EXPLAIN, session settings and notification delivery. `0aaefb9` covered relational DDL. `853fbf6` covered types, casts,
routines and anonymous blocks. `4f38f11` covered trigger effects, role membership, grants and row visibility. `8d23d6a`
covered foreign data, schema import, publication membership and offline subscription definitions. `df093a5` covered
collations, conversions and text search. `3a00e76` covered statistics, cluster administration and maintenance. The
expanded SQL reference suite passed 18 runs across 17.12 and 18.7, checking extension relocation, language handlers,
operator dependencies, hash indexes, table storage, transform registration, session settings after LOAD, alternative
reports and container cleanup. All 23 manual tests and the ledger check passed.

## Workspace and working agreement

The checkout moved to `/home/shared/github/romeosarkar10x_course/postgresql`. If the shell has stale group membership,
start in `/tmp` and run commands inside this shell.

```sh
newgrp shared << 'SHARED'
cd /home/shared/github/romeosarkar10x_course/postgresql || exit 1
git status --short -uall
SHARED
```

Reuse local archives and caches in `/tmp/course-manual`, `/tmp/lab-debs` and the checkout's `.ecpg` when available.

Keep `TODO.md` and `HANDOFF.md` until the work is done. Use one fresh `gpt-6.3-astra` agent at medium reasoning per
implementation task with only that task's context. Work sequentially. The parent verifies and commits one change before
starting the next agent. Ask questions via chat only.
