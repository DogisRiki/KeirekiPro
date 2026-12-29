#!/bin/bash
# =====================================================================
# 週1回のテスト足しのプログラム(mutation-tests.pl、select.mjs、check.mjs)のテスト
#
# 実行(node が要るので、コンテナで流す。作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash coreutils git jq perl nodejs >/dev/null 2>&1 && bash /w/.claude/scripts/mutation/tests/test-mutation-tests.sh'
# 場合を選んで流す: docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す
# 場合ごとに、偽の git のリポジトリと、偽の gh と pnpm と vitest を作る。GitHub には触れない。
# =====================================================================
set -u

SRC="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$SRC/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=new_case
ORIG_PATH=$PATH
has() { if grep -qF -- "$2" <<<"$3"; then ok "$1"; else ng "$1(「$2」が無い: $3)"; fi; }
hasnt() { if grep -qE -- "$2" <<<"$3"; then ng "$1(「$2」がある: $3)"; else ok "$1"; fi; }

# 標準入力の JSON を d に読み、式の値を出す: js '<式>'
js() { node -e 'const d = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

g() { git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

new_case() {
    show_case "$1"
    export GH="$WORK/$RAN/gh"
    REPO="$WORK/$RAN/repo"
    W="$REPO/frontend/reports/weekly-mutation-tests"
    mkdir -p "$GH/artifacts" "$WORK/$RAN/bin" "$REPO/.claude/scripts/retro" "$REPO/.github/vuln-review" "$REPO/frontend/src" "$REPO/frontend/node_modules/.bin"
    cp -r "$SRC" "$REPO/.claude/scripts/mutation"
    cp -r "$ROOT/.github/scripts" "$REPO/.github/scripts"
    cp "$ROOT/.github/vuln-review/claude-accounts" "$REPO/.github/vuln-review/"
    cp "$SRC/../retro/read-retry.pl" "$REPO/.claude/scripts/retro/"
    printf '[]' | tee "$GH/issues" "$GH/comments" "$GH/prs" "$GH/findings" "$GH/sent" >"$GH/runs"
    printf '["o","DogisRiki-bot"]' >"$GH/people"
    : >"$GH/log"
    fake_gh >"$WORK/$RAN/bin/gh"
    fake_pnpm >"$WORK/$RAN/bin/pnpm"
    fake_vitest >"$REPO/frontend/node_modules/.bin/vitest"
    chmod +x "$WORK/$RAN/bin/gh" "$WORK/$RAN/bin/pnpm" "$REPO/frontend/node_modules/.bin/vitest"
    shards 1
    PATH="$WORK/$RAN/bin:$ORIG_PATH"
    cd "$REPO" || exit 1
    git -c init.defaultBranch=main init -q .
    git init -q --bare "$WORK/$RAN/origin.git"
    git remote add origin "$WORK/$RAN/origin.git"
    printf '/frontend/reports/\n/frontend/node_modules\n' >.gitignore
    # 2026-12-26 は土曜。測定は 00:10、テスト足しは同じ日の 19:17 に始まる
    export KP_MUTATION_TEST_NOW=2026-12-26T19:17:00Z
    export GITHUB_REPOSITORY=o/r GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=555 FINDINGS_REPO=o/findings GH_TOKEN=job APP_TOKEN=app
}

shards() { mkdir -p "$REPO/.github/workflows" && printf "env:\n  STRYKER_SHARDS: '%s'\n" "$1" >"$REPO/.github/workflows/mutation-report.yaml"; }

# GitHub の応答の形のデータを置いた GH/ のファイルから答える
fake_gh() {
    cat <<'EOF'
#!/usr/bin/env node
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");
const dir = process.env.GH;
const args = process.argv.slice(2);
const all = args.join(" ");
const load = (n) => JSON.parse(fs.readFileSync(path.join(dir, n), "utf8"));
const save = (n, v) => fs.writeFileSync(path.join(dir, n), JSON.stringify(v));
const after = (flag) => (args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined);
const say = (v) => {
    const jq = after("--jq");
    process.stdout.write(jq ? execFileSync("jq", ["-c", jq], { input: JSON.stringify(v) }) : JSON.stringify(v) + "\n");
};
const artifacts = (run) => [path.join(dir, "artifacts-" + run), path.join(dir, "artifacts")].find((d) => fs.existsSync(d));
const bot = { login: "github-actions[bot]" };
const url = args.find((a) => a.startsWith("repos/")) ?? "";
if (fs.existsSync(path.join(dir, "down"))) { console.error("HTTP 403: secret detail"); process.exit(1); }
fs.appendFileSync(path.join(dir, "log"), process.env.GH_TOKEN + ": " + all.split("\n")[0] + "\n");
if (args[0] === "api" && after("--method") === "POST" && url.endsWith("/labels")) save("labels", [after("-f")]);
else if (/\/labels\/origin%2Fexisting$/.test(url)) { if (!fs.existsSync(path.join(dir, "labels"))) { console.error("HTTP 404"); process.exit(1); } say({}); }
else if (args[1] === "graphql") say({ data: { repository: { issues: { nodes: load("findings"), pageInfo: { hasNextPage: false, endCursor: null } } } } });
else if (args[0] === "api" && after("--input")) save("sent", [...load("sent"), { method: after("--method"), url, body: JSON.parse(fs.readFileSync(after("--input"), "utf8")) }]);
else if (args[0] === "api" && after("-F")) {
    if (fs.existsSync(path.join(dir, "norecord"))) { console.error("HTTP 502"); process.exit(1); }
    const body = fs.readFileSync(after("-F").replace("body=@", ""), "utf8");
    let list = load("comments");
    let id = Number((url.match(/issues\/comments\/(\d+)/) || [])[1]);
    if (id) list = list.map((c) => (c.id === id ? { ...c, body } : c));
    else list.push({ id: (id = 1000 + list.length), user: bot, body });
    save("comments", list);
    say({ id });
}
else if (/\/(collaborators|assignees)\?/.test(url)) {
    if (url.includes("collaborators") && fs.existsSync(path.join(dir, "nolist"))) { console.error("HTTP 403: secret detail"); process.exit(1); }
    say(load("people").map((login) => ({ login, type: "User" })));
}
else if (/\/comments\?/.test(url)) say(load("comments"));
else if (/\/artifacts\?/.test(url)) say({ artifacts: fs.readdirSync(artifacts(url.match(/runs\/(\d+)/)[1])).map((name) => ({ name, expired: false })) });
else if (/\/issues\?/.test(url)) say(load("issues"));
else if (all.startsWith("pr list ")) say(load("prs").filter((p) => p.headRefName === after("--head")));
else if (all.startsWith("run list ")) say(load("runs").filter((r) => after("--status") === "completed" || r.conclusion === after("--status")));
else if (all.startsWith("run download ")) {
    const names = fs.readdirSync(artifacts(args[2])).filter((n) => n.startsWith(after("--pattern").replace("*", "")));
    if (!names.length) { console.error("no artifact matches any of the names or patterns provided"); process.exit(1); }
    names.forEach((n) => fs.cpSync(path.join(artifacts(args[2]), n), path.join(after("--dir"), n), { recursive: true }));
}
else if (args[1] === "create") {
    const file = args[0] === "pr" ? "prs" : "issues";
    const list = load(file);
    const number = (args[0] === "pr" ? 500 : 77) + list.length;
    // GitHub は、256字を超える題名を拒む
    if ([...after("--title")].length > 256) { console.error("title is too long (maximum is 256 characters)"); process.exit(1); }
    const labels = args.flatMap((a, i) => (args[i - 1] === "--label" ? [a] : []));
    list.push({ number, user: bot, state: "open", title: after("--title"), body: fs.readFileSync(after("--body-file"), "utf8"), labels, headRefName: after("--head"), isCrossRepository: false });
    save(file, list);
    console.log(`https://github.com/o/r/${args[0] === "pr" ? "pull" : "issues"}/${number}`);
}
else if (all.startsWith("issue close ")) save("issues", load("issues").map((i) => (String(i.number) === args[2] ? { ...i, state: "closed" } : i)));
else { console.error("偽の gh が知らないコマンド: " + all); process.exit(9); }
EOF
}

fake_pnpm() {
    cat <<'EOF'
#!/bin/bash
[ "$1" = exec ] && shift
cmd=$1
shift
case "$cmd" in
oxlint)
    [ "$1" = --type-aware ] || exit 9
    if [ "$2" = --fix ]; then shift 2; sed -i 's/LINT_FIXABLE/fixed/' "$@"; else shift; fi
    ! grep -Hn LINT_ERROR "$@"
    ;;
oxfmt) sed -i 's/UGLY/pretty/' "$@" ;;
typecheck)
    rc=0
    for f in $(grep -rl TYPE_ERROR src); do echo "$f(1,1): error TS1: 型が違う"; rc=2; done
    exit $rc
    ;;
