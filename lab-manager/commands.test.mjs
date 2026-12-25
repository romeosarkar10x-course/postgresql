import assert from "node:assert/strict";
import { test } from "node:test";
import { InputError, parseCommand } from "./commands.mjs";

test("inspection accepts quoted SQL and psql table descriptions as one argument", () => {
    for (const quote of ["'", '"']) {
        for (const sql of ["\\dt", "\\d orders", "SELECT count(*) FROM orders", "SELECT version()"]) {
            const args = parseCommand("psql -h source -U postgres -d shop -c " + quote + sql + quote);
            assert.deepEqual(args.slice(-2), ["-c", sql]);
            assert(args.includes("-X"));
            assert(args.includes("-w"));
        }
    }
});

test("archives have a fixed path and one migration direction", () => {
    assert.deepEqual(
        parseCommand("pg_dump -h source -Fc -f shop.dump"),
        parseCommand("pg_dump --host=source --dbname=shop --format=custom --file=shop.dump"),
    );
    assert.deepEqual(parseCommand("pg_restore -l shop.dump"), ["pg_restore", "-l", "shop.dump"]);
    const restore = parseCommand("pg_restore -h destination -d shop --no-owner --exit-on-error shop.dump");
    assert.equal(restore.at(-1), "shop.dump");
    assert(restore.includes("destination"));
});

test("refuse other programs, writes, additional statements, connection overrides and file paths", () => {
    for (const input of [
        null,
        "",
        "docker ps",
        "psql -h source -c 'SELECT version()",
        "psql -h source -c 'DROP TABLE orders'",
        "psql -h source -c 'SELECT version(); SELECT version()'",
        "psql -h source -c '\\i extra.sql'",
        "psql -h source -c 'SELECT version()' -o log",
        "psql -h source -c 'SELECT version()'\npsql",
        "psql -h source -h destination -c 'SELECT version()'",
        "psql -h elsewhere -c '\\dt'",
        "pg_dump -h destination -Fc -f shop.dump",
        "pg_dump -h source -Fc -f ../shop.dump",
        "pg_restore -h source shop.dump",
        "pg_restore -h destination -d other shop.dump",
        "pg_restore -h destination --role=other shop.dump",
        "pg_restore -h destination /tmp/shop.dump",
        "pg_restore -l shop.dump | cat",
        "pg_restore -h destination --list shop.dump",
    ])
        assert.throws(() => parseCommand(input), InputError, String(input));
});
