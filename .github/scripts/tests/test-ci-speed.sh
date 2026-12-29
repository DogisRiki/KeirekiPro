#!/bin/bash
# =====================================================================
# 週1回の、遅い検査の直しのプログラム(ci-speed.pl)のテスト
#
# 実行(node が要るので、コンテナで流す。作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash coreutils git jq perl nodejs >/dev/null 2>&1 && bash /w/.github/scripts/tests/test-ci-speed.sh'
# 場合を選んで流す: docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す
# 場合ごとに、偽の git のリポジトリと、偽の gh と docker を作る。GitHub には触れない。
# =====================================================================
# 記録の Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -u

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
CASE_HOOK=new_case
ORIG_PATH=$PATH
ZWSP=$(printf '\342\200\213')
has() { if grep -qF -- "$2" <<<"$3"; then ok "$1"; else ng "$1(「$2」が無い: $3)"; fi; }
hasnt() { if grep -qF -- "$2" <<<"$3"; then ng "$1(「$2」がある: $3)"; else ok "$1"; fi; }
# 標準入力の JSON を d に読み、式の値を出す: js '<式>'
js() { node -e 'const d = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }
g() { git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

new_case() {
    show_case "$1"
    export GH="$WORK/$RAN/gh"
    REPO="$WORK/$RAN/repo"
    W="$REPO/ci-speed-work"
    mkdir -p "$GH" "$WORK/$RAN/bin" "$REPO/.claude/scripts/retro" "$REPO/.github/workflows"
    cp -r "$ROOT/.github/scripts" "$REPO/.github/scripts"
    # check は、写しの中のテストをすべて流す。このテスト自身を流し続けないように、テストを置き換える
    rm -r "$REPO/.github/scripts/tests"
    mkdir "$REPO/.github/scripts/tests"
    printf '#!/bin/bash\n! grep -q BROKEN "$(dirname "$0")/../tool.sh"\n' >"$REPO/.github/scripts/tests/test-tool.sh"
    echo 'process.exit(require("fs").readFileSync(".github/workflows/a.yaml", "utf8").includes("RELEASE_BROKEN") ? 1 : 0);' >"$REPO/.github/scripts/tests/test-release-gate.cjs"
    echo 'import "./test-release-gate.cjs";' >"$REPO/.github/scripts/tests/test-release-gate.mjs"
    cp "$ROOT/.github/labels.json" "$REPO/.github/"
    echo '# 規約' >"$REPO/CLAUDE.md"
    echo 'echo slow' >"$REPO/.github/scripts/tool.sh"
    cp "$ROOT/.claude/scripts/retro/read-retry.pl" "$REPO/.claude/scripts/retro/"
    cp "$ROOT/.github/workflows/guardrails.yaml" "$REPO/.github/workflows/"
    # 版の書き場所の検査が読む一覧。写したワークフローの分だけにする
    mkdir "$REPO/.github/audit"
    jq '.tools = {} | .excluded |= map(select(.file == ".github/workflows/guardrails.yaml"))' "$ROOT/.github/ci-tool-versions.json" >"$REPO/.github/ci-tool-versions.json"
    echo '{"targets":[]}' >"$REPO/.github/audit/inventory-targets.json"
    printf '[]' | tee "$GH/runs" "$GH/issues" "$GH/comments" "$GH/prs" "$GH/reviews" "$GH/statuses" >"$GH/closed"
    : >"$GH/log"
    fake_gh >"$WORK/$RAN/bin/gh"
    printf '#!/bin/bash\nif grep -rn LINT_ERROR .github; then exit 1; fi\ncat >/dev/null\n' >"$WORK/$RAN/bin/docker"
    chmod +x "$WORK/$RAN/bin/gh" "$WORK/$RAN/bin/docker"
    PATH="$WORK/$RAN/bin:$ORIG_PATH"
    cd "$REPO" || exit 1
    git -c init.defaultBranch=main init -q .
    git init -q --bare "$WORK/$RAN/origin.git"
    git remote add origin "$WORK/$RAN/origin.git"
    printf 'name: A\non:\n  pull_request:\n    branches: [main]\n  push:\n    branches: [main]\njobs: {}\n' >.github/workflows/a.yaml
    printf 'name: Nightly\non:\n  schedule:\n    - cron: "0 0 * * *"\njobs: {}\n' >.github/workflows/nightly.yaml
    commit_main 2026-12-01T00:00:00Z '土台'
    # 2026-12-27 は日曜
    export KP_CI_SPEED_NOW=2026-12-27T00:47:00Z
    export GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=555 GH_TOKEN=job APP_TOKEN=app
}
commit_main() { g add -A && GIT_COMMITTER_DATE="$1" GIT_AUTHOR_DATE="$1" g commit -q -m "$2" && git update-ref refs/remotes/origin/main HEAD; }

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
const exists = (n) => fs.existsSync(path.join(dir, n));
const after = (flag) => (args.includes(flag) ? args[args.indexOf(flag) + 1] : undefined);
const say = (v) => {
    if (args.includes("--slurp")) v = [v];
    const jq = after("--jq");
    process.stdout.write(jq ? execFileSync("jq", [jq === ".id" ? "-r" : "-c", jq], { input: JSON.stringify(v) }) : JSON.stringify(v) + "\n");
};
const bot = { login: "github-actions[bot]" };
const url = args.find((a) => a.startsWith("repos/")) ?? "";
const at = (re) => (url.match(re) || [])[1];
if (exists("down")) { console.error("HTTP 403: down"); process.exit(1); }
fs.appendFileSync(path.join(dir, "log"), process.env.GH_TOKEN + ": " + all.split("\n")[0] + "\n");
const jobs = () => load("runs").flatMap((r) => r.jobs);
if (args[1] === "graphql") {
    if (!/^query=query.*checkRuns/.test(after("-f"))) { console.error("graphql の問い合わせが無い"); process.exit(1); }
    const ids = args.filter((a) => a.startsWith("ids[]=")).map((a) => Number(a.slice(10)));
    say({ data: { nodes: [null, ...load("runs").filter((r) => ids.includes(r.id)).map((r) => ({
        workflowRun: { databaseId: r.id },
        checkRuns: { nodes: r.jobs.map((j) => ({ databaseId: j.id, name: j.name, conclusion: j.conclusion, startedAt: j.started_at, completedAt: j.completed_at })) },
    }))] } });
}
else if (args[0] === "api" && after("-F")) {
    if (exists("norecord")) { console.error("HTTP 502"); process.exit(1); }
    const body = fs.readFileSync(after("-F").replace("body=@", ""), "utf8");
    let list = load("comments");
    let id = Number(at(/issues\/comments\/(\d+)/));
    if (id) list = list.map((c) => (c.id === id ? { ...c, body } : c));
    else list.push({ id: (id = 1000 + list.length), user: bot, body });
    save("comments", list);
    say({ id });
}
else if (/gate-canary\.yaml\/runs\?branch=/.test(url)) say({ workflow_runs: [{ id: 4, event: "push", status: "completed", conclusion: "success", run_attempt: 1, head_repository: { full_name: "o/r" } }] });
else if (/\/actions\/runs\/4\/jobs/.test(url)) say({ jobs: [{ name: "judge", status: "completed", conclusion: exists("canary") ? "failure" : "success" }] });
else if (/\/actions\/workflows\//.test(url)) {
    const q = new URLSearchParams(url.split("?")[1]);
    const hit = load("runs").filter((r) => r.file === at(/workflows\/([^/]+)\//) && r.event === q.get("event")).sort((a, b) => b.from - a.from);
    const from = (q.get("page") - 1) * 100;
    say({ workflow_runs: hit.slice(from, from + 100).map((r) => ({ check_suite_node_id: "CS_" + "0" + r.id, created_at: new Date(r.from).toISOString().replace(".000Z", "Z"), repository: { full_name: "o/r" }, head_repository: { full_name: r.repo } })) });
}
else if (/\/runs\/\d+\/jobs/.test(url)) say({ jobs: load("runs").find((r) => r.id === Number(at(/runs\/(\d+)/))).jobs });
else if (/\/jobs\/\d+\/logs/.test(url)) {
    if (!args.includes("--allow-escape-sequences")) { console.error("pass --allow-escape-sequences to print it"); process.exit(1); }
    process.stdout.write("\u001b[36mlog of " + at(/jobs\/(\d+)/) + "\u001b[0m\n");
}
else if (/\/jobs\/3$/.test(url)) say({ steps: [{ name: "Checkout", conclusion: "success" }, { name: exists("step") ? fs.readFileSync(path.join(dir, "step"), "utf8") : "Run escape hatch check", conclusion: "failure" }] });
else if (/\/jobs\/\d+$/.test(url)) say(jobs().find((j) => j.id === Number(at(/jobs\/(\d+)$/))));
else if (/\/pulls\/\d+\/reviews/.test(url)) say(load("reviews"));
else if (/\/pulls\/\d+$/.test(url)) { const p = load("prs").find((x) => x.number === Number(at(/pulls\/(\d+)$/))); say({ ...p, head: { sha: "a".repeat(40) } }); }
else if (/\/pulls\/\d+\/files/.test(url)) say([{ filename: exists("changed") ? fs.readFileSync(path.join(dir, "changed"), "utf8") : "x" }]);
else if (/\/check-runs/.test(url)) say({ check_runs: load("checks") });
else if (/\/statuses/.test(url)) say(load("statuses"));
else if (/\/comments\?/.test(url)) say(load("comments"));
else if (/\/issues\?/.test(url)) say(load("issues"));
else if (all.startsWith("pr list ")) say(load("prs").filter((p) => p.headRefName === after("--head")));
else if (all.startsWith("pr diff ")) console.log("diff of " + args[2]);
else if (all.startsWith("pr close ")) save("closed", [...load("closed"), { number: Number(args[2]), comment: after("--comment") }]);
else if (args[1] === "create") {
    if (args[0] === "pr" && exists("nopr")) { console.error("HTTP 502"); process.exit(1); }
    const file = args[0] === "pr" ? "prs" : "issues";
    const list = load(file);
    const number = (args[0] === "pr" ? 500 : 77) + list.length;
    list.push({ number, user: bot, state: "open", merged_at: null, title: after("--title"), body: fs.readFileSync(after("--body-file"), "utf8"), headRefName: after("--head"), isCrossRepository: false });
    save(file, list);
    console.log(`https://github.com/o/r/${args[0] === "pr" ? "pull" : "issues"}/${number}`);
}
else if (all.startsWith("issue close ")) save("issues", load("issues").map((i) => (String(i.number) === args[2] ? { ...i, state: "closed" } : i)));
else { console.error("偽の gh が知らないコマンド: " + all); process.exit(9); }
EOF
}

# ジョブを、古い順に足す。1時間に1回動き、最後の実行が今の1時間前に始まったことにする。同じ時刻のジョブは、同じ実行に入れる
# 使い方: ran <ファイル> <きっかけ> <ジョブ> '<秒>x<回数>[/<待った秒>] …(古い順)' [<何日前まで動いたか>] [<リポジトリ>]
ran() {
    node -e '
        const fs = require("fs");
        const [file, event, name, spec, days = "0", repo = "o/r"] = process.argv.slice(1);
        const f = process.env.GH + "/runs";
        const list = JSON.parse(fs.readFileSync(f, "utf8"));
        const secs = spec.split(" ").flatMap((s) => { const [, sec, n, wait = "5"] = s.match(/^(\d+)x(\d+)(?:\/(\d+))?$/); return Array(Number(n)).fill([Number(sec), Number(wait)]); });
        const iso = (ms) => new Date(ms).toISOString().replace(".000Z", "Z");
        secs.forEach(([sec, wait], i) => {
            const from = Date.parse(process.env.KP_CI_SPEED_NOW) - days * 864e5 - (secs.length - i) * 36e5;
            const id = 10000 + list.length;
            const job = 60000 + list.reduce((n, r) => n + r.jobs.length, 0);
            const steps = [{ name: "Checkout", started_at: iso(from), completed_at: iso(from + 1e3) }, { name: "Run | tests", started_at: iso(from + 1e3).replace("Z", ".120Z"), completed_at: iso(from + sec * 1e3) }];
            let run = list.find((r) => r.file === file && r.event === event && r.repo === repo && r.from === from);
            if (!run) list.push((run = { id, file, event, repo, from, jobs: [] }));
            run.jobs.push({ id: job, name, conclusion: "SUCCESS", created_at: iso(from - wait * 1e3), started_at: iso(from), completed_at: iso(from + sec * 1e3), steps });
        });
        fs.writeFileSync(f, JSON.stringify(list));
    ' "$@"
}
run() {
    OUT=$(perl .github/scripts/ci-speed/ci-speed.pl "$@" 2>"$WORK/err")
    RC=$?
}
comment() { js 'd.at(-1).body' <"$GH/comments"; }
record() { js 'JSON.parse(d.at(-1).body.match(/v1 (\{.*?\}) -->/)[1])' <"$GH/comments" | js "$1"; }
slow() { record 'd.series.filter((s) => s.slow).map((s) => s.check + " " + s.event).join(",")'; }
offered() { js 'd.checks.map((c) => c.id + ":" + c.check).join(",")' <"$W/checks.json"; }
# 前の記録を1つ足す。使い方: past <何週前か> <JSON の残り>
past() {
    node -e '
        const fs = require("fs");
        const f = process.env.GH + "/comments";
        const list = JSON.parse(fs.readFileSync(f, "utf8"));
        const week = Math.floor((Date.parse(process.env.KP_CI_SPEED_NOW) / 864e5 - 3) / 7) - process.argv[1];
        const r = { week, run: "x", handling: {}, closed: [], series: [], done: true, ...JSON.parse(process.argv[2]) };
        list.push({ id: 100 + list.length, user: { login: "github-actions[bot]" }, body: "<!-- keirekipro-ci-speed-record:v1 " + JSON.stringify(r) + " -->\n" });
        fs.writeFileSync(f, JSON.stringify(list));
        fs.writeFileSync(process.env.GH + "/issues", JSON.stringify([{ number: 77, user: { login: "github-actions[bot]" }, state: "closed", title: "週1回の、遅い検査の直しの記録" }]));
    ' "$@"
}
# 使い方: pr <番号> <open|closed> <マージの時刻 か null>
pr() { printf '[{"number":%s,"title":"前の PR","body":"前の本文","state":"%s","merged_at":%s,"headRefName":"x"}]' "$1" "$2" "$3" >"$GH/prs"; }
REASON='{"reasons":[{"check":"a.yaml|t","seconds":{"pull_request":400},"reason":"直せない"}]}'
FIXED='{"pr":9,"fixed":[{"check":"a.yaml|t","seconds":{"pull_request":400}}]}'

if want '遅いと決める境目'; then
    ran a.yaml pull_request over '301x45'
    ran a.yaml pull_request at '300x45'
    ran a.yaml pull_request ratio '120x40 180x5'
    ran a.yaml pull_request under-ratio '120x40 179x5'
    ran a.yaml pull_request under-60 '100x40 159x5'
    ran a.yaml pull_request two-outliers '10x40 200x2 10x3'
    ran a.yaml pull_request only-five '200x5'
    run measure
    expect_eq '成功する' "$RC $OUT" '0 go=true'
    expect_eq '遅い検査' "$(slow)" 'a.yaml|over pull_request,a.yaml|ratio pull_request'
    expect_eq '長い順に渡す' "$(offered)" '1:a.yaml|over,2:a.yaml|ratio'
    expect_eq '終わったことにしない' "$(record d.done)" false
    has '記録の表' '| `ratio`(a.yaml) | PR | 3分 | 2分 | Claude が調べる |' "$(comment)"
    expect_eq '記録の Issue を閉じる' "$(js 'd.map((i) => i.title + i.state).join()' <"$GH/issues")" '週1回の、遅い検査の直しの記録closed'
fi

if want '前の回は40回まで比べる'; then
    ran a.yaml pull_request t '10x60 100x40 140x5'
    run measure
    expect_eq '古い回を数えない' "$OUT $(record 'd.series[0].before')" 'go=false 100'
fi

if want '前の回が偶数のとき'; then
    ran a.yaml pull_request t '100x1 140x1 200x5'
    run measure
    expect_eq '真ん中の2つの平均' "$(record 'd.series[0].before')" 120
fi

if want '検査ときっかけを分ける'; then
    printf 'name: Guardrails\non: [push, pull_request]\njobs: {}\n' >.github/workflows/guardrails.yaml
    printf 'name: Guard\non:\n  pull_request:\njobs: {}\n' >.github/workflows/gate-guard.yaml
    ran a.yaml pull_request t '10x45'
    ran a.yaml push t '10x40 200x5'
    ran guardrails.yaml pull_request escape-hatch '80x40 400x5'
    ran gate-guard.yaml pull_request checks-ran '100x40 900x5'
    ran nightly.yaml schedule n '900x45'
    run measure
    expect_eq '遅い検査' "$(slow)" 'a.yaml|t push,guardrails.yaml|escape-hatch pull_request'
    hasnt 'ほかの検査を待つだけの検査' checks-ran "$(comment)"
    hasnt '定期の実行だけのワークフロー' nightly "$(cat "$GH/log")"
fi

if want '判定しない検査'; then
    ran a.yaml pull_request ok '10x45'
    ran a.yaml pull_request four '900x4'
    ran a.yaml pull_request gone '900x45' 15
    ran a.yaml pull_request fork '900x45' 0 other/r
    node -e 'const f = process.env.GH + "/runs"; const l = JSON.parse(require("fs").readFileSync(f)); for (const r of l) r.jobs.push({ ...r.jobs[0], id: r.jobs[0].id + 5000, name: "failed", conclusion: "FAILURE" }); require("fs").writeFileSync(f, JSON.stringify(l))'
    run measure
    expect_eq '成功した同じリポジトリの新しい回だけを読む' "$OUT $(record 'd.series.map((s) => s.check).join()')" 'go=false a.yaml|ok'
fi

# ジョブを飛ばす PR が続くと、新しい100件の実行に、そのジョブが1つも無いことがある
if want 'たまにしか動かない検査'; then
    ran a.yaml pull_request other '10x110'
    ran a.yaml pull_request over '900x5' 5
    ran a.yaml pull_request grown '100x40 200x5' 5
    run measure
    expect_eq '遅い検査' "$(slow)" 'a.yaml|grown pull_request,a.yaml|over pull_request'
fi
if want '14日のうちに400回より多く動くワークフロー'; then
    node -e 'const now = Date.parse(process.env.KP_CI_SPEED_NOW); require("fs").writeFileSync(process.env.GH + "/runs", JSON.stringify(Array.from({ length: 450 }, (_, i) => {
        const from = now - (i + 1) * 12e5, iso = (ms) => new Date(ms).toISOString().replace(".000Z", "Z");
        return { id: 10000 + i, file: "a.yaml", event: "pull_request", repo: "o/r", from, jobs: [{ id: 60000 + i, name: i < 445 ? "other" : "t", conclusion: "SUCCESS", created_at: iso(from), started_at: iso(from), completed_at: iso(from + (i < 445 ? 10 : 900) * 1e3), steps: [] }] };
    })))'
    run measure
    expect_eq '遅い検査' "$(slow)" 'a.yaml|t pull_request'
