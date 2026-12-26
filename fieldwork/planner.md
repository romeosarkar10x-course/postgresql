# Why did the ticket plan change?

A clerk needs the sum paid on one route. A route index helps while the route is rare. What happens when most tickets use
it? Predict the plans before running the [driver](planner.sh). Use the
[cached images](operations.md#two-server-terminal-labs) from the repository root and submit only trusted SQL. Each
disposable, offline cluster runs your file as postgres.

## Predict and submit

Harbour has 20,000 tickets with IDs starting at one. Both the fee and matching receipt amount equal the ID. In the
uniform fixture route is ID modulo 1,000. In the skewed fixture final digits 0–6 go to route zero, 7–8 go to route one
and the rest cycle through routes 2–999. Zone always equals route.

For each experiment below, write down the expected result, node types and one number that would disprove your
prediction. Repeat the prediction for the original setting after reversing the change. Other experiments use skewed
tickets unless they have their own fixture.

| Experiment | Single change                                               | Question                                                        |
| ---------- | ----------------------------------------------------------- | --------------------------------------------------------------- |
| skew       | Uniform to skewed, rebuilding and analyzing both            | How many receipt probes would a nested loop need on route zero? |
| target     | Route statistics target 1 to 100, analyzing each time       | Which frequency is missing when estimating route one?           |
| joint      | Add a multicolumn most-common-values list and analyze       | What fraction matches route and zone both one?                  |
| prepared   | Force custom then generic for the same route-zero execution | Can the planner use the frequency of zero?                      |
| sort       | work_mem from 16 MB to 64 kB                                | Can all descending fees fit in memory?                          |
| hash       | Same memory change in a separate join of all receipts       | Will one hash batch suffice?                                    |
| pruning    | Disable partition pruning                                   | Which of days 1–100 and 101–200 must be scanned for day 130?    |
| jit        | Enable JIT with its cost threshold fixed at zero            | Will the sum compile expressions?                               |
| geqo       | Lower the genetic optimizer threshold from 12 to 5          | Which search applies to six aliases of a three-row table?       |
| parallel   | Cap parallel workers at zero with two allowed per Gather    | How many planned workers will actually start?                   |

Submit a persistent view `report(trial,phase,kind,estimate,actual,spill,planned,launched)` over
`nodes(trial text,phase text,node jsonb,position int)`. Keep every node including duplicates. Copy trial and phase, then
extract Node Type, Plan Rows and Actual Rows per loop as text and two numbers. Keep decimal precision. Set the boolean
spill flag when Sort Space Type is Disk or Hash Batches exceeds one, false otherwise. Return Workers Planned and Workers
Launched as nullable integers. Missing fields differ from zero.

## Worked harbour run

```sh
cat > harbour-planner.sql << 'SQL'
CREATE VIEW report AS
SELECT trial,phase,node->>'Node Type' AS kind,(node->>'Plan Rows')::int AS estimate,
       (node->>'Actual Rows')::numeric AS actual,
       (node->>'Sort Space Type'='Disk' OR (node->>'Hash Batches')::int>1) IS TRUE AS spill,
       (node->>'Workers Planned')::int AS planned,(node->>'Workers Launched')::int AS launched
FROM nodes;
SQL
./fieldwork/run.sh planner 17.12 harbour harbour-planner.sql
./fieldwork/run.sh planner 18.7 harbour harbour-planner.sql
```

Each phase uses a fresh session. Read the result, settings, JIT details and planning and execution milliseconds, then
the report and extra plan fields. The driver executes each query with EXPLAIN ANALYZE and again for its scalar result.
It checks the view against all accumulated nodes in both directions with EXCEPT ALL. The skew change affects the sum, so
check against the new ID set. All other comparisons preserve their result. Cache warmth and timing vary. These
measurements show plan behavior and cannot establish a speedup.

- **Scan and join.** Twenty qualifying tickets justify a bitmap scan and indexed receipt probes. With 14,000 matches
  expect sequential reads and a hash join. Compare the restored plan to the first.
- **Estimates.** Target one saves the 70% route and spreads the rest over the other values. Raising the target captures
  the 20% route. Other columns keep the analysis sample large enough for this entire table. With both targets high,
  assuming independence gives 800 matches instead of 4,000. The joint list captures the actual pair frequency. Compare
  the heap estimate with the index estimate, which uses only route.
- **Parameters.** The custom plan knows the hot value. Look for a sequential scan. The generic index condition retains
  `$1` and uses an average estimate. These forced modes isolate planning choices. Automatic mode may continue using
  custom plans.
- **Spills.** Look for external merge and temporary writes on Sort. In the separate hash join, multiple batches and
  temporary writes indicate that the build side overflowed. The hash budget also depends on hash_mem_multiplier, held
  fixed here. Both fit at 16 MB.
- **Pruning.** With a constant predicate only the late partition survives planning. Disabling pruning brings the early
  scan back even though it returns zero rows.
- **JIT and join search.** Compare generated function counts and compilation time against the cost of this small sum. At
  a fixed GEQO seed of 0.4, follow the six coin aliases in plan order. Six crosses the lower threshold. The scan order
  changes and returns when the threshold is restored. EXPLAIN shows the resulting tree, with no explicit GEQO marker.
  The 729 combinations still sum to 8,748.
- **Workers.** Low setup and transfer costs and a zero size threshold encourage parallel scanning. Gather requests two
  workers. A zero global cap leaves the leader to scan the entire table alone. Compare the launched count with the
  restored two-worker run.

## Independent depot run

Close the example and write your own view. Run `./fieldwork/run.sh planner 18.7 depot depot.sql` and repeat on 17.12.
Recompute predictions for 24,000 tickets. Save the SQL, release, commands, predictions, logs and a comparison of each
change and reversal. Explain why a correct sum can hide a poor estimate. Check `docker ps -a --filter name=NAME` with
the printed container name for NAME. Expect no container after success or failure. See the
[regression checks](../tests/planner.sh).
