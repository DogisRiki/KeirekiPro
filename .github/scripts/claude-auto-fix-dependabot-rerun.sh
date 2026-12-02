#!/usr/bin/env bash
# =====================================================================
# 止まった Dependabot の PR ごとに、head のコミットの赤の必須の検査を、まだ一度も動かし直されていなければ
# 1回だけ動かし直すかを判定するスクリプト(design.md の claude-auto-fix-dependabot-rerun.sh の節)
#
# 使い方: claude-auto-fix-dependabot-rerun.sh <期待一覧のパス> <止まった PR の一覧のパス>
#   止まった PR の一覧は、check-audit-dependabot-stuck.sh が STUCK_JSON_OUT に書いた形
#   [{number, sha, red: [{name, conclusion}]}] である
#
# 環境変数:
#   GH_TOKEN           gh が使うトークン(振り分けのスクリプトから受け継いだ GITHUB_TOKEN。必須)
#   GITHUB_REPOSITORY  読むリポジトリ(owner/name。必須)
#
# 標準出力に、PR ごとに1行の JSON {"number": <番号>, "sha": "<head の SHA>", "action": "<結果>", "notes": [...]} を出す。
# 結果は次のどれかである。
#   wait        その head のコミットの必須の検査のどれかが動いているか、ほかの呼び出しが先に動かし直している
#   rerun       この呼び出しで、少なくとも1つの検査の動かし直しを頼んだ
#   head-moved  動かし直しを頼む直前に PR の head のコミットが変わっていたので、何も頼まなかった
#   ready       動かし直す検査が残っておらず、必須の検査がすべて終わっている。振り分けのスクリプトは、
#               この PR について Claude を動かしてよい
#   error       その PR の検査の記録か実行か、PR を読めなかった
# notes には、動かし直した検査の名前と、動かし直さなかった検査の名前とその理由と、GitHub が断ったときの
# gh のエラーの文を入れる。進み具合と警告は標準エラーに出す。
#
# PR ごとに、次の順で判定する(design.md の手順の1から7)。
#   1. 赤の検査から、期待一覧の承認を待つ検査(approval_gated が true)を名前で除き、動かし直す検査を決める。
#      dependency-review は除かない。dependency-cooldown は承認を待つ検査なので除く
#   2. 期待一覧に載る名前の検査の記録のどれかか、名前が CAF_CHECK_WORKFLOWS に載るこのリポジトリの実行の
#      どれかが終わっていなければ、wait にする。実行も読むのは、同時実行の組で待っていて、まだ検査の記録を
#      作っていない実行を数えるためである
#   3. 動かし直す検査ごとに、開始時刻と id が最も新しい検査の記録の details_url から実行の ID を読む。
#      その実行の同じ名前の検査の記録が2つ以上の違う開始時刻を持てば、一度動かし直されたと数える
#   4. 一度動かし直されていない検査のうち、名前が CAF_RERUN_WITH_GATED に載る検査は、動かし直せない
#   5. 残った検査を実行ごとにまとめて動かし直す。頼む前に PR の head のコミットを読み直し、変わっていれば
#      head-moved にする。実行の head_sha が PR の head のコミットと違う実行は、動かし直さない。
#      最新の回の赤のジョブ(結論が success でも skipped でもないジョブ)が、すべて、動かし直す検査のジョブか
#      その検査が結論を読むジョブ(CAF_RERUN_NEEDS)で、結論がすべて failure か cancelled なら、
#      rerun-failed-jobs で赤のジョブをすべて動かし直す。そうでなければ、ジョブを1つだけ ID で動かし直す。
#      検査が結論を読む赤のジョブがあれば、検査のジョブの代わりにそのジョブを選び、結論が failure でも
#      cancelled でもないジョブを先に選ぶ
#   6. 動かし直しの API が失敗したら、実行を読み直す。実行が終わっていないか回の数が増えていれば wait にし、
#      そうでなければ GitHub が断ったと数えて、notes に gh のエラーの文を書き、動かし直せない検査として扱う
#   7. 1つでも動かし直しを頼んだら rerun にする。動かし直す検査がすべて、一度動かし直された検査か
#      動かし直せない検査なら、ready にする
#
# このスクリプトは状態を持たない。一度動かし直されたかは、毎回 GitHub の検査の記録から読む。
# このスクリプトが GitHub に頼む書き込みは、rerun-failed-jobs と、ジョブ1つの rerun の2つの API だけである。
# このスクリプトは、Claude を動かさず、対象ごとの実行を起動せず、実行を取り消さず、PR とコメントと Issue を書かない。
# 終わり方は、どの PR も読めたら0、1つでも error の PR があれば1、引数と環境の誤りなら2である。
# 1つの PR で読めなくても、ほかの PR の判定を続ける。
# =====================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.github/scripts/lib-claude-auto-fix.sh
. "$HERE/lib-claude-auto-fix.sh"

