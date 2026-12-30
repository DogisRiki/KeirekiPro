#!/usr/bin/env bash
# =====================================================================
# 検査 vuln-review の結果が古くなったときに、検査を動かし直す
#
# 使い方: bash rerun-vuln-review.sh <PR の番号> [<操作の時刻>]
#   main を取り出した作業フォルダの中で動かす。このスクリプトは合否を決めない。合否は、動かし直した検査が決める。
#   操作の時刻が無いとき: ワークフロー vuln-review-ci.yaml のジョブ rerun が、所有者が動かした審査のあとに呼ぶ。
#   操作の時刻があるとき: ワークフロー vuln-review-recheck.yaml が、開発者が指摘の Issue を操作したあとに呼ぶ。
#
# 動かし直す条件
#   操作の時刻が無いとき: 合う記録があるのに検査が失敗か取り消しで終わったときと、合う記録が無いのに検査が成功で
#     終わったときに、動かし直す。合う記録が無ければ、動いている検査を待たない。その検査が、自分で判定するためである
#   操作の時刻があるとき: 操作より前に始まった検査だけを動かし直す。操作のあとに始まった検査は、操作を読んで判定する
#
# 終了コード: 0 は成功(動かし直したときも、動かし直さなかったときも)。
#   1 は失敗(調べられなかった、5分待っても検査が終わらない、動かし直しに失敗した、引数の形が違う)
#
# テスト: .github/scripts/tests/test-rerun-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK_NAME=vuln-review
INTERVAL=15
LIMIT=300

PR="${1:-}"
OPERATED_AT="${2:-}"
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || ! [[ "$PR" =~ ^[1-9][0-9]*$ ]] ||
    { [ "$#" -eq 2 ] && ! [[ "$OPERATED_AT" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; }; then
    echo "::error::使い方: bash rerun-vuln-review.sh <PR の番号> [<操作の時刻>]"
    exit 1
fi

fail() {
    echo "::error::$1"
    exit 1
}

# gh api の --jq の式は、形が違うレスポンスを error で終わらせる。error で終わると、gh は0でない終了コードで終わる。
# 式に ? を付けない。? は形が違う値を黙って捨て、gh が何も出さずに成功で終わるためである

# PR の状態と head を「<状態> <head>」の形で出す
pr_state() {
    gh api "repos/{owner}/{repo}/pulls/${PR}" --jq '
        if (.state | type) == "string" and (.head.sha | type) == "string" and (.head.sha | test("\\A[0-9a-f]{40}\\z"))
        then "\(.state) \(.head.sha)" else error("PR の状態か head の形が違う") end' 2>/dev/null
}

# head が変わっていなければ 0 を返す。変わったか PR が閉じたら、その旨を出して成功で終わる
same_head() {
    local now
    now=$(pr_state) || fail "PR ${PR} の状態を読めませんでした(gh api)"
    if [ "$now" != "open $HEAD_SHA" ]; then
        echo "PR ${PR} の head が変わったか、PR が閉じたので、動かし直しません。新しい head では検査が自分で動きます"
        exit 0
    fi
}

# head の vuln-review の最新の検査を「<状態> <結論> <check suite の ID> <始まりの時刻>」の形で出す。まだ無ければ「none」を出す
latest_check() {
    # 動かし直すと検査がもう1つでき、最新が先に来るとは限らないので、始まりの新しいものを採る(始まりが同じなら ID の大きいもの)
    gh api "repos/{owner}/{repo}/commits/${HEAD_SHA}/check-runs?check_name=${CHECK_NAME}&filter=latest&per_page=100" --jq '
        .check_runs
        | if type != "array" then error("検査の一覧の形が違う")
          elif length == 0 then "none"
          else
              map(select(type == "object")) | sort_by([.started_at // "", .id // 0]) | last
              | if (.status | type) == "string" and (.check_suite.id | tostring | test("\\A[0-9]+\\z"))
                then [.status, .conclusion // "-", (.check_suite.id | tostring), .started_at // "-"] | join(" ")
                else error("検査の状態か check suite の ID の形が違う") end
          end' 2>/dev/null
}

state=$(pr_state) || fail "PR ${PR} の状態を読めませんでした(gh api)"
if [ "${state%% *}" != open ]; then
    echo "PR ${PR} は開いていないので、動かし直しません"
    exit 0
fi
HEAD_SHA=${state#* }
rc=0
if [ -z "$OPERATED_AT" ]; then
    bash "$DIR/check-vuln-review.sh" "$PR" "$HEAD_SHA" >/dev/null || rc=$?
    [ "$rc" -le 1 ] || fail "審査の記録を調べられなかったので、検査を動かし直せませんでした"
fi

waited=0
while :; do
    same_head
    check=$(latest_check) || fail "検査 ${CHECK_NAME} の結果を読めませんでした(gh api)"
    status=${check%% *}
    [ "$status" = completed ] && break
    if [ -n "$OPERATED_AT" ] || [ "$rc" -eq 1 ]; then
        echo "検査 ${CHECK_NAME} が終わっていないので、動かし直しません"
        exit 0
    fi
    [ "$waited" -lt "$LIMIT" ] || fail "検査 ${CHECK_NAME} が ${LIMIT} 秒待っても終わりませんでした"
    sleep "$INTERVAL"
    waited=$((waited + INTERVAL))
done
read -r _ conclusion suite started_at <<<"$check"

rerun=false
if [ -n "$OPERATED_AT" ]; then
    [[ "$started_at" < "$OPERATED_AT" ]] && rerun=true
else
    case "$rc $conclusion" in
        "0 failure" | "0 cancelled" | "0 timed_out" | "1 success") rerun=true ;;
    esac
fi
if [ "$rerun" = false ]; then
    echo "検査 ${CHECK_NAME} の結果は変わらないので、動かし直しません"
    exit 0
fi
run_id=$(gh api "repos/{owner}/{repo}/actions/runs?check_suite_id=${suite}" --jq '
    .workflow_runs
    | if type == "array" and length == 1 and (.[0].id | tostring | test("\\A[1-9][0-9]*\\z"))
      then .[0].id | tostring else error("実行が1つでないか、ID の形が違う") end' 2>/dev/null) ||
    fail "検査 ${CHECK_NAME} の実行を読めないか、1つに決められませんでした(gh api)"
same_head
gh api -X POST "repos/{owner}/{repo}/actions/runs/${run_id}/rerun" >/dev/null ||
    fail "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直せませんでした(gh api)"
echo "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直しました"