fi

if want '遅い検査が無い週'; then
    ran a.yaml pull_request t '10x45'
    run measure
    expect_eq '終える' "$RC $OUT $(record d.done)" '0 go=false true'
    has '記録' '遅い検査は無かった。' "$(comment)"
    expect_eq '資料を作らない' "$(ls "$W" 2>/dev/null)" ''
    before=$(grep -c graphql "$GH/log")
    run measure
    expect_eq '同じ週はもう読まない' "$RC $OUT $(js d.length <"$GH/comments") $(grep -c graphql "$GH/log")" "0 go=false 1 $before"
fi

if want '順番待ちだけが延びた週'; then
    ran a.yaml pull_request t '10x40/20 10x5/90'
    run measure
    expect_eq 'PR を作らない' "$RC $OUT $(record d.done)" '0 go=false true'
    has '待った時間' '| `t`(a.yaml) | PR | 1分30秒 | 20秒 |' "$(comment)"
    has '遅い検査は無い' '遅い検査は無かった。' "$(comment)"
fi

if want '直せない理由を記録した検査'; then
    past 1 "$REASON"
    ran a.yaml pull_request t '400x40 599x5'
    run measure
    expect_eq '1.5倍になるまで渡さない' "$OUT" 'go=false'
    has '扱い' '直せない理由を記録したので、さらに遅くなるまで待つ' "$(comment)"
