#!/usr/bin/env bash
# =====================================================================
# checks-ran-status.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを実行する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。実行には git と jq が必要である。
# 判定のスクリプト check-checks-ran.sh と check-owner-approval.sh は、結果を指定できる代わりのスクリプトに置き換える。
# =====================================================================
set -uo pipefail
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE RUN_URL

GITHUB_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GITHUB_REPOSITORY=example/repo GITHUB_REPOSITORY_OWNER=example CHECKS_RAN_RETRY_INTERVAL=0

mkdir -p "$WORK/copy/scripts" "$WORK/copy/audit" "$WORK/bin"
cp "$GITHUB_DIR/scripts/checks-ran-status.sh" "$WORK/copy/scripts/"
SCRIPT="$WORK/copy/scripts/checks-ran-status.sh"
LIST_BODY='{"jobs": [{"context": "a", "workflow": "W1", "steps": ["s"]}, {"context": "b", "workflow": "W2", "steps": ["s"]}]}'
echo "$LIST_BODY" >"$WORK/copy/audit/expected-runs.json"

export FAKE="$WORK/fake"
# 呼ばれた回ごとに judge-results の行「終了コード<TAB>結果の文」を返す。行が足りなければ最後の行を返す
cat >"$WORK/copy/scripts/check-checks-ran.sh" <<'S'
#!/usr/bin/env bash
n=$(($(cat "$FAKE/judge-count") + 1))
echo "$n" >"$FAKE/judge-count"
echo "$*" >>"$FAKE/judge-args"
line=$(sed -n "${n}p" "$FAKE/judge-results")
[ -n "$line" ] || line=$(tail -n 1 "$FAKE/judge-results")
text=${line#*$'\t'}
[ -z "$text" ] || printf '%s\n' "$text" >"$CHECKS_RAN_SUMMARY"
exit "${line%%$'\t'*}"
S
cat >"$WORK/copy/scripts/check-owner-approval.sh" <<'S'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/approval-args"
[ -e "$FAKE/approved" ] || exit 2
cat "$FAKE/approved"
S
# ステータスの書き込みは、引数をタブでつないで posts に残す
cat >"$WORK/bin/gh" <<'S'
#!/usr/bin/env bash
case "$*" in
*"-X POST repos/example/repo/statuses/"*)
    [ ! -e "$FAKE/post-fails" ] || { echo "HTTP 403" >&2; exit 1; }
    (IFS=$'\t'; echo "$*") >>"$FAKE/posts"
    ;;
*"repos/example/repo/pulls?state=open"*) cat "$FAKE/pulls.json" ;;
*"repos/example/repo/commits/"*"/status"*)
    sha=${2#repos/example/repo/commits/}
    cat "$FAKE/status.${sha%%/*}.json"
    ;;
*) exit 1 ;;
esac
S
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

git init -q --bare "$WORK/origin.git"
git init -q -b main "$WORK/repo"
cd "$WORK/repo" || exit 1
git remote add origin "$WORK/origin.git"
mkdir -p .github/audit .github/workflows
echo "$LIST_BODY" >.github/audit/expected-runs.json
printf 'jobs:\n  gate-weakening:\n    name: gate-weakening\n  checks-ran:\n    name: checks-ran\n' >.github/workflows/gate-guard.yaml
git add -A
git commit -q -m base
BASE=$(git rev-parse HEAD)
# 使い方: pull <PR の番号> <コマンド>   base にコマンドの変更を加えたコミットを、PR の head として origin に置き、SHA を出す
pull() {
    local number=$1
    shift
    git checkout -q "$BASE"
    "$@"
    git add -A
    git commit -q -m "pr $number"
    git push -q origin "HEAD:refs/pull/${number}/head"
    git rev-parse HEAD
}
change_app() { echo x >app.txt; }
drop_job() { printf 'jobs:\n  gate-weakening:\n    name: gate-weakening\n' >.github/workflows/gate-guard.yaml; }
change_list() { echo '{"jobs": [{"context": "a", "workflow": "W1", "steps": ["s"]}]}' >.github/audit/expected-runs.json; }
WITH_JOB=$(pull 1 change_app)
NO_JOB=$(pull 2 drop_job)
OTHER_LIST=$(pull 3 change_list)
git checkout -q "$BASE"

