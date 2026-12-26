import { defineConfig, type PlaywrightTestConfig } from "@playwright/test";

/**
 * ブラウザのテストの設定
 *
 * 実行するテストの種類を、環境変数 E2E_SUITES に空白で区切って書く。書かないときは screen だけを実行する。
 *   screen               画面のテスト。backend を起動せず、テストに書いた固定の応答を画面に返す
 *   system-every-pr      総合テストのうち、PR と main の両方で実行するもの
 *   system-after-merge   総合テストのうち、マージ後に main でだけ実行するもの
 *
 * 総合テストには、次のものが必要である。
 *   - localhost の 5432 の PostgreSQL と、6379 の Redis
 *   - 環境変数 E2E_BACKEND に書いた場所にある、ビルドした backend
 *   - dist-system にビルドした画面。VITE_API_URL を http://localhost:8080/api/ に、VITE_GA_MEASUREMENT_ID を空にする
 *   - PDF の文字を読むコマンド pdftotext
 */
const SUITES = ["screen", "system-every-pr", "system-after-merge"];

const suites = (process.env.E2E_SUITES ?? "screen").split(/\s+/).filter((suite) => suite !== "");
const unknown = suites.filter((suite) => !SUITES.includes(suite));
if (suites.length === 0 || unknown.length > 0) {
    throw new Error(`E2E_SUITES には ${SUITES.join("、")} のどれかを書いてください(書かれた値: ${suites.join(" ")})`);
}

const SCREEN_URL = "http://localhost:4173";
const SYSTEM_URL = "http://localhost:4174";
const AWS_STUB_URL = "http://localhost:4566";

const isCI = !!process.env.CI;
const runsSystem = suites.some((suite) => suite.startsWith("system-"));

const systemProject = (name: string, dir: string) => ({
    name,
    testMatch: `system/${dir}/**/*.spec.ts`,
    // 自動の保存を5回待つので、画面のテストより長くする
    timeout: 120_000,
    use: { baseURL: SYSTEM_URL, actionTimeout: 10_000 },
});

// 総合テストには1件で40秒ほどかかるものがある。最後に始めると全体が延びるので、先に並べる
const projects = [
    systemProject("system-every-pr", "every-pr"),
    systemProject("system-after-merge", "after-merge"),
    {
        name: "screen",
        testIgnore: "system/**",
        use: { baseURL: process.env.E2E_BASE_URL ?? SCREEN_URL },
    },
].filter(({ name }) => suites.includes(name));

const screenServer = {
    command: "pnpm exec vite preview --port 4173 --strictPort",
    url: SCREEN_URL,
    reuseExistingServer: !isCI,
    timeout: 60_000,
};

/** 先頭から順に起動する。backend は起動するときに AWS から設定を読むので、AWS の代わりのサーバーを先に置く */
const systemServers = [
    {
        command: "node e2e/system/awsStub.ts 4566",
        url: `${AWS_STUB_URL}/mails`,
        timeout: 30_000,
    },
    {
        command: '"$E2E_BACKEND" migrate && exec "$E2E_BACKEND"',
        url: "http://localhost:8080/healthz",
        timeout: 60_000,
        stdout: "pipe" as const,
        env: {
            KEIREKIPRO_ENV: "dev",
            KEIREKIPRO_AWS_ENDPOINT: AWS_STUB_URL,
            KEIREKIPRO_FRONTEND_BASE_URL: SYSTEM_URL,
            KEIREKIPRO_CORS_ALLOWED_ORIGINS: SYSTEM_URL,
        },
    },
    {
        // Vite は、同じフォルダで2つ目の確認用のサーバーを起動しようとすると停止するので、その確認を省く
        command: "pnpm exec vite preview --outDir dist-system --port 4174 --strictPort --bypass-lock",
        url: SYSTEM_URL,
        timeout: 60_000,
    },
];

const webServer: PlaywrightTestConfig["webServer"] = [
    ...(suites.includes("screen") ? [screenServer] : []),
    ...(runsSystem ? systemServers : []),
];

export default defineConfig({
    testDir: "./e2e",
    timeout: 30_000,
    fullyParallel: true,
    // GitHub のランナーの CPU は4つである。総合テストは保存を待つ時間が長いので、既定の2つより増やす
    workers: isCI ? 3 : undefined,
    reporter: [["list"], ["html", { open: "never" }]],
    use: { screenshot: "only-on-failure" },
    projects,
    webServer,
});
