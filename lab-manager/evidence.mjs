import { randomUUID } from "node:crypto";

// Map validated argument vectors to fixed labels. Never include SQL, CLI input,
// server messages, Docker details or command output in the downloadable report.
function commandLabel(args) {
    const tool = args[0];
    if (args[1] === "--version") return tool + " --version";
    if (tool === "psql") {
        const host = args[args.indexOf("-h") + 1] === "source" ? "source" : "destination";
        const sql = args.at(-1);
        const operation = sql.startsWith("\\")
            ? "catalog inspection"
            : /version/i.test(sql)
              ? "server version"
              : /count\(|sum\(/i.test(sql)
                ? "aggregate inspection"
                : "read-only query";
        return "psql -h " + host + " -d shop (" + operation + ")";
    }
    if (tool === "pg_dump") return "pg_dump -h source -d shop -Fc -f shop.dump";
    if (args[1] === "-l") return "pg_restore -l shop.dump";
    const options = [
        ["--clean", "-c"],
        ["--if-exists"],
        ["--no-owner", "-O"],
        ["--no-privileges", "-x"],
        ["--exit-on-error", "-e"],
        ["--single-transaction", "-1"],
    ]
        .filter((names) => names.some((name) => args.includes(name)))
        .map((names) => names[0]);
    return ["pg_restore -h destination -d shop", ...options, "shop.dump"].join(" ");
}

export class Report {
    #start = performance.now();
    #duration;
    #events = [];
    #verified = false;
    #cleaned = false;
    #meta;
    constructor(retest, sourceVersion, destinationVersion, rows) {
        this.#meta = {
            attempt: randomUUID(),
            retest,
            sourceVersion,
            destinationVersion,
            rows,
            startedAt: new Date().toISOString(),
        };
        this.record(retest ? "Independent retest" : "Guided migration", "Source seeded and write freeze started");
    }
    record(action, outcome) {
        // Keep the initial context and most recent activity.
        if (this.#events.length >= 100) this.#events.splice(1, 1);
        this.#events.push({ at: new Date().toISOString(), action, outcome });
    }
    command(args, ok) {
        if (args[0] === "pg_restore" && args.includes("destination")) this.#verified = false;
        this.record(commandLabel(args), ok ? "Succeeded" : "Command failed or timed out");
    }
    verify(passed, outcome) {
        this.#verified = passed;
        if (passed) this.#freeze();
        this.record("Verify migration", outcome);
    }
    #elapsed() {
        return Math.round(performance.now() - this.#start);
    }
    #freeze() {
        this.#duration ??= this.#elapsed();
    }
    close(reason) {
        if (this.#cleaned) return;
        this.#freeze();
        this.#cleaned = true;
        this.record("Cleanup", reason);
    }
    snapshot() {
        return {
            ...this.#meta,
            verified: this.#verified,
            downtimeMs: this.#duration ?? this.#elapsed(),
            events: [...this.#events],
            cleanedUp: this.#cleaned,
        };
    }
}