fi

# 記録した週には、main への push の回が足りなかった
if want '記録に無いきっかけの時間'; then
    past 2 "$REASON"
    ran a.yaml push t '400x45'
    run measure
    expect_eq '比べる時間が無い週は渡さない' "$OUT" 'go=false'
    has '扱い' '今週の時間を、次の週から比べる' "$(comment)"
    printf '[]' | tee "$GH/runs" >"$GH/comments"
    past 2 "$REASON"
    past 1 '{"series":[{"check":"a.yaml|t","event":"push","recent":400}]}'
    ran a.yaml push t '400x40 599x5'
    run measure
    expect_eq 'あとの週の時間より遅くなるまで渡さない' "$OUT" 'go=false'
    printf '[]' | tee "$GH/runs" >"$GH/comments"
    past 2 "$REASON"
    past 1 '{"series":[{"check":"a.yaml|t","event":"push","recent":400}]}'
    ran a.yaml push t '400x40 600x5'
    run measure
    expect_eq 'さらに遅くなったら渡す' "$OUT" 'go=true'
fi
if want '記録に無いきっかけのある、閉じた PR'; then
    past 1 "$FIXED"
    pr 9 closed null
    ran a.yaml pull_request t '400x45'
    ran a.yaml push t '400x45'
    run measure
    expect_eq '比べる時間が無い週は渡さない' "$OUT" 'go=false'
