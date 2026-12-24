import js from "@eslint/js";
import { defineConfig, globalIgnores } from "eslint/config";
import hooks from "eslint-plugin-react-hooks";
import tseslint from "typescript-eslint";

export default defineConfig(
    globalIgnores(["dist/**", "playwright-report/**", "test-results/**", ".impeccable/**"]),
    {
        files: ["**/*.{ts,tsx}"],
        extends: [js.configs.recommended, tseslint.configs.recommended],
    },
    {
        files: ["web/**/*.{ts,tsx}"],
        plugins: { "react-hooks": { meta: hooks.meta, rules: hooks.rules } },
        rules: {
            "react-hooks/rules-of-hooks": "error",
            "react-hooks/exhaustive-deps": "error",
        },
    },
);
