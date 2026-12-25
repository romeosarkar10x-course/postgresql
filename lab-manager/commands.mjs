// Parse a small command language, never a shell. Only approved argv reach the client.
export class InputError extends Error {}

function split(command) {
    if (typeof command !== "string" || !command.trim() || command.length > 2048 || /[\x00-\x08\x0a-\x1f]/.test(command))
        throw new InputError("Enter one command on a single line (up to 2048 characters).");
    const parts = [];
    let word = "",
        quote = "";
    for (const c of command.trim()) {
        if (quote) {
            if (quote === c) quote = "";
            else word += c;
        } else if (c === "'" || c === '"') quote = c;
        else if (/\s/.test(c)) {
            if (word) parts.push(word);
            word = "";
        } else word += c;
    }
    if (quote) throw new InputError("Close the quote around the command argument.");
    if (word) parts.push(word);
    return parts;
}

function inspection(input) {
    const sql = input.trim().replace(/;\s*$/, "").replace(/\s+/g, " ");
    if (/^\\(?:dt|di|ds|d|conninfo)\+?(?: (?:public\.)?(?:customers|orders|order_items))?$/.test(sql)) return sql;
    if (/^show server_version$/i.test(sql) || /^select (?:version|current_database)\(\)$/i.test(sql)) return sql;
    if (
        /^select (?:\*|count\(\*\)|sum\(total\)|id, ?total|id, ?status, ?total) from (?:public\.)?(?:customers|orders|order_items)(?: order by (?:id|order_id|1)(?: (?:asc|desc))?)?(?: limit \d{1,3})?$/i.test(
            sql,
        )
    )
        return sql;
    if (
        /^select status, ?count\(\*\)(?:, ?sum\(total\))? from (?:public\.)?orders group by status order by status$/i.test(
            sql,
        )
    )
        return sql;
    throw new InputError(
        "Use a read-only inspection such as \\dt, \\d orders, SELECT version(), SELECT count(*) FROM orders, or SELECT * FROM orders ORDER BY id.",
    );
}

export function parseCommand(command) {
    const [tool, ...args] = split(command);
    if (!["psql", "pg_dump", "pg_restore"].includes(tool)) throw new InputError("Choose psql, pg_dump or pg_restore.");
    if (args.length === 1 && args[0] === "--version") return [tool, "--version"];
    const params = new Map();
    const flags = new Set();
    const option = {
        "-h": "host",
        "--host": "host",
        "-U": "username",
        "--username": "username",
        "-d": "dbname",
        "--dbname": "dbname",
        "-c": "command",
        "--command": "command",
        "-f": "file",
        "--file": "file",
        "-F": "format",
        "--format": "format",
    };
    const allowed = {
        psql: ["host", "username", "dbname", "command"],
        pg_dump: ["host", "username", "dbname", "file", "format"],
        pg_restore: ["host", "username", "dbname"],
    };
    const switches = {
        psql: ["-X", "--no-psqlrc", "-A", "-t", "-At"],
        pg_dump: ["--no-owner", "-O", "--no-privileges", "-x", "--verbose", "-v"],
        pg_restore: [
            "--no-owner",
            "-O",
            "--no-privileges",
            "-x",
            "--verbose",
            "-v",
            "--list",
            "-l",
            "--clean",
            "-c",
            "--if-exists",
            "--exit-on-error",
            "-e",
            "--single-transaction",
            "-1",
        ],
    };
    for (let i = 0; i < args.length; i++) {
        const arg = args[i];
        if (switches[tool].includes(arg)) {
            flags.add(arg);
            continue;
        }
        if (arg === "shop.dump" && tool === "pg_restore" && i === args.length - 1) {
            flags.add(arg);
            continue;
        }
        const match = /^(--[a-z]+)=(.*)$/.exec(arg) ?? /^(-F)(c)$/.exec(arg);
        const name = Object.hasOwn(option, match?.[1] ?? arg) ? option[match?.[1] ?? arg] : null;
        if (!name || !allowed[tool].includes(name) || params.has(name))
            throw new InputError("Unsupported or repeated option. Use the example syntax and the file shop.dump.");
        const value = match ? match[2] : args[++i];
        if (!value) throw new InputError("Supply a value for --" + name + ".");
        params.set(name, value);
    }
    if ((params.get("username") ?? "postgres") !== "postgres" || (params.get("dbname") ?? "shop") !== "shop")
        throw new InputError("Use the postgres role and the shop database.");
    const host = params.get("host");
    const connection = ["-h", host, "-U", "postgres", "-d", "shop"];
    if (tool === "psql") {
        if (!["source", "destination"].includes(host) || !params.has("command"))
            throw new InputError('Use psql -h source or -h destination with -c "SELECT version()".');
        return [
            tool,
            "-X",
            "-w",
            "-v",
            "ON_ERROR_STOP=1",
            "-P",
            "pager=off",
            ...connection,
            ...flags,
            "-c",
            inspection(params.get("command")),
        ];
    }
    if (tool === "pg_dump") {
        if (host !== "source" || params.get("file") !== "shop.dump" || !["c", "custom"].includes(params.get("format")))
            throw new InputError("Create a custom archive with pg_dump -h source -d shop -Fc -f shop.dump.");
        return [tool, "-w", ...connection, ...flags, "-Fc", "-f", "shop.dump"];
    }
    if (!flags.delete("shop.dump")) throw new InputError("Use shop.dump as the final archive argument.");
    if (flags.has("-l") || flags.has("--list")) {
        if (flags.size !== 1 || params.size) throw new InputError("Inspect the archive with pg_restore -l shop.dump.");
        return [tool, "-l", "shop.dump"];
    }
    if (host !== "destination") throw new InputError("Restore only to destination using -h destination -d shop.");
    return [tool, "-w", ...connection, ...flags, "shop.dump"];
}
