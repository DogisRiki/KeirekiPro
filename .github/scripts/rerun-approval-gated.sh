#!/usr/bin/env bash
# =====================================================================
# 所有者の承認で結果が変わる検査のうち、承認の前に失敗したものを再実行する
# (rerun-approval-gated-checks.yaml と checks-ran-status.yaml から実行)
#
# 対象の検査は、承認の前の pull_request のイベントで一度失敗する。承認のあとに成功の実行ができても、
# 先に失敗した実行が残り、同じコミットに同じ名前の検査が複数あると、1つでも失敗していればマージされない。
# そのため、失敗した実行の、失敗したジョブを再実行する。判定には手を加えない。
#
# 実行の完了を待たない。待つとランナーを使い続け、ほかの検査の開始を遅らせるためである。
# 所有者が承認したときと、検査のワークフローが完了したときに呼ばれ、その時点で再実行できる実行だけを再実行する。
# 実行中の実行は、完了したときの呼び出しが再実行する。
#
# 再実行する実行は、次のすべてに当てはまるものである。
#   - PR の最新のコミットの実行である。古いコミットの実行を再実行すると、再実行は元の実行と同じ同時実行の組
#     (例: guardrails-<PR の番号>-pull_request)に入り、新しいコミットで実行中の同じ組の実行を取り消す
#   - 所有者が、そのコミットを承認している(判定のしかたは check-owner-approval.sh と同じ)
#   - 完了していて、結論が failure か cancelled で、対象の検査が失敗したか取り消されたことがある。
#     rerun-failed-jobs は、取り消されたジョブも再実行する
#   - 同じワークフローの同じイベントの実行が、ほかに実行中でない。同じ組で実行中の実行を取り消さないためである
#   - pull_request_review の実行は、同じワークフローの pull_request の実行も実行中でない。レビューで起動した
#     escape-hatch は、pull_request の実行のテストの結果を読む。テストの完了の前に再実行すると、待ちきれずにまた失敗し、
#     2回目からは再実行しないので、失敗が残る。pull_request の実行が完了したときの呼び出しが再実行する
#   - 最新の回が承認より前に開始されている。承認のあとに開始された回は、承認を読んで判定している。
#     この条件が、再実行の完了でこのスクリプトが呼ばれたときに、同じ実行を繰り返し再実行するのを防ぐ
#   - pull_request_review の実行は、承認のあとに開始されていても、1回目か、結論が cancelled なら再実行する。
#     承認で起動した実行か、その再実行が、同じ組の新しい実行に取り消されたときである。
#     失敗した実行は2回目からは再実行しないので、繰り返さない。取り消しは、新しいレビューが無ければ起きない
# 同じワークフローの同じイベントに当てはまる実行が複数あるときは、1回の呼び出しで1つだけ再実行する。
#
# GitHub は、ワークフローの完了の直後に、その実行を「実行中」のまま返すことがある。このあとにワークフローの完了が
# 無いと、再実行するきっかけが無くなる。完了した実行の番号を渡されたときは、その実行が「実行中」と返される間、
# 10秒おきに2回まで読み直す。
#
# fork からの PR は対象外にする。GITHUB_TOKEN が読み取り専用になり、再実行の API が 403 を返すためである。
#
# 終了コード: 0 = 再実行したか、再実行する実行が無かった、1 = 読めなかったか、再実行に失敗した
# テスト: .github/scripts/tests/test-rerun-approval-gated.sh
# 使い方: GH_TOKEN(actions: write、checks: read、pull-requests: read)を渡して
#   rerun-approval-gated.sh <PR の番号> <head の SHA> [<完了した実行の番号>] を呼ぶ。
#   GITHUB_REPOSITORY と GITHUB_REPOSITORY_OWNER は GitHub Actions が設定する。
#   RERUN_RETRY_INTERVAL(読み直すまでの秒)は、テストが短くするために変更できる
# =====================================================================
set -uo pipefail

TARGETS='["escape-hatch","dependency-gate","pre-merge-check","dependency-cooldown","gate-weakening","checks-ran"]'

fail() {
    echo "::error::rerun-approval-gated: $1"
    exit 1
}

pr="${1:-}"
head="${2:-}"
finished="${3:-0}"
[[ "$#" -ge 2 && "$#" -le 3 && "$pr" =~ ^[1-9][0-9]*$ && "$head" =~ ^[0-9a-f]{40}$ && "$finished" =~ ^[0-9]+$ ]] ||
    fail "使い方: rerun-approval-gated.sh <PR の番号> <head の SHA> [<完了した実行の番号>]"
