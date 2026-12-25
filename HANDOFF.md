# PostgreSQL roadmap handoff

Work is in [section 1 of TODO.md](TODO.md#1-establish-coverage-and-a-definition-of-done) as of 2026-12-25. The
interrupted terminal changes were completed in `7788885`. All 71 roadmap boxes remain open. The roadmap requires
teaching, testing and independent demonstration. No independent learner passes or human reviews were recorded.

## Resume here

1. Review the manual inventory gaps below, especially prose-only variants and platform restrictions. Check prerequisite
   and section assignments against each release.
2. Work through the [independent review queue](audit/README.md#section-1-review-queue). Collect reviewed attempts under
   the [ledger rules](manual/LEDGER.md#review-an-entry) before recording independent passes. Sections 2–15 still need
   their roadmap review.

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

The [initialization lab](fieldwork/operations.md#initialize-a-cluster) adds a tenth terminal-only drill. Run
`sh tests/initialize.sh` with both images cached. The eleventh drill covers
[setting precedence and restoration](fieldwork/operations.md#trace-settings-across-a-restart). Run
`sh tests/settings.sh` with the same images. The twelfth drill covers
[psql scripting](fieldwork/operations.md#script-a-transfer-with-psql). Run `sh tests/psql.sh` for both releases.

The thirteenth terminal drill covers [34 additional Part VI utilities](fieldwork/utilities.md). Run
`sh fieldwork/build-ecpg.sh /tmp/course-manual` with both verified archives, then `sh tests/utilities.sh`. Both fixtures
on both releases passed the command, diagnostic, manual inventory and cleanup checks. The scripted run does not
establish independent command selection.

The fourteenth terminal drill covers [five roles](fieldwork/operations.md#separate-five-roles). Run `sh tests/roles.sh`
against both images to check access, row security and bind logging.

The fifteenth terminal drill covers [authentication](fieldwork/operations.md#authenticate-local-clients). Run
`sh tests/authentication.sh` on both images. The [provider exercise](fieldwork/providers.md) checks successful and
rejected LDAP binds, then an LDAP outage, Ident refusal and RADIUS timeout. GSSAPI, SSPI, PAM, BSD and OAuth remain
designs only.

The sixteenth terminal drill covers [source builds](fieldwork/operations.md#build-postgresql-from-source). Run
`sh tests/source-build.sh /tmp/course-manual` with the archives and both cached images. The host builds both block sizes
per release and stages them privately. Only disposable containers start servers.

The seventeenth terminal drill covers [Debian packages](fieldwork/operations.md#install-postgresql-packages). Cache the
four archives and run `sh tests/packages.sh "$packages"`. Installation and dependency recovery run inside a disposable
copy of each image. The server runs as postgres.

The terminal comparison uses a pinned two-version build. Terminal and browser backup restores use separate read-only
tmpfs volumes for ciphertext and escrow. A helper holds both across source removal. The
[operations notebook](fieldwork/operations.md) documents the limits. Run `sh tests/staged.sh` with both pinned images
cached.

The browser manager now pins PostgreSQL 17.12 and 18.7. Commit `8c4c601` added forced timeout and abrupt restart checks.
The course and grading databases use separate internal networks. Grading storage and credentials are disposable. The
existing course database and progress volumes persist.

## Evidence and limits

The [coverage report](manual/coverage.txt) counts each release separately. All 566 objectives have links on each
release. Several objectives can teach the same entry. The pinned images added 1,463 extension-owned functions, operators
and casts on 17.12 and 1,494 on 18.7 to the [inventory](manual/README.md#objects-and-documented-forms). Each counts
separately in section 12.

| Release | Core entries linked | Explained | Guided | Independently passed / applicable |
| ------- | ------------------: | --------: | -----: | --------------------------------: |
| 17.12   |                 263 |        30 |    232 |                        0 / 14,711 |
| 18.7    |                 264 |        30 |    224 |                        0 / 14,975 |

- Review prose matches manually. Extension overloads link to Appendix F module pages. Some internal objects link to
  general catalog pages. Section assignments and prerequisites still need review. The release diff identifies checks to
  rerun.
- Investigation checks depend on the guided column order and sample up to four rows. A human still needs to assess
  explanations, independent performance, project tradeoffs and source-tour work.
- Export before leaving the quest or reloading. The optional attempt panel keeps its draft in memory. History can
  include other clients and retains up to 200 runs per quest. Inspect exports for sensitive text and missing fields
  before sharing. Exported attempts still need review under the [ledger rules](manual/LEDGER.md#review-an-entry).

## Verification already run

These checks passed at their respective checkpoints. No full roadmap rerun was made for this handoff. Use Node 24, pnpm,
Python 3.9+, Docker Compose, GNU `timeout` and the cached Linux amd64 images documented in
[the manual guide](manual/README.md). Some host checks used Node 26.5.1. Docker builds use Node 24.

| Command                                                                          | Observed result                                                                                                                                                                                         |
| -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `python3 -B -m unittest discover manual` and `python3 -B manual/ledger.py check` | 15 tests passed and report matched. Release tables were regenerated and source anchors checked against local manual builds.                                                                             |
| `pnpm test`, `pnpm lint`, `pnpm build`                                           | Unit, lint and build checks passed. Formatting passed after normalizing the backup and upgrade scripts.                                                                                                 |
| `./tests/verify.sh both`                                                         | Both database services reported the expected version in each project. Each release passed 412 logged cases, 117 silent decision checks and restart.                                                     |
| `pnpm test:browser`                                                              | 17 tests passed with disposable database and program services and the installed Chromium 1259 executable supplied through `CHROMIUM`. Use dedicated test databases because these tests rebuild schemas. |
| `./tests/migration.sh`                                                           | All ten rehearsals passed guided and changed-data runs. Offline migration, retest, saved progress and idle cleanup passed. This opt-in test uses the host Docker socket.                                |
| `node tests/project-probes.ts`                                                   | All 54 isolated runs passed, including expected failures and clean repeats.                                                                                                                             |
| `sh tests/single.sh` and `sh tests/pair.sh`                                      | Limits, interruption, timeout, cleanup and repeat runs passed. Two-server tests used two different row counts per workflow.                                                                             |

The resumed work reran `sh tests/single.sh`, `sh tests/staged.sh` and `./tests/migration.sh`. Both staged commands
passed interruption, timeout, cleanup and repeat checks with 7,500 and 12,345 rows. The migration suite also inspects
live container isolation, forces a rehearsal deadline and checks cleanup on both SIGKILL followed by restart and
graceful shutdown. Run `sh tests/stack.sh` to check grading password rotation and persistence in a separate project.

## Working agreement

The user requested one fresh `gpt-6.3-astra` agent at medium reasoning per implementation task, with only that task's
context. Run one agent at a time. The parent explores, verifies the finished changes and commits before starting the
next agent. Follow [AGENTS.md](AGENTS.md) for unsigned Codex author and committer settings and identity verification.
