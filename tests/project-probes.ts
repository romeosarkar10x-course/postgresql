import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

type Probe = {
    reference: string;
    alternative: string;
    mistake: string;
    failure: string;
    retest?: { mistake: string; failure: string };
};

const bank = (serialize: string, request = "request_id") => `
CREATE TABLE accounts(id int PRIMARY KEY, balance int NOT NULL CHECK (balance >= 0));
CREATE TABLE postings(token text, account_id int REFERENCES accounts, delta int, PRIMARY KEY(token,account_id));
CREATE PROCEDURE transfer(request_id text, src int, dst int, amount int) LANGUAGE plpgsql AS $$
BEGIN
    IF amount <= 0 OR src = dst THEN RAISE EXCEPTION 'invalid transfer'; END IF;
    ${serialize}
    IF EXISTS (SELECT FROM postings WHERE token = ${request}) THEN
        IF NOT EXISTS (SELECT FROM postings WHERE token = ${request} AND account_id = src AND delta = -amount)
        OR NOT EXISTS (SELECT FROM postings WHERE token = ${request} AND account_id = dst AND delta = amount)
        THEN RAISE EXCEPTION 'request changed'; END IF;
        RETURN;
    END IF;
    PERFORM id FROM accounts WHERE id IN (src,dst) ORDER BY id FOR UPDATE;
    UPDATE accounts SET balance = balance - amount WHERE id = src;
    UPDATE accounts SET balance = balance + amount WHERE id = dst;
    INSERT INTO postings VALUES (${request},src,-amount),(${request},dst,amount);
END $$;
`;

const tickets = (condition: string) => `
CREATE TABLE holds(seat text PRIMARY KEY, buyer text, starts int);
CREATE PROCEDURE reserve(text,text,int) LANGUAGE sql AS $$
    INSERT INTO holds VALUES ($1,$2,$3)
    ON CONFLICT(seat) DO UPDATE SET buyer = excluded.buyer, starts = excluded.starts
    WHERE ${condition};
$$;
`;

const analytics = (frame: string) => `
CREATE VIEW cohorts AS
WITH months AS (SELECT DISTINCT buyer,date_trunc('month',day)::date AS month FROM visits),
     joined AS (SELECT buyer,min(month) AS month FROM months GROUP BY buyer)
SELECT j.month,count(*) AS buyers,count(m.buyer) AS retained
FROM joined j LEFT JOIN months m ON j.buyer=m.buyer AND m.month=j.month+interval '1 month'
GROUP BY j.month;
CREATE VIEW rolling AS
SELECT day,${frame} AS coins FROM visits v GROUP BY day;
`;

const tenants = (actor: string) => `
CREATE TABLE notes(id int PRIMARY KEY, tenant text, body text);
CREATE TABLE audit(id int, actor text);
GRANT SELECT,INSERT,UPDATE ON notes TO red,blue;
ALTER TABLE notes ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON notes USING (tenant=current_user);
CREATE FUNCTION record_update() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,pg_temp AS $$
BEGIN
    INSERT INTO lab.audit VALUES (NEW.id,${actor});
    RETURN NEW;
END $$;
CREATE TRIGGER log_update AFTER UPDATE ON notes FOR EACH ROW EXECUTE FUNCTION record_update();
`;

const events = (conflict: string, day = "$2", cutoff = "<") => `
CREATE TABLE events(id int,day date,coins int,PRIMARY KEY(id,day)) PARTITION BY RANGE(day);
CREATE TABLE jan PARTITION OF events FOR VALUES FROM ('2025-01-01') TO ('2025-02-01');
CREATE TABLE feb PARTITION OF events FOR VALUES FROM ('2025-02-01') TO ('2025-03-01');
CREATE PROCEDURE ingest(int,date,int) LANGUAGE sql AS $$
    INSERT INTO events VALUES ($1,${day},$3) ON CONFLICT(id,day) ${conflict};
$$;
CREATE PROCEDURE expire(date) LANGUAGE sql AS $$ DELETE FROM events WHERE day ${cutoff} $1 $$;
`;