fi

if want '直せない理由のあとに、さらに遅くなった検査'; then
    past 1 "$REASON"
    ran a.yaml pull_request t '400x40 600x5'
    run measure
    expect_eq '渡す' "$OUT $(offered)" 'go=true 1:a.yaml|t'
    expect_eq '前の理由も渡す' "$(js 'd.checks[0].last_reason' <"$W/checks.json")" '直せない'
fi

if want '開いている PR が直す検査'; then
    past 1 "$FIXED"
    pr 9 open null
    printf '[{"id":1,"name":"escape-hatch","conclusion":"success","app":{"slug":"github-actions"}}]' >"$GH/checks"
    ran a.yaml pull_request t '400x40 900x5'
    run measure
    expect_eq '渡さない' "$OUT $(cat "$GH/closed")" 'go=false []'
    has '扱い' 'PR #9 が開いているので待つ' "$(comment)"
fi

if want '閉じた PR が直した検査'; then
    past 1 "$FIXED"
    pr 9 closed null
    ran a.yaml pull_request t '400x40 599x5'
    run measure
    expect_eq 'さらに遅くなるまで渡さない' "$OUT" 'go=false'
    printf '[]' >"$GH/runs"
    ran a.yaml pull_request t '400x40 600x5'
    export KP_CI_SPEED_NOW=2027-01-03T00:47:00Z
    run measure
    expect_eq 'さらに遅くなったら渡す' "$OUT" 'go=true'
fi

if want 'マージした PR が直した検査'; then
    past 1 "$FIXED"
    pr 9 closed '"2026-12-26T19:00:00Z"'
    ran a.yaml pull_request t '400x40 100x5'
    run measure
    expect_eq 'マージのあとの回だけで判定する' "$OUT $(record 'd.series[0].recent') $(record 'd.series[0].before ?? null')" 'go=false 100 null'
    printf '[]' >"$GH/runs"
    ran a.yaml pull_request t '100x40 400x5'
    export KP_CI_SPEED_NOW=2027-01-03T00:47:00Z
    run measure
    expect_eq 'マージのあともまだ遅ければ渡す' "$OUT" 'go=true'
    expect_eq '前の PR を渡す' "$(js 'd.checks[0].old_prs.join()' <"$W/checks.json") $(grep -c '前の本文\|diff of 9' "$W/check-1/pr-9.md")" '9 2'
