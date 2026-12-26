import type { Config } from "prettier";

const config = {
    plugins: ["prettier-plugin-sh", "prettier-plugin-sql", "@prettier/plugin-xml"],
    tabWidth: 4,
    useTabs: false,
    printWidth: 120,
    proseWrap: "always" as const,
    overrides: [
        { files: "content/**/*.json5", options: { objectWrap: "collapse" as const } },
        {
            files: ["{db,fieldwork}/**/*.sql", "lab-manager/checkout.sql"],
            options: { parser: "sql", language: "postgresql", expressionWidth: 120 },
        },
        { files: "tests/fixtures/**/*.sql", options: { parser: "sql", language: "sqlite", expressionWidth: 120 } },
        { files: "*.svg", options: { parser: "xml", xmlWhitespaceSensitivity: "ignore" } },
    ],
};

export default config satisfies Config;
