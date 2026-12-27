// record.cjs と user-test.cjs が共通で使う、ブラウザの起動とログインの処理。
const net = require("net");
const { chromium } = require("/app/node_modules/playwright");

const { RECORD_WEB_PORT, RECORD_API_PORT, RECORD_LOGIN_VALUE } = process.env;
const LOCALE = { locale: "ja-JP", timezoneId: "Asia/Tokyo", baseURL: `http://localhost:${RECORD_WEB_PORT}` };

const launch = (args = []) => chromium.launch({ channel: "chromium", args: ["--no-sandbox", ...args] });

// 画面の URL を所有者のブラウザと同じ localhost にするため、コンテナの中から PC のポートへ中継する
const forwardPorts = () => {
    for (const port of [RECORD_WEB_PORT, RECORD_API_PORT].map(Number)) {
        net.createServer((from) => {
            const to = net.connect(port, "host.docker.internal");
            from.pipe(to).pipe(from);
            from.on("error", () => to.destroy());
            to.on("error", () => from.destroy());
        }).listen(port, "localhost");
    }
};

const login = async (page, email) => {
    await page.goto("/login", { waitUntil: "domcontentloaded" });
    await page.getByRole("button", { name: "パスワードでログイン" }).click();
    await page.getByLabel("メールアドレス", { exact: true }).fill(email);
    await page.getByLabel("パスワード", { exact: true }).fill(RECORD_LOGIN_VALUE);
    await page.getByRole("button", { name: "ログイン", exact: true }).click();
    await page.waitForURL((url) => url.pathname !== "/login");
};

module.exports = { LOCALE, forwardPorts, launch, login };
