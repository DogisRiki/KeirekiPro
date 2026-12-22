#!/usr/bin/env bash
# =====================================================================
# 今回本番に出る PR の「マージのあとにすること」を、実行の画面(Summary)に出す(release.yaml から実行)
#
# 所有者は、承認する前に Summary を読み、先に済ませる作業が残っていないかを確かめられる(#1295)。
#
# 今回本番に出る PR の決め方:
#   前回、backend と frontend の両方を本番に出した Production Release を探し、そのコミットのあとから、
#   今回出すコミットまでの、main のコミットを作った PR とする。
#   前回出したコミットは、release.yaml のジョブ record-release の名前から読む。実行の head_sha は、
#   起動したときの main の先頭で、本番に出したコミットとは限らないためである(#1223)。
#   片方だけを出した実行と、失敗した実行は、前回に数えない。出し終わっていない変更の作業を見落とさないためである。
#   前回の記録が見つからないときは、直近の FALLBACK_COUNT 個のコミットを作った PR を調べる。
#
# 済んだ作業かどうかは、PR の本文からは分からないので、済んだ作業も出る。
# PR の本文は公開されている。ここに出す内容は、本文にすでに書かれているものだけである。
#
# テスト: .github/scripts/tests/test-list-owner-work.sh
# 使い方: list-owner-work.sh <本番に出すコミットの SHA(40桁)>
#   main の全部の履歴を取り出したリポジトリの中で動かす。
#   環境変数 GH_TOKEN(必須。actions: read と pull-requests: read) / GITHUB_REPOSITORY(必須)
#   調べられなかったときは 2 で終わる。
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

FALLBACK_COUNT=30
# 1つの PR から出す行の数の上限。Summary に出せる大きさには限りがあり、超えると何も出ないためである
MAX_LINES=100

die() {
    echo "::error::list-owner-work: $1"
    exit 2
}

[ $# -eq 1 ] && [[ "$1" =~ ^[0-9a-f]{40}$ ]] || die "引数は、本番に出すコミットの40桁の番号の1つです"
[ -n "${GITHUB_REPOSITORY:-}" ] || die "環境変数 GITHUB_REPOSITORY がありません"
deploy="$1"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
api="repos/${GITHUB_REPOSITORY}"

git cat-file -e "${deploy}^{commit}" 2>/dev/null || die "コミット ${deploy} が履歴にありません"

# 前回本番に出したコミットの番号を出す。見つからなければ何も出さない
previous_release() {
    local runs ids id jobs sha
    runs=$(gh api "${api}/actions/workflows/release.yaml/runs?branch=main&status=success&per_page=20") || return 1
    ids=$(jq -r '[.workflow_runs[]] | sort_by(.run_started_at) | reverse | .[].id' <<<"$runs") || return 1
    for id in $ids; do
        jobs=$(gh api "${api}/actions/runs/${id}/jobs?per_page=100") || return 1
        sha=$(jq -r '[.jobs[] | select(.conclusion == "success") | .name
            | capture("^本番に出したコミット (?<sha>[0-9a-f]{40})$").sha] | first // ""' <<<"$jobs") || return 1
        if [ -n "$sha" ]; then
            printf '%s' "$sha"
            return 0
        fi
    done
}

# PR の本文から「## マージのあとにすること」の節の中身を出す。
# コードブロックの中の # の行を、見出しとして読まない。節が本文の最後にあるときは、Issue の番号の行と署名の行を除く。
# コードブロックの途中で終わるときは、始まりの行と同じ字下げで閉じる。閉じないと、あとに続く PR の内容までコードブロックに入るためである。
# HTML のコメントの始まりも文字として出す。閉じていないと、あとに続く PR の内容が見えなくなるためである
owner_work() {
    awk -v max="$MAX_LINES" '
        { sub(/\r$/, "") }
        !inside { if ($0 ~ /^## +マージのあとにすること *$/) inside = 1; next }
        /^ *(```|~~~)/ { fence = !fence; close_line = $0; sub(/[^ `~].*$/, "", close_line) }
        !fence && /^##? / { exit }
        !fence && (/^(Refs|Closes|Spec):? /  || /^🤖 /) { next }
        lines >= max { cut = 1; exit }
        { gsub(/<!--/, "\\&lt;!--"); print; lines++ }
        END {
            if (inside && fence) print close_line
            if (cut) print "\n(長いので、続きは PR の本文で読んでください)"
        }'
}

previous=$(previous_release) || die "前回の Production Release を読めませんでした"
if [ -n "$previous" ] && git cat-file -e "${previous}^{commit}" 2>/dev/null; then
    commits=$(git rev-list --first-parent --reverse "${previous}..${deploy}")
    scope="前回本番に出したコミット \`${previous:0:8}\` のあとから、今回出すコミット \`${deploy:0:8}\` までの PR を調べました。"
else
    commits=$(git rev-list --first-parent --max-count="$FALLBACK_COUNT" --reverse "$deploy")
    scope="前回本番に出したコミットの記録が無いので、直近の ${FALLBACK_COUNT} 個の変更の PR を調べました。前に本番に出した PR も入っています。"
fi

found=""
for sha in $commits; do
    pulls=$(gh api "${api}/commits/${sha}/pulls") || die "コミット ${sha} の PR を読めませんでした"
    # PR の本文を作った PR 自身のコミットだけを見る。別の PR のブランチに入っただけのコミットの PR を数えない
    pull=$(jq -c --arg sha "$sha" '[.[] | select(.merged_at != null and .base.ref == "main" and .merge_commit_sha == $sha)] | first // empty' <<<"$pulls") ||
        die "コミット ${sha} の PR を解釈できませんでした"
    [ -n "$pull" ] || continue
    body=$(jq -r '.body // ""' <<<"$pull")
    work=$(owner_work <<<"$body")
    [[ "$work" =~ [^[:space:]] ]] || continue
    heading=$(jq -r '"### [PR #\(.number)](\(.html_url)) \(.title | @html)"' <<<"$pull")
    found+="${heading}"$'\n\n'"${work}"$'\n\n'
done

{
    echo "## 今回本番に出る PR の「マージのあとにすること」"
    echo
    echo "$scope"
    echo
    if [ -n "$found" ]; then
        echo "Production Release より先にする作業が残っているときは、承認せずに、その作業を先に済ませてください。済んだ作業は飛ばしてください。"
        echo
        printf '%s' "$found"
    else
        echo "マージのあとにすることが書かれた PR はありません。"
    fi
} >>"$summary"
echo "今回本番に出る PR の「マージのあとにすること」を、実行の画面の Summary に出しました。"
