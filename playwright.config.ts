import { defineConfig } from "@playwright/test";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const baseURL = "http://127.0.0.1:18001";
export default defineConfig({
    testMatch: "**/browser.spec.ts",
    workers: 1,
    timeout: 90000,
    use: {
        baseURL,
        launchOptions: process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {},
    },
    webServer: {
        command: "node server/app.ts",
        env: {
            TURSO_DATABASE_URL: "",
            TURSO_AUTH_TOKEN: "",
            PORT: "18001",
            STATE_DIR: mkdtempSync(join(tmpdir(), "ledger-browser-")),
        },
        url: baseURL + "/api/health",
    },
});
