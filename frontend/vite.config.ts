import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

export default defineConfig({
    plugins: [react()],
    resolve: {
        tsconfigPaths: true,
    },
    build: {
        rolldownOptions: {
            output: {
                // 部品を3つの組に分ける。priority の大きい組から当てはめる
                codeSplitting: {
                    groups: [
                        {
                            name: "vendor-mui",
                            test: /node_modules[\\/](@mui|@emotion)[\\/]/,
                            priority: 30,
                        },
                        {
                            name: "vendor-query",
                            test: /node_modules[\\/]@tanstack[\\/]/,
                            priority: 20,
                        },
                        {
                            name: "vendor",
                            test: /node_modules[\\/]/,
                            priority: 10,
                        },
                    ],
                },
            },
        },
    },
    server: {
        host: true,
        allowedHosts: ["host.docker.internal"],
        watch: {
            ignored: [
                "**/node_modules/**",
                "**/.git/**",
                "**/dist/**",
                "**/coverage/**",
                "**/.vite/**",
                "**/.idea/**",
                "**/.vscode/**",
            ],
        },
    },
    test: {
        globals: true,
        environment: "happy-dom",
        // ユニットテストは src 配下の *.test.* のみ(e2e/ は Playwright 管轄のため除外)
        include: ["src/**/*.test.{ts,tsx}"],
        setupFiles: ["./vitest-setup.ts"],
        reporters: ["default", ["junit", { outputFile: "test-results/junit.xml" }]],
        pool: "forks",
        deps: {
            interopDefault: true,
        },
        server: {
            deps: {
                external: ["axios-auth-refresh"],
            },
        },
        // カバレッジ閾値(drain-then-ratchet 運用)
        // 初期値は 2026-08-10 時点の実測値(Stmts 79.31 / Branch 59.65 / Funcs 80.6 / Lines 80.86)を
        // わずかに下回る値で固定。下げる変更は禁止、実測の向上に合わせて段階的に引き上げる。
        // このファイルは CODEOWNERS 保護対象。
        coverage: {
            reporter: ["text", "html", "json-summary"],
            // orval が作ったファイルは手で書かないので、割合の計算から外す
            exclude: ["src/lib/api/generated/**"],
            thresholds: {
                statements: 79,
                branches: 59,
                functions: 80,
                lines: 80,
            },
        },
    },
});
