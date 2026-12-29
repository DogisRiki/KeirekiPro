#!/usr/bin/env bash
# =====================================================================
# gate-canary.sh のテスト(guardrails.yaml のジョブ script-tests から実行)
#
# GitHub には問い合わせない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/gate-canary.sh"
LIST="$(cd "$(dirname "$0")/../.." && pwd)/audit/gate-canary.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=900 GITHUB_RUN_ATTEMPT=1 GITHUB_STEP_SUMMARY="$WORK/summary"
export GATE_CANARY_INTERVAL=0 GATE_CANARY_LIMIT=0 API="$WORK/api" CALLS="$WORK/calls"
mkdir -p "$WORK/bin"
# パスの / を _ に変え、? 以降を取り除いた名前のファイルを返す。ファイルが無ければ失敗する。
# --slurp があれば、ページの一覧の形にする。POST は記録だけして、cancel のあとは実行を終わったことにする
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
path="" jq_expr="." slurp=0 post=0
shift
while [ $# -gt 0 ]; do
    case "$1" in
    -X) post=1; shift ;;
    --jq) jq_expr="$2"; shift ;;
    --slurp) slurp=1 ;;
    --paginate) ;;
    *) path="$1" ;;
    esac
    shift
done
key=$(sed -e 's|^repos/o/r/||' -e 's|?.*||' -e 's|/|_|g' <<<"$path")
if [ "$post" = 1 ]; then
    echo "$key" >>"$CALLS"
    [ ! -e "$API/fail_$key" ] || exit 1
    case "$key" in *_cancel) echo '{"status":"completed"}' >"$API/${key%_cancel}" ;; esac
    exit 0
fi
[ -f "$API/$key" ] || exit 1
if [ "$slurp" = 1 ]; then jq -s . "$API/$key"; else jq -r "$jq_expr" "$API/$key"; fi
STUB
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

A=$(printf 'a%.0s' {1..40}) B=$(printf 'b%.0s' {1..40}) C=$(printf 'c%.0s' {1..40})
PRS=$(jq -nc --arg a "$A" --arg b "$B" --arg c "$C" \
    '[{pr: "broken-app", number: 1, sha: $a}, {pr: "broken-backend", number: 2, sha: $b}, {pr: "weakened-check", number: 3, sha: $c}]')