# 使い方: new_case <終了コード<TAB>結果の文>...
new_case() {
    mkdir -p "$FAKE"
    rm -f "$FAKE"/*
    echo 0 >"$FAKE/judge-count"
    printf '%s\n' "$@" >"$FAKE/judge-results"
    : >"$FAKE/posts"
    : >"$FAKE/judge-args"
    : >"$FAKE/approval-args"
}
# 使い方: run_one <PR の番号> <head> <きっかけのワークフロー>   終了コードを STATUS に入れる
run_one() {
    RUN_URL=https://example.com/run bash "$SCRIPT" one "$@" >/dev/null 2>&1
    STATUS=$?
}
# 書き込んだステータスを「名前 状態 説明」の形で1行ずつ出す
posted() {
    awk -F'\t' '{
        state = context = description = ""
        for (i = 1; i <= NF; i++) {
            if ($i ~ /^state=/) state = substr($i, 7)
            else if ($i ~ /^context=/) context = substr($i, 9)
            else if ($i ~ /^description=/) description = substr($i, 13)
        }
        print context, state, description
    }' "$FAKE/posts"
}

name="すべて実行されていれば success を書き込む"
if want "$name"; then
    new_case $'0\t実行されるはずの検査は、すべて実行されました'
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name: 終了コード" "$STATUS" 0
    expect_eq "$name" "$(posted)" "checks-ran-preview success 実行されるはずの検査は、すべて実行されました"
    expect_eq "$name: head のコミットに書き込む" "$(grep -c "statuses/${WITH_JOB}"$'\t' "$FAKE/posts")" 1
    expect_eq "$name: 実行の URL を渡す" "$(grep -c $'\ttarget_url=https://example.com/run$' "$FAKE/posts")" 1
    expect_eq "$name: once を付けて判定する" "$(cat "$FAKE/judge-args")" "once $WITH_JOB"
fi
name="head にジョブ checks-ran が無ければ、checks-ran の名前で書き込む"
if want "$name"; then
    new_case $'0\tok'
    run_one 2 "$NO_JOB" "CI Workflow"
    expect_eq "$name" "$(posted)" "checks-ran success ok"
fi
name="実行されていない検査があれば failure を書き込む"
if want "$name"; then
    new_case $'1\t実行されていない検査があります: a'
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name: 終了コード" "$STATUS" 0
    expect_eq "$name" "$(posted)" "checks-ran-preview failure 実行されていない検査があります: a"
fi
name="完了していない検査があるときは、Gate Guard の完了のときだけ pending を書き込む"
if want "$name"; then
    new_case $'3\tほかの検査の完了を待っています: a'
    run_one 1 "$WITH_JOB" "W2"
    expect_eq "$name: ほかのワークフローでは書き込まない" "$(posted)" ""
    expect_eq "$name: 書き込まなくても 0 で終了する" "$STATUS" 0
    new_case $'3\tほかの検査の完了を待っています: a'
    run_one 1 "$WITH_JOB" "Gate Guard"
    expect_eq "$name" "$(posted)" "checks-ran-preview pending ほかの検査の完了を待っています: a"
fi
name="完了していないのが、きっかけのワークフローの検査だけなら、判定し直す"
if want "$name"; then
    new_case $'3\tほかの検査の完了を待っています: a' $'0\tok'
    run_one 1 "$WITH_JOB" "W1"
    expect_eq "$name" "$(posted)" "checks-ran-preview success ok"
    expect_eq "$name: 2回判定する" "$(cat "$FAKE/judge-count")" 2
    new_case $'3\tほかの検査の完了を待っています: a'
    run_one 1 "$WITH_JOB" "W1"
    expect_eq "$name: 3回で打ち切る" "$(cat "$FAKE/judge-count")" 3
    expect_eq "$name: 打ち切ったときは pending を書き込む" "$(posted)" "checks-ran-preview pending ほかの検査の完了を待っています: a"
    new_case $'3\tほかの検査の完了を待っています: a、b' $'0\tok'
    run_one 1 "$WITH_JOB" "W1"
    expect_eq "$name: ほかのワークフローの検査も待っていれば、判定し直さない" "$(cat "$FAKE/judge-count")" 1
fi
name="head が PR の最新のコミットでなければ、判定せず、書き込まない"
if want "$name"; then
    new_case $'0\tok'
    run_one 1 "$NO_JOB" "CI Workflow"
    expect_eq "$name: 終了コード" "$STATUS" 0
    expect_eq "$name: 判定しない" "$(cat "$FAKE/judge-count")" 0
    expect_eq "$name" "$(posted)" ""
fi
name="一覧が main と同じ PR では、所有者の承認を問い合わせない"
if want "$name"; then
    new_case $'0\tok'
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name" "$(cat "$FAKE/approval-args")" ""
fi
name="一覧を変更した PR では、所有者が承認していれば approved を付けて判定する"
if want "$name"; then
    new_case $'0\tok'
    echo true >"$FAKE/approved"
    run_one 3 "$OTHER_LIST" "CI Workflow"
    expect_eq "$name" "$(cat "$FAKE/judge-args")" "once $OTHER_LIST approved"
    expect_eq "$name: PR の番号と head で承認を問い合わせる" "$(cat "$FAKE/approval-args")" "3 $OTHER_LIST"
    new_case $'0\tok'
    echo false >"$FAKE/approved"
    run_one 3 "$OTHER_LIST" "CI Workflow"
    expect_eq "$name: 承認していなければ付けない" "$(cat "$FAKE/judge-args")" "once $OTHER_LIST"
    new_case $'0\tok'
    run_one 3 "$OTHER_LIST" "CI Workflow"
    expect_eq "$name: 承認を確認できなければ 2 で終了する" "$STATUS" 2
    expect_eq "$name: 承認を確認できなければ書き込まない" "$(posted)" ""
fi
name="判定できなければ error を書き込み、2 で終了する"
if want "$name"; then
    new_case $'2\t'
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name: 終了コード" "$STATUS" 2
    expect_eq "$name" "$(posted)" "checks-ran-preview error 判定できませんでした。ワークフローの記録を確認してください"
fi
name="書き込めなければ 2 で終了する"
if want "$name"; then
    new_case $'0\tok'
    : >"$FAKE/post-fails"
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name" "$STATUS" 2
fi
name="説明は140文字までにする"
if want "$name"; then
    long=$(printf 'あ%.0s' $(seq 1 200))
    new_case $'1\t'"$long"
    run_one 1 "$WITH_JOB" "CI Workflow"
    expect_eq "$name" "$(posted | awk '{print $3}')" "$(printf 'あ%.0s' $(seq 1 140))"
fi
name="sweep は、結果が success でも failure でもない PR だけを判定する"
if want "$name"; then
    new_case $'3\tほかの検査の完了を待っています: a'
    jq -n --arg a "$WITH_JOB" --arg b "$NO_JOB" --arg c "$OTHER_LIST" \
        '[[{number: 1, head: {sha: $a}}, {number: 2, head: {sha: $b}}, {number: 3, head: {sha: $c}}]]' >"$FAKE/pulls.json"
    echo '{"statuses": [{"context": "checks-ran-preview", "state": "success"}]}' >"$FAKE/status.$WITH_JOB.json"
    echo '{"statuses": [{"context": "other", "state": "success"}, {"context": "checks-ran", "state": "pending"}]}' >"$FAKE/status.$NO_JOB.json"
    echo '{"statuses": [{"context": "checks-ran", "state": "failure"}]}' >"$FAKE/status.$OTHER_LIST.json"
    bash "$SCRIPT" sweep >/dev/null 2>&1
    expect_eq "$name: 終了コード" "$?" 0
    expect_eq "$name" "$(cat "$FAKE/judge-args")" "once $NO_JOB"
    expect_eq "$name: 完了していなければ pending を書き込む" "$(posted)" "checks-ran pending ほかの検査の完了を待っています: a"
fi
name="sweep は、PR の一覧を読めなければ 2 で終了する"
if want "$name"; then
    new_case $'0\tok'
    bash "$SCRIPT" sweep >/dev/null 2>&1
    expect_eq "$name" "$?" 2
fi
name="知らない引数は書き込まない"
if want "$name"; then
    new_case $'0\tok'
    for args in "" "one 1 $WITH_JOB" "one x $WITH_JOB W" "one 1 abc W" "sweep extra" "other"; do
        # shellcheck disable=SC2086 # 引数を空白で分けて渡す
        bash "$SCRIPT" $args >/dev/null 2>&1
        expect_eq "$name: [$args]" "$?" 2
    done
    expect_eq "$name" "$(posted)" ""
fi

WORKFLOW="$GITHUB_DIR/workflows/checks-ran-status.yaml"
name="ワークフローが、一覧にあるワークフローと Gate Guard の完了で起動する"
if want "$name"; then
    listed=$(awk '/^    workflows:/ { on = 1; next } on && /^      - / { sub(/^      - /, ""); sub(/\r$/, ""); print; next } on { exit }' "$WORKFLOW" | sort)
    wanted=$({ jq -r '.jobs[].workflow' "$GITHUB_DIR/audit/expected-runs.json"; echo "Gate Guard"; } | sort -u)
    expect_eq "$name" "$listed" "$wanted"
    missing=""
    while IFS= read -r w; do
        grep -lqxF "name: $w" "$GITHUB_DIR"/workflows/*.yaml || missing+=" [$w]"
    done <<<"$listed"
    expect_eq "$name: 並べた名前のワークフローがある" "$missing" ""
fi
name="ワークフローとスクリプトが、PR のコードを取り出さない"
if want "$name"; then
    # このワークフローは、ステータスを書き込む権限と実行を再実行する権限を持って、PR の検査の完了で起動する。
    # zizmor の dangerous-triggers の指摘を除外してあるので、PR のコードを取り出して実行する変更を、ここで検出する
    expect_eq "$name: 取り出すのは1回だけ" "$(grep -c 'uses: actions/checkout@' "$WORKFLOW")" 1
    expect_eq "$name: 取り出すのは main" "$(grep -E '^ +ref:' "$WORKFLOW" | sed -e 's/\r$//' -e 's/^ *//')" "ref: main"
    expect_eq "$name: 認証情報を残さない" "$(grep -c 'persist-credentials: false' "$WORKFLOW")" 1
    expect_eq "$name: 手順は main のスクリプトと照会だけを実行する" "$(grep -cE 'git (checkout|switch|worktree|merge|pull)( |$)|gh pr checkout|FETCH_HEAD|refs/pull' "$WORKFLOW")" 0
    for script in checks-ran-status.sh rerun-approval-gated.sh check-checks-ran.sh check-owner-approval.sh; do
        # PR の head は git show で内容として読むだけにする。取り出す操作と、読んだ内容をシェルに渡す形を検出する
        expect_eq "$name: $script" "$(grep -vE '^ *#' "$GITHUB_DIR/scripts/$script" | grep -cE 'git (checkout|switch|worktree|merge|pull|reset|restore)( |$)|gh pr checkout|git show[^|]*\| *(bash|sh|source|eval)|(source|eval|\.) +.*git show')" 0
    done
fi
name="ワークフローのジョブの名前が、必須の検査の名前でない"
if want "$name"; then
    jobs=$(awk '/^jobs:/ { on = 1; next } on && /^  [A-Za-z0-9_-]+:/ { sub(/:.*/, ""); sub(/^  /, ""); print } on && /^    name:/ { sub(/^    name: */, ""); print }' "$WORKFLOW" | sort -u)
    expect_eq "$name" "$(jq -r --arg jobs "$jobs" '[.checks[].context] - ([.checks[].context] - ($jobs | split("\n"))) | join(" ")' "$GITHUB_DIR/audit/required-checks.json")" ""
fi

cd / || exit 1
finish_tests