vitest) exec node_modules/.bin/vitest "$@" ;;
*) exit 9 ;;
esac
EOF
}

# テストのファイルの1行を「<名前>|<ソースのファイル>|<あれば通る文字列>」と読む。この形でない行は読み飛ばす。
# ソースに BROKEN があれば、テストのファイルを読み込めなかったときの報告を書く
fake_vitest() {
    cat <<'EOF'
#!/usr/bin/env node
const fs = require("fs");
const path = require("path");
const args = process.argv.slice(2);
const pattern = new RegExp(args.includes("-t") ? args[args.indexOf("-t") + 1] : "");
const testResults = args.filter((a) => a.startsWith("src/")).map((file) => {
    const rows = fs.readFileSync(file, "utf8").trim().split("\n").map((l) => l.split("|")).filter((r) => r.length === 3);
    let broken = false;
    const assertionResults = rows.map(([name, source, text]) => {
        const code = fs.readFileSync(source, "utf8");
        broken ||= code.includes("BROKEN");
        // 終わらないテスト。GH/slow があれば、そのあとは書き換える前のコードでも終わらない
        if (pattern.test(name) && (code.includes("HANG") || fs.existsSync(path.join(process.env.GH, "hung")))) {
            if (fs.existsSync(path.join(process.env.GH, "slow"))) fs.writeFileSync(path.join(process.env.GH, "hung"), "");
            for (;;);
        }
        const status = !pattern.test(name) ? "skipped" : code.includes(text) ? "passed" : "failed";
        return { ancestorTitles: name.split(" > ").slice(0, -1), title: name.split(" > ").pop(), status, failureMessages: status === "failed" ? ["AssertionError: x"] : [] };
    });
    const failed = broken || assertionResults.some((r) => r.status === "failed");
    return { name: path.resolve(file), status: failed ? "failed" : "passed", message: broken ? "読み込めない" : "", assertionResults: broken ? [] : assertionResults };
});
fs.writeFileSync(args.find((a) => a.startsWith("--outputFile=")).slice(13), JSON.stringify({ testResults }));
EOF
}

put() { mkdir -p "$(dirname "$REPO/frontend/$1")" && cat >"$REPO/frontend/$1"; }
commit() { g add -A && GIT_COMMITTER_DATE="$1" GIT_AUTHOR_DATE="$1" g commit -q --allow-empty -m "$1" && git update-ref refs/remotes/origin/main HEAD; }

# 測定の報告を作る。標準入力の1行は「<ファイル>|<変異の種類>|<元のコード>|<書き換え>[|<状態>]」
# 使い方: report <組の番号>
report() {
    mkdir -p "$GH/artifacts/stryker-report-$1/mutation"
    node -e '
        const fs = require("fs");
        const files = {};
        for (const line of fs.readFileSync(0, "utf8").trim().split("\n")) {
            const [file, mutatorName, original, replacement, status = "Survived"] = line.split("|");
            const source = fs.readFileSync("frontend/" + file, "utf8").replaceAll("\r\n", "\n");
            const from = source.indexOf(original);
            if (from < 0) throw new Error("元のコードが無い: " + line);
            const at = (i) => ({ line: source.slice(0, i).split("\n").length, column: i - source.lastIndexOf("\n", i - 1) });
            (files[file] ??= { source, mutants: [] }).mutants.push({ mutatorName, replacement, status, location: { start: at(from), end: at(from + original.length) } });
        }
        fs.writeFileSync(process.argv[1], JSON.stringify({ files }));
    ' "$GH/artifacts/stryker-report-$1/mutation/mutation.json"
}
measured() { printf '[{"databaseId":%s,"headSha":"%s","createdAt":"%s"}]' "$1" "$(git rev-parse HEAD)" "${2:-2026-12-26T00:10:00Z}" >"$GH/runs"; }

