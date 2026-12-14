#!/usr/bin/env bash
# =====================================================================
# 同じ実行のジョブ script-tests の結果を待ち、合否を決める(guardrails.yaml の escape-hatch から実行)
#
# 「script-tests 1」から「script-tests <組の数>」までのジョブが、すべて success で終わったときだけ 0 で終わる。
# 1つでも success でなければ(飛ばされたときと取り消されたときも)、1 で終わる。
# 制限の時間のうちに、ジョブが見つからないか、終わらないときも、1 で終わる。
#
# なぜ needs で待たないか(#1205):
#   必須の検査は escape-hatch である。needs で待つジョブの検査は、待つ相手が終わるまで GitHub に現れない。
#   その間に検査の一覧を読む側(rerun-approval-gated-checks.yaml と wait-checks.sh)が、
#   必須の検査の結果がそろったと読み違える。escape-hatch を始めから動かしておけば、読み違えない。
#   待つ間に escape-hatch 自身の検査も進むので、結果が出るのも早い。
#
# 失敗したジョブだけの動かし直し(rerun-failed-jobs)では、通った組は流し直されない。その組は、
# 新しい回のジョブの一覧にも前の結果のまま載るので、いまの回の一覧だけを読めばよい。
#
# 失敗した組があるときは、その組の記録の終わりも表示する。escape-hatch の記録だけを読んでも、
# どのテストがなぜ落ちたかが分かるようにするためである。記録を読めなくても合否は変わらない。
#
# 10秒ごとに1回問い合わせる。GITHUB_TOKEN で呼べる回数の上限は、リポジトリごとに1時間に1000回で、
# ほかのワークフローと分け合う
# (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)。
#
# テスト: .github/scripts/tests/test-wait-script-tests.sh
# 使い方: GH_TOKEN を渡して wait-script-tests.sh <組の数> を呼ぶ。トークンには actions: read が要る。
#   GITHUB_REPOSITORY GITHUB_RUN_ID GITHUB_RUN_ATTEMPT は GitHub Actions が入れる。
#   SCRIPT_TESTS_INTERVAL(問い合わせの間隔の秒)と SCRIPT_TESTS_LIMIT(制限の秒)は、テストが短くするために変えられる
# =====================================================================
set -uo pipefail

count="${1:-}"
if ! [[ "$count" =~ ^[1-9][0-9]?$ ]]; then
    echo "::error::wait-script-tests: 組の数が1から99の数ではありません: ${count}"
    exit 2
fi
interval="${SCRIPT_TESTS_INTERVAL:-10}"
limit="${SCRIPT_TESTS_LIMIT:-1200}"
repo="${GITHUB_REPOSITORY:?}"
jobs_path="repos/${repo}/actions/runs/${GITHUB_RUN_ID:?}/attempts/${GITHUB_RUN_ATTEMPT:?}/jobs?per_page=100"
LOG_LINES=300

# 組ごとに「番号 状態 結論 ジョブの番号」を1行ずつ出す。ジョブが無い組の状態は missing にする
read_shards() {
    gh api "$jobs_path" | jq -r --argjson count "$count" '
        .jobs as $jobs
        | if ($jobs | type) != "array" then error("jobs が配列ではない") else . end
        | range(1; $count + 1) as $n
        | ([$jobs[] | select(.name == "script-tests \($n)")] | last) as $j
        | "\($n) \($j.status // "missing") \($j.conclusion // "-") \($j.id // "-")"'
}

while :; do
    if shards=$(read_shards); then
        if ! grep -qvE '^[0-9]+ completed [a-z_]+ ' <<<"$shards"; then
            break
        fi
    else
        shards="(ジョブの一覧を読めませんでした)"
        echo "::warning::ジョブの一覧を読めませんでした。${interval}秒あとに読み直します。"
    fi
    if [ "$SECONDS" -ge "$limit" ]; then
        echo "::error::script-tests が${limit}秒のうちに終わりませんでした。組ごとの番号、状態、結論、ジョブの番号: ${shards//$'\n'/ / }"
        exit 1
    fi
    sleep "$interval"
done

bad=0
while read -r n _ conclusion id; do
    if [ "$conclusion" = success ]; then
        echo "script-tests ${n}: 通りました"
        continue
    fi
    bad=$((bad + 1))
    echo "script-tests ${n} の記録の終わりの${LOG_LINES}行:"
    gh api "repos/${repo}/actions/jobs/${id}/logs" 2>/dev/null | tail -n "$LOG_LINES" ||
        echo "(記録を読めませんでした)"
    echo "::error::script-tests ${n} の結果が success ではありません(結果: ${conclusion})。https://github.com/${repo}/actions/runs/${GITHUB_RUN_ID}/job/${id} の記録で、失敗したテストを確かめてください"
done <<<"$shards"

if [ "$bad" -gt 0 ]; then
    echo "${count} 組のうち ${bad} 組が通りませんでした。"
    exit 1
fi
echo "${count} 組のテストがすべて通りました。"
