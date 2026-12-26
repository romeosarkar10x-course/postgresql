# Keep the turnstiles open

A transit operator is introducing mobile tickets. You own a live PostgreSQL deployment for one shift. Make the audit
lookup faster, introduce the new writer alongside the desk clients, restore service when the scanners stop recording
fares and roll the release back at the operator's request. Preserve every paid journey. Stop before the worked example
for an independent attempt.

## Service handoff

The [application](capstone.cjs) has three persistent scanner connections and a reporting connection. Its
[initial database](capstone.sh) holds two million historical taps. Each gate charges a fixed fare in cents. Ticket
numbers are unique. Gates run from 1 to 10,000 and fares from 1 to 500. The desk records
`taps(ticket integer, gate integer, fare integer)`. The mobile build adds a fourth field `channel` set to `app`.
Historical and desk purchases must read as `desk`. Require a non-null channel and reject any other value. Preserve the
original ticket, gate and fare constraints and keep the tables logged.

The desk stays open on terminal 0. Terminals 1 and 2 read the single Boolean in `rollout(mobile)` before each new
request. Switch them to the mobile build once the schema supports both writers. A pending request keeps its original
payload across retries. Rollback must route **all three** to the desk code while preserving mobile receipts and a safe
path to redeploy. The `scanner` role starts with SELECT on both tables and INSERT on taps. Restore just that access.

The auditor requests five historical receipts from one gate, ranking the highest fares first and breaking ties by newest
ticket. Check the plan, buffers and measured times for the same twelve gates before and after your fix and after
rollback.

```sql
SELECT ticket, fare FROM taps
WHERE gate = $1 AND ticket <= 2000000
ORDER BY fare DESC, ticket DESC LIMIT 5;
```

Agree to these service targets before starting.

- Zero missing, duplicate, invented or altered receipts. Every accepted request must survive an immediate restart.
- Lookup p95 below 50 ms and below half the measured baseline after repair and rollback. The nearest rank over twelve
  observations is the slowest one. Run without competing benchmarks.
- At least 30 recorded writes per second across all terminals, with every terminal contributing, in each 350 ms
  baseline, mixed, restored and rolled-back window. Keep clients running during DDL and routing changes.
- Restore acknowledged writes on all three terminals within 3 seconds of starting the injected outage. Only the failed
  access check is retried. A later crash restart after draining clients tests durability separately.

## Take the shift

Use the [Node service prerequisites](service.md) on Linux amd64. Install dependencies with
`pnpm install --frozen-lockfile`, cache the two pinned Docker images and allow space in /tmp for a plain executable copy
of Node. Only run trusted SQL. Each invocation gets a new private socket and cluster under the
[offline limits](offline.sh), with two CPUs, 1280 MiB memory, 1 GiB temporary storage and a 90 second deadline. The
runner removes its container, database and scratch files on exit. Rerun the command to reset.

Record your prediction about the slow plan, DDL blocking, old writes and possible data loss. Submit one file under 128
KiB with the four markers below in order. Each section runs as one query string in a fresh `deploy` session as table
owner with 500 ms lock and 10 s statement timeouts. The runner injects the outage after observing the mixed clients.
Read the SQLSTATE and logs from your first failure, revise your plan and replay the same seed. Use `SELECT 1;` for any
undecided step. A file with four such statements gives you the baseline and fails the lookup target. The seed from 1
through 999999 changes gates, fares and terminal pacing. Scheduling and receipt counts vary.

```sh
cat > shift.sql << 'SQL'
-- fix
SELECT 1;
-- migrate
SELECT 1;
-- recover
SELECT 1;
-- rollback
SELECT 1;
SQL
./fieldwork/run.sh capstone 17.12 271 shift.sql > first.log 2>&1
# Save each revision and its log. Inspect before changing the next step.
grep -E '"event":"(plan|lookup|writes|denied|recovery)"|Error' first.log
./fieldwork/run.sh capstone 17.12 271 shift.sql > replay.log 2>&1
```

Save the exact command, file, exit status and complete combined log even on failure. Keep the container name and confirm
`docker ps -a --filter name=NAME` returns no matching container. The log gives the release, seed, client period, plans,
elapsed milliseconds, deployment SQL, requests before dispatch, acknowledgments after commit, denials, recovery and
recovered rows. Compare the ledger by ticket, including the denied requests. Explain the observed speedup, why each
generation can still write, which rights were restored and what makes a later retry safe. Explain how a failed
deployment could look healthy while destroying receipts. Record any help used. The scripted checks produce evidence
only. Independent review remains separate.

