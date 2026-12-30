// 週1回の処理のテスト(test-ci-speed.sh と test-mutation-tests.sh)のスタブの gh が共通に使う処理。
// 環境変数 GH のフォルダに置いた JSON のファイルを GitHub のデータとして読み書きする。
// スタブの gh は、const { … } = require(process.env.STUB_GH_LIB) で読み込む。
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const dir = process.env.GH;
const args = process.argv.slice(2);
const all = args.join(" ");
const url = args.find((a) => a.startsWith("repos/")) ?? "";
const bot = { login: "github-actions[bot]" };

const exists = (name) => fs.existsSync(path.join(dir, name));
const load = (name) => JSON.parse(fs.readFileSync(path.join(dir, name), "utf8"));
const save = (name, value) => fs.writeFileSync(path.join(dir, name), JSON.stringify(value));
const after = (flag) => (args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined);

// 値を、--slurp と --jq の指定のとおりに出力する
function say(value) {
    const v = args.includes("--slurp") ? [value] : value;
    const jq = after("--jq");
    process.stdout.write(jq ? execFileSync("jq", [jq === ".id" ? "-r" : "-c", jq], { input: JSON.stringify(v) }) : JSON.stringify(v) + "\n");
}

function fail(message) {
    console.error(message);
    process.exit(1);
}

// down のファイルがあれば GitHub が使えないときの動作をし、無ければ呼び方を log に書く
function start() {
    if (exists("down")) fail("HTTP 403: secret detail");
    fs.appendFileSync(path.join(dir, "log"), process.env.GH_TOKEN + ": " + all.split("\n")[0] + "\n");
}

// gh api -F body=@<ファイル>: 記録のコメントを作るか書き換える。norecord のファイルがあれば失敗する
function writeComment() {
    if (exists("norecord")) fail("HTTP 502");
    const body = fs.readFileSync(after("-F").replace("body=@", ""), "utf8");
    let list = load("comments");
    let id = Number((url.match(/issues\/comments\/(\d+)/) || [])[1]);
    if (id) list = list.map((c) => (c.id === id ? { ...c, body } : c));
    else list.push({ id: (id = 1000 + list.length), user: bot, body });
    save("comments", list);
    say({ id });
}

// gh pr create と gh issue create。extra は、テストごとに追加する項目
function create(extra) {
    const file = args[0] === "pr" ? "prs" : "issues";
    const list = load(file);
    const number = (args[0] === "pr" ? 500 : 77) + list.length;
    list.push({ number, user: bot, state: "open", title: after("--title"), body: fs.readFileSync(after("--body-file"), "utf8"), headRefName: after("--head"), isCrossRepository: false, ...extra });
    save(file, list);
    console.log(`https://github.com/o/r/${args[0] === "pr" ? "pull" : "issues"}/${number}`);
}

const closeIssue = () => save("issues", load("issues").map((i) => (String(i.number) === args[2] ? { ...i, state: "closed" } : i)));

function unknown() {
    console.error("スタブの gh が知らないコマンド: " + all);
    process.exit(9);
}

module.exports = { fs, path, dir, args, all, url, exists,load, save, after, say, fail, start, writeComment, create, closeIssue, unknown };