run() {
    OUT=$(perl .claude/scripts/mutation/mutation-tests.pl "$@" 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
}
picked() { js "$1" <"$W/picked.json"; }
places() { picked 'd.spots.map((s) => s.file + ":" + s.line).join(" ")'; }
record() { js 'JSON.parse(d.at(-1).body.match(/v1 (\{.*?\}) -->/)[1])' <"$GH/comments" | js "$1"; }
# 使い方: past <週の番号> <JSON の残り> [書いた人]。前の記録のコメントを1つ足す
past() {
    node -e '
        const fs = require("fs");
        const f = process.env.GH + "/comments";
        const list = JSON.parse(fs.readFileSync(f, "utf8"));
        const r = { week: Number(process.argv[1]), run: 1, handled: [], failed: [], candidates: 9, counts: { test: 0, same: 0, look: 0, bug: 0, failed: 0 }, ...JSON.parse(process.argv[2]) };
        list.push({ id: 100 + list.length, user: { login: process.argv[3] || "github-actions[bot]" }, body: "<!-- keirekipro-mutation-tests-record:v1 " + JSON.stringify(r) + " -->\n" });
        fs.writeFileSync(f, JSON.stringify(list));
        fs.writeFileSync(process.env.GH + "/issues", JSON.stringify([{ number: 77, user: { login: "github-actions[bot]" }, state: "closed", title: "週1回のテスト足しの記録", body: "" }]));
    ' "$@"
}
WEEK=$(node -p 'Math.floor((Date.parse("2026-12-26T19:17:00Z") / 864e5 - 2) / 7)')

picked_two() {
    printf 'export const a = x > 1 && y;\nexport const b = !z;\n' | put src/a.ts
    commit 2026-12-01T00:00:00Z
    report 1 <<'EOF'
src/a.ts|EqualityOperator|x > 1|x >= 1
src/a.ts|ConditionalExpression|x > 1 && y|true
src/a.ts|BooleanLiteral|!z|z
EOF
    measured 5
    run pick
    ID1=$(picked 'd.spots[0].id')
    ID2=$(picked 'd.spots[1].id')
}
# 使い方: plan <1つ目の箇所の2番目の書き換えの行> <2つ目の箇所の行>
plan() {
    printf '{"rows":[{"id":"%s","mutant":1,"kind":"test","file":"src/a.test.ts","name":"a > 1を超える"},{"id":"%s","mutant":2,%s},{"id":"%s","mutant":1,%s}]}' "$ID1" "$ID1" "$1" "$ID2" "$2" >"$W/plan.json"
}
plan_same() {
    printf '{"rows":[{"id":"%s","mutant":1,%s},{"id":"%s","mutant":2,%s},{"id":"%s","mutant":1,%s}]}' "$ID1" "$SAME" "$ID1" "$SAME" "$ID2" "$SAME" >"$W/plan.json"
}
good_tests() { printf 'a > 1を超える|src/a.ts|x > 1 \na > 両方|src/a.ts|&&\n' | put src/a.test.ts; }
not_test() { printf 'b > 否定|src/a.ts|!z\n' | put src/b.test.ts; }
SAME='"kind":"same","reason":"どちらでも|同じ"'
BOTH='"kind":"test","file":"src/a.test.ts","name":"a > 両方"'
NOT='"kind":"test","file":"src/b.test.ts","name":"b > 否定"'
# 人への呼びかけと Issue の番号を切る、幅の無い空白
ZWSP=$(printf '\342\200\213')
BUG='"kind":"bug","title":"保存できない","reason":"@someone 失敗する。Closes #12"'
fresh_tree() { git reset -q --hard && git clean -qfd; }
# ワークフローと同じ順に動かす。ジョブが変わるところで、作業フォルダを戻す
one_round() {
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    [ "$RC" = 0 ] || return
    fresh_tree
    run apply "$WORK/draft.patch"
    [ "$RC" = 0 ] || return
    run pack --patch "$W/tests.patch"
    [ "$RC" = 0 ] || return
    run check
}
problems() { js "(d.files['$1'] ?? []).join(' ')" <"$W/verdict.json"; }
pushed() { git diff --name-only HEAD "$(git -C "$WORK/$RAN/origin.git" rev-parse weekly-mutation-tests/2026-12-26)"; }

if want "見た目の指定と文言を選ばない"; then
    put src/View.tsx <<'EOF'
const slotProps = { inputLabel: { shrink: true } };
const cardStyle = { top: 1 };
const items = [{ label: "一覧", icon: <Home /> }];
const INPUT_LABEL = "code";
const color = () => "grey.400";
const box = [{ position: "absolute", inset: 0 }];
useEffect(() => { start(); }, []);
<Box sx={{ mt: open ? 2 : 3 }} className={"card"}>{"Close"}</Box>;
<Field label={"Name"} helperText={"必須"} />;
throw new Error("API_URL is required");
navigate({ path: "/top" }, { replace: true });
const message = "保存しました";
<Box sx={!last ? { mb: 4 } : undefined} />;
<Box sx={mergeSx({ position: "absolute", mt: `${n}px` }, { p: wide ? 1 : 2 })} />;
<Button variant={busy ? "outlined" : "contained"} onClick={() => send({ id: 1 })} />;
<Field helperText={failed ? "Required" : ""} />;
const mergeSx = (base, sx) => { if (!sx) return base; return { ...base, ...sx }; };
const after = { id: 2 };
EOF
    commit 2026-12-01T00:00:00Z
    report 1 <<'EOF'
src/View.tsx|ObjectLiteral|{ inputLabel: { shrink: true } }|{}
src/View.tsx|BooleanLiteral|true|false
src/View.tsx|ObjectLiteral|{ top: 1 }|{}
src/View.tsx|ObjectLiteral|{ label: "一覧", icon: <Home /> }|{}
src/View.tsx|StringLiteral|"code"|""
src/View.tsx|StringLiteral|"grey.400"|""
src/View.tsx|ObjectLiteral|{ position: "absolute", inset: 0 }|{}
src/View.tsx|ArrayDeclaration|[]|["Stryker was here"]
src/View.tsx|ObjectLiteral|{ mt: open ? 2 : 3 }|{}
src/View.tsx|ConditionalExpression|open|true
src/View.tsx|StringLiteral|"card"|""
src/View.tsx|StringLiteral|"Close"|""
src/View.tsx|StringLiteral|"Name"|""
src/View.tsx|StringLiteral|"必須"|""
src/View.tsx|StringLiteral|"API_URL is required"|""
src/View.tsx|StringLiteral|"保存しました"|""
src/View.tsx|CallExpression|start();|;
src/View.tsx|ObjectLiteral|{ path: "/top" }|{}
src/View.tsx|ObjectLiteral|{ replace: true }|{}
src/View.tsx|BooleanLiteral|!last|last
src/View.tsx|ObjectLiteral|{ mb: 4 }|{}
src/View.tsx|ObjectLiteral|{ position: "absolute", mt: `${n}px` }|{}
src/View.tsx|ConditionalExpression|wide|true
src/View.tsx|StringLiteral|"contained"|""
src/View.tsx|ObjectLiteral|{ id: 1 }|{}
src/View.tsx|ConditionalExpression|failed|true
src/View.tsx|StringLiteral|"Required"|""
src/View.tsx|ObjectLiteral|{ ...base, ...sx }|{}
src/View.tsx|ObjectLiteral|{ id: 2 }|{}
EOF
    measured 5
    run pick
    expect_eq "成功する" "$RC" 0
    expect_eq "動きの書き換えだけが残る" "$(places)" "src/View.tsx:7 src/View.tsx:16 src/View.tsx:11 src/View.tsx:15 src/View.tsx:18"
    expect_eq "同じ行の書き換えは1つの箇所にまとめる" "$(picked 'd.spots.find((s) => s.line === 11).mutants.length')" 2
fi

if want "見た目の指定にだけ使う変数と関数を選ばない"; then
    put src/Card.tsx <<'EOF'
const getBorder = ({ over }) => { if (over || failed) return "red"; return "blue"; };
const last = index === total - 1;
const gapSize = last ? 0 : 2;
const both = kind === "wide";
const handle = () => { save(1); };
export const shared = !open;
<Box sx={{ border: getBorder(state), mb: gapSize, p: shared ? 1 : 2 }} />;
<Paper elevation={both ? 1 : 2}>{both && <Close />}</Paper>;
<Input slotProps={{ input: { onBlur: handle } }} />;
EOF
    commit 2026-12-01T00:00:00Z
    report 1 <<'EOF'
src/Card.tsx|LogicalOperator|over || failed|over && failed
src/Card.tsx|EqualityOperator|index === total - 1|index !== total - 1
src/Card.tsx|ConditionalExpression|last ? 0 : 2|0
src/Card.tsx|EqualityOperator|kind === "wide"|kind !== "wide"
src/Card.tsx|CallExpression|save(1);|;
src/Card.tsx|BooleanLiteral|!open|open
EOF
    measured 5
    run pick
    expect_eq "見た目のほかにも使う名前、押したときなどの動き、ほかのファイルから使える名前は残す" "$(places)" "src/Card.tsx:4 src/Card.tsx:5 src/Card.tsx:6"
fi

if want "使える測定を選ぶ"; then
    printf 'export const a = !x;\n' | put src/a.ts
    commit 2026-12-01T00:00:00Z
    shards 2
    echo 'src/a.ts|BooleanLiteral|!x|x' | report 1
    mkdir -p "$GH/artifacts/stryker-report-2"
    cp -r "$GH/artifacts/stryker-report-1/mutation" "$GH/artifacts/stryker-report-2/"
    sha=$(git rev-parse HEAD)
    runs() { node -e 'const [sha, ...ids] = process.argv.slice(1); console.log(JSON.stringify(ids.map((i) => ({ databaseId: +i, headSha: sha, createdAt: "2026-12-26T00:10:00Z", conclusion: "failure" }))))' "$sha" "$@" >"$GH/runs"; }
    runs 7
    run pick
    expect_eq "backend だけを測れずに失敗した実行の結果も使う" "$RC $(js 'd.run' <"$W/state.json")" "0 7"
    mkdir -p "$GH/artifacts-8/stryker-report-1/mutation" "$GH/artifacts-9"
    cp -r "$GH/artifacts/stryker-report-1" "$GH/artifacts-9/"
    cp "$GH/artifacts/stryker-report-1/mutation/mutation.json" "$GH/artifacts-8/stryker-report-1/mutation/"
    mkdir -p "$GH/artifacts-8/stryker-report-2" "$GH/artifacts-10/gremlins-report"
    runs 10 9 8 7
    run pick
    expect_eq "結果の欠けた組がある実行は使わない" "$RC $(js 'd.run' <"$W/state.json")" "0 7"
    measured 7 2026-12-25T23:59:59Z
    run pick
    expect_eq "前の週の測定しか無ければ、使わずに失敗で終わる" "$RC $OUT" "1 "
    has "理由を示す" "今週の測定が無い" "$ERR"
fi

if want "選ぶ順と数の上限"; then
    for i in $(seq 1 41); do echo "export const v$i = !w$i;"; done | put src/lib/many.ts
    printf 'export const old = !p;\nexport const s = "";\n' | put src/hooks/mix.ts
    echo 'export const login = !q;' | put src/features/auth/login.ts
    echo 'export const out = !r;' | put src/hooks/useLogout.ts
    commit 2026-12-01T00:00:00Z
    printf 'export const old = !p;\nexport const s = "";\nexport const fresh = !n;\n' | put src/hooks/mix.ts
    commit 2026-12-22T00:00:00Z
    for i in $(seq 41 -1 1); do echo "src/lib/many.ts|BooleanLiteral|!w$i;|w$i;"; done | report 1
    report 2 <<'EOF'
src/hooks/mix.ts|BooleanLiteral|!p|p
src/hooks/mix.ts|StringLiteral|""|"x"
src/hooks/mix.ts|BooleanLiteral|!n|n
src/features/auth/login.ts|BooleanLiteral|!q|q|NoCoverage
src/hooks/useLogout.ts|BooleanLiteral|!r|r
src/lib/many.ts|BooleanLiteral|!w1;|w1;|Killed
EOF
    # 組2の many.ts の Killed の行は残す。Killed を選ぶと、many.ts の1行目が2か所になり、候補の数が増える
    node -e 'const fs=require("fs");const f=process.argv[1];const d=JSON.parse(fs.readFileSync(f));d.files["src/lib/killed.ts"]={source:"",mutants:[]};fs.writeFileSync(f,JSON.stringify(d))' "$GH/artifacts/stryker-report-2/mutation/mutation.json"
    measured 5
    run pick
    expect_eq "成功する" "$RC" 0
    expect_eq "テストが検出済みの変異は選ばない" "$(picked 'd.spots.filter((s) => s.file === "src/lib/many.ts" && s.line === 1).length')" 1
    expect_eq "40か所まで渡す" "$(picked 'd.spots.length')" 40
    expect_eq "変わったコード、ログインとユーザー設定、残りの順" "$(picked 'd.spots.slice(0, 5).map((s) => s.file + ":" + s.line).join(" ")')" \
        "src/hooks/mix.ts:3 src/features/auth/login.ts:1 src/hooks/useLogout.ts:1 src/lib/many.ts:1 src/lib/many.ts:2"
    expect_eq "候補の数" "$(js 'd.candidates' <"$W/state.json")" 46
    login=$(picked 'd.spots[1].id')
    printf '{"rows":[{"id":"%s","mutant":1,%s}]}' "$login" "$SAME" >"$W/plan.json"
    one_round
    run publish
    expect_eq "扱った箇所だけを記録する" "$RC $(record 'd.handled.join() + d.failed.join()')" "0 $login"
    hasnt "選ばなかった箇所を GitHub に書かない" 'many|mix' "$(cat "$GH/comments" "$GH/issues" "$GH/prs")"
fi

if want "ログインとユーザー設定のコードを見分ける"; then
    printf 'export const a = !x;\nexport const b = !y;\n' | tee >(put src/features/resume/hooks/useUser.ts) >(put src/lib/saveFile.ts) >/dev/null
    for f in lib/webauthn utils/passkeyUtils utils/returnPath routes/AdminGuard stores/userAuthStore lib/apiClient; do echo 'export const a = !x;' | put "src/$f.ts"; done
    commit 2026-12-01T00:00:00Z
    (cd frontend && find src -name '*.ts' | while read -r f; do echo "$f|BooleanLiteral|!x|x"; done; echo 'src/lib/saveFile.ts|BooleanLiteral|!y|y') | report 1
    measured 5
    run pick
    expect_eq "features の外のログインのコードを、残りより先に選ぶ" "$(picked 'd.spots.map((s) => s.layer + ":" + s.file.split("/").pop()).join(" ")')" \
        "login-and-user:apiClient.ts login-and-user:webauthn.ts login-and-user:AdminGuard.ts login-and-user:userAuthStore.ts login-and-user:passkeyUtils.ts login-and-user:returnPath.ts rest:saveFile.ts rest:saveFile.ts rest:useUser.ts"
fi

if want "測ったあとに変わったファイルの位置を直す"; then
    printf 'export const a = !x;\nexport const b = !y;\nexport const c = !z;\n' | put src/a.ts
    commit 2026-12-01T00:00:00Z
    printf 'src/a.ts|BooleanLiteral|!x|x\nsrc/a.ts|BooleanLiteral|!y|y\nsrc/a.ts|BooleanLiteral|!z|z\n' | report 1
    measured 5
    printf '// added\r\nexport const a = !x;\r\nexport const b = !changed;\r\nexport const c = !z;\r\nexport const c = !z;\r\n' | put src/a.ts
    run pick
    expect_eq "ずれた行に直し、変わった行と2か所ある行は選ばない" "$(places)" "src/a.ts:2"
    expect_eq "今のファイルの位置を指す" "$(node -p 'const m=JSON.parse(fs.readFileSync(process.argv[1])).spots[0].mutants[0];fs.readFileSync("frontend/src/a.ts","utf8").replaceAll("\r\n","\n").slice(m.from,m.to)' "$W/picked.json")" "!x"
fi

if want "調べた箇所を選び直さない"; then
    picked_two
    past $((WEEK - 3)) "{\"handled\":[\"$ID1\"]}"
    past $((WEEK - 2)) "{\"failed\":[\"$ID2\"]}"
    past $((WEEK - 1)) "{\"handled\":[\"$ID2\"]}" someone
    # 上に行が増えても、同じ箇所とみなす
    printf '// added\nexport const a = x > 1 && y;\nexport const b = !z;\n' | put src/a.ts
    run pick
    expect_eq "このワークフローが書いた記録にある箇所だけを外す" "$RC $(picked 'd.spots.map((s) => s.id).join()')" "0 $ID2"
    past $((WEEK - 1)) "{\"failed\":[\"$ID2\"]}"
    run pick
    expect_eq "テストを2回書けなかった箇所は選ばず、箇所が無ければ成功で終わる" "$RC $OUT" "0 go=false"
fi

if want "週に1つまでにする"; then
    picked_two
    expect_eq "箇所を選べば進める" "$RC $OUT" "0 go=true"
    hasnt "選んだだけでは GitHub に何も書かない" ' create | close | -F | --input ' "$(cat "$GH/log")"

    pr() { printf '[{"number":9,"body":"","headRefName":"%s","isCrossRepository":%s}]' "$1" "${2:-false}" >"$GH/prs"; }
    pr weekly-mutation-tests/2026-12-26
    run pick
    expect_eq "今週の PR があれば、成功で終えて進めない" "$RC $OUT" "0 go=false"
    has "PR の番号を示す" "#9" "$ERR"
    pr weekly-mutation-tests/2026-12-19
    run pick
    expect_eq "前の週の PR があっても進む" "$RC $OUT" "0 go=true"
    pr weekly-mutation-tests/2026-12-26 true
    run pick
    expect_eq "fork の PR は数えない" "$RC $OUT" "0 go=true"

    printf '[]' >"$GH/prs"
    past "$WEEK" '{"run":4}'
    KP_MUTATION_TEST_NOW=2026-12-27T19:17:00Z
    run pick
    expect_eq "今週の分が終わっていれば、2回目の回は成功で終える" "$RC $OUT" "0 go=false"
    KP_MUTATION_TEST_NOW=2027-01-02T00:00:00Z
    measured 6 2027-01-02T00:00:00Z
    run pick
    expect_eq "次の土曜から、次の週になる" "$RC $OUT" "0 go=true"
fi

if want "公開できない箇所を成果物に入れない"; then
    picked_two
    good_tests
    printf 'secret hole|src/a.ts|!z\n' | put src/hole.test.ts
    echo 'export const leaked = 1;' >>frontend/src/a.ts
    plan "$BOTH" '"kind":"held","vuln":"xss","title":"穴の題名","reason":"穴の中身"'
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "成功する" "$RC $OUT$ERR" "0 "
    hasnt "結果の一覧から外す" "穴|held|$ID2" "$(cat "$W/plan.json")"
    hasnt "使わないテストとアプリのコードを差分に入れない" 'hole|leaked' "$(cat "$WORK/draft.patch")"
    has "残した箇所のテストは差分に入る" "+a > 両方" "$(cat "$WORK/draft.patch")"

    cp "$WORK/held.json" "$WORK/one.json"
    plan '"kind":"held","reason":"穴の中身"' "$NOT"
    not_test
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "ほかの行と混ざった箇所は、箇所ごと抜き出す" "$RC $(js 'd.held.map((h) => h.rows.length).join()' <"$WORK/held.json")" "0 2"
    hasnt "同じ箇所のほかの行も、結果の一覧に残さない" "穴|held|$ID1" "$(cat "$W/plan.json")"
    hasnt "同じ箇所のテストを差分に入れない" 'a.test.ts|1を超える' "$(cat "$WORK/draft.patch")"
    has "ほかの箇所のテストは差分に入る" "+b > 否定" "$(cat "$WORK/draft.patch")"
    plan '"kind":"held","reason":"穴の中身"' "$BOTH"
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "抜き出した箇所のテストが入ったファイルは、ほかの箇所のテストが入っていても差分に入れない" "$RC $(cat "$WORK/draft.patch")" "0 "
    mv "$WORK/one.json" "$WORK/held.json"

    run report-held "$WORK/held.json"
    expect_eq "成功する" "$RC" 0
    held_log="$OUT$ERR"
    expect_eq "非公開のリポジトリに、Issue を起票する" "$(js 'd.map((s) => [s.method, s.url, s.body.title, s.body.labels].join(" ")).join()' <"$GH/sent")" \
        "POST repos/o/findings/issues 穴の題名 origin/existing"
    # shellcheck disable=SC2016 # Markdown のバッククォートで、コマンドの展開ではない
    has "場所と種類を書く" '- 種類: クロスサイトスクリプティング(`xss`)
- 場所: `frontend/src/a.ts:2`' "$(js 'd[0].body.body' <"$GH/sent")"
    has "中身を書く" "穴の中身" "$(js 'd[0].body.body' <"$GH/sent")"
    expect_eq "開発者だけを呼ぶ" "$(js 'd[0].body.body' <"$GH/sent" | grep -o '@.*')" "@o"
    has "無いラベルを作る" "name=origin/existing" "$(cat "$GH/labels")"

    js '[{ number: 1, title: d[0].body.title, body: d[0].body.body, state: "OPEN", createdAt: "2026-12-01T00:00:00Z", author: { __typename: "Bot", login: "keirekipro-ci" },
        labels: { nodes: [{ name: "origin/existing" }] }, comments: { nodes: [] }, timelineItems: { nodes: [] } }]' <"$GH/sent" >"$GH/findings"
    printf '[]' >"$GH/sent"
    run report-held "$WORK/held.json"
    expect_eq "起票した箇所は、もう起票しない" "$RC $(cat "$GH/sent")" "0 []"
    printf '[]' >"$GH/findings"
    js '({ held: d.held.map((h) => ({ ...h, rows: [...h.rows, { kind: "bug", title: "x", reason: "混ざった不具合" }].map((r) => ({ ...r, vuln: "unknown-kind" })) })) })' <"$WORK/held.json" >"$WORK/mixed.json"
    run report-held "$WORK/mixed.json"
    has "同じ箇所に混ざった不具合も、非公開の側に書く" "混ざった不具合" "$(cat "$GH/sent")"
    has "知らない種類は、その他にする" "- 種類: その他" "$(js 'd[0].body.body' <"$GH/sent")"
    printf '{"held":[]}' >"$WORK/none.json"
    run report-held "$WORK/none.json"
    expect_eq "箇所があってもなくても、同じログを出す" "$RC $OUT$ERR" "0 $held_log"

    printf '[]' >"$GH/sent"
    touch "$GH/nolist"
    run report-held "$WORK/held.json"
    expect_eq "参加者の一覧を読めなくても、担当者にできる人の一覧から呼ぶ" "$RC $(js 'd[0].body.body' <"$GH/sent" | grep -o '@.*') $OUT$ERR" "0 @o $held_log"
    rm "$GH/nolist"
    printf '["DogisRiki-bot"]' >"$GH/people"
    printf '[]' >"$GH/sent"
    run report-held "$WORK/none.json"
    without_held="$RC $ERR"
    run report-held "$WORK/held.json"
    expect_eq "呼ぶ開発者がいなければ起票せずに失敗し、箇所があってもなくても同じログを出す" "$RC $ERR $(cat "$GH/sent")" "$without_held []"
    has "失敗の理由を書く" "非公開のリポジトリを読めないか、書けない" "$without_held"

    touch "$GH/down"
    run report-held "$WORK/held.json"
    expect_eq "失敗する" "$RC" 1
    with_held="$ERR"
    run report-held "$WORK/none.json"
    expect_eq "失敗したときも、同じログを出す" "$ERR" "$with_held"
    hasnt "GitHub の応答をログに出さない" secret "$with_held"
    rm "$GH/down"

    echo '{"rows": 穴の中身' >"$W/plan.json"
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "読めない結果は失敗にする" "$RC" 1
    hasnt "読めない結果の中身をログに出さない" 穴 "$ERR"
    plan "$BOTH" '"kind":"same","reason":"sk-ant-abc"'
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    has "鍵の形の文字列があれば止める" "鍵の形" "$ERR"
fi

