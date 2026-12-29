#!/usr/bin/env bash
# =====================================================================
# わざと間違えた PR を必須の検査が止めたかを判定し、止めなかったときに、検査の仕組みを変える PR を
# 所有者の承認が要る動きに戻す(gate-canary.yaml と gate-guard.yaml から実行)
#
# 判定の結果は、main で動いた gate-canary.yaml のジョブ judge の結論として残す。PR の側から書き換えられず、
# 新しい置き場所も鍵も要らないためである。
#
# サブコマンド:
#   judge <PR の一覧の JSON>
#     gate-canary-create.sh publish の出力を受け、.github/audit/gate-canary.json の検査が終わるのを待ち、
#     決めた手順で落ちたかを調べる。報告を GITHUB_STEP_SUMMARY に書く。
#     0 = すべての検査が止めた、1 = 止めなかった検査がある、2 = 判定できない
#   state <head の SHA>
#     PR が .github/ か .claude/ を変えていなければ 0。変えていれば、いちばん新しい判定が合格のときだけ 0、
#     合格でなければ 1、読めなければ 2 で終わる。main を取り出し、head を fetch したフォルダで呼ぶ。
#   refresh <judge の結論>
#     開いている PR の gate-weakening を、新しい判定で動かし直す。judge の結論が success でなければ、
#     合格になっているか動いている途中の PR を動かし直し、前の判定のままマージされるのを防ぐ。
#     success で、前の判定が合格でなければ、不合格になっている PR を動かし直す。
#     0 = 終えた、1 = 動かし直せなかった PR がある、2 = 読めない
#
# テスト: .github/scripts/tests/test-gate-canary.sh
# 使い方: GH_TOKEN と GITHUB_REPOSITORY を渡して呼ぶ。refresh には GITHUB_RUN_ID と GITHUB_RUN_ATTEMPT も要る。
#   環境変数 GATE_CANARY_INTERVAL は待つ間隔の秒数、GATE_CANARY_LIMIT は judge が待つ上限の秒数で、テストが短くする
# =====================================================================
set -uo pipefail

REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY が要ります}"
LIST="$(cd "$(dirname "$0")/.." && pwd)/audit/gate-canary.json"
STATUS_RUNS="$(cd "$(dirname "$0")" && pwd)/status-check-runs.sh"
INTERVAL="${GATE_CANARY_INTERVAL:-60}"
GUARDED='^\.(github|claude)/'

die() {
    echo "::error::gate-canary: $1"
    exit 2
}