fi

if want 'マージのあとに直せない理由を記録した検査'; then
    past 2 "$FIXED"
    past 1 '{"reasons":[{"check":"a.yaml|t","seconds":{"pull_request":200},"reason":"直せない"}]}'
    pr 9 closed '"2026-12-26T09:00:00Z"'
    ran a.yaml pull_request t '400x35 100x5 200x5 300x5'
    run measure
    expect_eq 'マージのあとの回だけで判定する' "$OUT $(record 'd.series[0].before')" 'go=true 150'
fi
if want '別の扱いを記録したあとに開き直した PR'; then
    past 2 "$FIXED"
    past 1 "$REASON"
    pr 9 open null
    printf '[]' >"$GH/checks"
    ran a.yaml pull_request t '400x40 900x5'
    run measure
    expect_eq '渡さない' "$OUT" 'go=false'
    has '扱い' 'PR #9 が開いているので待つ' "$(comment)"
fi

# 使い方: broken <承認が要る PR か> <test のいちばん新しい結論>
# 同じ名前の検査の記録が success でも、ステータスの failure を結果として読むことを確認するために、
# checks-ran には検査の記録とステータスの両方を置く
broken() {
    past 1 "{\"pr\":9,\"approval\":$1,\"fixed\":[{\"check\":\"a.yaml|t\",\"seconds\":{\"pull_request\":400}}]}"
    pr 9 open null
    printf '[{"id":1,"name":"test","conclusion":"failure","app":{"slug":"github-actions"}},{"id":2,"name":"test","conclusion":"%s","app":{"slug":"github-actions"}},{"id":3,"name":"escape-hatch","conclusion":"failure","app":{"slug":"github-actions"}},{"id":4,"name":"gate-weakening","conclusion":"failure","app":{"slug":"github-actions"}},{"id":900,"name":"checks-ran","conclusion":"success","app":{"slug":"github-actions"}}]' "$2" >"$GH/checks"
    printf '[{"id":5,"context":"checks-ran","state":"failure","creator":{"login":"github-actions[bot]"}},{"id":6,"context":"checks-ran","state":"success","creator":{"login":"someone"}},{"id":7,"context":"other","state":"failure","creator":{"login":"github-actions[bot]"}}]' >"$GH/statuses"
    ran a.yaml pull_request t '400x45'
    run measure
}
if want '検査が落ちたまま残った PR'; then
    printf .github/audit/expected-runs.json >"$GH/changed"
    broken true failure
    expect_eq '承認待ちのほかの失敗だけを数えて閉じる' "$(js 'd.map((c) => c.number + c.comment.split(": ")[1]).join()' <"$GH/closed")" '9test'
    has '理由を記録する' 'PR #9' "$(comment)"
    has '落ちた検査を記録する' '落ちた検査: test' "$(comment)"
fi
if want '承認を待っているだけの PR'; then
    printf .github/audit/expected-runs.json >"$GH/changed"
    broken true success
    expect_eq '閉じない' "$RC $(cat "$GH/closed")" '0 []'
fi
if want '承認が要らないのに escape-hatch が落ちた PR'; then
    broken false success
    expect_eq '閉じる' "$(js 'd.length' <"$GH/closed")" 1
fi
if want '検査が飛ばされたまま残った PR'; then
    broken true success
    expect_eq '検査の一覧を変えていない PR の checks-ran は、承認では通らない' "$(js 'd.map((c) => c.comment.split(": ")[1]).join()' <"$GH/closed")" checks-ran
fi
if want '承認では通らない手順で escape-hatch が落ちた PR'; then
    printf .github/audit/expected-runs.json >"$GH/changed"
    printf 'Check workflow lockfile' >"$GH/step"
    broken true success
    expect_eq '閉じる' "$(js 'd.map((c) => c.comment.split(": ")[1]).join()' <"$GH/closed")" escape-hatch
fi
if want '承認したあとも検査が落ちている PR'; then
    printf '[{"user":{"login":"o"},"commit_id":"%s","state":"APPROVED","submitted_at":"2026-12-25T00:00:00Z"}]' "$(printf 'a%.0s' {1..40})" >"$GH/reviews"
    broken true success
    expect_eq '閉じる' "$(js 'd[0].comment.split(": ")[1]' <"$GH/closed")" 'checks-ran、escape-hatch、gate-weakening'
fi

if want 'Claude に渡す資料'; then
    echo w >>.github/workflows/a.yaml && commit_main 2026-12-09T00:00:00Z $'ci: a のテストを4つの組に分ける (#19)\n\n1つの組が2分になった'
    echo y >>.github/workflows/a.yaml && commit_main 2026-12-10T00:00:00Z 'ci: a の待ち時間を短くする (#20)'
    echo z >>.github/workflows/nightly.yaml && commit_main 2026-12-11T00:00:00Z 'ci: ほかの検査を速くする (#21)'
    echo x >x && commit_main 2026-12-26T19:00:00Z 'feat: 遅くした変更 (#30)'
    pr 20 closed '"2026-12-10T00:00:00Z"'
    for i in 1 2 3 4 5 6; do ran a.yaml pull_request "job$i" "10x40 $((i * 100))x5"; done
    run measure
    expect_eq '長い順に5つまで渡す' "$RC $(offered)" '0 1:a.yaml|job6,2:a.yaml|job5,3:a.yaml|job4,4:a.yaml|job3,5:a.yaml|job2'
    has '残りは次の週に回す' '| `job1`(a.yaml) | PR | 1分40秒 | 10秒 | 次の週に回す |' "$(comment)"
    has '手順ごとの時間' 'Run \| tests | 599' "$(cat "$W/check-1/steps.md")"
    has '遅い回のログ' "log of $(js 'd.at(-1).jobs.at(-1).id' <"$GH/runs")" "$(cat "$W/check-1/slow.log")"
    has '速い回のログ' 'log of ' "$(cat "$W/check-1/fast.log")"
    hasnt '色の指定を消す' '[36m' "$(cat "$W/check-1/slow.log")"
    has '間に入った変更' '遅くした変更' "$(cat "$W/check-1/changes.md")"
    hasnt '前に入った変更' '待ち時間' "$(cat "$W/check-1/changes.md")"
    expect_eq '前に速くした PR' "$(js 'd.checks[0].old_prs.join()' <"$W/checks.json")" 20
    has '題名に速さの言葉が無い PR も渡す' 'ci: a のテストを4つの組に分ける (#19)' "$(cat "$W/check-1/history.md")"
    has '題名に速さの言葉が無い PR も、説明を渡す' '1つの組が2分になった' "$(cat "$W/check-1/history.md")"
    has '題名に速さの言葉が無い PR も、差分を渡す' '+w' "$(cat "$W/check-1/history.diff")"
    hasnt 'ほかのワークフローを変えた PR' '#21' "$(cat "$W/check-1/history.md")"
