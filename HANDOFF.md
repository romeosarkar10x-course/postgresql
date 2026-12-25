# PostgreSQL roadmap handoff

As of 2026-12-26, 11 of 71 [engineering tasks](TODO.md) are complete. Learning and human assessment come after course
development. No independent passes have been recorded.

## Resume here

1. Continue [§3, SQL and data modeling](TODO.md#3-close-sql-data-modeling-and-portability-gaps). The
   [table lab](fieldwork/tables.md) compares six designs across sessions and restarts on both releases. The
   [partition lab](fieldwork/partitions.md) checks three routing strategies, defaults, attachment, detachment and
   executed scans with pruning off and on. The [view lab](fieldwork/views.md) checks filtered writes, concurrent refresh
   and dependencies. Next add executable success and failure cases for the SQL reference inventory.
2. Apply [§1](TODO.md#1-establish-coverage-and-a-definition-of-done) throughout. Confirm prose-only syntax, platform
   limits, section assignments and prerequisites against each pinned manual as topics come up. Extend prediction,
   evidence, reset and changed-data checks beyond the 393 SQL tasks with [attempt export](README.md#save-a-sql-attempt).
   Investigation checks sample up to four rows. The three source walkthroughs still lack a debugger run.
3. Keep [§2 authentication](fieldwork/providers.md) open. Local authentication and key rotation run on both releases, as
   do LDAP success, rejection and outage, Ident refusal and RADIUS timeout. Add isolated fixtures for GSSAPI and PAM,
   SSPI on Windows, BSD authentication on OpenBSD and OAuth on 18.7. These five have designs only.

## Evidence and verification

The [audit](audit/README.md) accounts for 530 exercises including the offline migration, 10 browser rehearsals counted
once across interfaces, 21 terminal-only drills, six projects and three source stops. It records scripted checks and
their limits. The [ledger](manual/LEDGER.md) links all 570 objectives on both releases. Roadmap boxes measure delivery
of course materials and tests. Most [manual entries](manual/coverage.txt) still need teaching material.

| Release | Core entries linked | Explained | Guided | Independently passed / applicable |
| ------- | ------------------: | --------: | -----: | --------------------------------: |
| 17.12   |                 277 |        26 |    251 |                        0 / 14,711 |
| 18.7    |                 278 |        27 |    243 |                        0 / 14,975 |

Use the [reproduction guide](audit/README.md#reproduce-from-the-repository-root) for pinned images, lab prerequisites
and per-drill commands. Run these checks from the repository root.

- After changing objectives, regenerate with `node tests/course-audit.ts`, update both release mappings and follow the
  [ledger checks](manual/LEDGER.md). Run `pnpm test`, `pnpm lint` and `pnpm build`.
- Run `./tests/verify.sh both` for the app smoke suite. Run `pnpm test:browser` against dedicated test databases because
  it rebuilds schemas. Projects, terminal labs and browser rehearsals have separate suites.
- Use `sh tests/single.sh`, `sh tests/pair.sh` and `sh tests/staged.sh` for terminal isolation and cleanup. The opt-in
  `./tests/migration.sh` exercises browser labs, timeout and manager restart. Only the manager mounts the Docker socket.
  Use `sh tests/stack.sh` for grading credential rotation and course data persistence.

For future assessment, keep the [learner queue](audit/README.md#section-1-review-queue) and
[pass requirements](manual/LEDGER.md#review-an-entry) separate from engineering checks.

## Working agreement

The user requested one fresh `gpt-6.3-astra` agent at medium reasoning per implementation task, with only that task's
context. Run one agent at a time. The parent explores, verifies the finished changes and commits before starting the
next agent.