# 使い方: judge_rows <PR の一覧>   検査ごとに「結果<TAB>検査<TAB>PR の番号<TAB>理由」を1行ずつ出す。
# 結果は stopped、missed、unknown、wait のどれか。GitHub から読めなければ 1 を返す。
# 一覧の検査に step があれば、検査の記録を読み、その手順で落ちたかを調べる。status があれば、コミットのステータスを読み、
# その状態になったかを調べる。ステータスに結果が書き込まれる検査には、ジョブも手順も無いためである
judge_rows() {
    local prs="$1" runs="[]" number sha one statuses id
    while IFS=$'\t' read -r number sha; do
        one=$(gh api "repos/${REPO}/commits/${sha}/check-runs?per_page=100" --paginate --slurp |
            jq -c --argjson number "$number" '[.[].check_runs[] | select(.app.slug == "github-actions")
                | {pr: $number, id, name, status, conclusion}]') || return 1
        statuses=$(bash "$STATUS_RUNS" "$sha" |
            jq -c --argjson number "$number" '[.check_runs[] | {pr: $number, id, name, status, conclusion, commit_status}]') || return 1
        runs=$(jq -c --argjson one "$one" --argjson statuses "$statuses" '. + $one + $statuses' <<<"$runs") || return 1
    done < <(jq -r '.[] | [.number, .sha] | @tsv' <<<"$prs")
    runs=$(jq -c --argjson prs "$prs" --slurpfile list "$LIST" '. as $runs | $list[0].checks | map(
        . as $check | ($prs[] | select(.pr == $check.pr) | .number) as $number
        | {check: ., number: $number, run: ([$runs[] | select(.pr == $number and .name == $check.context
            and ((.commit_status != null) == ($check.status != null)))] | max_by(.id))})' <<<"$runs") || return 1
    for id in $(jq -r '.[].run | select(.conclusion == "failure" and .commit_status == null) | .id' <<<"$runs"); do
        [ -z "${steps[$id]:-}" ] || continue
        steps[$id]=$(gh api "repos/${REPO}/actions/jobs/${id}" |
            jq -c '[.steps[] | select(.conclusion == "failure") | .name]') || return 1
    done
    for id in "${!steps[@]}"; do
        runs=$(jq -c --argjson id "$id" --argjson failed "${steps[$id]}" \
            'map(if .run.id == $id then .run.failed = $failed else . end)' <<<"$runs") || return 1
    done
    rows=$(jq -r '.[] | .check as $c | .run as $r | [
        (if $r == null then "wait", $c.context, .number, "検査が始まっていない"
         elif $r.status != "completed" then "wait", $c.context, .number, "検査が終わっていない"
         elif $c.status != null and $r.commit_status == $c.status then "stopped", $c.context, .number, ""
         elif $c.status != null and $r.commit_status != "success" then "unknown", $c.context, .number,
            "ステータスが \($c.status) ではなく \($r.commit_status) になった"
         elif $r.conclusion == "failure" and (($r.failed // []) | index($c.step)) then "stopped", $c.context, .number, ""
         elif $r.conclusion == "failure" then "unknown", $c.context, .number,
            "手順「\($c.step)」ではなく「\(($r.failed // []) | join("、"))」で落ちた"
         elif $r.conclusion == "success" or $r.conclusion == "skipped" or $r.conclusion == "neutral" then
            "missed", $c.context, .number, "結論が \($r.conclusion) で、間違いを止めていない"
         else "unknown", $c.context, .number, "結論が \($r.conclusion) で、止めたかどうかが分からない" end)] | @tsv' <<<"$runs")
}

judge() {
    local prs="$1" limit="${GATE_CANARY_LIMIT:-3600}" rows="" kind context number reason missed="" unknown=""
    local -A steps=()
    jq -e --slurpfile list "$LIST" '([.[].pr] | sort) == ([$list[0].checks[].pr] | unique)
        and all(.[]; (.number | type) == "number" and (.sha | test("^[0-9a-f]{40}$")))' <<<"$prs" >/dev/null 2>&1 || {
        printf '### わざと間違えた PR を作れませんでした\n\nジョブ create の記録に理由が出ている。\n' >>"$GITHUB_STEP_SUMMARY"
        die "わざと間違えた PR の一覧がそろっていません"
    }
    while :; do
        if judge_rows "$prs"; then
            grep -q '^wait' <<<"$rows" || break
            echo "まだ終わっていない検査: $(grep '^wait' <<<"$rows" | cut -f2 | tr '\n' ' ')"
        else
            echo "::warning::検査の結果を読めませんでした。あとで読み直します。"
        fi
        [ "$SECONDS" -lt "$limit" ] || break
        sleep "$INTERVAL"
    done
    if [ -z "$rows" ]; then
        printf '### わざと間違えた PR の検査の結果を読めませんでした\n' >>"$GITHUB_STEP_SUMMARY"
        die "検査の結果を1度も読めませんでした"
    fi
    while IFS=$'\t' read -r kind context number reason; do
        echo "${context}(PR #${number}): ${kind} ${reason}"
        case "$kind" in
        stopped) ;;
        missed) missed+="- \`${context}\`(PR #${number}): ${reason}"$'\n' ;;
        *) unknown+="- \`${context}\`(PR #${number}): ${reason}"$'\n' ;;
        esac
    done <<<"$rows"
    {
        [ -z "$missed" ] || printf '### わざと間違えた PR を止めなかった検査があります\n\n%s\n' "$missed"
        [ -z "$unknown" ] || printf '### わざと間違えた PR を止めたかどうかを判定できなかった検査があります\n\n%s\n' "$unknown"
        if [ -n "$missed$unknown" ]; then
            # shellcheck disable=SC2016 # ` は Markdown の記号である
            printf '次にすべての検査が止めたと判定されるまで、`.github/` か `.claude/` を変える PR は、所有者が承認するまでマージされない。\n'
        else
            printf '### わざと間違えた PR を、試したすべての検査が止めました\n'
        fi
    } >>"$GITHUB_STEP_SUMMARY"
    [ -z "$unknown" ] || return 2
    [ -z "$missed" ] || return 1
}

# 使い方: last_verdict [<除く実行の番号>]   いちばん新しい判定が合格なら 0、合格でなければ 1、読めなければ 2
last_verdict() {
    local runs id status conclusion attempt judged newest=1
    runs=$(gh api "repos/${REPO}/actions/workflows/gate-canary.yaml/runs?branch=main&per_page=50" |
        jq -r --arg repo "$REPO" --arg skip "${1:-}" '.workflow_runs[]
            | select((.event == "push" or .event == "workflow_dispatch") and .head_repository.full_name == $repo and "\(.id)" != $skip)
            | [.id, .status, .conclusion // "-", .run_attempt] | @tsv') || return 2
    while IFS=$'\t' read -r id status conclusion attempt; do
        [ -n "$id" ] || continue
        judged=$(gh api "repos/${REPO}/actions/runs/${id}/jobs?per_page=100" |
            jq -r '[.jobs[] | select(.name == "judge" and .status == "completed") | .conclusion][0] // "-"') || return 2
        [ "$judged" != success ] || return 0
        if [ "$status" != completed ] && [ "$judged" = - ]; then
            # 初めての判定の途中では、1つ前の判定を使う。やり直しの途中では、前の回が合格でなかったとみなす
            [ "$attempt" = 1 ] || return 1
        elif [ "$conclusion" != cancelled ] || [ "$newest" = 1 ]; then
            # 待っている間に新しい実行に置き換えられた実行は、cancelled で終わる
            return 1
        fi
        newest=0
    done <<<"$runs"
    return 1
}

state() {
    local base files
    base=$(git merge-base origin/main "$1") || die "main との分かれ目を読めません"
    # -z を付けないと、git は日本語の名前を引用符で囲んで出し、GUARDED に当たらなくなる
    files=$(git diff --no-renames --name-only -z "$base" "$1" | tr '\0' '\n') || die "PR が変えたファイルを読めません"
    if ! grep -qE "$GUARDED" <<<"$files"; then
        echo "検査の仕組みを変えていません。"
        return 0
    fi
    last_verdict
    case $? in
    0) echo "わざと間違えた PR を、必須の検査がすべて止めています。" ;;
    1)
        echo "::error::わざと間違えた PR を必須の検査が止めたことを、確かめられていません。確かめられるまで、.github/ か .claude/ を変える PR には所有者の承認が要ります。理由は、ワークフロー Gate Canary のいちばん新しい実行にあります。"
        return 1
        ;;
    *) die "わざと間違えた PR の判定の結果を読めません" ;;
    esac
}

