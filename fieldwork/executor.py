"""Compare submitted call-count predictions with two live single-user traces."""
from pathlib import Path
import re
import subprocess
import sys

release, site, prefix = sys.argv[1:]
cases = {"desk": [(100, 3, 0), (163, 5, 2)], "depot": [(250, 8, 6), (391, 4, 13)]}
commands = Path(__file__).with_suffix(".gdb")
model = {}
for line in Path("model").read_text().splitlines():
    name, *terms = line.split() or [""]
    if name in model or len(terms) != 4:
        sys.exit("Expected four predictions per distinct plan")
    model[name] = [term.split("+") for term in terms]
if set(model) != {"plain", "ordered", "indexed"}:
    sys.exit("Expected plain, ordered and indexed")


def check(ok, message):
    if not ok:
        sys.exit(message)


def trace(n, k, skip):
    query = "SELECT id, total FROM receipts"
    ordered = query + " ORDER BY total DESC, id"

    def explain(statement):
        return f"EXPLAIN (ANALYZE, TIMING OFF, COSTS OFF) {statement} LIMIT {k} OFFSET {skip};"

    sql = f"""CREATE TABLE receipts AS SELECT i id, i*7919%10007 total FROM generate_series(1,{n}) i;
ANALYZE receipts;
{explain(query)}
{explain(ordered)}
CREATE INDEX rank_idx ON receipts(total DESC,id);
SET enable_seqscan=off;
{explain(ordered)}
DROP TABLE receipts;
"""
    print(sql, flush=True)
    Path("query").write_text(sql)
    run = subprocess.run(["gdb", "-nx", "-batch", "-iex", "maintenance set worker-threads 2",
                          "-iex", "set auto-load off", "-iex", "set debuginfod enabled off",
                          "-x", str(commands), "-ex", "run --single -D data postgres < query",
                          prefix + "/bin/postgres"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    out = run.stdout
    print(out, flush=True)
    run.check_returncode()
    check("exited normally" in out and "ERROR:" not in out, "Incomplete backend run")
    counts = re.findall(r"COUNTERS (\d+) (\d+) (\d+) (\d+)", out)
    check(len(counts) == 3 and out.count("= LIMIT_WINDOWEND") == 3, "Missing LIMIT_WINDOWEND")
    scan = "ExecScan" if release == "17.12" else "ExecScanExtended"
    stacks = re.findall(r"#0  SeqNext .*?(?=\n\$\d+ =|\n#0 )", out, re.S)
    check(len(stacks) == 2, "Missing scan stack")
    for stack, sorted_input in zip(stacks, (False, True)):
        frames = re.findall(r" in (\w+) \(", stack)
        chain = [scan, "ExecSeqScan", "ExecSort", "ExecLimit"]
        expected = chain if sorted_input else [scan, "ExecSeqScan", "ExecLimit"]
        check([f for f in frames if f in chain] == expected, "Unexpected scan callers")
    check(out.count("#0  tuplesort_performsort ") == 1, "Missing sort boundary")
    check(out.count("Sort Method: top-N heapsort") == 1, "Expected a bounded sort")
    rows = re.findall(r'QUERY PLAN = "(?: +-> +)?(.+?) \(actual rows=(\d+)(?:\.0+)? loops=1\)"', out)
    limit = ("Limit", str(k))
    demand = str(k + skip)
    check(rows == [limit, ("Seq Scan on receipts", demand),
                   limit, ("Sort", demand), ("Seq Scan on receipts", str(n)),
                   limit, ("Index Only Scan using rank_idx on receipts", demand)], "Unexpected plan rows")
    values = {"n": n, "k": k, "s": skip, "0": 0, "1": 1}
    for name, observed in zip(("plain", "ordered", "indexed"), counts):
        terms = model[name]
        check(all(t in values for expr in terms for t in expr), "Unknown prediction term")
        predicted = [sum(values[t] for t in expr) for expr in terms]
        check(predicted == list(map(int, observed)), f"{name} prediction failed: {predicted} vs {observed}")


for case in cases[site]:
    trace(*case)
print(f"Verified {release} {site} executor.")
