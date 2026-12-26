# PostgreSQL roadmap handoff

As of 2026-12-26 the [roadmap](TODO.md) has 12 of 71 engineering tasks complete, 59 remaining, 572 objectives and 530
exercises. No learner reviews or independent passes have been recorded. Defer learner assessment until course
development is complete.

## Continue with type boundaries

1. Continue [§3](TODO.md#3-close-sql-data-modeling-and-portability-gaps) with boundary fixtures for every type family
   and explanations of pseudo-type restrictions. Next cover enums, arrays, composites, domains, ranges and multiranges.
   Check exact results and expected SQLSTATEs on 17.12 and 18.7.
2. Map both releases in `manual/reviews.tsv`. Regenerate with `node tests/course-audit.ts` and follow the
   [ledger checks](manual/LEDGER.md). Verify counts before updating documentation. Run `pnpm test`, `pnpm lint`,
   `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).
3. Continue §1 evidence checks throughout. §2 still needs isolated GSSAPI, PAM, SSPI, BSD authentication and OAuth
   fixtures.

## Last verified work

The [type lab](fieldwork/types.md) checks integer limits, decimal precision and rounding, money under the C locale and
special floats. It also checks UTF-8 strings, binary and bit data, Boolean, dates, times, intervals, network addresses,
geometry, XML and UUID. Run `sh tests/types.sh` with both pinned images cached. The suite checks harbour and depot, an
alternative view, rejected submissions and container cleanup. Extend `fieldwork/types` with case files named for manual
IDs. Link each in the guide and map both releases. Keep the 183 SQL command fixtures in `fieldwork/reference` separate.
The type boundary roadmap item remains open.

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
