#!/usr/bin/env bash
# =====================================================================
# 検査が動かないまま合格になった PR を止める(gate-guard.yaml のジョブ checks-ran から実行)
#
# GitHub は、飛ばされた必須の検査を合格として扱う。検査を動かすかを決める条件が壊れると、
# 検査が1つも動かないまま PR がマージされる。このスクリプトは、PR が変えたファイルから動くはずの検査を求め、
# その検査が飛ばされていないことと、検査の本体の手順が飛ばされていないことを確かめる。
#
# main を取り出したフォルダで動かし、main の一覧とスクリプトだけを使う。PR の側の一覧で決めると、
# PR が条件と一覧を一緒に変えて合格にできるためである。
# 所有者が承認したあとは、PR の側の一覧を使う。main の一覧のままだと、検査の名前を変える PR が、
# 古い名前の検査が無いために、いつまでもマージできないためである。承認のあとも、一覧に残る検査が飛ばされていれば止める。
#
# 動くはずの検査の一覧: .github/audit/expected-runs.json の jobs。欄は次のとおり。
#   context  : 検査の名前(ジョブの名前)
#   workflow : 検査のあるワークフローの名前。ほかのワークフローの同じ名前のジョブは数えない
#   paths    : この正規表現に合うファイルを PR が変えたときだけ、動くはずとする。無ければ、いつも動くはずとする
#   steps    : 動いて成功していなければならない手順の名前
#   started  : true なら、動き始めた検査を、終わりを待たずに「動いた」とする。終わりを待つと
#              この検査の時間の上限を超える、長い検査に付ける
#
# 検査ごとの決め方。同じ名前の検査が、イベントごとに2つ以上あることがある:
#   成功していて、手順もすべて成功している検査がある  → 動いた
#   started の検査が、動いている途中である            → 動いた
#   まだ終わっていない検査があるか、検査がまだ無い    → 待つ
#   失敗か取り消しで終わった検査がある                → 動いた。その検査自身がマージを止める
#   飛ばされた検査だけがあり、そのワークフローの実行が終わっていない → 待つ。落ちたジョブの動かし直しの間は、
#                                                       前の回の飛ばされた結果が残っているためである
#   どれでもない(飛ばされた検査だけがある、など)     → 動いていない
#
# 問い合わせの間隔は、最初の5分は20秒、そのあとは60秒。GITHUB_TOKEN で呼べる回数の上限は、
# リポジトリごとに1時間に1000回で、ほかのワークフローと分け合う
# (https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api)。
#
# once を付けた呼び方(checks-ran-status.sh から実行):
#   ほかの検査の完了を待たずに、1回だけ判定して終了する。ランナーを使ったまま待たないためである。
#   完了していない検査があれば 3 で終了する。検査のワークフローが完了するたびに呼び直されるので、
#   最後のワークフローが完了したときの呼び出しが、合否を決定する。
#   時間切れが無いので、検査がまだ無いときは、一覧にあるワークフローの実行がすべて完了していれば
#   「開始されていない」として 1 にする。完了していない実行があれば 3 にする。
#   環境変数 CHECKS_RAN_SUMMARY にファイルの場所を渡すと、結果を1行で書く。
#
# 終了コード: 0 = すべて動いた、1 = 動いていない検査があるか、制限の時間のうちに終わらない、2 = 判定できない、
#   3 = 完了していない検査がある(once を付けたときだけ)
# テスト: .github/scripts/tests/test-check-checks-ran.sh
# 使い方: GH_TOKEN(checks: read と actions: read)を渡して check-checks-ran.sh [once] <head の SHA> [approved] を呼ぶ。
#   approved は、所有者がこの head を承認しているときに付ける。
#   head のコミットは、先に fetch しておく。GITHUB_REPOSITORY は GitHub Actions が入れる。
#   GATE_BASE_REF(初期値 origin/main)は、分かれ目を求める相手。
#   CHECKS_RAN_INTERVAL(問い合わせの間隔の秒)と CHECKS_RAN_LIMIT(制限の秒)は、テストが短くするために変えられる
# =====================================================================
set -uo pipefail

