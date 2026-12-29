#!/usr/bin/env bash
# =====================================================================
# ジョブ script-tests と shellcheck の結果を待ち、合否を決める(guardrails.yaml の escape-hatch から実行)
#
# 「script-tests 1」から「script-tests <組の数>」までのジョブと、名前を渡したジョブが、
# すべて success で終わったときだけ 0 で終わる。
# 1つでも success でなければ(飛ばされたときと取り消されたときも)、1 で終わる。
# 制限の時間のうちに、ジョブが見つからないか、終わらないときも、1 で終わる。
#
# どの実行のジョブを読むか:
#   イベントが pull_request のとき: このスクリプトを動かしている実行の、いまの回のジョブを読む。
#   イベントが pull_request_review のとき(所有者の承認など): 待つジョブは流し直されないので、
#   同じコミットで動いた Guardrails の pull_request の実行のうち、いちばん新しいものの、最新の回のジョブを読む。
#   問い合わせのたびに実行を選び直すので、待つ間に実行が動かし直されても、新しい回の結果で決める。
#   テストが落ちているコミットと、実行が見つからないコミットでは失敗するので、承認しても緑にならない。
#
# 待つ場面:
#   pull_request の実行では、escape-hatch が needs で2つのジョブの完了を待ってから開始するので、
#   ふつうは1回目の問い合わせで結果がそろう。待つ間にランナーを使わないためである。
#   そろわないのは、GitHub が完了の直後のジョブを「実行中」と返したときだけである。
#   pull_request_review の実行では、同じコミットの pull_request の実行がまだ終わっていなければ、終わるまで待つ。
#   needs で待つジョブの検査は、待つ相手が終わるまで GitHub に現れない。検査の一覧を読む側
#   (wait-checks.sh と select-prs-to-update.sh)は、一覧に無い escape-hatch を、結果を待っている検査として扱う。
#
# 失敗したジョブだけの動かし直し(rerun-failed-jobs)では、通ったジョブは流し直されない。そのジョブは、
# 新しい回のジョブの一覧にも前の結果のまま載るので、最新の回の一覧だけを読めばよい。
#
# 失敗したジョブがあるときは、そのジョブの記録の終わりも表示する。escape-hatch の記録だけを読んでも、
# 何がなぜ落ちたかが分かるようにするためである。記録を読めなくても合否は変わらない。
#
# 10秒ごとに問い合わせる(pull_request では1回、pull_request_review では2回の呼び出し)。
# GITHUB_TOKEN で呼べる回数の上限は、リポジトリごとに1時間に1000回で、ほかのワークフローと分け合う
# (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)。
#
# テスト: .github/scripts/tests/test-wait-script-tests.sh
# 使い方: GH_TOKEN を渡して wait-script-tests.sh <組の数> [<待つジョブの名前>...] を呼ぶ。
#   トークンには actions: read が要る。
#   GITHUB_REPOSITORY GITHUB_EVENT_NAME GITHUB_RUN_ID GITHUB_RUN_ATTEMPT は GitHub Actions が入れる。
#   HEAD_SHA には PR の最新のコミットを渡す(pull_request_review のときに使う)。
#   SCRIPT_TESTS_INTERVAL(問い合わせの間隔の秒)と SCRIPT_TESTS_LIMIT(制限の秒)は、テストが短くするために変えられる
# =====================================================================
set -uo pipefail

WORKFLOW=guardrails.yaml
LOG_LINES=300

count="${1:-}"
if ! [[ "$count" =~ ^[1-9][0-9]?$ ]]; then
    echo "::error::wait-script-tests: 組の数が1から99の数ではありません: ${count}"
    exit 2
fi
shift
names=()
for ((n = 1; n <= count; n++)); do
    names+=("script-tests $n")
done
names+=("$@")

interval="${SCRIPT_TESTS_INTERVAL:-10}"
limit="${SCRIPT_TESTS_LIMIT:-1200}"
repo="${GITHUB_REPOSITORY:?}"
event="${GITHUB_EVENT_NAME:?}"
head_sha="${HEAD_SHA:-}"
run_id=""
run_attempt=""
case "$event" in
pull_request)
    run_id="${GITHUB_RUN_ID:?}"
    run_attempt="${GITHUB_RUN_ATTEMPT:?}"
    ;;
