#!/usr/bin/env bash
# =====================================================================
# frontend-mutation-issue.sh(変異テストの結果から Issue を作るスクリプト)の自動テスト
#
# gh を偽物に替える。偽の gh は、場合ごとに $FAKE_DIR/api に置いた JSON を API の答えとして返し、
# --paginate が無い呼び出しには続けて書いたページの最初のページだけを返し、
# $FAKE_DIR/artifacts に置いたフォルダを成果物として取り出し、呼ばれた引数を $FAKE_DIR/gh.log に記録する。
# 偽の gh は、Issue を作る呼び出しとコメントの呼び出しの本文を、$FAKE_DIR に写す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
#
# コンテナで流すコマンド(作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq coreutils tzdata >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-frontend-mutation-issue.sh'
# apk add の tzdata は、提案する作業の Issue の日を日本の時刻で求める場合のために入れる。
# alpine には時間帯の情報が無く、TZ=Asia/Tokyo を指定しても、エラーも警告も出さずに UTC の時刻で日が求められるためである。
# 場合を1つだけ流すときは、docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(cd "$TESTS_DIR/.." && pwd)/frontend-mutation-issue.sh"
LIB="$(cd "$TESTS_DIR/.." && pwd)/lib-frontend-mutation-diff.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case
# shellcheck source=.github/scripts/lib-frontend-mutation-diff.sh
. "$LIB"

REPO_NAME=owner/repo
SHA_A=0123456789abcdef0123456789abcdef01234567
SHA_B=89abcdef0123456789abcdef0123456789abcdef

# --- 偽の gh ---------------------------------------------------------------------

mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_DIR/gh.log"
[ -z "${FAKE_SLEEP:-}" ] || sleep "$FAKE_SLEEP"
if [ "$1" = run ] && [ "$2" = download ]; then
    name="" dir=""
    shift 2
    while [ "$#" -gt 0 ]; do
        case $1 in
        -n) name=$2; shift 2 ;;
        -D) dir=$2; shift 2 ;;
        *) shift ;;
        esac
    done
    [ -n "$name" ] && [ -d "$FAKE_DIR/artifacts/$name" ] || exit 1
    mkdir -p "$dir" && cp -R "$FAKE_DIR/artifacts/$name/." "$dir/"
    exit
fi
if [ "$1" = issue ]; then
    sub=$2 body=""
    shift 2
    while [ "$#" -gt 0 ]; do
        case $1 in
        --body-file) body=$2; shift 2 ;;
        *) shift ;;
        esac
    done
    [ -n "$body" ] && [ -f "$body" ] || exit 1
    case $sub in
    create)
        [ -z "${FAKE_CREATE_FAIL:-}" ] || exit 1
        cp "$body" "$FAKE_DIR/issue-create.md"
        echo "https://github.com/owner/repo/issues/77"
        ;;
    comment)
        [ -z "${FAKE_COMMENT_FAIL:-}" ] || exit 1
        n=$(find "$FAKE_DIR" -maxdepth 1 -name 'comment-*.md' | wc -l)
        cp "$body" "$FAKE_DIR/comment-$((n + 1)).md"
        ;;
    *) exit 1 ;;
    esac
    exit
fi
if [ "$1" = api ]; then
    shift
    path=""
    for a in "$@"; do
        case $a in -*) ;; *) [ -n "$path" ] || path=$a ;; esac
    done
    f="$FAKE_DIR/api/$(printf '%s' "$path" | tr '/?&=' '____')"
    [ -f "$f" ] || exit 1
    # --paginate が無ければ、続けて書いたページのうち、最初のページだけを返す
    case " $* " in
    *" --paginate "*) cat "$f" ;;
    *) jq -c -n input "$f" ;;
    esac
    exit
fi
exit 1
EOF
chmod +x "$WORK/bin/gh"
export FAKE_DIR="$WORK/fake"
export PATH="$WORK/bin:$PATH"
export GITHUB_REPOSITORY=$REPO_NAME

# 使い方: reset_fake。場合ごとに、偽の gh の答えと記録を空にする
reset_fake() {
    rm -rf "$FAKE_DIR"
    mkdir -p "$FAKE_DIR/api" "$FAKE_DIR/artifacts"
    : >"$FAKE_DIR/gh.log"
}

# 使い方: api_resp <API のパス> <JSON>。偽の gh がそのパスで返す JSON を置く
api_resp() { printf '%s\n' "$2" >"$FAKE_DIR/api/$(printf '%s' "$1" | tr '/?&=' '____')"; }