const lockToken = "PERFORM pg_advisory_xact_lock(hashtext(request_id));";
const index = "CREATE INDEX urgent ON dispatch(id) WHERE lane=2 AND NOT done;";
export const projectProbes: Record<string, Probe> = {
    bank: {
        reference: bank(lockToken),
        alternative: bank("LOCK TABLE postings IN SHARE ROW EXCLUSIVE MODE;"),
        mistake: bank(lockToken, "hashtext(request_id)::text"),
        failure: "SELECT token,account_id,delta FROM postings ORDER BY 1,2 expected a|1|-40",
    },
    tickets: {
        reference: tickets("holds.starts + 10 <= excluded.starts"),
        alternative: tickets("excluded.starts - holds.starts >= 10"),
        mistake: tickets("holds.starts < excluded.starts"),
        failure: "SELECT buyer FROM holds WHERE seat='A1' expected Kim, received Ari",
        retest: {
            mistake: tickets("holds.starts + 10 < excluded.starts"),
            failure: "SELECT buyer FROM holds WHERE seat='A1' expected Jo, received Ari",
        },
    },
    analytics: {
        reference: analytics(
            "sum(sum(coins)) OVER (ORDER BY day RANGE BETWEEN interval '6 days' PRECEDING AND CURRENT ROW)",
        ),
        alternative: analytics("(SELECT sum(coins) FROM visits x WHERE x.day BETWEEN v.day-6 AND v.day)"),
        mistake: analytics("sum(coins)"),
        failure: "2025-02-01|5\n2025-02-02|11",
        retest: {
            mistake: analytics("sum(sum(coins)) OVER (ORDER BY day ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)"),
            failure: "2025-03-02|20, received 2025-03-01|42\n2025-03-02|48",
        },
    },
    tenants: {
        reference: tenants("session_user"),
        alternative: tenants("current_setting('session_authorization')"),
        mistake: tenants("current_user"),
        failure: "2|blue, received 1|builder\n2|builder",
    },
    events: {
        reference: events("DO NOTHING"),
        alternative: events("DO UPDATE SET coins=excluded.coins WHERE events.coins IS DISTINCT FROM excluded.coins"),
        mistake: events("DO NOTHING", "$2 + 1"),
        failure: "2025-02-01|9, received 1|2025-01-02|7",
        retest: {
            mistake: events("DO NOTHING", "$2", "<="),
            failure: "SELECT id,coins FROM events expected 2|9, received",
        },
    },
    incident: {
        reference: index,
        alternative: "CREATE INDEX pending ON dispatch(lane,done,id DESC);",
        mistake: index + " UPDATE dispatch SET done=true WHERE lane=1;",
        failure: "SELECT count(*) FROM dispatch WHERE id BETWEEN 1 AND",
    },
};

function check(id: string, round: string, file: string, answer: string, failure?: string) {
    writeFileSync(file, answer, { mode: 0o644 });
    const name = "ledger-project-" + randomUUID();
    const result = spawnSync(
        "docker",
        [
            "run",
            "--rm",
            "--name",
            name,
            "--network",
            "none",
            "--user",
            "postgres",
            "--memory",
            "512m",
            "--cpus",
            "2",
            "-v",
            resolve("fieldwork") + ":/fieldwork:ro",
            "-v",
            file + ":/answer.sql:ro",
            "postgres:17",
            "timeout",
            "90",
            "sh",
            "/fieldwork/projects/assess.sh",
            id,
            round,
        ],
        { encoding: "utf8" },
    );
    if (result.error) throw result.error;
    const output = result.stdout + result.stderr;
    assert.equal(
        execFileSync("docker", ["ps", "-aq", "--filter", "name=^/" + name + "$"], { encoding: "utf8" }).trim(),
        "",
        name,
    );
    assert.equal(result.status, failure ? 1 : 0, output);
    if (failure) assert(output.includes(failure), output);
}

if (import.meta.main) {
    const dir = mkdtempSync(join(tmpdir(), "ledger-projects-"));
    try {
        const file = join(dir, "answer.sql");
        for (const [id, p] of Object.entries(projectProbes)) {
            for (const round of ["first", "retest"]) {
                console.log(id, round);
                check(id, round, file, p.reference);
                check(id, round, file, p.alternative);
                check(id, round, file, p.mistake, p.failure);
                if (p.retest)
                    check(id, round, file, p.retest.mistake, round === "retest" ? p.retest.failure : undefined);
                check(id, round, file, p.reference);
                console.log("Verified acceptance, rejection, cleanup and repeat");
            }
        }
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
}