fi

if want 'ワークフローのファイルを変えずに速くした PR'; then
    printf 'jobs:\n  first:\n    steps:\n      - run: bash .github/scripts/other.sh\n  second:\n    name: job6 ${{ matrix.n }}\n    steps:\n      - run: bash .github/scripts/tool.sh\n' >>.github/workflows/a.yaml
    commit_main 2026-12-05T00:00:00Z '仕事を足す'
    echo 'echo fast' >.github/scripts/tool.sh && commit_main 2026-12-10T00:00:00Z 'ci: 道具を速くする (#20)'
    echo 'echo fast' >.github/scripts/other.sh && commit_main 2026-12-11T00:00:00Z 'ci: ほかの道具を速くする (#21)'
    echo x >x && commit_main 2026-12-12T00:00:00Z $'ci: 検査を速くする (#22)\n\njob6 の準備を1回にまとめる'
    echo y >x && commit_main 2026-12-13T00:00:00Z $'ci: まとめ方を変える (#23)\n\n待ち時間が2分縮まった'
    echo z >x && commit_main 2026-12-14T00:00:00Z $'feat: 関わらない変更 (#24)\n\n画面を足す'
    pr 20 closed '"2026-12-10T00:00:00Z"'
    js 'd.concat({ ...d[0], number: 22 })' <"$GH/prs" >"$GH/p" && mv "$GH/p" "$GH/prs"
    ran a.yaml pull_request 'job6 2' '10x40 600x5'
    run measure
    expect_eq '検査が呼ぶスクリプトを変えた PR と、説明に検査の名前がある PR' "$RC $(js 'd.checks[0].old_prs.join()' <"$W/checks.json")" '0 22,20'
    expect_eq '速さの言葉がある PR の一覧' "$(grep -o '^- #[0-9]*' "$W/speedups/index.md" | tr -d '\n')" '- #23- #22- #21- #20'
    has '題名と変えたファイル' '- #20 2026-12-10 ci: 道具を速くする: .github/scripts/tool.sh' "$(cat "$W/speedups/index.md")"
    has '説明' '待ち時間が2分縮まった' "$(cat "$W/speedups/23.md")"
    has '差分' '+echo fast' "$(cat "$W/speedups/20.md")"
fi

if want '前の回が5回より少ない検査の資料'; then
    ran a.yaml pull_request t '100x1 140x1 400x5'
    run measure
    has '同じ回を2度書かない' '| 全体 | 400 | 400 | 400 | 400 | 400 | 140 | 100 |' "$(cat "$W/check-1/steps.md")"
fi

if want 'GitHub を読めない回'; then
    ran a.yaml pull_request t '400x45'
    : >"$GH/down"
    run measure
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG) $OUT $(cat "$GH/comments")" 'NG  []'
fi
if want '判定できる検査が無い回'; then
    run measure
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG) $OUT" 'NG '
fi

# 2つの検査を渡した週の始まり
two_checks() {
    if [ ! -d "$WORK/two" ]; then
        ran a.yaml pull_request t1 '10x40 500x5'
        ran a.yaml pull_request t2 '10x40 400x5'
        run measure
        mkdir "$WORK/two"
        cp -r "$GH" "$W" "$WORK/two/"
    fi
    cp -r "$WORK/two/gh/." "$GH/"
    mkdir -p "$W" && cp -r "$WORK/two/ci-speed-work/." "$W/"
    T="$WORK/$RAN/target"
    git clone -q "$REPO" "$T"
    cp -r "$W" "$T/"
}
result() { printf '{"fixed":%s,"skipped":%s}' "$1" "$2" >"$T/ci-speed-work/result.json"; }
FIX='{"id":1,"also":[],"cause":"原因","change":"直し方","read":[]}'
FIX2='{"id":2,"also":[],"cause":"@someone のため。Closes #12 --> x","change":"直し方","read":[]}'
SKIP='[{"id":1,"reason":"減らさないと直せない"}]'
SKIPS='[{"id":1,"reason":"減らさないと直せない"},{"id":2,"reason":"ばらつき"}]'
sealed() {
    cd "$T" || exit 1
    OUT=$(perl "$REPO/.github/scripts/ci-speed/ci-speed.pl" seal "$WORK/$RAN/draft" 2>&1)
    RC=$?
    cd "$REPO" || exit 1
    [ "$RC" != 0 ] || cp "$WORK/$RAN/draft/"* "$W/"
}
checked() {
    sealed
    [ "$RC" = 0 ] || return
    # CI では、直すジョブと調べるジョブが、それぞれ新しい写しを取り出す
    git clone -q "$REPO" "$T.check"
    run check "$T.check"
    rm -r "$T.check"
}
verdict() { js "$1" <"$W/verdict.json"; }

if want '鍵の形の文字列'; then
    two_checks
    result "$FIX" '[]'
    # 秘密の値の検査に当たらないように、2つに分けて書く
    printf 'echo %s%s\n' sk-ant- x >"$T/.github/scripts/tool.sh"
    sealed
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG)" NG
    has '理由' '鍵の形の文字列' "$OUT"
fi

if want '直しを確かめる'; then
    two_checks
    result "$FIX" '[]'
    echo 'echo fast' >"$T/.github/scripts/tool.sh"
    checked
    expect_eq '合格' "$RC $OUT" "0 problems=false
