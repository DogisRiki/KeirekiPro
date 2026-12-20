#!/usr/bin/env bash
# =====================================================================
# frontend の PR ごとの変異テストの結果から、2種類の Issue を作るスクリプト
# (.github/workflows/frontend-mutation-issue.yaml と frontend-mutation-trial-issue.yaml から呼ぶ)
#
# 測ることと数えることはせず、検査のワークフロー(frontend-mutation-diff.yaml)が残した
# 成果物の result.json を使う。状態は、github-actions[bot] が作った Issue の本文の
# HTML のコメントだけに持つ。
#
# 使い方:
#   resolve-push <sha>
#     <sha> を main に入れたマージのコミットとする PR の番号を標準出力に書く。
#     merged_at があり merge_commit_sha が <sha> と同じ PR が無ければ、何も書かずに0で終わる。
#   resolve-run <run_id>
#     検査のワークフローの pull_request の実行が成功で終わったときだけ、その実行の成果物の
#     result.json の pr を読み、PR の head.sha が実行の head_sha と同じときだけ番号を書く。
#     どれかに当たらなければ、何も書かずに0で終わる。
#   survivors <pr>
#     マージされた PR の、最後のコミットの最新の検査の結果に生き残った変異があり、その PR の Issue が
#     まだ無いときだけ、テストを足す作業の Issue を作る。作らないときは、理由を標準出力に書いて0で終わる。
#
# 終了コード: 0 = 終えた(番号を書いたか、書かなかった)、1 = API の呼び出しか、成果物の読み取りか確認に失敗した、
#             2 = 使い方の誤り
#
# gh と jq と timeout が要る。環境変数 GITHUB_REPOSITORY(owner/name)と GH_TOKEN が要る。
# gh の呼び出しは、1回ごとに60秒で打ち切る(環境変数 FMD_GH_TIMEOUT で秒の数を変えられる)。
# =====================================================================
set -euo pipefail

# shellcheck source=.github/scripts/lib-frontend-mutation-diff.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib-frontend-mutation-diff.sh"

WORKFLOW_PATH=.github/workflows/frontend-mutation-diff.yaml
# 環境変数 FMD_GH_TIMEOUT は、テストで打ち切りを確かめるときだけ使う
GH_TIMEOUT=${FMD_GH_TIMEOUT:-60}

usage() {
    cat >&2 <<'EOF'
使い方:
  frontend-mutation-issue.sh resolve-push <sha>
  frontend-mutation-issue.sh resolve-run <run_id>
  frontend-mutation-issue.sh survivors <pr>
EOF
    exit 2
}

fail() {
    echo "frontend-mutation-issue.sh: $*" >&2
    exit 1
}

# gh を、1回ごとに時間の上限を付けて呼ぶ
gh_call() {
    timeout -k 10 "$GH_TIMEOUT" gh "$@"
}

