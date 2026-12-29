#!/usr/bin/env bash
# =====================================================================
# 実行されるはずの検査が実行されたかを1回だけ判定し、結果を PR の head のコミットのステータスに書き込む
# (checks-ran-status.yaml から実行)
#
# 判定は check-checks-ran.sh が行う。このスクリプトは、ほかの検査の完了を待たない。
# 検査のワークフローが完了するたびに呼ばれ、最後のワークフローが完了したときの呼び出しが、合否を書き込む。
# ジョブの結果ではなくコミットのステータスに書き込むのは、ステータスには「待機中」があり、
# ランナーを使ったまま待たなくても、ほかの検査が完了するまで PR のマージを止められるためである。
#
# main を取り出したフォルダで実行し、main のスクリプトと一覧だけを使う。PR の head は git の内容として読む。
#
# ステータスの名前は checks-ran で、必須の検査の結果になる。
#
# 書き込む状態:
#   success  実行されるはずの検査が、すべて実行された
#   failure  スキップされた検査か、開始されなかった検査がある
#   pending  完了していない検査がある。次の2つのときだけ書き込む。API の呼び出しを増やさないためである。
#            書き込まない間も、必須の検査の結果が無い PR はマージされない
#            - きっかけのワークフローが Gate Guard のとき。Gate Guard は push のすぐあとに完了するので、head ごとに1回で済む
#            - 完了していない検査が、きっかけのワークフローの検査だけのとき。GitHub は、ワークフローの完了の直後に、
#              検査の状態を「実行中」のまま返すことがある。このあとにワークフローの完了が無いと、判定し直すのは
#              定期実行の sweep だけになる。sweep は success と failure の PR を判定しないので、前の判定の結果を
#              pending で置き換える。判定し直して待つことはしない。待つ間、ランナーを使い続けるためである
#            開いていない PR には書き込まない
#   error    判定できなかった
#
# サブコマンド:
#   one <PR の番号> <head の SHA> <きっかけのワークフローの名前>
#     head が PR の最新のコミットでなければ、何も書き込まずに 0 で終了する。
#   sweep
#     開いている PR のうち、ステータスが success でも failure でもない PR を、one と同じ方法で判定する。
#     ワークフローの完了のきっかけを取りこぼした PR が、待機中のまま残らないようにする。
#
# 終了コード: 0 = 書き込んだか、書き込む必要が無かった、2 = 判定できなかったか、PR の状態を読めなかったか、書き込めなかった
# テスト: .github/scripts/tests/test-checks-ran-status.sh
# 使い方: GH_TOKEN(actions: read、checks: read、pull-requests: read、statuses: write)を渡して呼ぶ。
#   GITHUB_REPOSITORY と GITHUB_REPOSITORY_OWNER は GitHub Actions が設定する。
#   RUN_URL には、ステータスの「Details」のリンク先にする実行の URL を渡す
# =====================================================================
set -uo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
LIST="$DIR/../audit/expected-runs.json"
REPO="${GITHUB_REPOSITORY:?}"
SWEEP_TRIGGER="定期実行"
CONTEXT=checks-ran

die() {
    echo "::error::checks-ran-status: $1"
    exit 2
}

write_status() {
    local description
    # GitHub は、140文字を超える説明を拒否する
    description=$(jq -rn --arg d "$4" '$d[0:140]') || return 1
    gh api -X POST "repos/${REPO}/statuses/$1" -f "state=$3" -f "context=$2" -f "description=${description}" \
        -f "target_url=${RUN_URL:-}" >/dev/null
}

# 使い方: only_from <きっかけのワークフローの名前> <説明>
# 説明に並んだ検査が、すべてきっかけのワークフローの検査なら 0
only_from() {
    jq -e --arg trigger "$1" --arg description "$2" '
        ([.jobs[] | select(.workflow == $trigger) | .context]) as $mine
        | ($description | sub("^[^:]*: "; "") | split("、")) as $waiting
        | ($waiting | length) > 0 and all($waiting[]; IN($mine[]))' "$LIST" >/dev/null
}

