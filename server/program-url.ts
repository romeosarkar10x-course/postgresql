import { readFileSync } from "node:fs";

// The disposable server rotates this password on every start, including restarts
// while the app is still running. Local development can supply a complete URL.
export function programUrl() {
    const url = process.env.PROGRAM_DATABASE_URL;
    const file = process.env.PROGRAM_PASSWORD_FILE;
    if (!url || !file) return url;
    const target = new URL(url);
    target.password = readFileSync(file, "utf8").trim();
    return target.href;
}