## Read the grade

The [grader](grade-capstone.cjs) runs in a fresh process after immediate restart. The application appends client events
to a file outside PostgreSQL before printing them. Keep stdout because the file disappears with the cluster. The grader
checks all two million historical tickets against the seed and matches every additional row to exactly one request and
one acknowledgment, including the original payload after a denial. Replaying a ticket must fail with 23505. It checks
logged tables, ownership and the original table grants with no column grants or grant options. Within a transaction as
scanner it reads the rollback flag, tries both writers, checks the desk default and rejects nulls, out-of-range fields
and an unknown channel. It rolls the probes back.

Find the final `grade` event and the verification line. Missing evidence or a nonzero exit leaves the run incomplete.
Check the p95 values in milliseconds against the twelve raw times in each lookup. Recalculate writes per second from
requests starting strictly after each window's start and acknowledged by its end. Divide by the actual duration in
seconds. Trace the denied ticket for each terminal to its acknowledgment. Downtime in milliseconds runs from the start
of revocation to the last of those acknowledgments. Reconcile a mobile ticket by hand through the crash dump. These
short windows measure this fixture. They cannot predict peak production capacity.

## Reviewer rubric

Require two clean runs with the submitted SQL. Assign the second seed privately after the first run. Change both the
seed modulo 10,000 and its remainder modulo 15 so gates and pacing change. Use the other pin and a new invocation,
verify cleanup between runs and capture a fresh baseline. Supply only the service handoff, targets and blank file for
the blind attempt. Withhold the worked answer and tests. Keep each command, SQL revision, full log, status, resource
limits, cleanup proof and assistance record together. Compare the two workloads and account for changes in latency,
recovery and receipt count. A missed service target or failed database check requires repair and a fresh repeat.

Score each item 0 for missing or unsafe work, 1 for a plausible but incomplete answer and 2 for demonstrated work.
Record the reviewer, date, log lines and reason for each score. Require 2 on every item and both clean grades before
recommending readiness. Record hints and rehearsals separately. Keep this decision outside manual coverage.

- **Diagnosis.** Predict the bottleneck and outage cause, then use plan nodes, buffers, measured times and the denied
  operation to test those claims. Explain an alternative and the cost of the fix for writes.
- **Runbook.** Give another operator executable deployment, verification, stop and rollback steps. Identify lock risks,
  retry boundaries and how to avoid losing an in-flight mobile sale.
- **Evidence.** Show both complete records, independently check the metrics and receipts above, and explain any failed
  attempt. Distinguish a denied insert from a lost acknowledgment and explain what the crash test covers.
- **Handoff.** Report the timeline, affected clients, remaining schema and grants, residual risks, next owner and a
  concrete trigger for escalation or redeployment. Have the next operator locate the evidence and explain how to resume.

<details>
<summary>Worked shift and a failure to reproduce</summary>

```sh
cat > worked.sql << 'SQL'
-- fix
CREATE INDEX CONCURRENTLY recent ON taps(gate, fare DESC, ticket DESC);
-- migrate
ALTER TABLE taps ADD COLUMN channel text NOT NULL DEFAULT 'desk' CHECK(channel IN ('desk','app'));
UPDATE rollout SET mobile=true;
-- recover
GRANT INSERT ON taps TO scanner;
-- rollback
UPDATE rollout SET mobile=false;
SQL
./fieldwork/run.sh capstone 18.7 899 worked.sql > worked.log 2>&1
sed 's/GRANT INSERT/GRANT SELECT/' worked.sql > incomplete.sql
./fieldwork/run.sh capstone 18.7 899 incomplete.sql > failed.log 2>&1
```

The gate prefix narrows the scan and the remaining keys supply the ranking. The concurrent build leaves desk traffic
running. The constant default covers old rows and future desk writes. Validating the check can still hold up writers, so
inspect the gap between acknowledgments around migration. The injected revocation denies inserts. Restoring SELECT alone
leaves three outstanding requests and misses the deadline. Restore INSERT and watch the same tickets commit. Retain the
expanded schema after switching back so previously issued mobile receipts remain distinguishable.

</details>
