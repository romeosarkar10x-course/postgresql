import { defineConfig } from "vite";

export default defineConfig({
    root: "web",
    server: {
        proxy: {
            "/rpc": { target: "ws://127.0.0.1:8000", ws: true },
            "/api": "http://127.0.0.1:8000",
        },
    },
    build: { outDir: "../dist", emptyOutDir: true },
});
