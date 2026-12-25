# Course evidence audit

On 2026-12-25 the course at `b3c5a41` had **558 distinct objectives** in the [ID inventory](course.tsv). **No
independent learner passes were established.** The inventory describes what a runner can check. A scripted retest, a
difficulty label and a solved flag cannot establish who did the work or whether they used help.

| Evidence    | IDs | Baseline observation                                                                                                                                                                                                                           |
| ----------- | --: | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| reference   | 529 | [Smoke suite](../tests/smoke.ts) accepted 264 reports, 81 programs, 31 changes, 19 matching sets and 17 investigations. It also checked every option for 117 decisions without printing pass lines.                                            |
| reference   |   1 | [Offline migration](../tests/migration.ts) verified `migrate-shop` on PostgreSQL 17 → 18, including a failed empty target, reset, larger fixture, evidence and cleanup. This is exercise 530.                                                  |
| scripted    |  10 | [Browser rehearsals](../tests/rehearsals.ts) verified guided and changed data runs, downloaded evidence and cleanup. The [manager](../lab-manager/rehearse.mjs) also checks scenario output. Each ID doubles as its terminal command argument. |
| scripted    |   9 | Terminal drills exited successfully with default fixtures and the supplied till reference. Recovery used `market_closed`.                                                                                                                      |
| grader-only |   6 | [Project briefs](../fieldwork/projects/README.md) and [first and retest assertions](../fieldwork/projects/assess.sh) inspected. No submissions or reviewer records assessed.                                                                   |
| guided      |   3 | [Executor walkthrough](../fieldwork/executor.md) indexed by source file stem. Plans, debugger frames and the optional counter exercise require review. No debugger session run.                                                                |

## Where to strengthen existing checks

Filter `course.tsv` by `next_review` before adding exercises. The recommendation identifies one immediate gap per ID.
The runner and check source are paths from the repository root. Program rows list the individual probe labels run by
[gradeProgram](../server/programs.ts). The [course loader](../server/course.ts) supplies the task or matching prompts.

- **291 SQL tasks** (210 reports, 56 programs, 25 changes) need a plausible wrong answer checked in the smoke suite.
  This count credits explicit task-specific counterexamples and rejected repair starters. Generic unrelated SQL, missing
  notes and no-op updates do not count. For example, try dropping the tie-breaker in `first-three` and confirm a fixture
  exposes it. For 84 more, check a valid alternative. `stock-floor` already accepts an alternative repair and rejects a
  weak constraint. Vary its starting data next.
- **16 investigations** accept statement patterns, a keyed conclusion and a minimum note length. For `sort-spill`,
  compare the observed sort methods. Only `two-counts` checks the reported numbers against six actual observations.
  Explanation quality needs human review throughout. The 136 choice and matching tasks measure recognition.
- **Projects and fieldwork** need retained independent attempts and review. For example, `incident` checks restored
  output but prints plans without proving a performance improvement. Collect the plans and review the diagnosis.

## Reproduce from the repository root

Use the project's Node 24 environment. Run `node tests/course-audit.ts` to regenerate the TSV and `pnpm test` to check
freshness, IDs, paths and script coverage. Generation reads local content and static mappings only. It does not execute
labs or certify a new baseline. Review the counterexample list in [the generator](../tests/course-audit.ts) against the
smoke suite whenever those probes change.

The baseline also passed 18 unit tests, 16 browser tests, lint and build. Rerun with `pnpm test`, `pnpm test:browser`,
`pnpm lint`, `pnpm build`, `./tests/verify.sh` and `./tests/migration.sh`. The last two require Docker. The migration
suite uses the opt-in lab manager with Docker socket access and accepts a Chromium executable via `CHROMIUM`.

For the terminal-only rows run `./fieldwork/run.sh ID` for `operations`, `contention`, `backfill`, `rescue`, `move` and
`transfer`. Run `./fieldwork/run.sh programs fieldwork/programs/reference.sql` for the combined till checks. Run
`docker compose --env-file /dev/null -p ledger-audit run --rm -T ID` for `benchmark` and `recovery`. The shared cluster
setup, backup stage, selective restore and fallback scripts belong to their calling drills (`cluster.sh` is shared,
`backup-stage.sh` belongs to `backups`, `selective.sh` to `move`, and `fallback.sh` to `transfer`).