if want "20か所を超えて扱わせない"; then
    for i in $(seq 1 25); do echo "export const v$i = !w$i;"; done | put src/many.ts
    commit 2026-12-01T00:00:00Z
    for i in $(seq 1 25); do echo "src/many.ts|BooleanLiteral|!w$i;|w$i;"; done | report 1
    measured 5
    run pick
    rows() { js "({ rows: d.spots.slice(0, $1).map((s, i) => ({ id: s.id, mutant: 1, kind: i < $2 ? 'look' : 'same', reason: 'x' })) })" <"$W/picked.json" >"$W/plan.json"; }
    rows 25 5
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "見た目か文言だけの箇所は数えない" "$RC" 0
    rows 25 4
    run seal --patch "$WORK/draft.patch" --held "$WORK/held.json"
    expect_eq "21か所は失敗にする" "$RC" 1
    has "理由を示す" "上限(20)" "$ERR"
fi

if want "見た目か文言だけと分かった箇所を記録する"; then
    for i in $(seq 1 22); do echo "export const v$i = !w$i;"; done | put src/many.ts
    commit 2026-12-01T00:00:00Z
    for i in $(seq 1 22); do echo "src/many.ts|BooleanLiteral|!w$i;|w$i;"; done | report 1
    measured 5
    run pick
    ID1=$(picked 'd.spots[0].id')
    js "({ rows: d.spots.map((s, i) => ({ id: s.id, mutant: 1, kind: i < 3 ? 'look' : 'same', reason: 'x' })) })" <"$W/picked.json" >"$W/plan.json"
    one_round
    run publish
    expect_eq "見た目だけの箇所の数を記録する" "$RC $(record 'd.counts.look + " " + d.counts.same')" "0 3 19"
    expect_eq "見た目だけの箇所も、調べた箇所として残す" "$(record "d.handled.includes('$ID1') && d.handled.length")" 22
    KP_MUTATION_TEST_NOW=2027-01-02T19:17:00Z
    measured 6 2027-01-02T00:10:00Z
    run pick
    expect_eq "次の週に選び直さない" "$RC $OUT" "0 go=false"
