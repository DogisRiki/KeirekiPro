// ユーザーごとのテストを実行する。user-test.sh がコンテナの中で実行する。
// 操作のファイルの書き方は、user-test.sh の冒頭にある。
//
// 使い方: node user-test.cjs list <操作のファイル名>   ユーザーの一覧を Markdown の表で出力する
//         node user-test.cjs count <操作のファイル名>  ユーザーの数を出力する
//         node user-test.cjs run <操作のファイル名>    ユーザーごとに画面を操作し、結果を出力する
// 終了コード: 0 = 成功(run では、すべてのユーザーが合格)、1 = 不合格のユーザーがいる、2 = 操作のファイルの書き方の間違い
const path = require("path");

// 19人を同時に操作すると、開発サーバが過負荷になり、画面の表示が時間切れになった
const CONCURRENCY = 8;
const USER_TIMEOUT_MS = 4 * 60 * 1000;

const readUsers = (file) => {
    const { users } = require(path.join("/ops", file));
    if (!Array.isArray(users) || users.length === 0) throw new Error("操作のファイルに users の配列が無い");
    const names = new Set();
    users.forEach((user, index) => {
        for (const key of ["name", "situation", "confirm"]) {
            if (typeof user[key] !== "string" || user[key].trim() === "") throw new Error(`${index + 1}番目のユーザーに ${key} が無い`);
        }
        if (typeof user.run !== "function") throw new Error(`「${user.name}」に run が無い`);
        if (names.has(user.name)) throw new Error(`「${user.name}」が2人いる`);
        names.add(user.name);
    });
    return users.map((user, index) => ({ ...user, number: index + 1 }));
};

const cell = (text) => text.replace(/\s+/g, " ").replace(/\|/g, "\\|");
const table = (header, rows) =>
    [header, header.map(() => "---"), ...rows].map((row) => `| ${row.map((c) => cell(String(c))).join(" | ")} |`).join("\n");

const operate = async (browser, user) => {
    const { ResumeUser } = require("./resume-user.cjs");
    const email = `usertest-${process.env.USER_TEST_RUN}-${user.number}@example.com`;
    const startedAt = Date.now();
    const u = new ResumeUser({ browser, number: user.number, email, device: user.device });
    let timer;
    try {
        const timeout = new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error("4分以内に操作が完了しない")), USER_TIMEOUT_MS);
        });
        await Promise.race([u.start().then(() => user.run(u)), timeout]);
        if (u.checks.length === 0) u.check("確認を1つ以上行う", false, "run の中で check、includes、excludes のどれも呼んでいない");
    } catch (error) {
        await u.screenshot("failed").catch(() => {});
        u.check("最後まで操作できる", false, `${error.message}\n画面は ${user.number}-failed.png にある`);
    } finally {
        clearTimeout(timer);
        await u.close().catch(() => {});
    }
    return { user, checks: u.checks, problems: u.problems, seconds: Math.round((Date.now() - startedAt) / 1000) };
};

const run = async (users) => {
    const only = (process.env.USER_TEST_ONLY || "").split(",").filter(Boolean).map(Number);
    const unknown = only.filter((number) => !users.some((user) => user.number === number));
    if (unknown.length > 0) throw new Error(`--only の番号のユーザーがいない: ${unknown.join(",")}`);
    const queue = users.filter((user) => only.length === 0 || only.includes(user.number));

    const { forwardPorts, launch } = require("./browser.cjs");
    forwardPorts();
    const browser = await launch();
    const results = [];
    const work = async () => {
        for (let user; (user = queue.shift()); ) results.push(await operate(browser, user));
    };
    await Promise.all(Array.from({ length: CONCURRENCY }, work));
    await browser.close();
    results.sort((a, b) => a.user.number - b.user.number);

    const failedOf = ({ checks }) => checks.filter((c) => !c.ok);
    const rows = results.map((r) => {
        const failed = failedOf(r).length;
        return [r.user.number, r.user.name, failed ? "不合格" : "合格", `${r.checks.length - failed} / ${r.checks.length}`, `${r.seconds}秒`];
    });
    console.log(table(["番号", "ユーザー", "結果", "合格した確認", "時間"], rows));
    for (const r of results) {
        for (const c of failedOf(r)) console.log(`\n[不合格] ${r.user.number} ${r.user.name}: ${c.what}\n${c.detail}`);
    }
    const problems = new Map();
    for (const r of results) {
        for (const text of r.problems) problems.set(text, [...(problems.get(text) ?? []), r.user.number]);
    }
    if (problems.size > 0) console.log("\nブラウザのコンソールのエラーと警告:");
    for (const [text, numbers] of problems) console.log(`- ${text}(ユーザー ${numbers.join("、")})`);
    return results.every((r) => failedOf(r).length === 0);
};

const main = async ([mode, file]) => {
    const users = readUsers(file);
    if (mode === "count") console.log(users.length);
    else if (mode === "list") {
        console.log(table(["番号", "ユーザー", "状況", "確認する内容"], users.map((u) => [u.number, u.name, u.situation, u.confirm])));
    } else if (!(await run(users))) return 1;
    return 0;
};

main(process.argv.slice(2)).then(
    (code) => process.exit(code),
    (error) => {
        console.error(`[user-test] ${error.message}`);
        process.exit(2);
    },
);