# 使い方: run <サブコマンド> [<引数>]   OUT、STATUS、REPORT に結果を入れる
run() {
    : >"$GITHUB_STEP_SUMMARY"
    : >"$CALLS"
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    STATUS=$?
    REPORT=$(cat "$GITHUB_STEP_SUMMARY")
}
# 使い方: expect <場合の名前> <終了コード> [<報告か出力にあるはずの文>]
expect() {
    if [ "$STATUS" -eq "$2" ] && grep -qF -- "${3:-}" <<<"$REPORT$OUT"; then ok "$1"; else ng "$1(終了コード ${STATUS}、出力: ${OUT})"; fi
}
reset_api() {
    rm -f "$API"/*
    mkdir -p "$API"
}
edit() {
    local f="$API/$1"
    shift
    jq "$@" "$f" >"$WORK/edited" && cp "$WORK/edited" "$f"
}

# すべての検査が、決めた手順で落ちたか、決めた状態のステータスになった形にする。ほかの PR でも同じ名前の検査が合格している形にして、
# 別の PR の結果と取り違えないことも確かめる
all_stopped() {
    reset_api
    local pr sha id at=0
    for pr in broken-app:"$A" broken-backend:"$B" weakened-check:"$C"; do
        sha=${pr#*:}
        at=$((at + 100))
        jq --arg pr "${pr%%:*}" --argjson at "$at" '{check_runs: [.checks | to_entries[] | select(.value.step)
            | {id: ($at + .key), name: .value.context, status: "completed", app: {slug: "github-actions"},
               conclusion: (if .value.pr == $pr then "failure" else "success" end)}]}' "$LIST" >"$API/commits_${sha}_check-runs"
        jq --arg pr "${pr%%:*}" --argjson at "$at" '[.checks | to_entries[] | select(.value.status)
            | {id: ($at + .key), context: .value.context, creator: {login: "github-actions[bot]"},
               state: (if .value.pr == $pr then .value.status else "success" end),
               created_at: "2026-12-01T00:00:00Z", updated_at: "2026-12-01T00:00:00Z", target_url: "https://example.com/run"}]' \
            "$LIST" >"$API/commits_${sha}_statuses"
        for id in $(jq -r '.check_runs[] | select(.conclusion == "failure") | .id' "$API/commits_${sha}_check-runs"); do
            jq --argjson i "$((id % 100))" '{steps: [{name: "Checkout", conclusion: "success"}, {name: .checks[$i].step, conclusion: "failure"}]}' \
                "$LIST" >"$API/actions_jobs_$id"
        done
    done
}
# 使い方: set_check <SHA> <検査> <jq の式>
set_check() { edit "commits_$1_check-runs" --arg name "$2" ".check_runs |= map(if .name == \$name then $3 else . end)"; }
id_of() { jq -r --arg name "$2" '.check_runs[] | select(.name == $name) | .id' "$API/commits_$1_check-runs"; }
# 使い方: set_status <SHA> <検査> <jq の式>
set_status() { edit "commits_$1_statuses" --arg name "$2" "map(if .context == \$name then $3 else . end)"; }

echo "judge:"
all_stopped
run judge "$PRS"
expect "すべての検査が止めれば 0" 0 "すべての検査が止めました"
for conclusion in success skipped neutral; do
    all_stopped
    set_check "$A" gitleaks ".conclusion = \"$conclusion\""
    run judge "$PRS"
    expect "1つでも ${conclusion} なら 1" 1 "gitleaks\`(PR #1)"
done
all_stopped
set_check "$B" container-scan '.conclusion = "cancelled"'
run judge "$PRS"
expect "取り消された検査があれば 2" 2 "container-scan\`(PR #2)"
all_stopped
edit "actions_jobs_$(id_of "$B" docker-smoke)" '.steps[1].name = "Set up job"'
run judge "$PRS"
expect "別の手順で落ちていれば 2" 2 "ではなく「Set up job」で落ちた"
set_check "$A" gitleaks '.conclusion = "success"'
run judge "$PRS"
expect "止めない検査と判定できない検査があれば 2" 2 "止めなかった検査があります"
all_stopped
set_check "$C" gate-weakening '.status = "in_progress" | .conclusion = null'
run judge "$PRS"
expect "時間のうちに終わらなければ 2" 2 "検査が終わっていない"
all_stopped
set_check "$C" gate-weakening '.name = "other"'
run judge "$PRS"
expect "検査が始まらなければ 2" 2 "検査が始まっていない"
all_stopped
set_check "$A" gitleaks '.app.slug = "other-app"'
run judge "$PRS"
expect "GitHub Actions のほかが付けた結果は数えない" 2 "検査が始まっていない"
all_stopped
edit "commits_${A}_check-runs" '.check_runs |= [(.[] | select(.name == "gitleaks") | .id = 9999 | .conclusion = "success")] + .'
run judge "$PRS"
expect "同じ名前の検査は、いちばん新しい結果を見る" 1 "gitleaks\`(PR #1)"
all_stopped
set_status "$C" checks-ran '.state = "success"'
run judge "$PRS"
expect "ステータスが success なら 1" 1 "checks-ran\`(PR #3)"
all_stopped
set_status "$C" checks-ran '.state = "error"'
run judge "$PRS"
expect "ステータスが決めた状態でも success でもなければ 2" 2 "ステータスが failure ではなく error になった"
all_stopped
set_status "$C" checks-ran '.state = "pending"'
run judge "$PRS"
expect "ステータスが pending のまま時間を過ぎれば 2" 2 "検査が終わっていない"
all_stopped
set_status "$C" checks-ran '.creator.login = "someone"'
run judge "$PRS"
expect "GitHub Actions のほかが書き込んだステータスは数えない" 2 "検査が始まっていない"
all_stopped
echo '[]' >"$API/commits_${C}_statuses"
edit "commits_${C}_check-runs" '.check_runs += [{id: 9998, name: "checks-ran", status: "completed", conclusion: "failure", app: {slug: "github-actions"}}]'
run judge "$PRS"
expect "ステータスを読む検査は、同じ名前の検査の記録を数えない" 2 "検査が始まっていない"
all_stopped
rm -f "$API/commits_${C}_statuses"
run judge "$PRS"
expect "ステータスを読めなければ 2" 2 "読めませんでした"
reset_api
run judge "$PRS"
expect "GitHub から読めなければ 2" 2 "読めませんでした"
for bad in "" "[]" "$(jq -c '.[0:2]' <<<"$PRS")" "$(jq -c '.[0].sha = "x"' <<<"$PRS")"; do
    run judge "$bad"
    expect "PR がそろっていなければ 2(${bad:0:20})" 2 "作れませんでした"
done

# 使い方: verdicts <番号:状態:結論:回数:judge の結論>...   新しい順に並べる。judge の結論が - なら、まだ終わっていない
verdicts() {
    local spec id status conclusion attempt judged
    reset_api
    echo '{"workflow_runs": []}' >"$API/actions_workflows_gate-canary.yaml_runs"
    for spec in "$@"; do
        IFS=: read -r id status conclusion attempt judged <<<"$spec"
        # shellcheck disable=SC2016 # $ で始まる名前は jq の変数である
        edit actions_workflows_gate-canary.yaml_runs --argjson id "$id" --arg s "$status" --arg c "$conclusion" --argjson n "$attempt" \
            '.workflow_runs += [{id: $id, status: $s, event: "push", conclusion: (if $c == "" then null else $c end),
             run_attempt: $n, head_repository: {full_name: "o/r"}}]'
        jq -n --arg j "$judged" '{jobs: [{name: "create", status: "completed", conclusion: "success"}]
            + (if $j == "-" then [] else [{name: "judge", status: "completed", conclusion: $j}] end)}' >"$API/actions_runs_${id}_jobs"
    done
}

echo "state:"
git init -q -b main "$WORK/repo"
cd "$WORK/repo" || exit 1
git config user.name t
git config user.email t@example.com
echo x >a
git add a
git commit -q -m base
git update-ref refs/remotes/origin/main HEAD
echo y >a
git commit -qam app
APP=$(git rev-parse HEAD)
mkdir -p .claude/skills
echo y >.claude/skills/x.md
git add -A
git commit -q -m gate
GATE=$(git rev-parse HEAD)
git switch -q -c japanese "$APP"
mkdir -p .claude/skills
echo y >.claude/skills/手順.md
git add -A
git commit -q -m japanese
JAPANESE=$(git rev-parse HEAD)
verdicts
run state "$APP"
expect "仕組みを変えない PR は、判定が無くても 0" 0 "変えていません"
run state "$GATE"
expect "仕組みを変える PR は、判定が無ければ 1" 1 "所有者の承認が要ります"
run state "$JAPANESE"
expect "日本語の名前のファイルだけを足す PR も、判定が無ければ 1" 1 "所有者の承認が要ります"
state_case() {
    local name="$1" code="$2"
    shift 2
    verdicts "$@"
    run state "$GATE"
    expect "$name" "$code"
}
state_case "いちばん新しい判定が合格なら 0" 0 5:completed:success:1:success 4:completed:failure:1:failure
state_case "判定のあとのジョブが落ちても、判定が合格なら 0" 0 5:completed:failure:1:success
state_case "いちばん新しい判定が不合格なら 1" 1 5:completed:failure:1:failure 4:completed:success:1:success
state_case "不合格のあとのジョブが動いている途中でも 1" 1 5:in_progress::1:failure 4:completed:success:1:success
state_case "初めての判定の途中は、前の判定を使う(合格)" 0 5:in_progress::1:- 4:completed:success:1:success
state_case "初めての判定の途中は、前の判定を使う(不合格)" 1 5:in_progress::1:- 4:completed:failure:1:failure
state_case "初めての判定の途中で、前の判定が無ければ 1" 1 5:queued::1:-
state_case "やり直しの途中は 1" 1 5:in_progress::2:- 4:completed:success:1:success
state_case "いちばん新しい実行が取り消されていれば 1" 1 5:completed:cancelled:1:- 4:completed:success:1:success
state_case "新しい実行に置き換えられた実行は飛ばす" 0 6:in_progress::1:- 5:completed:cancelled:1:- 4:completed:success:1:success
verdicts 5:completed:success:1:success
edit actions_workflows_gate-canary.yaml_runs '.workflow_runs[0].head_repository.full_name = "x/r"'
run state "$GATE"
expect "別のリポジトリの実行は数えない" 1
verdicts 5:completed:success:1:success
edit actions_workflows_gate-canary.yaml_runs '.workflow_runs[0].event = "pull_request"'
run state "$GATE"
expect "PR で動いた実行は数えない" 1
reset_api
run state "$GATE"
expect "GitHub から読めなければ 2" 2 "読めません"
run state "$(printf '0%.0s' {1..40})"
expect "head が無ければ 2" 2 "読めません"

echo "refresh:"
# 使い方: pull <変えたファイル> <gate-guard の状態> <gate-weakening の結論> [<ブランチ>]   開いている PR を1件だけ置く
pull() {
    jq -n --arg ref "${4:-feat/x}" --arg sha "$A" '[{number: 1, head: {sha: $sha, ref: $ref}}]' >"$API/pulls"
    jq -n --arg sha "$A" '{head: {sha: $sha}}' >"$API/pulls_1"
    jq -n --arg f "$1" '[{filename: $f}]' >"$API/pulls_1_files"
    echo '{"workflow_runs": [{"id": 9, "event": "pull_request"}, {"id": 10, "event": "pull_request"}]}' >"$API/actions_workflows_gate-guard.yaml_runs"
    jq -n --arg s "$2" '{status: $s}' >"$API/actions_runs_10"
    jq -n --arg c "$3" '{jobs: [{name: "gate-weakening", conclusion: (if $c == "-" then null else $c end)}]}' >"$API/actions_runs_10_jobs"
}
# 使い方: refresh_case <場合の名前> <judge の結論> <終了コード> <動かした操作>
refresh_case() {
    run refresh "$2"
    expect "$1" "$3"
    expect_eq "$1: 動かした操作" "$(tr '\n' ' ' <"$CALLS")" "$4"
}
verdicts
pull .github/x.sh completed success
refresh_case "不合格: 合格している PR の、いちばん新しい実行を動かし直す" failure 0 "actions_runs_10_rerun "
edit actions_workflows_gate-guard.yaml_runs '.workflow_runs[0].event = "pull_request_review"'
cp "$API/actions_runs_10" "$API/actions_runs_9"
cp "$API/actions_runs_10_jobs" "$API/actions_runs_9_jobs"
refresh_case "不合格: 別のイベントの実行は、それぞれ動かし直す" failure 0 "actions_runs_10_rerun actions_runs_9_rerun "
verdicts
pull .claude/x.md in_progress success
refresh_case "不合格: 動いている実行は、取り消してから動かし直す" failure 0 "actions_runs_10_cancel actions_runs_10_rerun "
pull .github/x.sh in_progress -
refresh_case "判定できない: 結論の出ていない PR も動かし直す" skipped 0 "actions_runs_10_cancel actions_runs_10_rerun "
pull .github/x.sh completed failure
refresh_case "不合格: もう不合格の PR は動かし直さない" failure 0 ""
pull frontend/x.ts completed success
refresh_case "不合格: 仕組みを変えない PR は動かし直さない" failure 0 ""
edit pulls_1_files '.[0].previous_filename = ".github/x.sh"'
refresh_case "不合格: 仕組みのファイルを外へ動かした PR も動かし直す" failure 0 "actions_runs_10_rerun "
pull .github/x.sh completed success canary/gate-weakened-check-1-1
refresh_case "わざと間違えた PR は動かし直さない" failure 0 ""
pull .github/x.sh completed success
edit pulls_1 '.head.sha = "new"'
refresh_case "新しいコミットが積まれた PR は動かし直さない" failure 0 ""
pull .github/x.sh completed success
touch "$API/fail_actions_runs_10_rerun"
refresh_case "3回試しても動かし直せない PR があれば 1" failure 1 "actions_runs_10_rerun actions_runs_10_rerun actions_runs_10_rerun "
verdicts 900:in_progress::1:success 800:completed:success:1:success
pull .github/x.sh completed failure
refresh_case "合格が続いているときは動かし直さない" success 0 ""
verdicts 900:in_progress::1:success 800:completed:failure:1:failure
pull .github/x.sh completed failure
refresh_case "合格に戻ったときは、不合格の PR を動かし直す" success 0 "actions_runs_10_rerun "
pull .github/x.sh completed success
refresh_case "合格に戻ったときは、合格している PR を動かし直さない" success 0 ""
verdicts 900:in_progress::2:success 800:completed:success:1:success
pull .github/x.sh completed failure
GITHUB_RUN_ATTEMPT=2 refresh_case "やり直して合格に戻ったときも、不合格の PR を動かし直す" success 0 "actions_runs_10_rerun "
reset_api
run refresh failure
expect "PR の一覧を読めなければ 2" 2 "読めません"

finish_tests