changed=true"
    expect_eq '承認は要らない' "$(verdict 'd.approval.join()')" ''
    hasnt '資料を差分に入れない' ci-speed-work "$(cat "$W/draft.patch")"
fi

# 写しを変えたあとに呼ぶ。使い方: bad <名前> <誤りの文>
bad() {
    checked
    expect_eq "$1" "$RC $(head -n 1 <<<"$OUT")" '0 problems=true'
    has "$1の理由" "$2" "$(cat "$W/feedback.md")"
}
if want 'スクリプトのテストが落ちる直し'; then
    two_checks
    result "$FIX" '[]'
    echo 'echo BROKEN' >"$T/.github/scripts/tool.sh"
    bad 'テスト' 'スクリプトのテストが落ちた'
fi
if want '静的な検査が落ちる直し'; then
    two_checks
    result "$FIX" '[]'
    echo '# LINT_ERROR' >>"$T/.github/workflows/a.yaml"
    bad '静的な検査' 'actionlint が落ちた'
fi
if want '本番に出すワークフローのテストが落ちる直し'; then
    two_checks
    result "$FIX" '[]'
    echo '# RELEASE_BROKEN' >>"$T/.github/workflows/a.yaml"
    echo '{}' >"$T/.github/labels.json"
    head -c 30000 /dev/zero | tr '\0' x >>"$T/CLAUDE.md"
    bad '本番に出すワークフローのテスト' 'test-release-gate.mjs が落ちた'
    has 'ラベルの一覧' 'sync-labels.sh が落ちた' "$(cat "$W/feedback.md")"
    has '読み込まれる文書の量' 'check-claude-md-size.sh が落ちた' "$(cat "$W/feedback.md")"
fi
# 必須の検査に手順を足したときに、ここで落ちて気づけるようにする。
# 除くもの: ほかのジョブの結果と承認を読むだけのもの、run-script-tests.sh が流すテスト、マイグレーションの検査
if want '必須の検査 escape-hatch が動かすスクリプト'; then
    while read -r s; do
        case ${s##*/} in wait-script-tests.sh | check-owner-approval.sh | test-*.sh | *migration*) continue ;; esac
        has "${s##*/} を check が動かす" "${s##*/}" "$(grep -v '^ *#' "$ROOT/.github/scripts/ci-speed/ci-speed.pl")"
    done < <(grep -v '^ *#' "$ROOT/.github/workflows/guardrails.yaml" | grep -oE '\.github/scripts/[A-Za-z0-9_./-]+' | sort -u)
fi
if want '変えてはいけないファイル'; then
    two_checks
    result "$FIX" '[]'
    echo x >"$T/.claude/x"
    rm "$T/.github/scripts/tests/test-tool.sh"
    bad '.claude のファイル' '.claude/x'
    has 'テストのファイル' 'test-tool.sh' "$(cat "$W/feedback.md")"
fi
if want '変えてはいけないファイルの名前を変える差分'; then
    two_checks
    result "$FIX" '[]'
    echo 'echo fast' >"$T/.github/scripts/tool.sh"
    sealed
    for p in '.claude/scripts/retro/read-retry.pl .github/moved.pl' '.github/scripts/tests/test-tool.sh .github/moved.sh'; do
        printf 'diff --git a/%s b/%s\nsimilarity index 100%%\nrename from %s\nrename to %s\n' "${p% *}" "${p#* }" "${p% *}" "${p#* }" >>"$W/draft.patch"
    done
    git clone -q "$REPO" "$T.check"
    run check "$T.check"
    expect_eq '合格にしない' "$RC $(head -n 1 <<<"$OUT")" '0 problems=true'
    has '.claude のファイル' '.claude/scripts/retro/read-retry.pl: .claude/ のファイルは変えられない' "$(cat "$W/feedback.md")"
    has 'テストのファイル' 'test-tool.sh: テストのファイルを消している' "$(cat "$W/feedback.md")"
fi
if want 'テストのファイルをリンクに替える直し'; then
    two_checks
    result "$FIX" '[]'
    ln -sf ../tool.sh "$T/.github/scripts/tests/test-tool.sh"
    bad 'リンクに替えたテスト' 'test-tool.sh: テストのファイルを消している'
fi
if want '結果の書き方の誤り'; then
    two_checks
    result "$FIX2" '[]'
    bad '変えていない' 'fixed を書いたのに、ファイルを変えていない'
    has '調べ残し' 'id 1 は、直した検査より遅いのに、調べた結果が無い' "$(cat "$W/feedback.md")"
    result null "$SKIP"
    bad '全部を調べていない' 'id 2 を調べた結果が無い'
    js '(d.checks[1].old_prs = [20], d)' <"$W/checks.json" >"$WORK/c" && cp "$WORK/c" "$W/checks.json"
    result "$FIX2" "$SKIP"
    bad '前の PR を読んでいない' 'PR #20 を読んだ結果が、fixed の read に無い'
    echo x >"$T/x" && result null "$SKIPS"
    bad '直していないのに変えた' 'ファイルを変えたのに、fixed が null である'
    echo '{' >"$T/ci-speed-work/result.json"
    bad '読めない結果' 'result.json'
fi
if want '1つも直せなかった結果'; then
    two_checks
    result null "$SKIPS"
    checked
    expect_eq '合格' "$RC $OUT" "0 problems=false
changed=false"
fi
if want '所有者の承認が要る直し'; then
    two_checks
    result "$FIX" '[]'
    echo >>"$T/.github/labels.json"
    mkdir -p "$T/frontend/src/pages" && echo x >"$T/frontend/src/pages/a.tsx" && mkdir "$T/frontend/src/pages/__tests__" && echo x >"$T/frontend/src/pages/__tests__/a.tsx"
    checked
    expect_eq '合格' "$RC $(head -n 1 <<<"$OUT")" '0 problems=false'
    has 'ゲート設定' '.github/labels.json' "$(verdict 'd.approval.join("/")')"
    has '画面' 'frontend/src/pages/a.tsx' "$(verdict 'd.approval.join("/")')"
    expect_eq '画面のテスト' "$(verdict 'd.approval.filter((a) => a.startsWith("画面") && a.includes("__tests__")).length')" 0
fi

# 検査まで終わった状態から PR を作る。使い方: published <fixed> <skipped> [<review.json の中身>]
published() {
    two_checks
    result "$1" "$2"
    [ "$1" = null ] || echo 'echo fast' >"$T/.github/scripts/tool.sh"
    checked
    [ -z "${3:-}" ] || printf '%s' "$3" >"$W/review.json"
    run publish
}
GOOD='{"reduced":false,"one_cause":true,"reason":"同じものを調べている"}'
prs() { js 'd.length' <"$GH/prs"; }

if want 'PR を作る'; then
    published "$FIX2" "$SKIP" "$GOOD"
    expect_eq '1つだけ作る' "$RC $(prs) $(record 'd.pr + " " + d.done')" '0 1 500 true'
    body=$(js 'd[0].body' <"$GH/prs")
    has '題名' '2026-12-27 の週' "$(js 'd[0].title' <"$GH/prs")"
    has '承認が要るか' '要る理由は見つかりませんでした' "$body"
    has '時間' '| `t2`(a.yaml) | PR | 6分40秒 | 10秒 |' "$body"
    has '呼びかけを切る' "@${ZWSP}someone" "$body"
    hasnt 'Issue を閉じる言葉を切る' 'Closes #12' "$body"
    expect_eq 'ブランチの中身' "$(git --git-dir="$WORK/$RAN/origin.git" show weekly-ci-speedup/2026-12-27:.github/scripts/tool.sh)" 'echo fast'
    has 'PR は App の鍵で作る' 'app: pr create' "$(cat "$GH/log")"
    has '直せなかった理由を記録する' '`t1`(a.yaml)は直せなかった。理由: 減らさないと直せない' "$(comment)"
    run publish
    expect_eq '動かし直しても増えない' "$RC $(prs)" '0 1'
    run measure
    expect_eq '同じ週はもう読まない' "$OUT" 'go=false'
fi

# .github/ と .claude/ を変える PR は、わざと間違えた PR を必須の検査が止めたと確かめられるまで、承認が要る
if want '必須の検査の確かめが合格していない週の PR'; then
    : >"$GH/canary"
    published "$FIX" '[]' "$GOOD"
    expect_eq 'PR を作る' "$RC $(prs) $(record d.approval)" '0 1 true'
    has '承認が要る理由' '- わざと間違えた PR を必須の検査が止めたことを、確かめられていません' "$(js 'd[0].body' <"$GH/prs")"
fi

refused() {
    expect_eq 'PR を作らずに終える' "$RC $(prs) $(record d.done)" '0 0 true'
    has '理由を記録する' "$1" "$(comment)"
}
if want '検査が減る直し'; then
    published "$FIX" '[]' '{"reduced":true,"one_cause":true,"reason":"テストを飛ばす"}'
    refused 'テストを飛ばす'
    has '調べなかった検査' '| `t2`(a.yaml) | PR | 6分40秒 | 10秒 | 次の週に回す |' "$(comment)"
fi
if want '原因が2つある直し'; then
    published "$FIX" '[]' '{"reduced":false,"one_cause":false,"reason":"2つある"}'
    refused '2つある'
fi
if want '2回とも検査に落ちた直し'; then
    published "$FIX2" '[]'
    refused '2回'
fi
if want 'どの検査も直せない週'; then
    published null "$SKIPS"
    refused '`t2`(a.yaml)は直せなかった。理由: ばらつき'
fi
if want '直し直しても結果を読めない回'; then
    two_checks
    echo '{' >"$T/ci-speed-work/result.json"
    checked
    run publish
    expect_eq '失敗で終わり、月曜にやり直せる' "$([ "$RC" != 0 ] && echo NG) $(prs) $(record d.done)" 'NG 0 false'
    has '理由を記録する' 'result.json が無いか、JSON として読めないか' "$(comment)"
fi
if want '審査の結果を読めない回'; then
    published "$FIX" '[]' '{"reduced":"false","one_cause":true,"reason":"x"}'
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG) $(prs) $(record d.done)" 'NG 0 false'
fi
if want 'PR を作れない回'; then
    : >"$GH/nopr"
    published "$FIX" '[]' "$GOOD"
    expect_eq '終わったことにしない' "$([ "$RC" != 0 ] && echo NG) $(record d.done)" 'NG false'
    rm "$GH/nopr"
    # 動かし直したジョブは、main を取り出し直してから始まる
    git reset -q --hard
    run publish
    expect_eq '動かし直すと作る' "$RC $(prs) $(record d.done)" '0 1 true'
