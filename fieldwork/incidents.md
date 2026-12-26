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

## Recovery checks

A nonempty file starts the recovery clock. Finish the SQL intervention within 10 seconds, measured from client launch
through exit. Fixture creation, dashboards, grading and the forced restart are outside that window. Keep scratch storage
within 2 MiB. A clean result requires every check to pass. An unresolved shift exits with failure even if the SQL ran.

- **State and retry.** The grader records the original receipts outside the database. It compares IDs, tickets and
  amounts in both orders and the export, reconciles east jobs and retries a ticket with changed case.
- **Availability and latency.** New sessions must read the correct price, amend, deploy and load the entire archive.
  Meet the printed lock timeout and the 12-block lookup budget. The block limit measures work independent of cache
  warmth. The three-second statement timeout applies throughout.
- **Permissions.** Preserve service role attributes, membership boundaries and effective privileges on the original
  service objects. A broad grant that restores connectivity can still fail.
- **Report, freshness and durability.** The report must match the receipts before and immediately after a committed
  checkout. After an immediate database shutdown and restart, the new purchase, all acknowledged receipts, the archive
  and dispatch jobs must survive. This simulates a server crash within the disposable container.

## Retain a shift and debrief

Capture exploratory logs privately. For a final submission, use a new directory per attempt. The following command
copies the submitted SQL and saves timestamped output, including errors. Keep secrets out of the SQL and logs.

```sh
sh fieldwork/replay-incident.sh 17.12 35824 shift.sql shift-01
```

A pass ends after one run. A graded failure triggers a clean replay of the saved SQL. Only matching dispatch details and
check results unlock the original diagnosis. Compare both logs before opening the debrief. The command returns 1 for a
reproduced failure and 2 for an incomplete or inconsistent attempt. Correct SQL errors before resubmitting. For blind
work, leave the control and maintainer tests to the reviewer.

## Submit a response

For a reviewed shift skip the debrief helper. Use the dashboard and SQL interface above and retain your exploratory
logs. Write simulated updates as events unfold. In a private folder called `response`, put the final `shift.sql`, a
`response.md` with the six level-two headings below and a `prevention.sql`. Keep each file under 128 KiB.

- **`## Triage`** — Timestamp the page, impact, severity and evidence. Record a competing explanation and the probe that
  distinguished it. Include session state and waits before and after intervention.
- **`## Opening update`** — Give affected teams a timestamp, known scope, uncertainty, workaround and next update time.
- **`## Containment`** — Decide what to pause or keep serving, who can authorize it and when to reverse it. Compare a
  second option. Record when and whom you paged or the trigger for escalating if you held off.
- **`## Recovery`** — Link the intervention to before and after measurements, restart results and a go or hold decision.
  State when to back out and how. Distinguish simulated actions from SQL you ran.
- **`## Closing update`** — Give a timestamp, actual impact interval, restored functions, residual risk and follow-up
  owner.
- **`## Postmortem`** — Trace the trigger through contributing conditions to impact. Explain the detection gap and
  assign a due date, owner and deployment or monitoring step for the prevention test.

Write one read-only SQL query returning one boolean, false during the fault and true once repaired. Test a condition
that would catch recurrence on other data. Use the operator session and ordinary inspection privileges. Submit from the
repository root with Python 3.9+ and a fresh output path. Append all other previously seen seeds as arguments.

```sh
python3 fieldwork/submit-incident.py 17.12 35824 response evidence-01
```

The helper copies all three files, grades the repair (`first.log`), then runs the same prevention query on either side
of the repair on a fresh fixture (`regression.sql` and `regression.log`). The combined SQL must also fit under 128 KiB
and finish within 10 seconds. Keep failed attempts. Only complete submissions with both runs green and the expected
false → true transition get a `repeat.txt` containing a fresh release/seed assignment on the same pin with a different
fault. Have the reviewer check it against the learner's history before handing it over. Repeat the full response with
only the brief, dashboards, logs and permitted tools. Withhold feedback, previous files, controls and debriefs until
both submissions are sealed.

## Human review

Score each row separately for each shift. Give 2 for the evidence described, 1 for a defensible but incomplete answer
and 0 for missing, contradicted or unsafe work. Record the reviewer, date, release, seed, assistance and a log or
response reference per score. Require 2 in every row on both shifts for an independent pass. Record a fresh attempt for
any shortfall. The helper checks structure and execution only.

| Review area   | Evidence for full credit                                                                                                                              |
| ------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| Triage        | Timeline and fresh observations support the severity and rule out the alternative.                                                                    |
| Tradeoffs     | Compares customer impact, write safety and reversibility of both options and justifies the containment window.                                        |
| Escalation    | A named role can act on a specific risk threshold. Timing or deferral follows the evidence and authority limits.                                      |
| Recovery      | SQL and restart probes support the release decision, all budgets and a feasible rollback.                                                             |
| Communication | Both updates match the timeline, explain impact plainly and account for the promised follow-up.                                                       |
| Prevention    | The causal account explains every symptom. The assigned test detects the underlying risk without relying on seed values or an incidental side effect. |
