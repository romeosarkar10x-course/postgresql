# Incident Room

## Service brief

You are on call for Dispatch. Decide whether checkout and the release can proceed. Preserve every acknowledged order and
its amount. The frozen `archive` is the reconciled export for this shift. Each ticket needs exactly one east dispatch
job, even across retries and changes of letter case. Reports must reflect committed purchases immediately. Keep the
service roles separate.

## Dashboards and logs

Open the page with a release and a decimal seed from 1 through 999999. The two pinned images must already be cached.
Keep the same release and seed for a replay. The dispatch, amounts, ticket, retry policy and timeout repeat. PIDs,
buffer residency and measured times can change.

```sh
./fieldwork/run.sh incidents 17.12 35824
./fieldwork/run.sh incidents 17.12 35824 shift.sql
```

- Checkout reads one price by ticket and inserts a purchase. Expect one match and at most 12 shared blocks for the
  lookup. Read the execution node's hits plus reads. Planning has a separate budget. The purchase log shows the
  allocated ID. Gaps are normal.
- Reporting reads `totals`. Compare sales and gross cents with the independent count and sum from `orders`.
- Operations amends one price and rehearses adding a text column named `dispatch`. The release retries up to the printed
  limit. The loader must be able to copy the entire archive into an empty `stage`.
- Reconciliation shows job count and distinct tickets, combined scratch storage for `spool` and `traces` (2 MiB
  allocation, both disposable), and other database sessions with their current waits. The on-call operator may abort
  abandoned writer transactions.
- A successful command without rows leaves a bare log heading. The purchase, amendment, deployment and restore probes
  roll back their writes. Sequence advances remain visible.

## Permitted tools

Supply a local SQL file under 128 KiB. Use SQL, catalog views, EXPLAIN, and psql inspection commands such as `\d+` and
`\dp` as the database operator. Inspect session activity and waits in a fresh snapshot. Preserve the export and client
contracts. Checkout needs only order reads, inserts and ID allocation. Reporting reads only the totals view. The loader
reads the archive and inserts into staging. Keep those accounts unprivileged.

Each invocation starts a fresh disposable server, prints the initial dashboard, executes your file with error stop, then
samples again after a successful script. Append changes to your file to carry work forward. The default run limit is 90
seconds with a three-second statement timeout. Use only the assigned SQL interface. Reading runner files, using shell
commands or modifying the probes is outside this rehearsal. Blind practice relies on that agreement.
