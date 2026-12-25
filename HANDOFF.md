# PostgreSQL roadmap handoff

**Paused 2026-12-26 at commit `ee827c6`.** The committed [roadmap](TODO.md) has 11 of 71 engineering tasks complete, 60
remaining, 570 objectives and 530 exercises. These counts exclude the unfinished local changes. No learner reviews or
independent passes have been recorded. Defer learner assessment until course development is complete.

## Resume the SQL reference work

**Unverified work exists only in this local checkout.** Preserve it and inspect both the diff and untracked files before
editing. A fresh clone of the commit will omit it.

- Modified files are `audit/course.tsv`, `fieldwork/single.sh`, `manual/coverage.txt`, `manual/ledger.py`,
  `manual/reviews.tsv`, `manual/test_ledger.py` and `tests/course-audit.ts`.
- Untracked files are `fieldwork/reference.sh`, `fieldwork/reference/sql-select.case` and
  `fieldwork/reference/sql-values.case`.

1. Resume [§3](TODO.md#3-close-sql-data-modeling-and-portability-gaps). Each pinned manual (17.12 and 18.7) lists 183
   SQL commands. Start with SELECT. Review the draft runner and SELECT/VALUES fixtures for exact results, expected
   SQLSTATEs, isolation and cleanup. Run both releases and document how to reproduce the checks.
2. Check the audit registration and case-file fingerprints. Regenerate with `node tests/course-audit.ts`, reconcile both
   release mappings and follow the [ledger checks](manual/LEDGER.md). Verify counts before updating documentation. Run
   `pnpm test`, `pnpm lint`, `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).
3. Keep the SQL reference box open until success and failure cases cover the inventory and the topics listed in §3.
   Continue §1 evidence checks throughout. §2 still needs isolated GSSAPI, PAM, SSPI, BSD authentication and OAuth
   fixtures.

## Last verified work

Commits `fa6f17f` and `dba0d87` covered order modeling, dependencies and competing writes. `cfc70f6` covered table
visibility, foreign writes and restart durability. `7aca096` covered partition routing, attachment and pruning.
`ee827c6` covered view updates, concurrent refresh and dependency rollback. The latest checks passed 28 view cases, 20
manual tests, 28 Node tests, lint and formatting. The build passed with warnings. These results predate the SQL draft.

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
