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
#   trial
#     github-actions[bot] が作った提案する作業の Issue が、閉じたものも含めてまだ無いときだけ、検査のワークフローが
#     main に入った日(日本の時刻)と、その28日後の日を書いた、提案する作業の Issue を作る。あれば、理由を書いて0で終わる。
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
  frontend-mutation-issue.sh trial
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

# GitHub の Issue とコメントの本文の文字の数の上限
BODY_LIMIT=65536

# 使い方: survivors_parts <本文の頭のファイル> <一覧のファイル>
# 本文の頭に一覧を変異ごとに足し、上限を超える変異から先を、コメントの本文に分ける。
# 本文とコメントの本文を、JSON の文字列の配列で標準出力に書く。
# 一覧は、フェンスの外の見出し「### <番号>. 」の行で変異ごとに区切る。数えるのは jq の文字の数である
survivors_parts() {
    jq -R -s -c --rawfile head "$1" --argjson limit "$BODY_LIMIT" '
        # 一覧を変異ごとの文字列に分ける。フェンスの中の見出しの形の行では区切らない
        def entries:
            split("\n") | (if .[-1] == "" then .[:-1] else . end)
            | reduce .[] as $l ({fence: null, list: [], cur: null};
                (if .fence == null and ($l | test("\\A### [0-9]+\\. ")) then
                    (if .cur != null then .list += [.cur] else . end) | .cur = ""
                 else . end)
                | .cur = ((.cur // "") + $l + "\n")
                | if ($l | test("\\A\u0060{3,}\\z")) then
                    (if .fence == null then .fence = $l elif .fence == $l then .fence = null else . end)
                  else . end)
            | if .cur != null then .list + [.cur] else .list end;
        reduce entries[] as $e ([$head];
            if ((.[-1] + $e) | length) <= $limit then .[-1] += $e
            else . + ["生き残った変異の一覧の続きです。\n\n" + $e] end)
    ' "$2"
}

# 使い方: create_survivors_issue <pr> <実行の URL> <head_sha>
# RESULT の result.json から、テストを足す作業の Issue を作る
create_survivors_issue() {
    local pr=$1 run_url=$2 head_sha=$3 measured omitted counts parts n i url
    measured=$(jq -r '.measured_sha' "$RESULT")
    [[ $measured =~ ^[0-9a-f]{40}$ ]] || fail "成果物の measured_sha が40桁の16進数ではありません"
    omitted=$(jq -r '.survivors_omitted' "$RESULT")
    counts=$(jq -r '.counts | "測った変異: \(.measured)、テストが気づいた変異: \(.detected)、生き残った変異: \(.survived)、測った数に入れない変異(CompileError と RuntimeError): \(.excluded)"' "$RESULT")
    {
        issue_marker "$pr"
        echo
        echo "## やりたいこと"
        echo
        echo "PR #$pr で、変えた行の変異テストで生き残った変異に、テストを足す。スキル \`frontend-mutation-diff\` の手順で進める。"
        echo
        echo "## どうなれば解決か"
        echo
        echo "生き残った変異ごとに、テストを足したか、テストを足さなかった種類と理由が、PR の本文か、この Issue のコメントに書かれている。"
        echo
        echo "## 測った結果"
        echo
        echo "- 実行: $run_url"
        echo "- PR の最後のコミット: \`$head_sha\`"
        echo "- 測ったマージのコミット: \`$measured\`"
        echo "- $counts"
        echo
        echo "## 生き残った変異"
        echo
        if [ "$omitted" -gt 0 ]; then
            echo "成果物の result.json に書かなかった $omitted 件は、この一覧にありません。成果物の mutation.json にあります。"
            echo
        fi
    } >"$FMD_TMP/head.md"
    fmd_survivor_markdown "$RESULT" >"$FMD_TMP/list.md" || fail "生き残った変異の一覧を書けません"
    parts=$FMD_TMP/parts.json
    survivors_parts "$FMD_TMP/head.md" "$FMD_TMP/list.md" >"$parts" || fail "Issue の本文を分けられません"
    jq -j '.[0]' "$parts" >"$FMD_TMP/body.md"
    url=$(gh_call issue create -R "$GITHUB_REPOSITORY" --title "変異テストで生き残った変異にテストを足す: PR #$pr" \
        --label mutation-survivors --body-file "$FMD_TMP/body.md") || fail "PR $pr の Issue を作れません"
    url=$(tail -n 1 <<<"$url")
    n=$(jq 'length' "$parts")
    for ((i = 1; i < n; i++)); do
        jq -j ".[$i]" "$parts" >"$FMD_TMP/comment.md"
        gh_call issue comment "$url" -R "$GITHUB_REPOSITORY" --body-file "$FMD_TMP/comment.md" \
            || fail "Issue $url に、生き残った変異の一覧の続き($i 件目のコメント)を書けません"
    done
    echo "PR $pr の Issue を作りました: $url"
}

cmd_survivors() {
    [ "$#" -eq 1 ] || usage
    local pr=$1 pull head_sha issues found runs run id attempt files outside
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
    #    jq -e は、見つかれば0、見つからなければ1で終わる。一覧を読めないときに Issue を重ねて作らないよう、ほかの終了コードでは止める
    found=0
    jq -e -s --arg mark "$(issue_marker "$pr")" '
        add // [] | any(.[]; .user.login == "github-actions[bot]" and ((.body // "") | contains($mark)))
    ' <<<"$issues" >/dev/null 2>&1 || found=$?
    case $found in
    0) done_with "PR $pr の Issue はすでにあるので、Issue を作りません" ;;
    1) ;;
    *) fail "ラベル mutation-survivors の Issue の一覧を読めません" ;;
    esac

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

    # 6. テストを足す作業の Issue を作る
    create_survivors_issue "$pr" "$(jq -r '.html_url' <<<"$run")" "$head_sha"
}