# 使い方: rerun_guard <PR の番号> <head の SHA> <動かし直さない結論>
# gate-guard.yaml の実行のうち、イベントごとにいちばん新しいものを動かし直す
rerun_guard() {
    local number="$1" sha="$2" keep="$3" ids id gate status waited
    ids=$(gh api "repos/${REPO}/actions/workflows/gate-guard.yaml/runs?head_sha=${sha}&per_page=100" |
        jq -r '.workflow_runs | group_by(.event)[] | max_by(.id) | .id') || return 1
    for id in $ids; do
        gate=$(gh api "repos/${REPO}/actions/runs/${id}/jobs?per_page=100" |
            jq -r '[.jobs[] | select(.name == "gate-weakening") | .conclusion // "-"][0] // "-"') || return 1
        case "$keep:$gate" in
        success:success) continue ;;
        failure:failure) continue ;;
        esac
        # 新しいコミットが積まれていれば、その検査は新しい判定を読む。古い実行を動かし直すと、新しい実行を取り消してしまう
        [ "$(gh api "repos/${REPO}/pulls/${number}" --jq .head.sha)" = "$sha" ] || return 0
        for waited in {0..30}; do
            status=$(gh api "repos/${REPO}/actions/runs/${id}" --jq .status) || return 1
            [ "$status" != completed ] || break
            [ "$waited" != 0 ] || gh api -X POST "repos/${REPO}/actions/runs/${id}/cancel" >/dev/null || true
            sleep "$((INTERVAL < 10 ? INTERVAL : 10))"
        done
        [ "$status" = completed ] || return 1
        gh api -X POST "repos/${REPO}/actions/runs/${id}/rerun" >/dev/null || return 1
        echo "PR #${number}: gate-guard の実行 ${id} を動かし直しました。"
    done
}

refresh() {
    local keep=failure prs number sha files try bad=0
    if [ "$1" = success ]; then
        keep=success
        if [ "${GITHUB_RUN_ATTEMPT:?}" = 1 ]; then
            last_verdict "${GITHUB_RUN_ID:?}"
            case $? in
            0)
                echo "前の判定も合格なので、動かし直す PR はありません。"
                return 0
                ;;
            2) die "前の判定の結果を読めません" ;;
            esac
        fi
    fi
    prs=$(gh api "repos/${REPO}/pulls?state=open&base=main&per_page=100" --paginate --slurp |
        jq -r '.[][] | select(.head.ref | startswith("canary/") | not) | [.number, .head.sha] | @tsv') ||
        die "開いている PR の一覧を読めません"
    while IFS=$'\t' read -r number sha; do
        [ -n "$number" ] || continue
        if files=$(gh api "repos/${REPO}/pulls/${number}/files?per_page=100" --paginate --slurp |
            jq -r '.[][] | .filename, (.previous_filename // empty)'); then
            grep -qE "$GUARDED" <<<"$files" || continue
            for try in 1 2 3; do
                rerun_guard "$number" "$sha" "$keep" && continue 2
                [ "$try" = 3 ] || sleep "$INTERVAL"
            done
        fi
        echo "::error::PR #${number} の gate-guard を動かし直せませんでした。"
        bad=1
    done <<<"$prs"
    return "$bad"
}

command -v jq >/dev/null 2>&1 || die "jq が見つかりません"
case "${1:-}:$#" in
judge:2) judge "$2" ;;
state:2) [[ "$2" =~ ^[0-9a-f]{40}$ ]] || die "SHA の形が違います: $2"; state "$2" ;;
refresh:2) refresh "$2" ;;
*) die "使い方: gate-canary.sh <judge <PR の一覧の JSON>|state <head の SHA>|refresh <judge の結論>>" ;;
esac