one() {
    local pr="$1" head="$2" trigger="$3" args approved summary rc=0 state description pr_state
    git fetch --no-tags --quiet origin "refs/pull/${pr}/head" || die "PR #${pr} の head を取得できません"
    if [ "$(git rev-parse FETCH_HEAD)" != "$head" ]; then
        echo "PR #${pr} の最新のコミットは ${head} ではないので、書き込みません。"
        return 0
    fi

    args=("$head")
    # 所有者の承認で変わるのは、どちらの一覧を使うかだけである。一覧が同じ PR では、承認を問い合わせない
    if ! git show "${head}:.github/audit/expected-runs.json" 2>/dev/null | cmp -s - "$LIST"; then
        approved=$(bash "$DIR/check-owner-approval.sh" "$pr" "$head") || die "所有者の承認を確認できません"
        [ "$approved" != true ] || args+=(approved)
    fi

    summary=$(mktemp) || die "一時ファイルを作れません"
    CHECKS_RAN_SUMMARY="$summary" bash "$DIR/check-checks-ran.sh" "${args[@]}" || rc=$?
    description=$(head -n 1 "$summary")
    rm -f "$summary"

    case "$rc" in
    0) state=success ;;
    1) state=failure ;;
    3) state=pending ;;
    *)
        state=error
        description="判定できませんでした。ワークフローの記録を確認してください"
        ;;
    esac
    if [ "$state" = pending ] && [ "$trigger" != "Gate Guard" ] && [ "$trigger" != "$SWEEP_TRIGGER" ] &&
        ! only_from "$trigger" "$description"; then
        echo "PR #${pr}: ${description}"
        return 0
    fi
    # マージされたか閉じられた PR は、sweep が判定し直さない。前の判定の結果を pending で置き換えると、
    # 置き換えたまま残り、週次の監査が、マージされた PR の checks-ran を「実行されていない」と数える
    if [ "$state" = pending ] && [ "$trigger" != "$SWEEP_TRIGGER" ]; then
        pr_state=$(gh api "repos/${REPO}/pulls/${pr}" --jq .state) || die "PR #${pr} の状態を読めません"
        if [ "$pr_state" != open ]; then
            echo "PR #${pr} は開いていないので、pending を書き込みません。${description}"
            return 0
        fi
    fi
    write_status "$head" "$CONTEXT" "$state" "$description" || die "PR #${pr} のステータスを書き込めません"
    echo "PR #${pr}: ${CONTEXT} に ${state} を書き込みました。${description}"
    [ "$state" != error ] || return 2
}

sweep() {
    local prs number head state bad=0
    prs=$(gh api "repos/${REPO}/pulls?state=open&base=main&per_page=100" --paginate --slurp |
        jq -r '.[][] | [.number, .head.sha] | @tsv') || die "開いている PR の一覧を読めません"
    while IFS=$'\t' read -r number head; do
        [ -n "$number" ] || continue
        # GitHub Actions のトークンのほかが書き込んだステータスを、結果として数えない
        state=$(bash "$DIR/status-check-runs.sh" "$head" |
            jq -r --arg context "$CONTEXT" '[.check_runs[] | select(.name == $context) | .commit_status][0] // "none"') || {
            echo "::warning::PR #${number} のステータスを読めません"
            bad=1
            continue
        }
        case "$state" in
        success | failure) continue ;;
        esac
        (one "$number" "$head" "$SWEEP_TRIGGER") || bad=1
    done <<<"$prs"
    [ "$bad" -eq 0 ] || return 2
}

command -v jq >/dev/null 2>&1 || die "jq が見つかりません"
case "${1:-}:$#" in
one:4)
    [[ "$2" =~ ^[1-9][0-9]*$ && "$3" =~ ^[0-9a-f]{40}$ && -n "$4" ]] || die "PR の番号か SHA かワークフローの名前の形が違います"
    one "$2" "$3" "$4"
    ;;
sweep:1) sweep ;;
*) die "使い方: checks-ran-status.sh <one <PR の番号> <head の SHA> <きっかけのワークフローの名前>|sweep>" ;;
esac
