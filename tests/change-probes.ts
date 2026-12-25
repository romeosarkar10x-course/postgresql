import assert from "node:assert/strict";
import type { Quest } from "../shared/contracts.ts";

// Require a specific observed difference. Syntax errors and unrelated rejections
// must fail the suite even when the mistaken SQL is rejected.
const stock = /^Visible fixture • Check stock in key order/;
const hiddenStock = /^Hidden fixture • Check stock in key order/;
const staging = /^Visible fixture • Check staging in key order/;
const hiddenStaging = /^Hidden fixture • Check staging in key order/;
const receipt = /^Visible fixture • Check the RETURNING/;
type Probe = [reference: string, alternative: string, mistake: string, reason: RegExp];

export const changeProbes: Record<string, Probe> = {
    "stock-floor": [
        "UPDATE stock SET units=0 WHERE units<0; ALTER TABLE stock ADD CHECK(units>=0)",
        "UPDATE stock SET units=greatest(units,0); ALTER TABLE stock ADD CONSTRAINT floor CHECK (0<=units)",
        "UPDATE stock SET units=0 WHERE units<0; ALTER TABLE stock ADD CHECK(units>=-5)",
        /^Add and validate a CHECK rejecting even -1/,
    ],
    "bin-design": ["slot>0", "slot>=1", "slot<>0", /^Reject nonpositive slots/],
    "stock-import": [
        "DISTINCT ON(id) id,units FROM staging ORDER BY id,revision DESC",
        "id,units FROM staging WHERE (id,revision) IN (SELECT id,max(revision) FROM staging GROUP BY id)",
        "id,max(units) FROM staging GROUP BY id",
        /^Keep untouched bins and apply only the latest version/,
    ],
    "missing-balances": [
        "SELECT DISTINCT id,0 FROM staging ON CONFLICT DO NOTHING",
        "SELECT id,0 FROM staging GROUP BY id EXCEPT SELECT id,0 FROM stock",
        "SELECT id,min(units) FROM staging GROUP BY id ON CONFLICT DO NOTHING",
        stock,
    ],
    "debt-receipts": [
        "-units WHERE units<0 RETURNING id,units",
        "abs(units) WHERE units<0 RETURNING id,units",
        "-units WHERE units<0 RETURNING id,-units AS units",
        receipt,
    ],
    "clear-dormant": [
        "units=0 AND NOT EXISTS(SELECT FROM staging t WHERE t.id=s.id)",
        "units=0 AND id NOT IN (SELECT id FROM staging)",
        "units=0",
        hiddenStock,
    ],
    "revision-prune": [
        "USING staging b WHERE a.id=b.id AND a.revision<b.revision",
        "WHERE revision<(SELECT max(revision) FROM staging b WHERE b.id=a.id)",
        "USING staging b WHERE a.id=b.id AND a.revision<b.revision AND b.revision=a.revision+1",
        staging,
    ],
    "opening-count": [
        "SELECT DISTINCT ON(id) id,units FROM staging ORDER BY id,revision",
        "SELECT id,units FROM staging WHERE (id,revision) IN (SELECT id,min(revision) FROM staging GROUP BY id)",
        "SELECT id,min(units) AS units FROM staging GROUP BY id",
        hiddenStock,
    ],
    "delta-shipment": ["sum(units)", "sum(greatest(units,0))+sum(least(units,0))", "sum(abs(units))", hiddenStock],
    "newest-only": [
        "DISTINCT ON(id) id,units FROM staging ORDER BY id,revision DESC",
        "id,units FROM staging a WHERE NOT EXISTS(SELECT FROM staging b WHERE b.id=a.id AND b.revision>a.revision)",
        "DISTINCT ON(id) id,units FROM staging ORDER BY id,revision",
        hiddenStock,
    ],
    "raise-records": [
        "greatest(stock.units,excluded.units)",
        "excluded.units WHERE excluded.units>stock.units",
        "excluded.units",
        hiddenStock,
    ],
    "consume-queue": [
        "USING stock s WHERE t.id=s.id",
        "WHERE id IN (SELECT id FROM stock)",
        "WHERE id IN (SELECT id FROM stock) AND (id,revision) IN (SELECT id,max(revision) FROM staging GROUP BY id)",
        staging,
    ],
    "restock-transfer": [
        "AND EXISTS(SELECT FROM stock WHERE id=2 AND units>=3) AND EXISTS(SELECT FROM stock WHERE id=3)",
        "AND (SELECT units FROM stock WHERE id=2)>=3 AND 3 IN (SELECT id FROM stock)",
        "AND EXISTS(SELECT FROM stock WHERE id=3)",
        hiddenStock,
    ],
    "rebase-queue": [
        "UPDATE staging SET revision=revision+1000",
        "WITH original AS (DELETE FROM staging RETURNING *) INSERT INTO staging SELECT id,revision+1000,units FROM original",
        "UPDATE staging SET revision=revision+999",
        staging,
    ],
    "audit-snapshot": [
        "coalesce(max(t.revision),0)+1",
        "coalesce(max(t.revision)+1,1)",
        "(SELECT max(revision)+1 FROM staging)",
        staging,
    ],
    "replace-manifest": [
        "DELETE FROM staging; INSERT INTO staging SELECT id,1,units FROM stock",
        "DELETE FROM staging; INSERT INTO staging(id,units,revision) SELECT id,units,1 FROM stock",
        "DELETE FROM staging WHERE id IN (SELECT id FROM stock); INSERT INTO staging SELECT id,1,units FROM stock",
        staging,
    ],
    "archive-debt": [
        "WITH moved AS (DELETE FROM stock WHERE units<0 RETURNING id,units) INSERT INTO staging SELECT id,0,units FROM moved",
        "INSERT INTO staging SELECT id,0,units FROM stock WHERE units<0; DELETE FROM stock WHERE units<0",
        "INSERT INTO staging SELECT id,0,abs(units) FROM stock WHERE units<0; DELETE FROM stock WHERE units<0",
        staging,
    ],
    "split-bins": [
        "id<1000 AND units>8",
        "units>8 AND id NOT IN (SELECT id+1000 FROM stock WHERE id<1000)",
        "units>8",
        hiddenStock,
    ],
    "stock-swap": [
        "t.units FROM stock t WHERE s.id IN (1,2) AND t.id=3-s.id",
        "(SELECT units FROM stock t WHERE t.id=CASE s.id WHEN 1 THEN 2 ELSE 1 END) WHERE id IN (1,2)",
        "(SELECT units FROM stock WHERE id=2) WHERE id=1; UPDATE stock SET units=(SELECT units FROM stock WHERE id=1) WHERE id=2",
        stock,
    ],
    "revision-diff": ["t.units-s.units", "-(s.units-t.units)", "s.units-t.units", staging],
    "orphan-purge": [
        "NOT EXISTS(SELECT FROM stock s WHERE s.id=t.id) RETURNING id,revision,units",
        "id NOT IN (SELECT id FROM stock) RETURNING t.*",
        "id NOT IN (SELECT id FROM stock) RETURNING id,units AS revision,revision AS units",
        receipt,
    ],
    "merge-retire": [
        "WHEN MATCHED AND t.units=0 THEN DELETE",
        "WHEN MATCHED AND t.units<0 THEN DO NOTHING WHEN MATCHED AND t.units<=0 THEN DELETE",
        "WHEN MATCHED AND t.units<=0 THEN DELETE",
        hiddenStock,
    ],
    "authoritative-stock": [
        "WHEN NOT MATCHED BY SOURCE THEN DELETE",
        "; DELETE FROM stock WHERE id NOT IN (SELECT id FROM staging)",
        "",
        stock,
    ],
    "stage-trim": [
        "greatest(s.units-2,least(s.units+2,t.units))",
        "least(s.units+2,greatest(s.units-2,t.units))",
        "least(s.units+2,t.units)",
        staging,
    ],
    "smallest-debt": [
        "ORDER BY units,id LIMIT 1",
        "ORDER BY units,id FETCH FIRST ROW ONLY",
        "ORDER BY units,id DESC LIMIT 1",
        hiddenStock,
    ],
    "reduce-backlog": [
        "(id,revision) IN (SELECT id,min(revision) FROM staging GROUP BY id)",
        "NOT EXISTS(SELECT FROM staging b WHERE b.id=staging.id AND b.revision<staging.revision)",
        "revision=1",
        hiddenStaging,
    ],
    "bin-ranks": [
        "row_number() OVER(ORDER BY units DESC,id)",
        "rank() OVER(ORDER BY units DESC,id)",
        "rank() OVER(ORDER BY units DESC)",
        hiddenStaging,
    ],
    "equalize-bins": [
        "floor(avg(units)) FROM stock WHERE units>=0",
        "sum(units)/count(*) FROM stock WHERE units>=0",
        "floor(avg(units)) FROM stock",
        stock,
    ],
    "replay-credit": [
        "WITH posted AS (INSERT INTO staging VALUES(2,0,4) ON CONFLICT DO NOTHING RETURNING id,units) UPDATE stock s SET units=s.units+p.units FROM posted p WHERE s.id=p.id",
        "UPDATE stock SET units=units+4 WHERE id=2 AND NOT EXISTS(SELECT FROM staging WHERE id=2 AND revision=0); INSERT INTO staging VALUES(2,0,4) ON CONFLICT DO NOTHING",
        "INSERT INTO staging VALUES(2,0,4) ON CONFLICT DO NOTHING; UPDATE stock SET units=units+4 WHERE id=2",
        stock,
    ],
    "cancel-pairs": [
        "count(*)<=2 AND sum(units)=0",
        "count(*) IN (1,2) AND sum(units)=0",
        "sum(units)=0",
        hiddenStaging,
    ],
    "prioritize-load": [
        "ORDER BY units DESC,id LIMIT 1",
        "ORDER BY units DESC,id FETCH FIRST ROW ONLY",
        "ORDER BY units DESC,id DESC LIMIT 1",
        hiddenStock,
    ],
};

export function changeAnswers(q: Quest) {
    const probe = changeProbes[q.id];
    assert(probe, q.id + " needs change probes");
    const [reference, alternative, mistake, reason] = probe;
    assert(reference && q.solution.includes(reference), q.id + " reference has changed");
    return {
        alternative: q.solution.replace(reference, () => alternative),
        mistake: q.solution.replace(reference, () => mistake),
        reason,
    };
}