# 使い方: artifact <成果物の名前> <result.json の中身>
artifact() { mkdir -p "$FAKE_DIR/artifacts/$1" && printf '%s\n' "$2" >"$FAKE_DIR/artifacts/$1/result.json"; }

# 使い方: run_issue <引数>…。標準出力を OUT、終了コードを RC に入れる
run_issue() {
    OUT=$(bash "$SCRIPT" "$@" 2>"$WORK/stderr")
    RC=$?
}

# 使い方: pass_run <run_id> <head_sha> [<attempt>]。検査のワークフローの、成功で終わった pull_request の実行
pass_run() {
    api_resp "repos/$REPO_NAME/actions/runs/$1" \
        "{\"id\":$1,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$2\",\"run_attempt\":${3:-1}}"
}

# --- resolve-push ----------------------------------------------------------------

if want "resolve-push: マージのコミットから PR を選ぶ"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[
        {\"number\":10,\"merged_at\":null,\"merge_commit_sha\":\"$SHA_A\"},
        {\"number\":11,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_B\"},
        {\"number\":12,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_A\"}]"
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "マージされ、マージのコミットが同じ PR の番号" "$OUT" 12
    expect_eq "コミットの PR の一覧を読む" "$(cat "$FAKE_DIR/gh.log")" "api repos/$REPO_NAME/commits/$SHA_A/pulls"
fi

if want "resolve-push: 合う PR が無ければ何も書かない"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[
        {\"number\":10,\"merged_at\":null,\"merge_commit_sha\":\"$SHA_A\"},
        {\"number\":11,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_B\"}]"
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "何も書かない" "$OUT" ""
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[]"
    run_issue resolve-push "$SHA_A"
    expect_eq "PR の無いコミットでも終了コードが0" "$RC" 0
    expect_eq "PR の無いコミットでは何も書かない" "$OUT" ""
fi

if want "resolve-push: API の失敗で1で終わる"; then
    reset_fake
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: コミット $SHA_A の PR を読めません"
fi

# --- resolve-run -----------------------------------------------------------------

if want "resolve-run: 成果物の PR の番号を書く"; then
    reset_fake
    pass_run 500 "$SHA_A" 2
    artifact frontend-mutation-diff-result-2 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    run_issue resolve-run 500
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "PR の番号" "$OUT" 42
    if grep -qx -- "run download 500 -R $REPO_NAME -n frontend-mutation-diff-result-2 -D .*" "$FAKE_DIR/gh.log"; then
        ok "実行の run_attempt の成果物を取り出す"
    else
        ng "実行の run_attempt の成果物を取り出す(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
fi

if want "resolve-run: head.sha の違う成果物の番号を捨てる"; then
    reset_fake
    pass_run 500 "$SHA_A"
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_B\"}}"
    run_issue resolve-run 500
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "何も書かない" "$OUT" ""
fi

if want "resolve-run: 検査のワークフローでない実行を捨てる"; then
    reset_fake
    api_resp "repos/$REPO_NAME/actions/runs/500" \
        "{\"id\":500,\"path\":\".github/workflows/ci.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    run_issue resolve-run 500
    expect_eq "ほかのワークフローでは終了コードが0" "$RC" 0
    expect_eq "ほかのワークフローでは何も書かない" "$OUT" ""
    expect_eq "ほかのワークフローでは成果物を取り出さない" "$(grep -c 'run download' "$FAKE_DIR/gh.log")" 0
    api_resp "repos/$REPO_NAME/actions/runs/500" \
        "{\"id\":500,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"push\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
    run_issue resolve-run 500
    expect_eq "pull_request でない実行では終了コードが0" "$RC" 0
    expect_eq "pull_request でない実行では何も書かない" "$OUT" ""
fi

if want "resolve-run: 成功でない実行を捨てる"; then
    reset_fake
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    for conclusion in failure cancelled null; do
        [ "$conclusion" = null ] && c=null || c="\"$conclusion\""
        api_resp "repos/$REPO_NAME/actions/runs/500" \
            "{\"id\":500,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":$c,\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
        run_issue resolve-run 500
        expect_eq "$conclusion では終了コードが0" "$RC" 0
        expect_eq "$conclusion では何も書かない" "$OUT" ""
    done
    expect_eq "成果物を取り出さない" "$(grep -c 'run download' "$FAKE_DIR/gh.log")" 0
fi

if want "resolve-run: 成果物を取り出せなければ1で終わる"; then
    reset_fake
    pass_run 500 "$SHA_A"
    run_issue resolve-run 500
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    expect_eq "取り出せない理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 実行 500 の成果物 frontend-mutation-diff-result-1 を取り出せません"
    artifact frontend-mutation-diff-result-1 '{"pr":"42; x"}'
    run_issue resolve-run 500
    expect_eq "pr が番号でなければ終了コードが1" "$RC" 1
    expect_eq "pr が番号でなければ何も書かない" "$OUT" ""
    expect_eq "pr が番号でない理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 実行 500 の result.json の pr が PR の番号ではありません"
    expect_eq "pr が番号でなければ PR を読まない" "$(grep -c "pulls/" "$FAKE_DIR/gh.log")" 0
fi

# --- survivors -------------------------------------------------------------------

PR_NUM=42
ISSUES_PATH="repos/$REPO_NAME/issues?labels=mutation-survivors&state=all"
RUNS_PATH="repos/$REPO_NAME/actions/workflows/frontend-mutation-diff.yaml/runs?head_sha=$SHA_A&event=pull_request"
MARK_42='<!-- frontend-mutation-diff-issue: pr=42 -->'

# 使い方: result_json [<survived>] [<status>]。PR 42 の最後のコミット SHA_A を測った result.json を書く。
# 生き残った変異は src/a.ts の3行目から数えて <survived> 件(既定は1件)
result_json() {
    local n=${1:-1} status=${2:-measured}
    jq -n -c --argjson n "$n" --arg status "$status" --arg head "$SHA_A" --arg measured "$SHA_B" '{
        schema_version: 1, pr: 42, head_sha: $head, measured_sha: $measured, status: $status,
        counts: {measured: ($n + 2), detected: 2, survived: $n, excluded: 0, ignored: 5},
        survivors_omitted: 0,
        survivors: [range($n) | {file: "src/a.ts", line: (. + 3), end_line: (. + 3), mutator: "ConditionalExpression",
                                  status: "Survived", original: "a > b", replacement: "true"}]
    }'
}

# 使い方: survivors_fake。Issue を作る条件をすべて満たす答えを置く。場合ごとに、1つだけを置き換えて確かめる
survivors_fake() {
    reset_fake
    api_resp "repos/$REPO_NAME/pulls/$PR_NUM" \
        "{\"number\":42,\"merged_at\":\"2026-12-20T00:00:00Z\",\"head\":{\"sha\":\"$SHA_A\"}}"
    api_resp "$ISSUES_PATH" '[]'
    api_resp "$RUNS_PATH" "{\"total_count\":1,\"workflow_runs\":[
        {\"id\":700,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T10:00:00Z\",\"html_url\":\"https://github.com/$REPO_NAME/actions/runs/700\"}]}"
    artifact frontend-mutation-diff-result-1 "$(result_json)"
    api_resp "repos/$REPO_NAME/pulls/$PR_NUM/files" '[{"filename":"frontend/src/a.ts"},{"filename":"README.md"}]'
}

# 使い方: expect_no_issue <名前>。Issue を作っていないことを確かめる
expect_no_issue() {
    expect_eq "$1: Issue を作らない" "$(grep -c '^issue ' "$FAKE_DIR/gh.log")" 0
}

if want "survivors: 条件をすべて満たせば Issue を作る"; then
    survivors_fake
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "Issue を作る" "$OUT" "PR 42 の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
fi

if want "survivors: マージされていない PR では作らない"; then
    survivors_fake
    api_resp "repos/$REPO_NAME/pulls/$PR_NUM" "{\"number\":42,\"merged_at\":null,\"head\":{\"sha\":\"$SHA_A\"}}"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "PR 42 はマージされていないので、Issue を作りません"
    expect_no_issue "マージされていない PR"
    expect_eq "Issue の一覧を読まない" "$(grep -c 'issues?' "$FAKE_DIR/gh.log")" 0
fi

if want "survivors: HTML のコメントのある Issue があれば作らない"; then
    survivors_fake
    # 閉じた Issue と、2つめのページにある Issue も探す。ページは --paginate で続けて返る
    jq -n -c --arg mark "$MARK_42" '[{number: 5, state: "open", user: {login: "github-actions[bot]"}, body: "<!-- frontend-mutation-diff-issue: pr=421 -->"}],
        [{number: 6, state: "closed", user: {login: "github-actions[bot]"}, body: ($mark + "\n本文")}]' >"$WORK/issues.json"
    api_resp "$ISSUES_PATH" "$(cat "$WORK/issues.json")"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "PR 42 の Issue はすでにあるので、Issue を作りません"
    expect_no_issue "Issue がある"
    if grep -qx -- "api $ISSUES_PATH --paginate" "$FAKE_DIR/gh.log"; then
        ok "閉じた Issue も含めて、すべてのページを読む"
    else
        ng "閉じた Issue も含めて、すべてのページを読む(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
fi

if want "survivors: Issue の一覧が読めなければ1で終わる"; then
    survivors_fake
    api_resp "$ISSUES_PATH" '<html>oops</html>'
    run_issue survivors 42
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: ラベル mutation-survivors の Issue の一覧を読めません"
    expect_no_issue "Issue の一覧が読めない"
fi

if want "survivors: github-actions[bot] でない利用者が書いた HTML のコメントでは止まらない"; then
    survivors_fake
    jq -n -c --arg mark "$MARK_42" '[{number: 7, state: "open", user: {login: "someone"}, body: $mark},
        {number: 8, state: "open", user: {login: "github-actions[bot]"}, body: "<!-- frontend-mutation-diff-issue: pr=421 -->"},
        {number: 9, state: "open", user: {login: "github-actions[bot]"}, body: null}]' >"$WORK/issues.json"
    api_resp "$ISSUES_PATH" "$(cat "$WORK/issues.json")"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "Issue を作る" "$OUT" "PR 42 の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
fi

if want "survivors: run_started_at で最新の実行を選ぶ"; then
    survivors_fake
    # 番号の大きい実行より、あとに始まった実行を選ぶ。最新の実行は、2つめのページにある2回目の試行
    api_resp "$RUNS_PATH" "{\"total_count\":3,\"workflow_runs\":[
        {\"id\":900,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T09:00:00Z\",\"html_url\":\"u900\"},
        {\"id\":850,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T10:00:00Z\",\"html_url\":\"u850\"}]}
        {\"total_count\":3,\"workflow_runs\":[
        {\"id\":800,\"run_attempt\":2,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T11:00:00Z\",\"html_url\":\"u800\"}]}"
    artifact frontend-mutation-diff-result-2 "$(result_json)"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "Issue を作る" "$OUT" "PR 42 の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
    expect_eq "最新の実行の、その試行の成果物を取り出す" \
        "$(grep '^run download' "$FAKE_DIR/gh.log" | cut -d' ' -f3-7)" "800 -R $REPO_NAME -n frontend-mutation-diff-result-2"
fi

if want "survivors: 最新の実行が成功でなければ、前の実行が成功でも作らない"; then
    survivors_fake
    for conclusion in failure cancelled; do
        api_resp "$RUNS_PATH" "{\"total_count\":2,\"workflow_runs\":[
            {\"id\":701,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"$conclusion\",\"run_started_at\":\"2026-12-19T11:00:00Z\",\"html_url\":\"u701\"},
            {\"id\":700,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T10:00:00Z\",\"html_url\":\"u700\"}]}"
        run_issue survivors 42
        expect_eq "$conclusion: 終了コードが0" "$RC" 0
        expect_eq "$conclusion: 理由" "$OUT" "PR 42 の最後のコミットの最新の検査の実行が成功で終わっていないので、Issue を作りません"
    done
    expect_no_issue "最新の実行が成功でない"
    expect_eq "成果物を取り出さない" "$(grep -c '^run download' "$FAKE_DIR/gh.log")" 0
fi

if want "survivors: 終わっていない実行では作らない"; then
    survivors_fake
    api_resp "$RUNS_PATH" "{\"total_count\":2,\"workflow_runs\":[
        {\"id\":701,\"run_attempt\":1,\"status\":\"in_progress\",\"conclusion\":null,\"run_started_at\":\"2026-12-19T11:00:00Z\",\"html_url\":\"u701\"},
        {\"id\":700,\"run_attempt\":1,\"status\":\"completed\",\"conclusion\":\"success\",\"run_started_at\":\"2026-12-19T10:00:00Z\",\"html_url\":\"u700\"}]}"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "PR 42 の最後のコミットの最新の検査の実行が終わっていないので、Issue を作りません。実行が終わったときに、もう一度判定します"
    expect_no_issue "終わっていない実行"
    api_resp "$RUNS_PATH" '{"total_count":0,"workflow_runs":[]}'
    run_issue survivors 42
    expect_eq "実行が無くても終了コードが0" "$RC" 0
    expect_eq "実行が無いときの理由" "$OUT" "PR 42 の最後のコミット($SHA_A)の検査の実行が無いので、Issue を作りません"
fi

if want "survivors: 生き残った変異が0なら作らない"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json 0)"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "PR 42 で生き残った変異は無いので、Issue を作りません"
    expect_no_issue "生き残った変異が0"
fi

if want "survivors: no-lines なら作らない"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json 0 no-lines)"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "PR 42 には測る行が無かったので、Issue を作りません"
    expect_no_issue "no-lines"
fi

if want "survivors: 確認に通らない成果物で1で終わる"; then
    survivors_fake
    # 別の PR の結果
    artifact frontend-mutation-diff-result-1 "$(result_json | jq -c '.pr = 43')"
    run_issue survivors 42
    expect_eq "別の PR の結果で終了コードが1" "$RC" 1
    if grep -q 'pr が 42 でない' "$WORK/stderr" && grep -q '^frontend-mutation-issue.sh: 実行 700 の成果物が確認に通りません$' "$WORK/stderr"; then
        ok "別の PR の結果で理由を書く"
    else
        ng "別の PR の結果で理由を書く(標準エラー: [$(cat "$WORK/stderr")])"
    fi
    # 見出しに改行を挟んだファイルの名前
    artifact frontend-mutation-diff-result-1 "$(result_json | jq -c '.survivors[0].file = "src/a.ts\n### 2. x.ts"')"
    run_issue survivors 42
    expect_eq "file の形が違えば終了コードが1" "$RC" 1
    expect_no_issue "確認に通らない成果物"
fi

if want "survivors: PR で変えていないファイルの変異で1で終わる"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json 2 | jq -c '.survivors[1].file = "src/b.ts"')"
    # 2つめのページに src/c.ts があっても、src/b.ts は無い
    api_resp "repos/$REPO_NAME/pulls/$PR_NUM/files" '[{"filename":"frontend/src/a.ts"}] [{"filename":"frontend/src/c.ts"},{"filename":"src/b.ts"}]'
    run_issue survivors 42
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 実行 700 の成果物に、PR 42 で変えていないファイルの変異があります: src/b.ts"
    expect_no_issue "変えていないファイル"
    # 2つめのページにあるファイルの変異は通す
    api_resp "repos/$REPO_NAME/pulls/$PR_NUM/files" '[{"filename":"frontend/src/a.ts"}] [{"filename":"frontend/src/b.ts"}]'
    run_issue survivors 42
    expect_eq "2つめのページのファイルなら終了コードが0" "$RC" 0
    expect_eq "2つめのページのファイルなら Issue を作る" "$OUT" "PR 42 の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
fi

if want "survivors: API の失敗で1で終わる"; then
    survivors_fake
    rm "$FAKE_DIR/api/$(printf '%s' "$RUNS_PATH" | tr '/?&=' '____')"
    run_issue survivors 42
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: PR 42 の検査の実行を読めません"
    expect_no_issue "API の失敗"
fi

# 使い方: chars <ファイル>。ファイルの文字の数を書く
chars() { jq -R -s 'length' "$1"; }

if want "survivors: 題名とラベルと4つの節で Issue を作る"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json 2)"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "作った Issue を書く" "$OUT" "PR 42 の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
    expect_eq "Issue を1つ作る" "$(grep -c '^issue create ' "$FAKE_DIR/gh.log")" 1
    if grep -q "^issue create -R $REPO_NAME --title 変異テストで生き残った変異にテストを足す: PR #42 --label mutation-survivors --body-file " "$FAKE_DIR/gh.log"; then
        ok "題名とラベル"
    else
        ng "題名とラベル(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
    expect_eq "コメントを書かない" "$(grep -c '^issue comment ' "$FAKE_DIR/gh.log")" 0
    BODY="$FAKE_DIR/issue-create.md"
    expect_eq "節の順" "$(grep '^## ' "$BODY" | tr '\n' '|')" "## やりたいこと|## どうなれば解決か|## 測った結果|## 生き残った変異|"
    if grep -q 'PR #42 で' "$BODY" && grep -qF 'frontend-mutation-diff' "$BODY"; then
        ok "PR の番号とスキルの名前を書く"
    else
        ng "PR の番号とスキルの名前を書く"
    fi
    for want_line in "- 実行: https://github.com/$REPO_NAME/actions/runs/700" \
        "- 測った変異: 4、テストが気づいた変異: 2、生き残った変異: 2、測った数に入れない変異(CompileError と RuntimeError): 0"; do
        if grep -qxF -- "$want_line" "$BODY"; then ok "測った結果: $want_line"; else ng "測った結果: $want_line"; fi
    done
    if grep -q "^- PR の最後のコミット: .$SHA_A.\$" "$BODY" && grep -q "^- 測ったマージのコミット: .$SHA_B.\$" "$BODY"; then
        ok "測った結果のコミット"
    else
        ng "測った結果のコミット"
    fi
    # 一覧は fmd_survivor_markdown の出力と同じ
    fmd_survivor_markdown "$FAKE_DIR/artifacts/frontend-mutation-diff-result-1/result.json" >"$WORK/list.md"
    sed -n '/^## 生き残った変異$/,$p' "$BODY" | tail -n +3 >"$WORK/body-list.md"
    if cmp -s "$WORK/list.md" "$WORK/body-list.md"; then
        ok "一覧が fmd_survivor_markdown の出力と同じ"
    else
        ng "一覧が fmd_survivor_markdown の出力と同じ($(diff "$WORK/list.md" "$WORK/body-list.md" | head -5))"
    fi
fi

if want "survivors: 本文の1行目に HTML のコメントを書く"; then
    survivors_fake
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "1行目" "$(head -n 1 "$FAKE_DIR/issue-create.md")" "$MARK_42"
fi

if want "survivors: 書かなかった変異の件数を書く"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json 1 | jq -c '.survivors_omitted = 3 | .counts.survived = 4 | .counts.measured = 6')"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    if grep -qxF "成果物の result.json に書かなかった 3 件は、この一覧にありません。成果物の mutation.json にあります。" "$FAKE_DIR/issue-create.md"; then
        ok "書かなかった件数と、mutation.json にあること"
    else
        ng "書かなかった件数と、mutation.json にあること"
    fi
    survivors_fake
    run_issue survivors 42
    expect_eq "書かなかった変異が無ければ書かない" "$(grep -c 'mutation.json にあります' "$FAKE_DIR/issue-create.md")" 0
fi

if want "survivors: 65536文字を超える本文を変異ごとに分けてコメントに書く"; then
    survivors_fake
    # 1件が約8千文字の変異を20件。書き換える前のコードの頭に、フェンスの中の見出しの形の行を入れる。
    # フェンスの中で区切ると、見出しの形の行から始まるコメントができる
    jq -n -c --argjson base "$(result_json 20)" '
        $base | .survivors |= map(. + {original: ("x\n### 99. fake\n" + ("あ" * 3900)), replacement: ("い" * 3990)})
    ' >"$WORK/big.json"
    artifact frontend-mutation-diff-result-1 "$(cat "$WORK/big.json")"
    run_issue survivors 42
    expect_eq "終了コードが0" "$RC" 0
    ncomment=$(grep -c '^issue comment ' "$FAKE_DIR/gh.log")
    if [ "$ncomment" -ge 1 ]; then ok "コメントに分ける($ncomment 件)"; else ng "コメントに分ける"; fi
    if grep -q "^issue comment https://github.com/$REPO_NAME/issues/77 -R $REPO_NAME --body-file " "$FAKE_DIR/gh.log"; then
        ok "作った Issue にコメントする"
    else
        ng "作った Issue にコメントする(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
    over=0
    for f in "$FAKE_DIR"/issue-create.md "$FAKE_DIR"/comment-*.md; do
        [ "$(chars "$f")" -le 65536 ] || over=1
    done
    expect_eq "どの本文も65536文字以下" "$over" 0
    # 本文の一覧とコメントの一覧をつなぐと、fmd_survivor_markdown の出力と同じ
    fmd_survivor_markdown "$WORK/big.json" >"$WORK/list.md"
    {
        sed -n '/^## 生き残った変異$/,$p' "$FAKE_DIR/issue-create.md" | tail -n +3
        for ((k = 1; k <= ncomment; k++)); do tail -n +3 "$FAKE_DIR/comment-$k.md"; done
    } >"$WORK/joined.md"
    if cmp -s "$WORK/list.md" "$WORK/joined.md"; then
        ok "つなぐと一覧と同じ"
    else
        ng "つなぐと一覧と同じ"
    fi
    # コメントは、続きであることを書いたあと、変異の見出しから始まる
    bad=0
    for ((k = 1; k <= ncomment; k++)); do
        [ "$(sed -n 1p "$FAKE_DIR/comment-$k.md")" = "生き残った変異の一覧の続きです。" ] || bad=1
        grep -qE '^### [0-9]+\. frontend/src/a\.ts:[0-9]+$' <(sed -n 3p "$FAKE_DIR/comment-$k.md") || bad=1
    done
    expect_eq "コメントは変異の見出しから始まる" "$bad" 0
fi

if want "survivors: コメントに失敗したら1で終わる"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(jq -n -c --argjson base "$(result_json 20)" '$base | .survivors |= map(. + {original: ("あ" * 3990), replacement: ("い" * 3990)})')"
    OUT=$(FAKE_COMMENT_FAIL=1 bash "$SCRIPT" survivors 42 2>"$WORK/stderr")
    RC=$?
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "Issue は1つ作る" "$(grep -c '^issue create ' "$FAKE_DIR/gh.log")" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: Issue https://github.com/$REPO_NAME/issues/77 に、生き残った変異の一覧の続き(1 件目のコメント)を書けません"
fi

if want "survivors: Issue を作れなければ1で終わる"; then
    survivors_fake
    OUT=$(FAKE_CREATE_FAIL=1 bash "$SCRIPT" survivors 42 2>"$WORK/stderr")
    RC=$?
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: PR 42 の Issue を作れません"
fi

if want "survivors: measured_sha の形が違えば1で終わる"; then
    survivors_fake
    artifact frontend-mutation-diff-result-1 "$(result_json | jq -c '.measured_sha = "abc @someone"')"
    run_issue survivors 42
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 成果物の measured_sha が40桁の16進数ではありません"
    expect_no_issue "measured_sha の形が違う"
fi

# --- trial -----------------------------------------------------------------------

TRIAL_ISSUES_PATH="repos/$REPO_NAME/issues?state=all&per_page=100"
COMMITS_PATH="repos/$REPO_NAME/commits?path=.github/workflows/frontend-mutation-diff.yaml&sha=main&per_page=100"
TRIAL_MARK='<!-- frontend-mutation-trial-issue -->'

# 使い方: trial_fake。Issue が無く、検査のワークフローのコミットが2ページにある main
# 最も古いコミットは、UTC では 2026-12-20 で、日本の時刻では 2026-12-21 になる
trial_fake() {
    reset_fake
    api_resp "$TRIAL_ISSUES_PATH" '[{"number":1,"user":{"login":"someone"},"body":null}]'
    api_resp "$COMMITS_PATH" '[{"sha":"c3","commit":{"committer":{"date":"2027-01-10T03:00:00Z"}}},{"sha":"c2","commit":{"committer":{"date":"2026-12-25T00:00:00Z"}}}]
[{"sha":"c1","commit":{"committer":{"date":"2026-12-20T16:30:00Z"}}}]'
}

if want "trial: 題名とラベルと本文の節で Issue を作る"; then
    trial_fake
    run_issue trial
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "作った Issue を書く" "$OUT" "提案する作業の Issue を作りました: https://github.com/$REPO_NAME/issues/77"
    expect_eq "Issue を1つ作る" "$(grep -c '^issue create ' "$FAKE_DIR/gh.log")" 1
    if grep -q "^issue create -R $REPO_NAME --title frontend の PR ごとの変異テストを4週間試した結果を提案する --label kind/enhancement --label area/dev-platform --body-file " "$FAKE_DIR/gh.log"; then
        ok "題名とラベル"
    else
        ng "題名とラベル(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
    BODY="$FAKE_DIR/issue-create.md"
    expect_eq "1行目" "$(head -n 1 "$BODY")" "$TRIAL_MARK"
    expect_eq "節の順" "$(grep '^## ' "$BODY" | tr '\n' '|')" "## やりたいこと|## どうなれば解決か|## マージのあとに確かめること|"
    if grep -qF 'frontend-mutation-diff' <(sed -n '/^## やりたいこと$/,/^## どうなれば解決か$/p' "$BODY"); then
        ok "スキルの名前を書く"
    else
        ng "スキルの名前を書く"
    fi
    expect_eq "マージのあとに確かめる3つの項目" "$(sed -n '/^## マージのあとに確かめること$/,$p' "$BODY" | grep -cE '^[123]\. ')" 3
fi

if want "trial: 最も古いコミットの日と28日後の日を日本の時刻で求める"; then
    trial_fake
    run_issue trial
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "検査が main に入った日" "$(grep '^- 検査が main に入った日: ' "$FAKE_DIR/issue-create.md")" "- 検査が main に入った日: 2026-12-21"
    expect_eq "4週間後の日" "$(grep '^- 4週間後の日: ' "$FAKE_DIR/issue-create.md")" "- 4週間後の日: 2027-01-18"
    if grep -q "^api $COMMITS_PATH --paginate\$" "$FAKE_DIR/gh.log"; then
        ok "コミットの一覧をすべてのページで読む"
    else
        ng "コミットの一覧をすべてのページで読む(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
fi

if want "trial: HTML のコメントのある Issue があれば作らない"; then
    trial_fake
    api_resp "$TRIAL_ISSUES_PATH" "[{\"number\":1,\"state\":\"open\",\"user\":{\"login\":\"someone\"},\"body\":null}]
[{\"number\":5,\"state\":\"open\",\"user\":{\"login\":\"github-actions[bot]\"},\"body\":\"$TRIAL_MARK\\n\\n本文\"}]"
    run_issue trial
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "理由" "$OUT" "提案する作業の Issue はすでにあるので、Issue を作りません"
    expect_no_issue "HTML のコメントのある Issue がある"
    trial_fake
    api_resp "$TRIAL_ISSUES_PATH" "[{\"number\":5,\"state\":\"open\",\"user\":{\"login\":\"someone\"},\"body\":\"$TRIAL_MARK\"}]"
    run_issue trial
    expect_eq "github-actions[bot] でない利用者の HTML のコメントでは止まらない" "$(grep -c '^issue create ' "$FAKE_DIR/gh.log")" 1
fi

if want "trial: 閉じた Issue も探す"; then
    trial_fake
    api_resp "$TRIAL_ISSUES_PATH" "[]
[{\"number\":5,\"state\":\"closed\",\"user\":{\"login\":\"github-actions[bot]\"},\"body\":\"$TRIAL_MARK\"}]"
    run_issue trial
    expect_eq "終了コードが0" "$RC" 0
    expect_no_issue "閉じた Issue がある"
    if grep -q "^api $TRIAL_ISSUES_PATH --paginate\$" "$FAKE_DIR/gh.log"; then
        ok "閉じた Issue を含めて、すべてのページで読む"
    else
        ng "閉じた Issue を含めて、すべてのページで読む(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
fi

if want "trial: 読めないときは1で終わる"; then
    trial_fake
    api_resp "$COMMITS_PATH" '[]'
    run_issue trial
    expect_eq "コミットが無い: 終了コードが1" "$RC" 1
    expect_eq "コミットが無い: 理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: main に検査のワークフローのコミットがありません"
    expect_no_issue "コミットが無い"
    trial_fake
    api_resp "$COMMITS_PATH" '[{"sha":"c1","commit":{"committer":{"date":"yesterday"}}}]'
    run_issue trial
    expect_eq "日時の形が違う: 終了コードが1" "$RC" 1
    expect_no_issue "日時の形が違う"
    trial_fake
    rm "$FAKE_DIR/api/$(printf '%s' "$COMMITS_PATH" | tr '/?&=' '____')"
    run_issue trial
    expect_eq "コミットの一覧を読めない: 終了コードが1" "$RC" 1
    expect_no_issue "コミットの一覧を読めない"
    trial_fake
    api_resp "$TRIAL_ISSUES_PATH" '<html>oops</html>'
    run_issue trial
    expect_eq "Issue の一覧を読めない: 終了コードが1" "$RC" 1
    expect_no_issue "Issue の一覧を読めない"
    trial_fake
    OUT=$(FAKE_CREATE_FAIL=1 bash "$SCRIPT" trial 2>"$WORK/stderr")
    expect_eq "Issue を作れない: 終了コードが1" "$?" 1
fi

# --- gh の打ち切り ----------------------------------------------------------------

if want "gh が返らなければ打ち切って1で終わる"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[]"
    start=$(date +%s)
    OUT=$(FAKE_SLEEP=30 FMD_GH_TIMEOUT=1 bash "$SCRIPT" resolve-push "$SHA_A" 2>"$WORK/stderr")
    RC=$?
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    if [ $(($(date +%s) - start)) -lt 20 ]; then ok "待ち続けない"; else ng "待ち続けない"; fi
fi

# --- 入口 ------------------------------------------------------------------------

if want "引数の誤りで終了コード2を返す"; then
    reset_fake
    run_issue
    expect_eq "サブコマンドが無い" "$RC" 2
    run_issue unknown
    expect_eq "知らないサブコマンド" "$RC" 2
    run_issue resolve-push abc
    expect_eq "resolve-push の sha が40桁の16進数でない" "$RC" 2
    run_issue resolve-push
    expect_eq "resolve-push の引数が無い" "$RC" 2
    run_issue resolve-run 0x1
    expect_eq "resolve-run の番号が数でない" "$RC" 2
    run_issue survivors 0
    expect_eq "survivors の PR の番号が1以上の数でない" "$RC" 2
    run_issue survivors
    expect_eq "survivors の引数が無い" "$RC" 2
    run_issue trial extra
    expect_eq "trial に引数がある" "$RC" 2
    if grep -qxF "  frontend-mutation-issue.sh trial" "$WORK/stderr"; then
        ok "使い方に trial を書く"
    else
        ng "使い方に trial を書く(標準エラー: [$(cat "$WORK/stderr")])"
    fi
    OUT=$(GITHUB_REPOSITORY='' bash "$SCRIPT" resolve-push "$SHA_A" 2>/dev/null)
    expect_eq "GITHUB_REPOSITORY が無い" "$?" 2
    expect_eq "引数の誤りでは gh を呼ばない" "$(wc -l <"$FAKE_DIR/gh.log" | tr -d ' ')" 0
fi

finish_tests