die() {
    echo "::error::check-checks-ran: $1"
    exit 2
}

once=false
if [ "${1:-}" = once ]; then
    once=true
    shift
fi
head="${1:-}"
[[ "$#:${2:-}" =~ ^(1:|2:approved)$ && "$head" =~ ^[0-9a-f]{40}$ ]] || die "使い方: check-checks-ran.sh [once] <head の SHA> [approved]"
repo="${GITHUB_REPOSITORY:?}"
limit="${CHECKS_RAN_LIMIT:-5400}"
base=$(git merge-base "${GATE_BASE_REF:-origin/main}" "$head") || die "main と PR の分かれ目を求められません"
if [ $# -eq 2 ]; then
    list=$(git show "${head}:.github/audit/expected-runs.json") || die "PR の側の一覧を読めません"
else
    list=$(cat "$(dirname "$0")/../audit/expected-runs.json") || die "一覧を読めません"
fi

expected=$(git diff --no-renames --name-only -z "$base" "$head" | jq -Rsc --argjson list "$list" '
    (split("\u0000") | map(select(. != ""))) as $files
    | [$list.jobs[] | select(.paths == null or (.paths as $p | any($files[]; test($p))))]
    | if length == 0 or any(.[]; (.steps | length) == 0) then error("一覧の形が違う") else . end') ||
    die "動くはずの検査を求められません"
echo "動くはずの検査: $(jq -r 'map(.context) | join("、")' <<<"$expected")"
watched=$(jq -c '[.jobs[].workflow] | unique' <<<"$list") || die "一覧のワークフローの名前を読めません"

# 使い方: summary <文>   once の結果を、呼び出し元が読むファイルに書く
summary() {
    echo "$1"
    [ -z "${CHECKS_RAN_SUMMARY:-}" ] || printf '%s\n' "$1" >"$CHECKS_RAN_SUMMARY"
}

# 成功した検査の番号ごとの、ワークフローの名前と手順の結果。終わった検査の結果は変わらないので、1回だけ読む
jobs='{}'

read_steps() {
    local id one
    for id in $(jq -r --argjson expected "$expected" --argjson jobs "$jobs" '
        ($expected | map(.context)) as $names
        | .[] | select(.conclusion == "success" and (.name as $n | $names | index($n)) and ($jobs["\(.id)"] | not)) | .id' <<<"$runs"); do
        one=$(gh api "repos/${repo}/actions/jobs/${id}" | jq -c '
            {workflow: .workflow_name, steps: [.steps[] | select(.conclusion == "success") | .name]}') || return 1
        jobs=$(jq -c --arg id "$id" --argjson one "$one" '.[$id] = $one' <<<"$jobs") || return 1
    done
}

running='[]'
read_running() {
    running='[]'
    jq -e --argjson expected "$expected" --argjson once "$once" '. as $runs | ($expected | map(.context)) as $names
        | any($runs[]; .conclusion == "skipped" and (.name as $n | $names | index($n)))
            or ($once and any($names[]; . as $n | all($runs[]; .name != $n)))' <<<"$runs" >/dev/null || return 0
    running=$(gh api "repos/${repo}/actions/runs?head_sha=${head}&per_page=100" --paginate --slurp |
        jq -c '[.[].workflow_runs[] | select(.status != "completed") | .name] | unique')
}

# 検査ごとに「結果<TAB>検査の名前<TAB>理由」を1行ずつ出す。結果は ran、wait、failed、skipped のどれか
judge() {
    jq -r --argjson expected "$expected" --argjson jobs "$jobs" --argjson running "$running" \
        --argjson once "$once" --argjson watched "$watched" '
        . as $runs | $expected[] | . as $e
        | [$runs[] | select(.name == $e.context)
            | select(.conclusion != "success" or $jobs["\(.id)"].workflow == $e.workflow)] as $mine
        | [$mine[] | select(.conclusion == "success") | $e.steps - $jobs["\(.id)"].steps] as $missing
        | if any($missing[]; length == 0) then ["ran", $e.context, ""]
          elif ($mine | length) == 0 and $once and all($running[]; IN($watched[]) | not)
            then ["skipped", $e.context, "検査が開始されていません"]
          elif ($mine | length) == 0 then ["wait", $e.context, "まだ始まっていません"]
          elif $e.started and any($mine[]; .status == "in_progress") then ["ran", $e.context, ""]
          elif any($mine[]; .status != "completed") then ["wait", $e.context, "まだ終わっていません"]
          elif any($mine[]; .conclusion | IN("success", "skipped", "neutral") | not) then ["failed", $e.context, ""]
          elif ($running | index($e.workflow)) then ["wait", $e.context, "飛ばされていますが、ワークフローがまだ動いています"]
          elif ($missing | length) > 0 then ["skipped", $e.context, "動いていない手順があります: " + ($missing[0] | join("、"))]
          else ["skipped", $e.context, "検査が飛ばされています"] end
        | @tsv' <<<"$runs"
}

read_runs() {
    runs=$(gh api "repos/${repo}/commits/${head}/check-runs?per_page=100" --paginate --slurp |
        jq -c '[.[].check_runs[] | select(.app.slug == "github-actions") | {id, name, status, conclusion}]')
}

# 完了していない検査の名前を「、」でつないで出す。手順の結果を読む前に呼ぶ。
# 手順の結果は検査ごとに1回ずつ問い合わせるので、待つと決まる呼び出しでは読まない
unfinished() {
    jq -r --argjson expected "$expected" '. as $runs | [$expected[] | . as $e
        | [$runs[] | select(.name == $e.context)] as $mine
        | select((($e.started and any($mine[]; .status == "in_progress")) | not) and any($mine[]; .status != "completed"))
        | .context] | join("、")' <<<"$runs"
}

if "$once"; then
    if ! { read_runs && waiting=$(unfinished); }; then die "検査の一覧を読めませんでした"; fi
    if [ -z "$waiting" ]; then
        if ! { read_steps && read_running && result=$(judge); }; then die "検査の結果を読めませんでした"; fi
        waiting=$(grep '^wait' <<<"$result" | cut -f2 | paste -sd, - | sed 's/,/、/g')
    fi
    if [ -n "$waiting" ]; then
        summary "ほかの検査の完了を待っています: ${waiting}"
        exit 3
    fi
fi

while ! "$once"; do
    if read_runs && read_steps && read_running && result=$(judge); then
        grep -q '^wait' <<<"$result" || break
        waiting=$(grep '^wait' <<<"$result" | cut -f2,3 | tr '\t\n' ' /')
    else
        waiting="検査の一覧を読めませんでした"
        echo "::warning::${waiting}。あとで読み直します。"
    fi
    if [ "$SECONDS" -ge "$limit" ]; then
        echo "::error::${limit}秒のうちに、動くはずの検査が終わりませんでした: ${waiting}"
        exit 1
    fi
    if [ -n "${CHECKS_RAN_INTERVAL:-}" ]; then
        sleep "$CHECKS_RAN_INTERVAL"
    elif [ "$SECONDS" -lt 300 ]; then
        sleep 20
    else
        sleep 60
    fi
done

bad=0
names=()
while IFS=$'\t' read -r kind context reason; do
    case "$kind" in
    ran) echo "${context}: 動きました" ;;
    failed) echo "${context}: 動いて、通りませんでした。この検査自身がマージを止めます" ;;
    *)
        bad=$((bad + 1))
        names+=("$context")
        echo "::error::${context}: ${reason}"
        ;;
    esac
done <<<"$result"
if [ "$bad" -gt 0 ]; then
    ! "$once" || summary "実行されていない検査があります: $(printf '%s\n' "${names[@]}" | paste -sd, - | sed 's/,/、/g')"
    echo "動くはずの検査のうち ${bad} 個が動いていません。先に動く検査が落ちたために飛ばされたときは、落ちた検査を通してから、この検査を動かし直してください。"
    exit 1
fi
! "$once" || summary "実行されるはずの検査は、すべて実行されました"
echo "動くはずの検査は、すべて動きました。"