pull_request_review)
    if ! [[ "$head_sha" =~ ^[0-9a-f]{40}$ ]]; then
        echo "::error::wait-script-tests: HEAD_SHA がコミットの SHA ではありません: ${head_sha}"
        exit 2
    fi
    ;;
*)
    echo "::error::wait-script-tests: イベント ${event} では使えません(pull_request か pull_request_review だけ)"
    exit 2
    ;;
esac

# 同じコミットで動いた pull_request の実行のうち、いちばん新しいものを run_id と run_attempt に入れる。
# 実行が無ければ、2つを空にする。一覧を読めなければ 1 を返す
find_run() {
    local found
    found=$(gh api "repos/${repo}/actions/workflows/${WORKFLOW}/runs?event=pull_request&head_sha=${head_sha}&per_page=100" |
        jq -r --arg sha "$head_sha" '
            if (.workflow_runs | type) != "array" then error("workflow_runs が配列ではない") else . end
            | [.workflow_runs[] | select(.event == "pull_request" and .head_sha == $sha)]
            | if length == 0 then "" else max_by(.run_number) | "\(.id) \(.run_attempt)" end') || return 1
    read -r run_id run_attempt <<<"$found"
    return 0
}

# 待つジョブごとに「状態 結論 ジョブの番号 名前」を1行ずつ出す。ジョブが無いときの状態は missing にする
read_jobs() {
    gh api "repos/${repo}/actions/runs/${run_id}/attempts/${run_attempt}/jobs?per_page=100" | jq -r '
        .jobs as $jobs
        | if ($jobs | type) != "array" then error("jobs が配列ではない") else . end
        | $ARGS.positional[] as $name
        | ([$jobs[] | select(.name == $name)] | last) as $j
        | "\($j.status // "missing") \($j.conclusion // "-") \($j.id // "-") \($name)"' --args "${names[@]}"
}

while :; do
    jobs=""
    if [ "$event" = pull_request_review ] && ! find_run; then
        jobs="(実行の一覧を読めませんでした)"
        echo "::warning::Guardrails の実行の一覧を読めませんでした。${interval}秒あとに読み直します。"
    elif [ -z "$run_id" ]; then
        jobs="(コミット ${head_sha} の pull_request の実行が見つかりませんでした)"
    elif jobs=$(read_jobs); then
        if ! grep -qvE '^completed [a-z_]+ ' <<<"$jobs"; then
            break
        fi
    else
        jobs="(ジョブの一覧を読めませんでした)"
        echo "::warning::ジョブの一覧を読めませんでした。${interval}秒あとに読み直します。"
    fi
    if [ "$SECONDS" -ge "$limit" ]; then
        echo "::error::待つジョブが${limit}秒のうちに終わりませんでした。ジョブごとの状態、結論、ジョブの番号、名前: ${jobs//$'\n'/ / }"
        exit 1
    fi
    sleep "$interval"
done

echo "結果を読んだ実行: https://github.com/${repo}/actions/runs/${run_id}/attempts/${run_attempt}"
bad=0
while read -r _ conclusion id name; do
    if [ "$conclusion" = success ]; then
        echo "${name}: 通りました"
        continue
    fi
    bad=$((bad + 1))
    echo "${name} の記録の終わりの${LOG_LINES}行:"
    gh api "repos/${repo}/actions/jobs/${id}/logs" 2>/dev/null | tail -n "$LOG_LINES" ||
        echo "(記録を読めませんでした)"
    echo "::error::${name} の結果が success ではありません(結果: ${conclusion})。https://github.com/${repo}/actions/runs/${run_id}/job/${id} の記録で、失敗した理由を確かめてください"
done <<<"$jobs"

if [ "$bad" -gt 0 ]; then
    echo "${#names[@]} 個のジョブのうち ${bad} 個が通りませんでした。"
    exit 1
fi
echo "${#names[@]} 個のジョブがすべて通りました。"