fi

if want "テストのほかのファイルを変える差分を受け付けない"; then
    picked_two
    for f in src/a.ts src/__tests__/data.ts src/test/util.ts vite.config.ts 'src/a[1].test.ts'; do
        fresh_tree
        echo x | put "$f"
        git add -N . && git diff --binary HEAD >"$WORK/bad.patch"
        fresh_tree
        run apply "$WORK/bad.patch"
        expect_eq "$f を受け付けない" "$RC $(git status --porcelain)" "1 "
    done
    printf 'diff --git a/%s b/%s\nsimilarity index 100%%\nrename from %s\nrename to %s\n' \
        frontend/src/a.ts frontend/src/moved.test.ts frontend/src/a.ts frontend/src/moved.test.ts >"$WORK/bad.patch"
    run apply "$WORK/bad.patch"
    expect_eq "アプリのコードの名前をテストのファイルの名前に変える差分を受け付けない" "$RC $(git status --porcelain)" "1 "
    has "理由" "差分がテストのほかのファイルを変えている" "$ERR"
    : >"$WORK/empty.patch"
    run apply "$WORK/empty.patch"
    expect_eq "空の差分は、何もせずに成功する" "$RC" 0
fi

if want "足したテストが書き換えで失敗することを確かめる"; then
    picked_two
    good_tests
    not_test
    plan "$BOTH" "$NOT"
    one_round
    expect_eq "すべて失敗すれば通る" "$RC $OUT" "0 problems=false"
    expect_eq "確かめた数" "$(js 'd.rows.length' <"$W/result.json")" 3
    expect_eq "作業フォルダのコードを書き換えない" "$(git diff --name-only -- frontend/src/a.ts)" ""

    printf 'b > 否定|src/a.ts|z\n' | put src/b.test.ts
    run check
    expect_eq "失敗しないテストがあれば誤りにする" "$RC $OUT" "0 problems=true"
    has "どの書き換えかを示す" "書き換えても、テストが失敗しない" "$(problems src/b.test.ts)"
    has "Claude に渡す文にも書く" "書き換えても、テストが失敗しない" "$(cat "$W/feedback.md")"
    expect_eq "ほかのファイルは誤りにしない" "$(problems src/a.test.ts)" ""

    printf 'b > 否定|src/a.ts|無い\n' | put src/b.test.ts
    run check
    has "書き換える前に通らないテストは認めない" "このテストが通らない(failed)" "$(problems src/b.test.ts)"

    not_test
    replace() { node -e 'const f=process.argv[1];const d=JSON.parse(fs.readFileSync(f));d.spots[1].mutants[0].replacement=process.argv[2];fs.writeFileSync(f,JSON.stringify(d))' "$W/picked.json" "$1"; }
    replace BROKEN
    run check
    has "読み込めずに落ちたテストは認めない" "テストのファイルを読み込めない" "$(problems src/b.test.ts)"

    replace HANG
    export KP_MUTATION_TEST_TIMEOUT_MS=3000
    run check
    expect_eq "書き換えると終わらなくなれば、気づいたとみなす" "$RC $OUT" "0 problems=false"
    touch "$GH/slow"
    run check
    has "書き換える前のコードでも終わらなければ、認めない" "書き換える前のコードでも通らない" "$(cat "$W/verdict.json")"
    unset KP_MUTATION_TEST_TIMEOUT_MS