require_repo() {
    [[ ${GITHUB_REPOSITORY:-} =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || {
        echo "frontend-mutation-issue.sh: 環境変数 GITHUB_REPOSITORY が owner/name の形ではありません" >&2
        exit 2
    }
}

cmd_resolve_push() {
    [ "$#" -eq 1 ] || usage
    local sha=$1 pulls
    [[ $sha =~ ^[0-9a-f]{40}$ ]] || usage
    require_repo
    pulls=$(gh_call api "repos/$GITHUB_REPOSITORY/commits/$sha/pulls") || fail "コミット $sha の PR を読めません"
    jq -r --arg sha "$sha" '
        [.[] | select(.merged_at != null and .merge_commit_sha == $sha) | .number] | first // empty
    ' <<<"$pulls" || fail "コミット $sha の PR の一覧を読めません"
}

cmd_resolve_run() {
    [ "$#" -eq 1 ] || usage
    local id=$1 run attempt head_sha dir pr pull
    [[ $id =~ ^[1-9][0-9]*$ ]] || usage
    require_repo
    run=$(gh_call api "repos/$GITHUB_REPOSITORY/actions/runs/$id") || fail "実行 $id を読めません"
    if ! jq -e --arg path "$WORKFLOW_PATH" '
        .path == $path and .event == "pull_request" and .conclusion == "success"
    ' <<<"$run" >/dev/null; then
        echo "実行 $id は、検査のワークフローの、成功で終わった pull_request の実行ではありません" >&2
        return 0
    fi
    attempt=$(jq -r '.run_attempt' <<<"$run")
    head_sha=$(jq -r '.head_sha' <<<"$run")
    [[ $attempt =~ ^[1-9][0-9]*$ ]] || fail "実行 $id の run_attempt が読めません"
    [[ $head_sha =~ ^[0-9a-f]{40}$ ]] || fail "実行 $id の head_sha が読めません"
    dir=$(mktemp -d) || fail "一時のフォルダを作れません"
    if ! gh_call run download "$id" -R "$GITHUB_REPOSITORY" -n "frontend-mutation-diff-result-$attempt" -D "$dir"; then
        rm -rf "$dir"
        fail "実行 $id の成果物 frontend-mutation-diff-result-$attempt を取り出せません"
    fi
    pr=$(jq -r '.pr' "$dir/result.json" 2>/dev/null) || pr=""
    rm -rf "$dir"
    [[ $pr =~ ^[1-9][0-9]*$ ]] || fail "実行 $id の result.json の pr が PR の番号ではありません"
    pull=$(gh_call api "repos/$GITHUB_REPOSITORY/pulls/$pr") || fail "PR $pr を読めません"
    if [ "$(jq -r '.head.sha' <<<"$pull")" != "$head_sha" ]; then
        echo "PR $pr の最後のコミットは、実行 $id が測ったコミット($head_sha)ではありません" >&2
        return 0
    fi
    echo "$pr"
}

# 終えた理由を標準出力に書いて0で終わる
done_with() {
    echo "$*"
    exit 0
}

# PR <pr> の Issue の本文の1行目に書く HTML のコメント
issue_marker() {
    printf '<!-- frontend-mutation-diff-issue: pr=%s -->' "$1"
}

cmd_survivors() {
    [ "$#" -eq 1 ] || usage
    local pr=$1 pull head_sha issues runs run id attempt files outside
    [[ $pr =~ ^[1-9][0-9]*$ ]] || usage
    require_repo

    # 1. マージされた PR か
    pull=$(gh_call api "repos/$GITHUB_REPOSITORY/pulls/$pr") || fail "PR $pr を読めません"
    jq -e '.merged_at != null' <<<"$pull" >/dev/null || done_with "PR $pr はマージされていないので、Issue を作りません"
    head_sha=$(jq -r '.head.sha' <<<"$pull")
    [[ $head_sha =~ ^[0-9a-f]{40}$ ]] || fail "PR $pr の head.sha が読めません"

    # 2. 同じ PR の Issue が、github-actions[bot] の作った Issue にすでにあるか。閉じた Issue も探す。
    #    --paginate はページごとの配列を続けて書くので、-s でまとめる
    issues=$(gh_call api "repos/$GITHUB_REPOSITORY/issues?labels=mutation-survivors&state=all" --paginate) \
        || fail "ラベル mutation-survivors の Issue を読めません"
    if jq -e -s --arg mark "$(issue_marker "$pr")" '
        add // [] | any(.[]; .user.login == "github-actions[bot]" and ((.body // "") | contains($mark)))
    ' <<<"$issues" >/dev/null; then
        done_with "PR $pr の Issue はすでにあるので、Issue を作りません"
    fi

    # 3. PR の最後のコミットの、最新の検査の実行が成功で終わったか
    runs=$(gh_call api "repos/$GITHUB_REPOSITORY/actions/workflows/frontend-mutation-diff.yaml/runs?head_sha=$head_sha&event=pull_request" --paginate) \
        || fail "PR $pr の検査の実行を読めません"
    run=$(jq -c -s '[.[].workflow_runs[]] | sort_by(.run_started_at) | last // empty' <<<"$runs") \
        || fail "PR $pr の検査の実行の一覧を読めません"
    [ -n "$run" ] || done_with "PR $pr の最後のコミット($head_sha)の検査の実行が無いので、Issue を作りません"
    jq -e '.status == "completed"' <<<"$run" >/dev/null \
        || done_with "PR $pr の最後のコミットの最新の検査の実行が終わっていないので、Issue を作りません。実行が終わったときに、もう一度判定します"
    jq -e '.conclusion == "success"' <<<"$run" >/dev/null \
        || done_with "PR $pr の最後のコミットの最新の検査の実行が成功で終わっていないので、Issue を作りません"
    id=$(jq -r '.id' <<<"$run")
    attempt=$(jq -r '.run_attempt' <<<"$run")
    [[ $id =~ ^[1-9][0-9]*$ && $attempt =~ ^[1-9][0-9]*$ ]] || fail "PR $pr の検査の実行の番号が読めません"

    # 4. 成果物が確認に通り、生き残った変異のファイルが PR で変えたファイルに入るか
    FMD_TMP=$(mktemp -d) || fail "一時のフォルダを作れません"
    trap 'rm -rf "$FMD_TMP"' EXIT
    gh_call run download "$id" -R "$GITHUB_REPOSITORY" -n "frontend-mutation-diff-result-$attempt" -D "$FMD_TMP" \
        || fail "実行 $id の成果物 frontend-mutation-diff-result-$attempt を取り出せません"
    RESULT=$FMD_TMP/result.json
    fmd_validate_result "$RESULT" "$pr" "$head_sha" || fail "実行 $id の成果物が確認に通りません"
    files=$(gh_call api "repos/$GITHUB_REPOSITORY/pulls/$pr/files" --paginate) || fail "PR $pr の変えたファイルを読めません"
    outside=$(jq -r -s --slurpfile r "$RESULT" '
        [.[][].filename] as $changed
        | [$r[0].survivors[].file | select(("frontend/" + .) as $f | any($changed[]; . == $f) | not)]
        | unique | join(" ")
    ' <<<"$files") || fail "PR $pr の変えたファイルの一覧を読めません"
    [ -z "$outside" ] || fail "実行 $id の成果物に、PR $pr で変えていないファイルの変異があります: $outside"

    # 5. 生き残った変異があるか
    if jq -e '.status == "no-lines"' "$RESULT" >/dev/null; then
        done_with "PR $pr には測る行が無かったので、Issue を作りません"
    fi
    if jq -e '.counts.survived == 0' "$RESULT" >/dev/null; then
        done_with "PR $pr で生き残った変異は無いので、Issue を作りません"
    fi
    echo "PR $pr で生き残った変異の Issue を作ります"
}

main() {
    [ "$#" -ge 1 ] || usage
    local sub=$1
    shift
    case $sub in
    resolve-push) cmd_resolve_push "$@" ;;
    resolve-run) cmd_resolve_run "$@" ;;
    survivors) cmd_survivors "$@" ;;
    *) usage ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
