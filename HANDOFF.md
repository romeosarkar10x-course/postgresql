# PostgreSQL roadmap handoff

As of 2026-12-26 the [roadmap](TODO.md) has 12 of 71 engineering tasks complete, 59 remaining, 571 objectives and 530
exercises. No learner reviews or independent passes have been recorded. Defer learner assessment until course
development is complete.

## Continue with type boundaries

1. Continue [§3](TODO.md#3-close-sql-data-modeling-and-portability-gaps) with boundary fixtures for every type family
   and explanations of pseudo-type restrictions. Start with numeric precision, money and special floats. Check exact
   results and expected SQLSTATEs on 17.12 and 18.7.
2. Map both releases in `manual/reviews.tsv`. Regenerate with `node tests/course-audit.ts` and follow the
   [ledger checks](manual/LEDGER.md). Verify counts before updating documentation. Run `pnpm test`, `pnpm lint`,
   `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).
3. Continue §1 evidence checks throughout. §2 still needs isolated GSSAPI, PAM, SSPI, BSD authentication and OAuth
   fixtures.

## Last verified work

The [SQL reference lab](fieldwork/reference.md) checks results and SQLSTATEs for all 183 command IDs on both pins. The
case files, guide links and guided mappings cover both manual inventories. Individual syntax forms remain separate.
Subscriptions stay offline. SECURITY LABEL tests assignment, rejection and removal with PostgreSQL's regression
provider, which enforces no access policy. All 23 manual tests and the ledger check passed.

Follow the [setup](fieldwork/reference.md#prepare-once) before running `sh tests/reference.sh`. The suite checks harbour
and depot examples, an alternative report, rejected submissions and container cleanup.

## Workspace and working agreement

The checkout moved to `/home/shared/github/romeosarkar10x_course/postgresql`. If the shell has stale group membership,
start in `/tmp` and run commands inside this shell.

```sh
newgrp shared << 'SHARED'
cd /home/shared/github/romeosarkar10x_course/postgresql || exit 1
git status --short -uall
SHARED
```

Reuse local archives and caches in `/tmp/course-manual`, `/tmp/lab-debs` and the checkout's `.ecpg` and `.seclabel` when
available.

Keep `TODO.md` and `HANDOFF.md` until the work is done. Use one fresh `gpt-6.3-astra` agent at medium reasoning per
implementation task with only that task's context. Work sequentially. The parent verifies and commits one change before
starting the next agent. Ask questions via chat only.
