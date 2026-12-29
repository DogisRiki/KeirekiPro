#!/usr/bin/env bash
# =====================================================================
# check-checks-ran.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。実行には git と jq が要る。
# =====================================================================
set -uo pipefail
unset GATE_BASE_REF GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

GITHUB_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_REPOSITORY=example/repo CHECKS_RAN_INTERVAL=0 CHECKS_RAN_LIMIT=20

mkdir -p "$WORK/copy/scripts" "$WORK/copy/audit" "$WORK/bin" "$WORK/repo"
cp "$GITHUB_DIR/scripts/check-checks-ran.sh" "$WORK/copy/scripts/"
SCRIPT="$WORK/copy/scripts/check-checks-ran.sh"
cat >"$WORK/copy/audit/expected-runs.json" <<'J'
{"jobs": [
  {"context": "always", "workflow": "W", "steps": ["Check"]},
  {"context": "app-test", "workflow": "W", "paths": "^app/", "steps": ["Lint", "Test"]},
  {"context": "review", "workflow": "W", "paths": "^review/", "started": true, "steps": ["Check"]}
]}
J

# 偽の gh。check-runs は、呼ばれた回ごとに runs.<回>.json を返し、その回のファイルが無ければ最後のファイルを返す。
# ファイルが空なら、問い合わせの失敗にする
export FAKE="$WORK/fake"
cat >"$WORK/bin/gh" <<'S'
#!/usr/bin/env bash
case "$2" in
*/check-runs\?*)
    n=$(($(cat "$FAKE/count") + 1))
    echo "$n" >"$FAKE/count"
    while [ ! -e "$FAKE/runs.$n.json" ]; do
        n=$((n - 1))
        [ "$n" -gt 0 ] || exit 1
    done
    [ -s "$FAKE/runs.$n.json" ] || { echo "HTTP 502" >&2; exit 1; }
    cat "$FAKE/runs.$n.json"
    ;;
*/actions/runs\?*) cat "$FAKE/workflow-runs.json" ;;
*/actions/jobs/*) cat "$FAKE/job.${2##*/}.json" ;;
*) exit 1 ;;
esac
S
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

cd "$WORK/repo" || exit 1
git init -q -b main .
echo base >README.md
git add -A
git commit -q -m base
GATE_BASE_REF=$(git rev-parse HEAD)
export GATE_BASE_REF
mkdir app docs
echo x >docs/a.md
git add -A
git commit -q -m docs
DOCS=$(git rev-parse HEAD)
echo x >app/a.ts
git add -A
git commit -q -m app
APP=$(git rev-parse HEAD)
# 使い方: with_list <一覧の中身>   アプリのファイルと一覧を変えたコミットの SHA を出す
with_list() {
    git checkout -q "$APP"
    mkdir -p .github/audit
    echo "$1" >.github/audit/expected-runs.json
    git add -A
    git commit -q -m list
    git rev-parse HEAD
}
SAME=$(with_list "$(cat "$WORK/copy/audit/expected-runs.json")")
DROPPED=$(with_list '{"jobs": [{"context": "always", "workflow": "W", "steps": ["Check"]}]}')
EMPTY=$(with_list '{"jobs": []}')
git checkout -q "$GATE_BASE_REF"
mkdir review
echo x >review/a.md
git add -A
git commit -q -m review
REVIEW=$(git rev-parse HEAD)