cmd_trial() {
    [ "$#" -eq 0 ] || usage
    require_repo
    local mark='<!-- frontend-mutation-trial-issue -->' issues found commits first start end body url
    # 1. github-actions[bot] が作った、閉じた Issue も含めて、HTML のコメントのある Issue を探す
    issues=$(gh_call api "repos/$GITHUB_REPOSITORY/issues?state=all&per_page=100" --paginate) \
        || fail "Issue の一覧を読めません"
    found=0
    jq -e -s --arg mark "$mark" '
        add // [] | any(.[]; .user.login == "github-actions[bot]" and ((.body // "") | contains($mark)))
    ' <<<"$issues" >/dev/null 2>&1 || found=$?
    case $found in
    0) done_with "提案する作業の Issue はすでにあるので、Issue を作りません" ;;
    1) ;;
    *) fail "Issue の一覧を読めません" ;;
    esac

    # 2. 検査のワークフローの最も古いコミットの日を、日本の時刻で求め、その28日後の日を求める
    commits=$(gh_call api "repos/$GITHUB_REPOSITORY/commits?path=$WORKFLOW_PATH&sha=main&per_page=100" --paginate) \
        || fail "検査のワークフローのコミットの一覧を読めません"
    first=$(jq -r -s '[.[][].commit.committer.date] | min // empty' <<<"$commits" 2>/dev/null) \
        || fail "検査のワークフローのコミットの一覧を読めません"
    [ -n "$first" ] || fail "main に検査のワークフローのコミットがありません"
    [[ $first =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] \
        || fail "検査のワークフローのコミットの日時が読めません: $first"
    start=$(TZ=Asia/Tokyo date -d "$first" +%F) || fail "検査のワークフローのコミットの日時が読めません: $first"
    end=$(TZ=UTC date -d "$start +28 days" +%F) || fail "4週間後の日を求められません"

    # 3. 提案する作業の Issue を作る
    FMD_TMP=$(mktemp -d) || fail "一時のフォルダを作れません"
    trap 'rm -rf "$FMD_TMP"' EXIT
    body=$FMD_TMP/body.md
    {
        echo "$mark"
        echo
        echo "- 検査が main に入った日: $start"
        echo "- 4週間後の日: $end"
        echo
        echo "## やりたいこと"
        echo
        echo "検査が main に入った日から4週間後の日までの4週間の数を調べ、生き残った変異の割合の下限の案と、frontend の PR ごとの変異テストの検査を必須の検査にするかどうかの案を、理由を添えて所有者に提案する。スキル \`frontend-mutation-diff\` の手順で進める。"
        echo
        echo "## どうなれば解決か"
        echo
        echo "調べた数と2つの案が、理由を添えてこの Issue のコメントに書かれ、所有者が答えている。"
        echo
        echo "## マージのあとに確かめること"
        echo
        echo "1. この提案する作業の Issue が作られること"
        echo "2. 検査を足した PR のマージの push で、Issue のワークフロー \`frontend-mutation-issue.yaml\` が動き、成功で終わること"
        echo "3. マージのあとの frontend の PR で、検査の実行が終わったときに、Issue のワークフロー \`frontend-mutation-issue.yaml\` が \`workflow_run\` で動き、成功で終わること"
    } >"$body"
    url=$(gh_call issue create -R "$GITHUB_REPOSITORY" --title "frontend の PR ごとの変異テストを4週間試した結果を提案する" \
        --label kind/enhancement --label area/dev-platform --body-file "$body") || fail "提案する作業の Issue を作れません"
    url=$(tail -n 1 <<<"$url")
    echo "提案する作業の Issue を作りました: $url"
}

main() {
    [ "$#" -ge 1 ] || usage
    local sub=$1
    shift
    case $sub in
    resolve-push) cmd_resolve_push "$@" ;;
    resolve-run) cmd_resolve_run "$@" ;;
    survivors) cmd_survivors "$@" ;;
    trial) cmd_trial "$@" ;;
    *) usage ;;
    esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
