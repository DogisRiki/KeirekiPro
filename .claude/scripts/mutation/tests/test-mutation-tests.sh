#!/bin/bash
# =====================================================================
# 週1回のテスト足しのプログラム(mutation-tests.pl、select.mjs、check.mjs)のテスト
#
# 実行(node が要るので、コンテナで流す。作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash git perl nodejs >/dev/null 2>&1 && bash /w/.claude/scripts/mutation/tests/test-mutation-tests.sh'
# 場合を選んで流す: docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す
# 場合ごとに、偽の git のリポジトリと、偽の gh と、偽の vitest を作る。GitHub にも本物のコンテナにも触れない。
# =====================================================================
set -u

SRC="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$SRC/../../../.github/scripts/tests/lib-test.sh"
CASE_HOOK=new_case
ORIG_PATH=$PATH
has() { if grep -qF -- "$2" <<<"$3"; then ok "$1"; else ng "$1(「$2」が無い: $3)"; fi; }

# 標準入力の JSON を d に読み、式の値を出す: js '<式>'
js() { node -e 'const d = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

g() { git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

new_case() {
    show_case "$1"
    export GH="$WORK/$RAN/gh"
    REPO="$WORK/$RAN/repo"
    W="$REPO/frontend/reports/weekly-mutation-tests"
    mkdir -p "$GH/artifacts" "$WORK/$RAN/bin" "$REPO/.claude/scripts/parallel" "$REPO/.claude/scripts/usage" "$REPO/frontend/src" "$REPO/frontend/node_modules/.bin"
    cp -r "$SRC" "$REPO/.claude/scripts/mutation"
    cp "$SRC/../usage/read-retry.pl" "$REPO/.claude/scripts/usage/"
    # 本物の run-check.sh の代わりに、コンテナを使わずに同じコマンドを動かす
    # shellcheck disable=SC2016 # 書いたファイルを動かすときに展開する
    printf '%s\n' '[ "$1 $2" = "--wait frontend" ] || exit 9' 'shift 2' 'cd frontend && "$@"' >"$REPO/.claude/scripts/parallel/run-check.sh"
    printf '[]' | tee "$GH/issues" "$GH/comments" "$GH/prs" >"$GH/runs"
    : >"$GH/log"
    fake_gh >"$WORK/$RAN/bin/gh"
    fake_vitest >"$REPO/frontend/node_modules/.bin/vitest"
    chmod +x "$WORK/$RAN/bin/gh" "$REPO/frontend/node_modules/.bin/vitest"
    shards 1
    PATH="$WORK/$RAN/bin:$ORIG_PATH"
    cd "$REPO" || exit 1
    git -c init.defaultBranch=main init -q .
    printf '/frontend/reports/\n/frontend/node_modules\n' >.gitignore
    # 2026-12-26 は土曜。測定は 00:10、テスト足しは翌日の日曜に始まる
    export KP_MUTATION_TEST_NOW=2026-12-27T01:00:00Z
}

# 使い方: shards <全体の測定の組の数>
shards() { mkdir -p "$REPO/.github/workflows" && printf "env:\n  STRYKER_SHARDS: '%s'\n" "$1" >"$REPO/.github/workflows/mutation-report.yaml"; }

fake_gh() {
    cat <<'EOF'
#!/usr/bin/env node
const fs = require("fs");
const path = require("path");
const dir = process.env.GH;
const args = process.argv.slice(2);
const read = (n) => fs.readFileSync(path.join(dir, n), "utf8");
const all = args.join(" ");
const comments = () => JSON.parse(read("comments"));
// 実行ごとの成果物。artifacts-<実行の番号> が無ければ、artifacts を使う
const artifacts = (run) => [path.join(dir, "artifacts-" + run), path.join(dir, "artifacts")].find((d) => fs.existsSync(d));
const after = (flag) => args[args.indexOf(flag) + 1];
if (/^api --paginate \S+\/comments\?/.test(all)) console.log(read("comments"));
else if (/^api --paginate \S+\/artifacts\?/.test(all)) console.log(JSON.stringify(fs.readdirSync(artifacts(all.match(/runs\/(\d+)/)[1]))));
else if (all.startsWith("api --paginate ")) console.log(read("issues"));
else if (all.startsWith("pr list ")) console.log(read("prs"));
else if (all.startsWith("pr view ")) console.log(read("pr"));
else if (all.startsWith("run list ")) console.log(JSON.stringify(JSON.parse(read("runs")).filter((r) => after("--status") === "completed" || r.conclusion === after("--status"))));
else if (all.startsWith("run download ")) {
    const names = fs.readdirSync(artifacts(args[2])).filter((n) => n.startsWith(after("--pattern").replace("*", "")));
    if (!names.length) { console.error("no artifact matches any of the names or patterns provided"); process.exit(1); }
    names.forEach((n) => fs.cpSync(path.join(artifacts(args[2]), n), path.join(after("--dir"), n), { recursive: true }));
}
else if (args[0] === "api") {
    const body = fs.readFileSync(after("-F").replace("body=@", ""), "utf8");
    let list = comments();
    let id = Number((all.match(/issues\/comments\/(\d+)/) || [])[1]);
    if (id) list = list.map((c) => (c.id === id ? { ...c, body } : c));
    else {
        // ほかの PC が、この PC の直前に書いた場面を作る
        if (fs.existsSync(path.join(dir, "race"))) list.push({ id: 900, author_association: "OWNER", body: read("race") });
        id = 1000 + list.length;
        list.push({ id, author_association: "OWNER", body });
    }
    fs.writeFileSync(path.join(dir, "comments"), JSON.stringify(list));
    console.log(id);
} else {
    fs.appendFileSync(path.join(dir, "log"), all + "\n");
    if (all.startsWith("issue create ")) {
        fs.writeFileSync(path.join(dir, "issues"), JSON.stringify([{ number: 77, author_association: "OWNER", state: "closed", locked: true }]));
        console.log("https://github.com/o/r/issues/77");
    }
}
EOF
}

# テストのファイルの1行を「<名前> <ソースのファイル> <あれば通る文字列>」と読む。
# ソースに BROKEN があれば、テストのファイルを読み込めなかったときの報告を書く
fake_vitest() {
    cat <<'EOF'
#!/usr/bin/env node
const fs = require("fs");
const path = require("path");
const args = process.argv.slice(2);
const file = args.find((a) => a.startsWith("src/"));
const pattern = new RegExp(args[args.indexOf("-t") + 1]);
const rows = fs.readFileSync(file, "utf8").trim().split("\n").map((l) => l.split("|"));
const assertionResults = rows.map(([name, source, text]) => {
    const code = fs.readFileSync(source, "utf8");
    // 終わらないテスト。GH/slow があれば、そのあとは書き換える前のコードでも終わらない
    if (pattern.test(name) && (code.includes("HANG") || fs.existsSync(path.join(process.env.GH, "hung")))) {
        if (fs.existsSync(path.join(process.env.GH, "slow"))) fs.writeFileSync(path.join(process.env.GH, "hung"), "");
        for (;;);
    }
    const status = !pattern.test(name) ? "skipped" : code.includes(text) ? "passed" : "failed";
    return { ancestorTitles: name.split(" > ").slice(0, -1), title: name.split(" > ").pop(), status, failureMessages: status === "failed" ? ["AssertionError: x"] : [], broken: code.includes("BROKEN") };
});
const broken = assertionResults.some((r) => r.broken);
fs.writeFileSync(args.find((a) => a.startsWith("--outputFile=")).slice(13), JSON.stringify({ testResults: [{ assertionResults: broken ? [] : assertionResults }] }));
EOF
}

# 使い方: put <frontend からの相対パス>。標準入力を書く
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

# 使い方: run <引数…>。OUT に標準出力、ERR に標準エラー、RC に終了コードを入れる
run() {
    OUT=$(perl .claude/scripts/mutation/mutation-tests.pl "$@" 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
}
picked() { js "$1" <"$W/picked.json"; }
places() { picked 'd.spots.map((s) => s.file + ":" + s.line).join(" ")'; }
record() { js 'JSON.parse(d.at(-1).body.match(/v1 (\{.*?\}) -->/)[1])' <"$GH/comments" | js "$1"; }
# 使い方: past <週の始めの土曜からの日の番号> <JSON の残り>。前の記録のコメントを1つ足す
past() {
    node -e '
        const fs = require("fs");
        const f = process.env.GH + "/comments";
        const list = JSON.parse(fs.readFileSync(f, "utf8"));
        const r = { week: Number(process.argv[1]), folder: "aaaaaaaaaaaa", ...JSON.parse(process.argv[2]) };
        list.push({ id: 100 + list.length, author_association: process.argv[3] || "OWNER", body: "<!-- keirekipro-mutation-tests-record:v1 " + JSON.stringify(r) + " -->\n" });
        fs.writeFileSync(f, JSON.stringify(list));
        fs.writeFileSync(process.env.GH + "/issues", JSON.stringify([{ number: 77, author_association: "OWNER", state: "closed", locked: true }]));
    ' "$@"
}
WEEK=$(node -p 'Math.floor((Date.parse("2026-12-27T01:00:00Z") / 864e5 - 2) / 7)')

# 2つの箇所(src/a.ts の1行目に2つの書き換え、2行目に1つ)を選び終えたところまで進める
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
good_tests() { printf 'a > 1を超える|src/a.ts|x > 1 \na > 両方|src/a.ts|&&\na > 否定|src/a.ts|!z\n' | put src/a.test.ts; }
SAME='"kind":"same","reason":"どちらでも|同じ"'
BOTH='"kind":"test","file":"src/a.test.ts","name":"a > 両方"'
NOT='"kind":"test","file":"src/a.test.ts","name":"a > 否定"'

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

if want "見た目か文言だけと分かった箇所を替える"; then
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do echo "export const v$i = !w$i;"; done | put src/many.ts
    commit 2026-12-01T00:00:00Z
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22; do echo "src/many.ts|BooleanLiteral|!w$i;|w$i;"; done | report 1
    measured 5
    run pick
    ID1=$(picked 'd.spots[0].id')
    ID2=$(picked 'd.spots[1].id')
    echo "{\"rows\":[{\"id\":\"$ID1\",\"mutant\":1,\"kind\":\"look\",\"reason\":\"x\"}]}" >"$W/plan.json"
    run check
    has "見た目だけの箇所を残したまま進めない" "$ID1: 見た目か文言だけの箇所は、look で次の候補に替える" "$ERR"
    run look --id "$ID1"
    expect_eq "次の候補を足す" "$RC $(picked 'd.spots.length + " " + d.spots[0].line + " " + d.spots.at(-1).line')" "0 20 2 21"
    expect_eq "足した箇所を示す" "$(js 'd.added.length + " " + d.look' <<<"$OUT")" "1 1"
    run look --id "$ID1"
    expect_eq "選んでいない箇所は受け付けない" "$RC" 1
    run pick
    expect_eq "同じ週に始め直しても、選び直さない" "$(picked 'd.spots[0].line + " " + d.spots.at(-1).line')" "2 21"
    run look --id "$ID2,$(picked 'd.spots[1].id')"
    expect_eq "候補が足りなければ、ある分だけにする" "$(picked 'd.spots.length + " " + d.counts.picked.rest')" "19 19"
    node -e 'const d=JSON.parse(fs.readFileSync(process.argv[1]));console.log(JSON.stringify({rows:d.spots.map((s)=>({id:s.id,mutant:1,kind:"same",reason:"x"}))}))' "$W/picked.json" >"$W/plan.json"
    run check
    run publish
    expect_eq "替えた数を記録する" "$RC $(record 'd.counts.look + " " + d.counts.same')" "0 3 19"
    expect_eq "次の週に選び直さない" "$(record "d.handled.includes('$ID1') && d.handled.length")" 22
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
    expect_eq "backend だけを測れずに失敗した実行の結果も使う" "$RC $(js 'd.run' <<<"$OUT")" "0 7"
    mkdir -p "$GH/artifacts-8/stryker-report-1/mutation" "$GH/artifacts-9"
    cp -r "$GH/artifacts/stryker-report-1" "$GH/artifacts-9/"
    cp "$GH/artifacts/stryker-report-1/mutation/mutation.json" "$GH/artifacts-8/stryker-report-1/mutation/"
    mkdir -p "$GH/artifacts-8/stryker-report-2" "$GH/artifacts-10/gremlins-report"
    runs 10 9 8 7
    run pick
    expect_eq "結果の欠けた組がある実行は使わない" "$RC $(js 'd.run' <<<"$OUT")" "0 7"
    printf '[]' >"$GH/comments"
    past $((WEEK - 1)) '{"done":true,"run":7}'
    run pick
    expect_eq "使った測定より古いものへ戻らない" "$RC" 2
fi

if want "選ぶ順と数の上限"; then
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21; do echo "export const v$i = !w$i;"; done | put src/lib/many.ts
    printf 'export const old = !p;\nexport const s = "";\n' | put src/hooks/mix.ts
    echo 'export const login = !q;' | put src/features/auth/login.ts
    echo 'export const out = !r;' | put src/hooks/useLogout.ts
    commit 2026-12-01T00:00:00Z
    printf 'export const old = !p;\nexport const s = "";\nexport const fresh = !n;\n' | put src/hooks/mix.ts
    commit 2026-12-22T00:00:00Z
    for i in 21 20 19 18 17 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1; do echo "src/lib/many.ts|BooleanLiteral|!w$i;|w$i;"; done | report 1
    report 2 <<'EOF'
src/hooks/mix.ts|BooleanLiteral|!p|p
src/hooks/mix.ts|StringLiteral|""|"x"
src/hooks/mix.ts|BooleanLiteral|!n|n
src/features/auth/login.ts|BooleanLiteral|!q|q|NoCoverage
src/hooks/useLogout.ts|BooleanLiteral|!r|r
src/lib/many.ts|BooleanLiteral|!w1;|w1;|Killed
EOF
    # Killed の行だけのファイルを足さないよう、組2の many.ts は消す
    node -e 'const fs=require("fs");const f=process.argv[1];const d=JSON.parse(fs.readFileSync(f));delete d.files["src/lib/many.ts"];d.files["src/lib/killed.ts"]={source:"",mutants:[]};fs.writeFileSync(f,JSON.stringify(d))' "$GH/artifacts/stryker-report-2/mutation/mutation.json"
    measured 5
    run pick
    expect_eq "成功する" "$RC" 0
    expect_eq "20か所まで" "$(picked 'd.spots.length')" 20
    expect_eq "変わったコード、ログインとユーザー設定、残りの順" "$(picked 'd.spots.slice(0, 5).map((s) => s.file + ":" + s.line).join(" ")')" \
        "src/hooks/mix.ts:3 src/features/auth/login.ts:1 src/hooks/useLogout.ts:1 src/lib/many.ts:1 src/lib/many.ts:2"
    expect_eq "候補の数" "$(js 'd.counts.candidates' <<<"$OUT")" '{"changed":1,"login-and-user":2,"rest":23}'
    hidden=$(js 'd.map((c) => c.body).join("")' <"$GH/comments")
    if grep -q 'many\|mix' <<<"$hidden"; then ng "選ばなかった箇所を GitHub に書かない($hidden)"; else ok "選ばなかった箇所を GitHub に書かない"; fi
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
    past $((WEEK - 2)) "{\"done\":true,\"run\":3,\"handled\":[\"$ID1\"]}"
    past $((WEEK - 1)) "{\"done\":true,\"run\":4,\"handled\":[\"$ID2\"]}" NONE
    # 上に行が増えても、同じ箇所とみなす
    printf '// added\nexport const a = x > 1 && y;\nexport const b = !z;\n' | put src/a.ts
    run pick
    expect_eq "途中の週は、同じ作業フォルダが続きから始められる" "$RC" 0
    expect_eq "関係者の記録にある箇所だけを外す" "$(picked 'd.spots.map((s) => s.id).join()')" "$ID2"
fi

if want "週に1回だけ進める"; then
    picked_two
    expect_eq "記録の Issue を閉じてロックする" "$(grep -c '^issue close 77 \|^issue lock 77' "$GH/log")" 2
    expect_eq "始めたことを記録する" "$(record 'd.week')" "$WEEK"
    saved=$(cat "$GH/comments")

    g worktree add -q "$WORK/$RAN/second" HEAD
    (cd "$WORK/$RAN/second" && perl .claude/scripts/mutation/mutation-tests.pl pick >"$WORK/out2" 2>&1)
    expect_eq "同じ PC の別の作業フォルダは進めない" "$?" 2

    # 前の週に選んだ箇所の PR が、週が変わったあとに作られた場面
    printf '[{"number":9,"createdAt":"2026-12-26T00:00:00Z","headRefName":"late"}]' >"$GH/prs"
    run pick
    expect_eq "今週の PR があれば進めない" "$RC" 2
    has "PR の番号を示す" "#9" "$ERR"
    printf '[{"number":9,"createdAt":"2026-12-25T23:59:59Z","headRefName":"late"}]' >"$GH/prs"
    run pick
    expect_eq "前の週に作られた PR は数えない" "$RC" 0
    printf '[]' >"$GH/prs"

    printf '[]' >"$GH/comments"
    past "$WEEK" '{}'
    run pick
    expect_eq "ほかの PC が始めていれば進めない" "$RC" 2

    printf '[]' >"$GH/comments"
    past "$WEEK" '{"done":true,"run":4}'
    run pick
    expect_eq "今週の分が終わっていれば進めない" "$RC" 2

    printf '[]' >"$GH/comments"
    past $((WEEK - 1)) '{"done":true,"run":5}'
    run pick
    expect_eq "新しい測定が無ければ進めない" "$RC" 2

    printf '[]' >"$GH/comments"
    printf '<!-- keirekipro-mutation-tests-record:v1 {"week":%s,"folder":"bbbbbbbbbbbb"} -->' "$WEEK" >"$GH/race"
    run pick
    expect_eq "同時に始めたときは、先に書いた作業フォルダだけが進む" "$RC" 2
    rm "$GH/race"

    printf '[]' >"$GH/runs"
    printf '%s' "$saved" >"$GH/comments"
    run pick
    expect_eq "測定が無ければ進めない" "$RC" 2

    KP_MUTATION_TEST_NOW=2027-01-02T00:00:00Z
    measured 6
    run pick
    expect_eq "次の土曜から、次の週になる" "$RC" 0
    expect_eq "次の週の記録を足す" "$(record 'd.week')" $((WEEK + 1))
fi

if want "足したテストが書き換えで失敗することを確かめる"; then
    picked_two
    good_tests
    plan "$BOTH" "$NOT"
    before=$(cat frontend/src/a.ts)
    run check
    expect_eq "すべて失敗すれば通る" "$RC $ERR" "0 "
    expect_eq "確かめた数" "$(js 'd.checked' <<<"$OUT")" 3
    expect_eq "作業フォルダのコードを書き換えない" "$(cat frontend/src/a.ts)" "$before"

    printf 'a > 1を超える|src/a.ts|x > 1 \na > 両方|src/a.ts|&&\na > 否定|src/a.ts|z\n' | put src/a.test.ts
    run check
    expect_eq "失敗しないテストがあれば通さない" "$RC" 2
    has "どの書き換えかを示す" "$ID2 の 1: 書き換えても、テストが失敗しない" "$ERR"

    printf 'a > 1を超える|src/a.ts|x > 1 \na > 両方|src/a.ts|&&\na > 否定|src/a.ts|無い\n' | put src/a.test.ts
    run check
    has "書き換える前に通らないテストは認めない" "このテストが通らない(failed)" "$ERR"

    good_tests
    node -e 'const f=process.argv[1];const d=JSON.parse(fs.readFileSync(f));d.spots[1].mutants[0].replacement="BROKEN";fs.writeFileSync(f,JSON.stringify(d))' "$W/picked.json"
    run check
    has "読み込めずに落ちたテストは認めない" "テストのファイルを読み込めない" "$ERR"

    node -e 'const f=process.argv[1];const d=JSON.parse(fs.readFileSync(f));d.spots[1].mutants[0].replacement="HANG";fs.writeFileSync(f,JSON.stringify(d))' "$W/picked.json"
    export KP_MUTATION_TEST_TIMEOUT_MS=3000
    run check
    expect_eq "書き換えると終わらなくなれば、気づいたとみなす" "$RC $ERR" "0 "
    touch "$GH/slow"
    run check
    has "書き換える前のコードでも終わらなければ、認めない" "書き換える前のコードでも通らない" "$ERR"
    unset KP_MUTATION_TEST_TIMEOUT_MS
fi

if want "結果の一覧の誤りを見つける"; then
    picked_two
    good_tests
    plan "$BOTH" '"kind":"bug","reason":"x"'
    run check
    expect_eq "通さない" "$RC" 2
    has "不具合には Issue の番号が要る" "起票した番号が issue に無い" "$ERR"
    plan "$BOTH" '"kind":"same"'
    run check
    has "理由が要る" "reason が無い" "$ERR"
    plan "$BOTH" '"kind":"test","file":"src/old.test.ts","name":"a"'
    run check
    has "変えていないテストのファイルは認めない" "この作業で変えたテストのファイルでない" "$ERR"
    plan '"kind":"held"' "$NOT"
    run check
    has "公開できない書き換えと、ほかの書き換えを、同じ箇所に混ぜない" "$ID1: held のある箇所は" "$ERR"
    printf '{"rows":[]}' >"$W/plan.json"
    run check
    has "結果の無い書き換えを示す" "$ID1 の 2: 結果が無い" "$ERR"
fi

if want "テストのほかのファイルを変えたら進めない"; then
    picked_two
    good_tests
    plan "$BOTH" "$NOT"
    printf 'export const a = x > 1 && y;\nexport const b = !z; // x\n' | put src/a.ts
    run check
    expect_eq "コードの変更を見つける" "$RC" 2
    has "ファイルを示す" "frontend/src/a.ts" "$ERR"
    git checkout -q -- frontend/src/a.ts
    echo x | put src/__tests__/data.ts
    run check
    expect_eq "テストのフォルダの部品は認める" "$RC" 0
    echo x | put src/test/util.ts
    run body --out "$WORK/body.md"
    expect_eq "確かめたあとに足したファイルも見つける" "$RC" 2
fi

if want "PR の本文と記録を書く"; then
    picked_two
    good_tests
    plan "$BOTH" "$SAME"
    run body --out "$WORK/body.md"
    expect_eq "確かめる前は作らない" "$RC" 2
    run check
    run body --out "$WORK/body.md"
    expect_eq "確かめたあとは作る" "$RC" 0
    printf '[{"number":9,"createdAt":"2026-12-27T00:00:00Z","headRefName":"other"}]' >"$GH/prs"
    run body --out "$WORK/body.md"
    expect_eq "選んだあとに、ほかのブランチの PR が作られていれば作らない" "$RC" 2
    printf '[{"number":9,"createdAt":"2026-12-27T00:00:00Z","headRefName":"main"}]' >"$GH/prs"
    run body --out "$WORK/body.md"
    expect_eq "このブランチの PR の本文は作り直せる" "$RC" 0
    # shellcheck disable=SC2016 # バッククォートは Markdown の文字である
    has "足したテストの表" '| `src/a.ts:1` | EqualityOperator | a > 1を超える |' "$(cat "$WORK/body.md")"
    # shellcheck disable=SC2016 # バッククォートは Markdown の文字である
    has "足さなかった理由" '- `src/a.ts:2` BooleanLiteral: アプリの動きが変わらない。理由: どちらでも|同じ' "$(cat "$WORK/body.md")"

    node -e 'console.log(JSON.stringify({body: fs.readFileSync(process.argv[1],"utf8"), files:[{path:"frontend/src/a.test.ts"},{path:"frontend/src/a.ts"}]}))' "$WORK/body.md" >"$GH/pr"
    run publish --pr 12
    expect_eq "PR がテストのほかを変えていれば記録しない" "$RC" 2
    node -e 'console.log(JSON.stringify({body: fs.readFileSync(process.argv[1],"utf8"), files:[{path:"frontend/src/a.test.ts"}]}))' "$WORK/body.md" >"$GH/pr"
    run publish
    expect_eq "テストを足したのに PR の番号が無ければ失敗する" "$RC" 1
    run publish --pr 12
    expect_eq "記録する" "$RC" 0
    expect_eq "箇所ごとに1つに数える" "$(record 'd.counts')" '{"bug":0,"look":0,"same":1,"test":1}'
    expect_eq "調べた箇所と PR を残す" "$(record 'd.handled.join() + " " + d.pr')" "$ID1,$ID2 12"
    expect_eq "同じコメントを書き直す" "$(js 'd.length' <"$GH/comments")" 1
    expect_eq "見直しの時期でない" "$(js 'd.review' <<<"$OUT")" null

    echo 'a > 足した|src/a.ts|x' >>frontend/src/a.test.ts
    run body --out "$WORK/body.md"
    expect_eq "確かめたあとにテストが変わったら作らない" "$RC" 2
fi

if want "セキュリティの穴に関わる箇所を公開しない"; then
    picked_two
    good_tests
    plan "$BOTH" '"kind":"held"'
    run check
    expect_eq "チャットに書くための数を出す" "$RC $(js 'd.held' <<<"$OUT")" "0 1"
    run body --out "$WORK/body.md"
    if grep -q 'a\.ts:2\|held' "$WORK/body.md"; then ng "PR の本文に書かない($(cat "$WORK/body.md"))"; else ok "PR の本文に書かない"; fi
    node -e 'console.log(JSON.stringify({body: fs.readFileSync(process.argv[1],"utf8"), files:[{path:"frontend/src/a.test.ts"}]}))' "$WORK/body.md" >"$GH/pr"
    run publish --pr 12
    expect_eq "記録に書かない" "$RC $(record 'd.handled.join() + " " + d.counts.test')" "0 $ID1 1"
fi

if want "足すテストが無い週"; then
    picked_two
    printf '{"rows":[{"id":"%s","mutant":1,%s},{"id":"%s","mutant":2,%s},{"id":"%s","mutant":1,"kind":"bug","reason":"x","issue":8}]}' "$ID1" "$SAME" "$ID1" "$SAME" "$ID2" >"$W/plan.json"
    run check
    expect_eq "vitest を動かさずに通る" "$RC" 0
    run publish --pr 12
    expect_eq "PR の番号を受け付けない" "$RC" 1
    run publish
    expect_eq "PR の無い記録を書く" "$RC $(record 'd.counts')" '0 {"bug":1,"look":0,"same":1,"test":0}'
fi

if want "4週間後に上限の数を見直す"; then
    picked_two
    past $((WEEK - 4)) '{"done":true,"run":1,"counts":{"test":15},"pr":3,"candidates":800}'
    printf '{"rows":[{"id":"%s","mutant":1,%s},{"id":"%s","mutant":2,%s},{"id":"%s","mutant":1,%s}]}' "$ID1" "$SAME" "$ID1" "$SAME" "$ID2" "$SAME" >"$W/plan.json"
    run check
    run publish
    expect_eq "それまでの週の数を出す" "$(js 'd.review.limit + " " + d.review.weeks.map((w) => w.week + ":" + (w.counts.test ?? "-")).join(" ")' <<<"$OUT")" "20 2026-11-28:15 2026-12-26:0"
    run reviewed --issue 40
    expect_eq "案を出したことを記録する" "$RC" 0
    run publish
    expect_eq "2回目は出さない" "$(js 'd.review' <<<"$OUT")" null
fi

finish_tests
