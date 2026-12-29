#!/usr/bin/env bash
# =====================================================================
# head のコミットのステータスを、検査の記録(check-runs の API の1ページ)と同じ形で出す
#
# 必須の検査 checks-ran の結果は、ジョブの結果ではなく、コミットのステータスに書き込まれる
# (checks-ran-status.sh)。必須の検査の結果を検査の記録から読むスクリプトは、この出力を検査の記録の
# ページに加え、ステータスの検査も同じ処理で読む。
#
# 下の STATUS_CHECKS の名前の、GitHub Actions のトークンが書き込んだステータスだけを、名前ごとに最新の1つだけ出す。
# ほかのアカウントが書き込んだステータスを、検査の結果として数えないためである。
# 名前を限るのは、ジョブの結果で合否が出る検査を、同じ名前のステータスで「実行された」と数えないためである。
#
# 出力は1行の JSON で、形は {"check_runs": [...]} である。要素の欄は次のとおり。
#   id, name, started_at, details_url : ステータスの id, context, created_at, target_url
#   status        : pending は in_progress、ほかは completed
#   conclusion    : pending は null、success は success、failure と error は failure
#   completed_at  : pending は null、ほかは updated_at
#   app           : {"slug": "github-actions"}
#   commit_status : ステータスの状態。failure(不合格と判定した)と error(判定できなかった)を見分けるときに読む
#
# 終了コード: 0 = 出力した、1 = 読めなかった
# テスト: .github/scripts/tests/test-status-check-runs.sh
# 使い方: GH_TOKEN(statuses: read)を渡して status-check-runs.sh <head の SHA> を呼ぶ。
#   GITHUB_REPOSITORY は GitHub Actions が設定する
# =====================================================================
set -uo pipefail

# 結果がコミットのステータスに書き込まれる必須の検査の名前
STATUS_CHECKS='["checks-ran"]'

sha="${1:-}"
if [[ $# -ne 1 || ! "$sha" =~ ^[0-9A-Za-z]+$ ]]; then
    echo "::error::status-check-runs: 使い方: status-check-runs.sh <head の SHA>" >&2
    exit 1
fi
repo="${GITHUB_REPOSITORY:?}"

gh api "repos/${repo}/commits/${sha}/statuses?per_page=100" --paginate --slurp | jq -ce --argjson names "$STATUS_CHECKS" '
    if type == "array" and all(.[]; type == "array")
        and all(.[][]; (.id | type) == "number" and (.context | type) == "string" and (.state | type) == "string") then
        {check_runs: ([.[][] | select(.creator.login? == "github-actions[bot]" and (.context | IN($names[])))]
            | group_by(.context) | map(max_by(.id))
            | map({
                id,
                name: .context,
                status: (if .state == "pending" then "in_progress" else "completed" end),
                conclusion: (if .state == "pending" then null elif .state == "success" then "success" else "failure" end),
                started_at: .created_at,
                completed_at: (if .state == "pending" then null else .updated_at end),
                details_url: .target_url,
                app: {slug: "github-actions"},
                commit_status: .state
            }))}
    else error("ステータスの一覧の形が違う") end' || {
    echo "::error::status-check-runs: コミット ${sha} のステータスを読めません" >&2
    exit 1
}