usage() {
    echo "::error::claude-auto-fix-dependabot-rerun: $1" >&2
    echo "使い方: claude-auto-fix-dependabot-rerun.sh <期待一覧のパス> <止まった PR の一覧のパス>" >&2
    exit 2
}
warn() { echo "::warning::claude-auto-fix-dependabot-rerun: $1" >&2; }

[ $# -eq 2 ] || usage "引数は2つです(${#}個でした)"
REQUIRED="$1" STUCK="$2"
[ -n "${GH_TOKEN:-}" ] || usage "GH_TOKEN がありません"
REPO=$(_caf_repo 2>/dev/null) || usage "GITHUB_REPOSITORY がありません"
jq -e '(.checks | type) == "array" and all(.checks[]; (.context | type) == "string")' "$REQUIRED" >/dev/null 2>&1 ||
    usage "期待一覧を読めません: ${REQUIRED}"
jq -e 'type == "array" and all(.[]; (.number | type) == "number" and (.sha | type) == "string"
        and (.sha | test("^[0-9a-f]{40}$")) and (.red | type) == "array" and all(.red[]; (.name | type) == "string"))' \
    "$STUCK" >/dev/null 2>&1 || usage "止まった PR の一覧を読めません: ${STUCK}"
for c in CAF_CHECK_WORKFLOWS CAF_RERUN_WITH_GATED; do
    jq -e 'type == "array" and all(.[]; type == "string")' <<<"${!c:-}" >/dev/null 2>&1 ||
        usage "lib-claude-auto-fix.sh の ${c} の形が違います"
done

# 期待一覧の承認を待つ検査の名前と、期待一覧に載るすべての名前
GATED=$(jq -c '[.checks[] | select(.approval_gated == true) | .context]' "$REQUIRED")
LISTED=$(jq -c '[.checks[].context]' "$REQUIRED")

TMP=$(mktemp -d) || usage "一時のフォルダを作れません"
trap 'rm -rf -- "$TMP"' EXIT

# 1つの PR の結果の行を出す: emit <番号> <SHA> <結果> <notes の JSON の配列>
emit() {
    jq -nc --argjson n "$1" --arg sha "$2" --arg a "$3" --argjson notes "$4" \
        '{number: $n, sha: $sha, action: $a, notes: $notes}'
}
# notes の配列に文を足す: add_note <notes の JSON の配列> <文>
add_note() { jq -c --arg s "$2" '. + [$s]' <<<"$1"; }
# gh のエラーの文を1行にまとめる
err_text() { tr '\n' ' ' <"$TMP/err" | sed 's/[[:space:]]*$//'; }

# 検査の記録の details_url から、実行の ID とジョブの ID を読む jq の関数
JQ_RUN_OF='def run_of: ((.details_url // "") | tostring
    | capture("/actions/runs/(?<run>[0-9]+)/job/(?<job>[0-9]+)")?) // {run: null, job: null};'

