const assert = require("node:assert/strict");
const { Client } = require("pg");
const [, , version, policy] = process.argv;
const connect = async () => {
    const client = new Client({ user: "clerk" });
    await client.connect();
    assert.equal((await client.query("SHOW server_version_num")).rows[0].server_version_num, version);
    return client;
};
async function run() {
    const client = await connect();
    const modern = version === "180007";
    const lookup =
        "SELECT a.id, b.units, a.total, a.units*a.price AS computed" +
        (modern ? ", a.live" : "") +
        " FROM stock a JOIN stock b ON a.id=b.id WHERE a.id=$1";
    const plan = (
        await client.query(
            "EXPLAIN (ANALYZE, BUFFERS, TIMING OFF, FORMAT JSON) " +
                "SELECT a.id,b.units FROM stock a JOIN stock b ON a.id=b.id WHERE a.id BETWEEN 1 AND $1",
            [5],
        )
    ).rows[0]["QUERY PLAN"][0].Plan;
    console.log(
        "plan",
        version,
        plan["Node Type"],
        "estimated",
        plan["Plan Rows"],
        "actual",
        plan["Actual Rows"],
        "hits",
        plan["Shared Hit Blocks"],
        "reads",
        plan["Shared Read Blocks"],
    );
    assert.equal(plan["Actual Rows"], 5);
    assert.equal(plan["Node Type"], modern ? "Index Scan" : "Nested Loop");
    async function read(connection, units) {
        const value = String(9007199254740993n * BigInt(units));
        const result = await connection.query({ name: "lookup", text: lookup, values: [1] });
        assert.deepEqual(result.rows, [
            { id: 1, units, total: value, computed: value, ...(modern ? { live: value } : {}) },
        ]);
    }
    await read(client, 10);
    const code = modern ? "23001" : "23503";
    await assert.rejects(client.query("DELETE FROM stock WHERE id=$1", [1]), { code, constraint: "sales_item_fkey" });
    console.log(
        "read=" +
            version +
            " restrict=" +
            code +
            " generated=" +
            (modern ? "stored,expression,virtual" : "stored,expression"),
    );
    await client.query("BEGIN");
    const write = client.query("UPDATE stock SET units=units-1 WHERE id=$1 RETURNING units", [1]);
    if (policy === "deny") {
        await assert.rejects(write, { code: "42501" });
        console.log("Promotion blocked 42501");
    } else {
        assert.deepEqual((await write).rows, [{ units: 9 }]);
        await read(client, 9);
    }
    await client.query(policy === "fallback" ? "COMMIT" : "ROLLBACK");
    await client.end();
    const fresh = await connect();
    const units = policy === "fallback" ? 9 : 10;
    await read(fresh, units);
    await fresh.end();
    console.log("fresh=" + version + " policy=" + policy + " units=" + units);
}
run().catch((error) => {
    console.error(error);
    process.exit(1);
});
