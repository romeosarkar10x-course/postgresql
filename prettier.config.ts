import type { Config } from "prettier";

export default {
  overrides: [
    { files: ["*.yaml", "*.yml"], options: { tabWidth: 4, useTabs: false } },
  ],
} satisfies Config;