# 1つの PR を判定し、結果の行を出す。PR の検査の記録か実行を読めなければ1を返す
judge_pr() {
    local pr="$1" number sha todo notes runs wf running name info state remaining head requested waiting run_id
    number=$(jq -r '.number' <<<"$pr")
    sha=$(jq -r '.sha' <<<"$pr")
    echo "PR #${number}(head ${sha})を調べます" >&2

    # 1. 動かし直す検査を決める
    todo=$(jq -c --argjson gated "$GATED" '[.red[].name] | unique | map(select(IN($gated[]) | not))' <<<"$pr")
    notes=$(jq -c --argjson gated "$GATED" \
        '[.red[].name] | unique | map(select(IN($gated[])) | "\(.) は承認を待つ検査なので、動かし直さない")' <<<"$pr")

    # 2. 動いている検査を探す
    if ! gh api --paginate --slurp "repos/${REPO}/commits/${sha}/check-runs?filter=all&per_page=100" >"$TMP/runs" 2>"$TMP/err" ||
        ! runs=$(jq -ce 'if type == "array" and all(.[]; (.check_runs | type) == "array") then [.[].check_runs[]] else error end' \
            "$TMP/runs" 2>/dev/null); then
        warn "PR #${number} の検査の記録を読めません: $(err_text)"
        emit "$number" "$sha" error "$(add_note "$notes" "検査の記録を読めない: $(err_text)")"
        return 1
    fi
    running=$(jq -r --argjson listed "$LISTED" \
        '[.[] | select((.name | type) == "string" and (.name | IN($listed[])) and .status != "completed") | .name]
        | unique | join(", ")' <<<"$runs")
    if [ -n "$running" ]; then
        emit "$number" "$sha" wait "$(add_note "$notes" "動いている検査: ${running}")"
        return 0
    fi
    if ! gh api --paginate --slurp "repos/${REPO}/actions/runs?head_sha=${sha}&per_page=100" >"$TMP/wf" 2>"$TMP/err" ||
        ! wf=$(jq -ce 'if type == "array" and all(.[]; (.workflow_runs | type) == "array") then [.[].workflow_runs[]] else error end' \
            "$TMP/wf" 2>/dev/null); then
        warn "PR #${number} の実行を読めません: $(err_text)"
        emit "$number" "$sha" error "$(add_note "$notes" "実行を読めない: $(err_text)")"
        return 1
    fi
    running=$(jq -r --argjson names "$CAF_CHECK_WORKFLOWS" --arg repo "$REPO" \
        '[.[] | select((.name | IN($names[])) and .head_repository.full_name? == $repo and .status != "completed") | .name]
        | unique | join(", ")' <<<"$wf")
    if [ -n "$running" ]; then
        emit "$number" "$sha" wait "$(add_note "$notes" "終わっていない実行: ${running}")"
        return 0
    fi

    # 3 と 4. 一度動かし直された検査と、承認を待つ検査を一緒に動かし直さないと動かし直せない検査を除く
    remaining='[]'
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        info=$(jq -c --arg n "$name" "$JQ_RUN_OF"'
            [.[] | select(.name == $n)] as $rs
            | if ($rs | length) == 0 then {state: "missing"}
              else ($rs | max_by([(.started_at // ""), (.id // 0)]) | run_of) as $m
              | if $m.run == null then {state: "missing"}
                else ([$rs[] | select((run_of | .run) == $m.run) | .started_at // empty] | unique | length) as $k
                | {state: (if $k >= 2 then "once" else "fresh" end), run: ($m.run | tonumber), job: ($m.job | tonumber)}
                end
              end' <<<"$runs")
        state=$(jq -r '.state' <<<"$info")
        if [ "$state" = missing ]; then
            notes=$(add_note "$notes" "${name} は検査の記録から実行を読めないので、動かし直さない")
        elif [ "$state" = once ]; then
            notes=$(add_note "$notes" "${name} は一度動かし直されたので、動かし直さない")
        elif jq -e --arg n "$name" 'index($n) != null' <<<"$CAF_RERUN_WITH_GATED" >/dev/null; then
            notes=$(add_note "$notes" "${name} は、承認を待つ検査を一緒に動かし直さないと動かし直せないので、動かし直さない")
        else
            remaining=$(jq -c --arg n "$name" --argjson i "$info" '. + [{name: $n, run: $i.run, job: $i.job}]' <<<"$remaining")
        fi
    done < <(jq -r '.[]' <<<"$todo")

    # 7. 動かし直す検査が残っていなければ ready にする
    if [ "$remaining" = '[]' ]; then
        emit "$number" "$sha" ready "$notes"
        return 0
    fi

    # 5. 頼む直前に、PR の head のコミットを読み直す
    if ! gh api "repos/${REPO}/pulls/${number}" >"$TMP/pull" 2>"$TMP/err" ||
        ! head=$(jq -re '.head.sha | strings' "$TMP/pull" 2>/dev/null); then
        warn "PR #${number} を読めません: $(err_text)"
        emit "$number" "$sha" error "$(add_note "$notes" "PR を読めない: $(err_text)")"
        return 1
    fi
    if [ "$head" != "$sha" ]; then
        emit "$number" "$sha" head-moved "$(add_note "$notes" "PR の head のコミットが ${head} に変わっていたので、何も頼まない")"
        return 0
    fi
    requested=0 waiting=0
    while IFS= read -r run_id; do
        if ! rerun_run "$run_id"; then
            emit "$number" "$sha" error "$notes"
            return 1
        fi
    done < <(jq -r 'map(.run) | unique | .[]' <<<"$remaining")

    # 7. 1つでも動かし直しを頼んだら rerun、ほかの呼び出しが先に動かし直していれば wait、そうでなければ ready にする
    if [ "$requested" -eq 1 ]; then
        emit "$number" "$sha" rerun "$notes"
    elif [ "$waiting" -eq 1 ]; then
        emit "$number" "$sha" wait "$notes"
    else
        emit "$number" "$sha" ready "$notes"
    fi
    return 0
}

# 1つの実行の、残った検査の動かし直しを頼む: rerun_run <実行の ID>
# judge_pr の number・sha・remaining を読み、notes・requested・waiting を書き換える。
# 実行かジョブを読めなければ、notes に書いて1を返す
rerun_run() {
    local run_id="$1" names label run attempt jobs target path what reason
    names=$(jq -c --argjson r "$run_id" '[.[] | select(.run == $r) | .name]' <<<"$remaining")
    label=$(jq -r 'join(", ")' <<<"$names")
    if ! gh api "repos/${REPO}/actions/runs/${run_id}" >"$TMP/run" 2>"$TMP/err" ||
        ! run=$(jq -ce 'select((.head_sha | type) == "string")' "$TMP/run" 2>/dev/null); then
        warn "PR #${number} の実行 ${run_id} を読めません: $(err_text)"
        notes=$(add_note "$notes" "実行 ${run_id} を読めない: $(err_text)")
        return 1
    fi
    if [ "$(jq -r '.head_sha' <<<"$run")" != "$sha" ]; then
        notes=$(add_note "$notes" "${label} は、実行 ${run_id} の head のコミットが PR の head のコミットと違うので、動かし直さない")
        return 0
    fi
    attempt=$(jq -r '.run_attempt // 0' <<<"$run")
    if ! gh api --paginate --slurp "repos/${REPO}/actions/runs/${run_id}/jobs?filter=latest&per_page=100" >"$TMP/jobs" 2>"$TMP/err" ||
        ! jobs=$(jq -ce 'if type == "array" and all(.[]; (.jobs | type) == "array") then [.[].jobs[]] else error end' \
            "$TMP/jobs" 2>/dev/null); then
        warn "PR #${number} の実行 ${run_id} のジョブを読めません: $(err_text)"
        notes=$(add_note "$notes" "実行 ${run_id} のジョブを読めない: $(err_text)")
        return 1
    fi
    # 頼み方を決める。ジョブの名前は、言語ごとに分かれるジョブの「analyze (go)」のような後ろの括弧を除いた名前でも照らす
    target=$(jq -c --argjson names "$names" --argjson needs "$CAF_RERUN_NEEDS" '
        def base: sub(" \\(.*\\)$"; "");
        def fc: .conclusion == "failure" or .conclusion == "cancelled";
        [.[] | select(.conclusion != "success" and .conclusion != "skipped")] as $red
        | ($names + [$names[] as $n | ($needs[$n] // [])[]]) as $allowed
        | if ($red | length) > 0
             and all($red[]; (.name | IN($allowed[])) or (.name | base | IN($allowed[])))
             and all($red[]; fc)
          then {mode: "failed"}
          else [$names[] as $n
                | [$red[] | select((.name | base) as $b | any(($needs[$n] // [])[]; . == $b))] as $rn
                | if ($rn | length) > 0 then $rn[] else (map(select(.name == $n)) | .[0] // empty) end]
            | sort_by(if fc then 1 else 0 end)
            | if length > 0 then {mode: "job", id: .[0].id, name: .[0].name} else {mode: "none"} end
          end' <<<"$jobs")
    case "$(jq -r '.mode' <<<"$target")" in
    failed)
        path="actions/runs/${run_id}/rerun-failed-jobs"
        what="実行 ${run_id} の赤のジョブをすべて動かし直す"
        ;;
    job)
        path="actions/jobs/$(jq -r '.id' <<<"$target")/rerun"
        what="ジョブ $(jq -r '.name' <<<"$target") を1つだけ動かし直す"
        ;;
    *)
        notes=$(add_note "$notes" "${label} は、実行 ${run_id} の最新の回にジョブが無いので、動かし直さない")
        return 0
        ;;
    esac
    if gh api -X POST "repos/${REPO}/${path}" >/dev/null 2>"$TMP/err"; then
        requested=1
        notes=$(add_note "$notes" "${label} を動かし直すよう頼んだ。頼んだこと: ${what}")
        return 0
    fi
    # 6. 動かし直しの API が失敗したら、実行を読み直す
    reason=$(err_text)
    if gh api "repos/${REPO}/actions/runs/${run_id}" >"$TMP/run" 2>/dev/null &&
        jq -e --argjson a "$attempt" '.status != "completed" or (.run_attempt // 0) > $a' "$TMP/run" >/dev/null 2>&1; then
        waiting=1
        notes=$(add_note "$notes" "${label} は、ほかの呼び出しが先に動かし直しているので待つ")
        return 0
    fi
    warn "PR #${number} の ${label} の動かし直しを GitHub が断りました: ${reason}"
    notes=$(add_note "$notes" "${label} は、GitHub が動かし直しを断ったので、動かし直さない: ${reason}")
    return 0
}

RC=0
COUNT=$(jq 'length' "$STUCK")
for ((i = 0; i < COUNT; i++)); do
    judge_pr "$(jq -c --argjson i "$i" '.[$i]' "$STUCK")" || RC=1
done
exit "$RC"
