# PostgreSQL roadmap handoff

As of 2026-12-26 the [roadmap](TODO.md) has 13 of 71 engineering tasks complete, 58 remaining, 573 objectives and 530
exercises. No learner reviews or independent passes have been recorded. Defer learner assessment until course
development is complete.

## Continue with function and operator boundaries

1. Continue [§3](TODO.md#3-close-sql-data-modeling-and-portability-gaps) with section 9.10 onward. Check NULL, empty,
   malformed and boundary inputs. Predict result types and SQLSTATEs on 17.12 and 18.7. Include aggregates, ordered
   sets, set-returning functions, sequence gaps, system functions, overload resolution, implicit casts, polymorphism and
   common-type selection.
2. Map both releases in `manual/reviews.tsv`. Regenerate with `node tests/course-audit.ts` and follow the
   [ledger checks](manual/LEDGER.md). Verify counts before updating documentation. Run `pnpm test`, `pnpm lint`,
   `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).
3. Continue §1 evidence checks throughout. §2 still needs isolated GSSAPI, PAM, SSPI, BSD authentication and OAuth
   fixtures.

## Last verified work

The [function lab](fieldwork/functions.md) checks sample expressions for sections 9.1–9.9 on both pins. Run
`sh tests/functions.sh` with both images cached. Each [case](fieldwork/functions) needs `probe null`, `probe empty`,
`probe boundary` and `reject`. Extend the section range in `manual/test_ledger.py` alongside new cases and mappings. The
packing exercise checks a view before and after changing the data.

The [type lab](fieldwork/types.md) checks every Chapter 8 family and transaction snapshots in 27 cases. Run
`sh tests/types.sh` with both pinned images cached. The suite checks exact results and SQLSTATEs, harbour and depot, an
alternative view, rejected submissions and container cleanup. The ledger checks Chapter 8 families against each manual
inventory. Keep the 183 SQL command fixtures in `fieldwork/reference` separate.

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