fi

if want "plan.json に無いテストを見つける"; then
    printf 'old > 前から|src/a.ts|x\n' | put src/a.test.ts
    picked_two
    printf 'old > 前から|src/a.ts|x\na > 1を超える|src/a.ts|x > 1 \na > 両方|src/a.ts|&&\n' | put src/a.test.ts
    not_test
    plan "$BOTH" "$NOT"
    one_round
    expect_eq "もとからあるテストは、行に無くてもよい" "$RC $OUT" "0 problems=false"
    before=$(cat frontend/src/a.test.ts)
    echo 'b > 何も見ない|src/a.ts|x' >>frontend/src/b.test.ts
    run check
    has "新しいファイルに足した、行に無いテスト" "「b > 何も見ない」が plan.json に無い" "$(problems src/b.test.ts)"
    expect_eq "ほかのファイルは誤りにしない" "$(problems src/a.test.ts)" ""
    expect_eq "調べたあとに、テストのファイルを元に戻す" "$(cat frontend/src/a.test.ts)" "$before"
    not_test
    echo 'old > 何も見ない|src/a.ts|x' >>frontend/src/a.test.ts
    run check
    has "もとからあるファイルに足した、行に無いテスト" "「old > 何も見ない」が plan.json に無い" "$(problems src/a.test.ts)"
    printf '%s\na > 両方|src/a.ts|x\n' "$before" | put src/a.test.ts
    run check
    has "行にあるテストと同じ名前で足したテスト" "同じ名前のテスト「a > 両方」" "$(problems src/a.test.ts)"
