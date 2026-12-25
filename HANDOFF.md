# PostgreSQL roadmap handoff

Work stopped on 2026-12-25 in [section 1 of TODO.md](TODO.md#1-establish-coverage-and-a-definition-of-done). The last
verified implementation commit is `2f3fe60`. There are 15 implementation commits after the roadmap baseline `2119373`.
All 71 roadmap boxes remain open. The roadmap requires teaching, testing and independent demonstration. The runs below
establish scripted behavior. No independent learner passes or human reviews were recorded.

## Resume here

**Five unstaged files contain interrupted work.** A fresh clone of the commits alone will omit these edits. Keep the
working tree or transfer the patch separately. Inspect it from the repository root with `git diff -- fieldwork`.

| Files under `fieldwork/`                                  | State at interruption                                                                                                                                                                                                                                      |
| --------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `compare.Dockerfile`, `compare.sh`, `run.sh`, `single.sh` | The comparison image uses pinned releases. The command now goes through the bounded single-container runner and checks the local data directory and socket. A local run log reached rollback verification. Final review and failure tests are outstanding. |
| `backup-stage.sh`                                         | The stage checks its user, network, read-only root, temporary filesystem and database location. The logical restore checks the connection as `loader`.                                                                                                     |

**The terminal backup command is incomplete in this working tree.** The unchanged `fieldwork/backups.sh` still uses
`postgres:17`, ordinary Docker volumes and a writable root without a tmpfs at `/tmp`. The new stage guard will reject
that environment. Finish the launcher before relying on `./fieldwork/run.sh backups`. Keep the guard in place.

1. Reuse [the pinned image helper](manual/postgres-image.sh) and [single-container limits](fieldwork/single.sh). Keep
   encrypted off-site data and key escrow separate and bounded. Both must survive source removal until the physical and
   logical restores finish, with read-only access during restore.
2. Check interruption, timeout, cleanup and clean repeats for both `backups` and `compare`. Check for leftover
   containers, volumes and networks belonging to each test. Preserve the existing recovery and rollback assertions.
3. Rerun `sh tests/single.sh` and `./tests/migration.sh`. The browser manager shares the stage and comparison scripts.
   Update [operations](fieldwork/operations.md) and the [audit](audit/README.md), then verify and commit this task.
4. Continue section 1 in order. Review isolation of the browser manager and remaining topologies, inventory gaps,
   independent variants and evidence requirements before checking boxes. Sections 2–15 still need their roadmap review.

## Completed work

| Commits                                    | Result                                                                                                                                                                                                                                                                                   |
| ------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `2fe1f0d`, `e2281ab`, `b3c5a41`            | [Dated manual inventories](manual/README.md) for 17.12 and 18.7, with structural IDs, catalog objects, documented syntax, platform candidates, source checksums and regeneration tests.                                                                                                  |
| `9569676`, `b236847`, `f052378`            | [Audit of 558 objectives](audit/course.tsv), [coverage ledger](manual/LEDGER.md), release diff, mapping and evidence checks. The 530 exercises include the offline migration. The remaining IDs cover 10 browser rehearsals, 9 terminal-only drills, 6 projects and 3 source-tour stops. |
| `8bb1cdd`, `2a4a7e6`, `b6fbaa9`, `0a52b88` | Paired valid alternatives and plausible mistakes for 264 reports, 31 changes, 81 programs and 17 investigations. Strengthened hidden data, first-call and replay checks, tenant isolation and error handling. Investigation resets preserve history and start a fresh grading window.    |
| `15e466b`                                  | [Attempt export](README.md#save-a-sql-attempt) for those 393 SQL exercises. Learners can lock a prediction and download a local JSON record.                                                                                                                                             |
| `372f62f`                                  | Six project graders exercised across 54 disposable runs. Added checks for individual postings, seat assignments and event dates. Scripted submissions do not write learner progress.                                                                                                     |
| `ffcb855`                                  | Pinned two-release verification. Fixed fractional row counts in text plans and version-dependent foreign-key errors.                                                                                                                                                                     |
| `d96b729`, `2f3fe60`                       | Bounded single-container and two-server terminal runners with isolated storage, resource limits, cleanup and repeat tests. Covers 12 single-container drills and the move, transfer, physical, logical and upgrade workflows.                                                            |

## Evidence and limits

The [coverage report](manual/coverage.txt) counts each release separately. All 558 objectives have links on each
release. Several objectives can teach the same entry.

| Release | Core entries linked | Explained | Guided | Independently passed / applicable |
| ------- | ------------------: | --------: | -----: | --------------------------------: |
| 17.12   |                 197 |        29 |    166 |                        0 / 13,248 |
| 18.7    |                 199 |        28 |    160 |                        0 / 13,481 |

- Review prose matches and extension-specific overloads manually. Some internal objects link to general catalog pages.
  Section assignments and prerequisites still need review. The release diff identifies checks to rerun.
- Investigation checks depend on the guided column order and sample up to four rows. A human still needs to assess
  explanations, independent performance, project tradeoffs and source-tour work.
- Export before leaving the quest or reloading. The optional attempt panel keeps its draft in memory. History can
  include other clients and retains up to 200 runs per quest. Inspect exports for sensitive text and missing fields
  before sharing. Exported attempts still need review under the [ledger rules](manual/LEDGER.md#review-an-entry).

## Verification already run

These checks passed at their respective checkpoints before the interrupted edits. No full rerun was made for this
handoff. Use Node 24, pnpm, Python 3.9+, Docker Compose, GNU `timeout` and the cached Linux amd64 images documented in
[the manual guide](manual/README.md). Some host checks used Node 26.5.1. Docker builds use Node 24.

| Command                                                                          | Observed result                                                                                                                                                                                         |
| -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `python3 -B -m unittest discover manual` and `python3 -B manual/ledger.py check` | 11 tests passed and report matched. Release tables were regenerated and source anchors checked against local manual builds.                                                                             |
| `pnpm test`, `pnpm lint`, `pnpm build`                                           | Unit, lint and build checks passed. Baseline `pnpm format:check` flagged `fieldwork/backup-stage.sh`, `fieldwork/backups.sh` and `fieldwork/upgrade.sh`.                                                |
| `./tests/verify.sh both`                                                         | Both database services reported the expected version in each project. Each release passed 412 logged cases, 117 silent decision checks and restart.                                                     |
| `pnpm test:browser`                                                              | 17 tests passed with disposable database and program services and the installed Chromium 1259 executable supplied through `CHROMIUM`. Use dedicated test databases because these tests rebuild schemas. |
| `./tests/migration.sh`                                                           | All ten rehearsals passed guided and changed-data runs. Offline migration, retest, saved progress and idle cleanup passed. This opt-in test uses the host Docker socket.                                |
| `node tests/project-probes.ts`                                                   | All 54 isolated runs passed, including expected failures and clean repeats.                                                                                                                             |
| `sh tests/single.sh` and `sh tests/pair.sh`                                      | Limits, interruption, timeout, cleanup and repeat runs passed. Two-server tests used two different row counts per workflow.                                                                             |

## Working agreement

The user requested one fresh `gpt-6.3-astra` agent at medium reasoning per implementation task, with only that task's
context. Run one agent at a time. The parent explores, verifies the finished changes and commits before starting the
next agent. Follow [AGENTS.md](AGENTS.md) for unsigned Codex author and committer settings and identity verification.