repo="${GITHUB_REPOSITORY:?}"
owner="${GITHUB_REPOSITORY_OWNER:?}"

# filter=all を指定する。既定は検査ごとに最新の1つだけを返すので、承認のあとに成功した検査だけが残り、
# 先に失敗した実行を取りこぼす。--paginate には --slurp を併用する(併用しないと jq がページごとに評価される)
run_ids=$(gh api "repos/${repo}/commits/${head}/check-runs?per_page=100&filter=all" --paginate --slurp |
    jq -c --argjson targets "$TARGETS" '[.[].check_runs[]
        | select(.name | IN($targets[])) | select(.conclusion == "failure" or .conclusion == "cancelled")
        | ((.details_url // "") | capture("/actions/runs/(?<id>[0-9]+)")? | .id | tonumber)] | unique') ||
    fail "検査の一覧を読めません"
if [ "$run_ids" = "[]" ]; then
    echo "再実行が必要な対象の検査はありません。"
    exit 0
fi

approved_at=$(gh api "repos/${repo}/pulls/${pr}/reviews" --paginate --slurp |
    jq -r --arg owner "$owner" --arg head "$head" '[.[][] | select(.user.login == $owner and .commit_id == $head)
        | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED")]
        | sort_by(.submitted_at) | last | if .state == "APPROVED" then .submitted_at else "" end') ||
    fail "レビューの一覧を読めません"
if [ -z "$approved_at" ]; then
    echo "所有者がこのコミットを承認していないので、再実行しません。"
    exit 0
fi

pull=$(gh api "repos/${repo}/pulls/${pr}" | jq -r '[.state, .head.sha, .head.repo.full_name] | @tsv') ||
    fail "PR #${pr} を読めません"
if [ "$pull" != "open"$'\t'"${head}"$'\t'"${repo}" ]; then
    echo "PR #${pr} は、開いていないか、最新のコミットが ${head} でないか、fork からの PR なので、再実行しません。"
    exit 0
fi

for try in 1 2 3; do
    all_runs=$(gh api "repos/${repo}/actions/runs?head_sha=${head}&per_page=100" --paginate --slurp) ||
        fail "実行の一覧を読めません"
    stale=$(jq --argjson finished "$finished" 'any(.[].workflow_runs[]; .id == $finished and .status != "completed")' <<<"$all_runs") ||
        fail "実行の一覧を読めません"
    if [ "$stale" != true ] || [ "$try" -eq 3 ]; then break; fi
    echo "完了した実行 ${finished} が、まだ完了していないと返されました。読み直します。"
    sleep "${RERUN_RETRY_INTERVAL:-10}"
done

todo=$(jq -r --argjson ids "$run_ids" --arg approved "$approved_at" '
        [.[].workflow_runs[] | select(.event == "pull_request" or .event == "pull_request_review")] as $runs
        | [$runs[] | select(.status != "completed") | [.name, .event]] as $busy
        | [$runs[] | select(.id | IN($ids[]))
            | select(.status == "completed" and (.conclusion == "failure" or .conclusion == "cancelled"))
            | select([.name, .event] | IN($busy[]) | not)
            | select(.event != "pull_request_review" or ([.name, "pull_request"] | IN($busy[]) | not))
            | select(.run_started_at < $approved
                or (.event == "pull_request_review" and (.run_attempt == 1 or .conclusion == "cancelled")))]
        | group_by([.name, .event]) | map(max_by(.id)) | .[].id' <<<"$all_runs") ||
    fail "実行の一覧を読めません"
if [ -z "$todo" ]; then
    echo "いま再実行できる実行はありません。"
    exit 0
fi

failed=0
for run_id in $todo; do
    echo "再実行: run=${run_id}"
    if out=$(gh api -X POST "repos/${repo}/actions/runs/${run_id}/rerun-failed-jobs" 2>&1); then
        continue
    fi
    case "$out" in
    # 別の呼び出しが先に再実行したときは、失敗したジョブが無いというエラーになる。承認を結果に反映する目的は満たしている
    *"failed jobs"* | *"failed_jobs"* | *"already running"*)
        echo "すでに再実行されています: run=${run_id}"
        ;;
    *)
        echo "::warning::run=${run_id} の再実行に失敗しました: ${out}"
        failed=$((failed + 1))
        ;;
    esac
done
[ "$failed" -eq 0 ] || fail "${failed} 件の実行を再実行できませんでした"