fi

if want "品質チェックの誤りをファイルごとに見つける"; then
    printf 'old > 前から|src/a.ts|x\nexpect(old).toBe(1);\n' | put src/old.test.ts
    picked_two
    good_tests
    not_test
    echo '// UGLY LINT_FIXABLE' >>frontend/src/a.test.ts
    plan "$BOTH" "$NOT"
    one_round
    expect_eq "書式と lint の直せる誤りは、直してから確かめる" "$OUT $(tail -n 1 frontend/src/a.test.ts)" "problems=false // pretty fixed"
    has "直したテストを差分に書く" "+// pretty fixed" "$(cat "$W/tests.patch")"

    echo '// LINT_ERROR' >>frontend/src/b.test.ts
    run check
    has "lint の誤り" "LINT_ERROR" "$(problems src/b.test.ts)"
    expect_eq "ほかのファイルは誤りにしない" "$(problems src/a.test.ts)" ""
    not_test
    echo '// TYPE_ERROR' >>frontend/src/b.test.ts
    run check
    has "型の誤り" "error TS1" "$(problems src/b.test.ts)"
    not_test
    echo 'it.skip("x", () => {});' >>frontend/src/b.test.ts
    printf 'old > 前から|src/a.ts|x\n' | put src/old.test.ts
    run check
    has "テストを飛ばす書き方" "検査を外す書き方" "$(problems src/b.test.ts)"
    has "もとからあるアサーションを消す変更" "検査を外す書き方" "$(problems src/old.test.ts)"
    expect_eq "ほかのファイルは誤りにしない" "$(problems src/a.test.ts)" ""

    fresh_tree
    printf 'export const a = x > 1 && y; // TYPE_ERROR\nexport const b = !z;\n' | put src/a.ts
    good_tests
    run check
    expect_eq "足したテストのほかの型の誤りは、テストのせいにせずに失敗する" "$RC" 1
fi

if want "結果の一覧の誤りを見つける"; then
    picked_two
    good_tests
    bad() {
        run check
        expect_eq "$1: 誤りにする" "$RC $OUT" "0 problems=true"
        has "$1" "$3" "$(js "(d.spots['$2'] ?? []).join(' ')" <"$W/verdict.json")"
    }
    plan "$BOTH" '"kind":"bug","reason":"x"'
    bad "不具合には題名が要る" "$ID2" "title が無い"
    plan "$BOTH" '"kind":"same"'
    bad "理由が要る" "$ID2" "reason が無い"
    plan "$BOTH" '"kind":"other"'
    bad "知らない決め方" "$ID2" "kind が違う"
    plan '"kind":"test","file":"src/old.test.ts","name":"a"' "$SAME"
    bad "変えていないテストのファイル" "$ID1" "変えたテストのファイルでない"
    has "誤りのある箇所のテストは PR に入れない" "$ID1" "$(problems src/a.test.ts)"
    printf '{"rows":[{"id":"%s","mutant":1,%s}]}' "$ID1" "$BOTH" >"$W/plan.json"
    bad "結果の無い書き換え" "$ID1" "行が無い"
    has "Claude に渡す文にも書く" "行が無い" "$(cat "$W/feedback.md")"
fi

if want "PR と記録と不具合の Issue を作る"; then
    picked_two
    good_tests
    plan "$BOTH" "$BUG"
    one_round
    fresh_tree
    run publish
    expect_eq "成功する" "$RC" 0
    expect_eq "テストのファイルだけを、週のブランチに送る" "$(pushed)" frontend/src/a.test.ts
    pr=$(js 'd[0].body' <"$GH/prs")
    expect_eq "PR のブランチとラベル" "$(js 'd[0].headRefName + " " + d[0].labels' <"$GH/prs")" "weekly-mutation-tests/2026-12-26 mutation-survivors"
    # shellcheck disable=SC2016 # バッククォートは Markdown の文字である
    has "足したテストの表" '| `src/a.ts:1` | EqualityOperator | a > 1を超える |' "$pr"
    # shellcheck disable=SC2016 # バッククォートは Markdown の文字である
    has "足さなかった理由" '- `src/a.ts:2` BooleanLiteral: 不具合として起票した(#77)。理由: '"@${ZWSP}someone 失敗する。Closes #${ZWSP}12" "$pr"
    hasnt "Claude の文で、人を呼ばず、Issue を閉じない" '@someone|Closes #12' "$pr$(cat "$GH/issues")"
    expect_eq "不具合を起票する" "$(js 'd[0].title + " " + d[0].labels.join()' <"$GH/issues")" "保存できない kind/bug,area/app"
    has "PR だけを App のトークンで作る" "app: pr create" "$(cat "$GH/log")"
    hasnt "Issue は App のトークンで書かない" 'app: (issue|api)' "$(cat "$GH/log")"
    expect_eq "箇所ごとに1つに数えて記録する" "$(record 'd.counts')" '{"bug":1,"failed":0,"look":0,"same":0,"test":1}'
    expect_eq "調べた箇所と PR と測定を残す" "$(record 'd.handled.join() + " " + d.pr + " " + d.run + " " + d.week')" "$ID1,$ID2 500 5 $WEEK"
    expect_eq "記録の Issue は閉じておく" "$(js 'd[1].title + " " + d[1].state' <"$GH/issues")" "週1回のテスト足しの記録 closed"
    expect_eq "4週間たつまで、上限を見直す案を出さない" "$(js 'd.length' <"$GH/issues")" 2

    count() { echo "$RC $(js 'd.length' <"$GH/prs") $(js 'd.length' <"$GH/issues") $(js 'd.length' <"$GH/comments")"; }
    fresh_tree
    run publish
    expect_eq "終わったあとに動かし直しても、PR も Issue も記録も増えない" "$(count)" "0 1 2 1"
    printf '[]' >"$GH/comments"
    fresh_tree
    run publish
    expect_eq "記録を書く前に失敗した回を動かし直すと、作った PR の番号で記録だけを書く" "$(count) $(record d.pr)" "0 1 2 1 500"
    printf '[]' >"$GH/comments"
    fresh_tree
    GITHUB_RUN_ID=5550
    run publish
    expect_eq "別の実行が今週の PR を作っていれば、何も作らない" "$(count)" "0 1 2 0"
    KP_MUTATION_TEST_NOW=2027-01-02T00:00:00Z
    run publish
    expect_eq "週が替わったあとに動かし直すと、何も作らずに失敗する" "$(count)" "1 1 2 0"