fi
if want 'PR のあとに記録できなかった週'; then
    two_checks
    result "$FIX" '[]'
    echo 'echo fast' >"$T/.github/scripts/tool.sh"
    checked
    printf '%s' "$GOOD" >"$W/review.json"
    : >"$GH/norecord"
    run publish
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG) $(prs) $(record d.done)" 'NG 1 false'
    rm "$GH/norecord"
    run measure
    expect_eq 'やり直しの回は、PR から記録を補って終える' "$OUT $(prs) $(record 'd.pr + " " + d.done + " " + d.fixed[0].check')" 'go=false 1 500 true a.yaml|t1'
fi
if want '週が変わったあとの動かし直し'; then
    two_checks
    result null "$SKIPS"
    checked
    export KP_CI_SPEED_NOW=2027-01-03T00:47:00Z
    run publish
    expect_eq '失敗で終わる' "$([ "$RC" != 0 ] && echo NG)" NG
fi

if want '引数の誤り'; then
    run
    expect_eq '64' "$RC" 64
    run check
    expect_eq '足りない引数' "$RC" 64
fi

if want '本物のワークフローのきっかけ'; then
    cp "$ROOT"/.github/workflows/*.yaml .github/workflows/
    ran guardrails.yaml pull_request escape-hatch '10x45'
    run measure
    expect_eq '読める' "$RC $OUT" '0 go=false'
    for w in ci guardrails codeql container-scan dependency-review pre-merge-check gate-guard; do
        has "$w を読む" "workflows/$w.yaml/runs?event=pull_request" "$(cat "$GH/log")"
    done
    hasnt '週1回のワークフロー' 'workflows/weekly-' "$(cat "$GH/log")"
fi

finish_tests