new_case() {
    mkdir -p "$FAKE"
    rm -f "$FAKE"/*
    echo 0 >"$FAKE/count"
    workflow_runs W:completed
}
# 使い方: workflow_runs <ワークフロー:状態>...
workflow_runs() {
    printf '%s\n' "$@" | jq -R 'split(":") | {name: .[0], status: .[1]}' | jq -s '[{workflow_runs: .}]' >"$FAKE/workflow-runs.json"
}
# 使い方: runs <回> <番号:名前:状態:結果[:書いたもの]>...   結果の - は null。書いたものを省くと GitHub Actions
runs() {
    local n=$1
    shift
    printf '%s\n' "$@" | jq -R 'split(":") | {id: (.[0] | tonumber), name: .[1], status: .[2],
        conclusion: (if .[3] == "-" then null else .[3] end), app: {slug: (.[4] // "github-actions")}}' |
        jq -s '[{check_runs: .}]' >"$FAKE/runs.$n.json"
}
# 使い方: job <番号> <ワークフロー> <手順:結果>...
job() {
    local id=$1 workflow=$2
    shift 2
    printf '%s\n' "$@" | jq -R 'split(":") | {name: .[0], conclusion: .[1]}' |
        jq -s --arg w "$workflow" '{workflow_name: $w, steps: .}' >"$FAKE/job.$id.json"
}
good_always() { job 1 W Check:success; }
# 使い方: judge <場合の名前> <head> <期待する終了コード> <出るはずの文> [approved]
judge() {
    local out status
    out=$(bash "$SCRIPT" "$2" ${5+"$5"} 2>&1)
    status=$?
    if [ "$status" -eq "$3" ] && grep -qF -- "$4" <<<"$out"; then ok "$1"; else ng "$1(終了コード ${status}、出力: ${out})"; fi
}

name="動くはずの検査がすべて動いた"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:success
    runs 1 1:always:completed:success 2:app-test:completed:success
    judge "$name" "$APP" 0 "すべて動きました"
fi
name="変えたファイルに関わらない検査が飛ばされるのは通す"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    judge "$name" "$DOCS" 0 "すべて動きました"
fi
name="動くはずの検査が飛ばされた"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    judge "$name" "$APP" 1 "::error::app-test: 検査が飛ばされています"
fi
name="飛ばされた検査のワークフローがまだ動いていれば待つ"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:success
    workflow_runs W:in_progress
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    runs 2 1:always:completed:success 2:app-test:completed:success
    judge "$name" "$APP" 0 "すべて動きました"
    expect_eq "$name: 2回目で終わる" "$(cat "$FAKE/count")" 2
fi
name="検査は成功したが、テストの手順が飛ばされた"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:skipped
    runs 1 1:always:completed:success 2:app-test:completed:success
    judge "$name" "$APP" 1 "::error::app-test: 動いていない手順があります: Test"
fi
name="検査は成功したが、テストの手順が無い"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success
    runs 1 1:always:completed:success 2:app-test:completed:success
    judge "$name" "$APP" 1 "動いていない手順があります: Test"
fi
name="落ちた検査は、動いたと数える"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:failure
    judge "$name" "$APP" 0 "app-test: 動いて、通りませんでした"
fi
name="レビューのイベントで飛ばされた同じ名前の検査があっても、動いた検査を数える"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 3:always:completed:skipped
    judge "$name" "$DOCS" 0 "すべて動きました"
fi
name="終わるまで待つ"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:success
    runs 1 1:always:in_progress:-
    runs 2 1:always:completed:success 2:app-test:queued:-
    runs 3 1:always:completed:success 2:app-test:completed:success
    judge "$name" "$APP" 0 "すべて動きました"
    expect_eq "$name: 3回目で終わる" "$(cat "$FAKE/count")" 3
fi
name="読めなかったときは読み直す"
if want "$name"; then
    new_case
    good_always
    : >"$FAKE/runs.1.json"
    runs 2 1:always:completed:success
    judge "$name" "$DOCS" 0 "あとで読み直します"
fi
name="検査が始まらないまま制限の時間を過ぎる"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success
    CHECKS_RAN_LIMIT=0 judge "$name" "$APP" 1 "app-test まだ始まっていません"
fi
name="読めないまま制限の時間を過ぎる"
if want "$name"; then
    new_case
    : >"$FAKE/runs.1.json"
    CHECKS_RAN_LIMIT=0 judge "$name" "$DOCS" 1 "検査の一覧を読めませんでした"
fi
name="別のワークフローの同じ名前の検査は数えない"
if want "$name"; then
    new_case
    job 1 Other Check:success
    runs 1 1:always:completed:success
    CHECKS_RAN_LIMIT=0 judge "$name" "$DOCS" 1 "always まだ始まっていません"
fi
name="GitHub Actions でないものが書いた合格は数えない"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success:other-app
    CHECKS_RAN_LIMIT=0 judge "$name" "$DOCS" 1 "always まだ始まっていません"
fi
name="所有者が承認しても、飛ばされた検査があれば止める"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    judge "$name" "$SAME" 1 "::error::app-test: 検査が飛ばされています" approved
fi
name="PR が一覧から検査を消しても、承認の前は main の一覧で止める"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    judge "$name" "$DROPPED" 1 "::error::app-test: 検査が飛ばされています"
fi
name="一覧から検査を消す PR は、所有者が承認すると通る"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    judge "$name" "$DROPPED" 0 "すべて動きました" approved
fi
name="PR の側の一覧が空か無いときは、承認があっても合格にしない"
if want "$name"; then
    new_case
    judge "$name: 空" "$EMPTY" 2 "動くはずの検査を求められません" approved
    judge "$name: 無い" "$APP" 2 "PR の側の一覧を読めません" approved
fi
name="終わりを待たない検査は、動き始めれば動いたと数える"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 4:review:queued:-
    runs 2 1:always:completed:success 4:review:in_progress:-
    judge "$name" "$REVIEW" 0 "すべて動きました"
    expect_eq "$name: 2回目で終わる" "$(cat "$FAKE/count")" 2
fi
name="終わりを待たない検査も、飛ばされれば止める"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 4:review:completed:skipped
    judge "$name" "$REVIEW" 1 "::error::review: 検査が飛ばされています"
fi
name="知らない引数は合格にしない"
if want "$name"; then
    new_case
    judge "$name: SHA でない" main 2 "使い方"
    judge "$name: 2つ目が approved でない" "$APP" 2 "使い方" yes
fi

# 使い方: workflow_file <ワークフローの名前>
workflow_file() {
    local f
    for f in "$GITHUB_DIR"/workflows/*.y*ml; do
        if [ "$(awk '/^name:/ { sub(/^name: */, ""); gsub(/["\047\r]/, ""); print; exit }' "$f")" = "$1" ]; then
            echo "$f"
            return 0
        fi
    done
    return 1
}
# 使い方: step_names <ファイル> <検査の名前>   検査のジョブの、手順の名前を1行ずつ出す
step_names() {
    awk -v want="$2" '
        function flush() { if (name == want) printf "%s", steps; steps = "" }
        { sub(/\r$/, "") }
        /^jobs:/ { on = 1; next }
        on && /^  [A-Za-z0-9_-]+:/ { flush(); name = $1; sub(/:$/, "", name) }
        on && /^    name:/ { name = $0; sub(/^    name: */, "", name); gsub(/["\047]/, "", name) }
        on && /^      (- |  )name:/ { s = $0; sub(/^      (- |  )name: */, "", s); gsub(/^["\047]|["\047]$/, "", s); steps = steps s "\n" }
        END { flush() }' "$1"
}
LIST="$GITHUB_DIR/audit/expected-runs.json"
name="本物の一覧の検査と手順が、本物のワークフローにある"
if want "$name"; then
    missing=""
    count=0
    while IFS=$'\t' read -r context workflow step; do
        count=$((count + 1))
        if ! file=$(workflow_file "$workflow"); then
            missing+=" [ワークフロー $workflow]"
        elif ! grep -qxF -- "$step" < <(step_names "$file" "$context"); then
            missing+=" [$context の $step]"
        fi
    done < <(jq -r '.jobs[] | . as $j | .steps[] | [$j.context, $j.workflow, .] | @tsv' "$LIST")
    expect_eq "$name" "$missing" ""
    if [ "$count" -ge 22 ]; then ok "$name: ${count} 個の手順を調べた"; else ng "$name: 調べた手順が ${count} 個しか無い"; fi
fi
name="必須の検査が、本物の一覧にすべて載っている"
if want "$name"; then
    expect_eq "$name" "$(jq -rn --slurpfile r "$GITHUB_DIR/audit/required-checks.json" --slurpfile l "$LIST" '
        [$r[0].checks[].context] - ["gate-weakening", "checks-ran"] - [$l[0].jobs[].context] | join(" ")')" ""
fi

# 使い方: once <場合の名前> <head> <期待する終了コード> <結果のファイルに出るはずの文> [approved]
once() {
    local out status
    : >"$WORK/summary"
    out=$(CHECKS_RAN_SUMMARY="$WORK/summary" bash "$SCRIPT" once "$2" ${5+"$5"} 2>&1)
    status=$?
    ONCE_OUT=$out
    if [ "$status" -eq "$3" ] && grep -qF -- "$4" "$WORK/summary"; then
        ok "$1"
    else
        ng "$1(終了コード ${status}、結果: $(cat "$WORK/summary")、出力: ${out})"
    fi
}
name="once: 実行されるはずの検査がすべて実行されていれば成功にする"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:success
    runs 1 1:always:completed:success 2:app-test:completed:success
    once "$name" "$APP" 0 "実行されるはずの検査は、すべて実行されました"
fi
name="once: 完了していない検査があれば、待たずに 3 で終了する"
if want "$name"; then
    new_case
    # 手順の結果のファイルを作らない。手順を問い合わせると、偽の gh が失敗して 2 で終了する
    runs 1 1:always:completed:success 2:app-test:in_progress:-
    runs 2 1:always:completed:success 2:app-test:completed:success
    once "$name" "$APP" 3 "ほかの検査の完了を待っています: app-test"
    expect_eq "$name: 検査の一覧を1回だけ読む" "$(cat "$FAKE/count")" 1
fi
name="once: started の検査は、実行中でも実行されたとする"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 3:review:in_progress:-
    once "$name" "$REVIEW" 0 "実行されるはずの検査は、すべて実行されました"
fi
name="once: 検査がまだ無く、一覧のワークフローが実行中なら 3 で終了する"
if want "$name"; then
    new_case
    good_always
    workflow_runs W:in_progress
    runs 1 1:always:completed:success
    once "$name" "$APP" 3 "ほかの検査の完了を待っています: app-test"
fi
name="once: 検査が無いまま、一覧のワークフローがすべて完了していれば失敗にする"
if want "$name"; then
    new_case
    good_always
    workflow_runs W:completed Other:in_progress
    runs 1 1:always:completed:success
    once "$name" "$APP" 1 "実行されていない検査があります: app-test"
    if grep -qF "::error::app-test: 検査が開始されていません" <<<"$ONCE_OUT"; then ok "$name: 理由を出す"; else ng "$name: 理由を出す(出力: ${ONCE_OUT})"; fi
fi
name="once: スキップされた検査があれば失敗にする"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    once "$name" "$APP" 1 "実行されていない検査があります: app-test"
fi
name="once: スキップされた検査のワークフローが実行中なら 3 で終了する"
if want "$name"; then
    new_case
    good_always
    workflow_runs W:in_progress
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    once "$name" "$APP" 3 "ほかの検査の完了を待っています: app-test"
fi
name="once: 成功した検査の手順がスキップされていれば失敗にする"
if want "$name"; then
    new_case
    good_always
    job 2 W Lint:success Test:skipped
    runs 1 1:always:completed:success 2:app-test:completed:success
    once "$name" "$APP" 1 "実行されていない検査があります: app-test"
fi
name="once: 検査の一覧を読めなければ、読み直さずに 2 で終了する"
if want "$name"; then
    new_case
    : >"$FAKE/runs.1.json"
    runs 2 1:always:completed:success
    out=$(CHECKS_RAN_SUMMARY="$WORK/summary" bash "$SCRIPT" once "$DOCS" 2>&1)
    expect_eq "$name" "$?" 2
    if grep -qF "検査の一覧を読めませんでした" <<<"$out"; then ok "$name: 理由を出す"; else ng "$name: 理由を出す(出力: ${out})"; fi
    expect_eq "$name: 検査の一覧を1回だけ読む" "$(cat "$FAKE/count")" 1
fi
name="once: approved を付けると、PR の側の一覧で判定する"
if want "$name"; then
    new_case
    good_always
    runs 1 1:always:completed:success 2:app-test:completed:skipped
    once "$name" "$DROPPED" 0 "実行されるはずの検査は、すべて実行されました" approved
    once "$name: approved が無ければ main の一覧で判定する" "$DROPPED" 1 "実行されていない検査があります: app-test"
fi

cd / || exit 1
finish_tests