fi

if want "PR を作ったあとに記録を書けなかった週も数える"; then
    picked_two
    good_tests
    plan "$BOTH" "$SAME"
    one_round
    touch "$GH/norecord"
    fresh_tree
    run publish
    expect_eq "記録を書けなければ失敗する" "$RC $(js 'd.length' <"$GH/prs") $(cat "$GH/comments")" "1 1 []"
    # shellcheck disable=SC2016 # バッククォートは Markdown の文字である
    has "足さなかった理由" '- `src/a.ts:2` BooleanLiteral: アプリの動きが変わらない。理由: どちらでも|同じ' "$(js 'd[0].body' <"$GH/prs")"
    rm "$GH/norecord"
    KP_MUTATION_TEST_NOW=2026-12-27T19:17:00Z
    run pick
    expect_eq "同じ週のやり直しの回は、PR を増やさない" "$RC $OUT" "0 go=false"

    KP_MUTATION_TEST_NOW=2027-01-23T22:17:00Z
    measured 6 2027-01-23T00:10:00Z
    run pick
    expect_eq "その週に調べた箇所を選び直さない" "$RC $OUT" "0 go=false"

    printf 'export const c = !v;\n' | put src/c.ts
    commit 2027-01-01T00:00:00Z
    echo 'src/c.ts|BooleanLiteral|!v|v' | report 1
    measured 6 2027-01-23T00:10:00Z
    run pick
    printf '{"rows":[{"id":"%s","mutant":1,%s}]}' "$(picked 'd.spots[0].id')" "$SAME" >"$W/plan.json"
    one_round
    run publish
    expect_eq "次に動いた回が、抜けた記録を書き足す" "$RC $(js 'd.map((c) => JSON.parse(c.body.match(/v1 (\{.*?\}) -->/)[1])).map((r) => r.week + ":" + (r.pr ?? "")).join()' <"$GH/comments")" "0 $WEEK:500,$((WEEK + 4)):"
    has "4週間後の案に、抜けた週の数を載せる" "| 2026-12-26 | 1 | 1 | 0 | 0 | 0 | 2 | #500 |" "$(js 'd.at(-1).body' <"$GH/issues")"
fi

if want "確かめを通ったファイルだけを PR にする"; then
    picked_two
    good_tests
    printf 'b > 否定|src/a.ts|z\n' | put src/b.test.ts
    plan "$BOTH" "$NOT"
    one_round
    fresh_tree
    run publish
    expect_eq "通ったファイルだけを送る" "$RC $(pushed)" "0 frontend/src/a.test.ts"
    hasnt "落としたテストを PR の本文に書かない" 'b > 否定' "$(js 'd[0].body' <"$GH/prs")"
    expect_eq "書けなかった箇所として記録する" "$(record 'd.failed.join() + " " + d.handled.join() + " " + d.counts.failed')" "$ID2 $ID1 1"
fi

if want "テストを書けなかった箇所の不具合も起票する"; then
    picked_two
    printf 'a > 1を超える|src/a.ts|x\n' | put src/a.test.ts
    plan "$BUG" "$SAME"
    one_round
    expect_eq "テストの誤りを見つける" "$RC $OUT" "0 problems=true"
    run publish
    expect_eq "不具合を起票し、箇所は書けなかったものとして記録する" "$RC $(js 'd[0].title' <"$GH/issues") $(record 'd.failed.join()')" "0 保存できない $ID1"
fi

if want "長い題名の不具合も起票する"; then
    picked_two
    plan "$SAME" "\"kind\":\"bug\",\"title\":\"$(printf '長%.0s' $(seq 1 300))\",\"reason\":\"x\""
    good_tests
    one_round
    run publish
    expect_eq "GitHub が受け付ける長さに切る" "$RC $(js 'd[0].title.length <= 256 && d[0].labels[0]' <"$GH/issues")" "0 kind/bug"
fi

if want "足すテストが無い週"; then
    picked_two
    plan_same
    one_round
    expect_eq "差分が無くても通る" "$RC $OUT" "0 problems=false"
    run publish
    expect_eq "PR を作らずに記録する" "$RC $(cat "$GH/prs") $(record 'd.counts.same + " " + (d.pr ?? "なし")')" "0 [] 2 なし"
fi

if want "4週間後に上限の数を見直す案を出す"; then
    picked_two
    review() {
        printf '[]' >"$GH/comments"
        past $((WEEK - 4)) "$1"
        plan_same
        one_round
        run publish
        BODY=$(js 'd.at(-1).body' <"$GH/issues")
    }
    review '{"counts":{"test":15,"same":2,"look":1,"bug":0,"failed":2},"pr":3,"candidates":800}'
    expect_eq "案を起票する" "$RC $(js 'd.at(-1).title' <"$GH/issues")" "0 週1回のテスト足しで1回に扱う箇所の上限を見直す"
    has "所有者を呼ぶ" "@o" "$BODY"
    has "前の週の数" "| 2026-11-28 | 15 | 2 | 1 | 0 | 2 | 800 | #3 |" "$BODY"
    has "今週の数" "| 2026-12-26 | 0 | 2 | 0 | 0 | 0 | 2 | なし |" "$BODY"
    has "案" "変えずに 20 か所" "$BODY"
    expect_eq "案の番号を記録する" "$(record 'd.review_issue')" 78
    fresh_tree
    run publish
    expect_eq "2回目は出さない" "$RC $(js 'd.length' <"$GH/issues")" "0 2"
    review '{"counts":{"test":38,"same":0,"look":0,"bug":0,"failed":0}}'
    has "ほとんどを扱い終えていれば、増やす案にする" "増やして 30 か所" "$BODY"
    review '{"counts":{"test":4,"same":0,"look":0,"bug":0,"failed":6}}'
    has "書けない箇所が多ければ、減らす案にする" "減らして 10 か所" "$BODY"
fi

finish_tests
