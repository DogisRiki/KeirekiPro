#!/usr/bin/env bash
# =====================================================================
# mutation testing のスコアを台帳のIssueに1行追記する(mutation-report CI から実行)
#
# 処理: Stryker(frontend)の mutation.json と、
#       gremlins(backend。make mutation-full)の mutation-report.json から
#       スコアを計算し、固定タイトルのIssue「メトリクス台帳: mutationスコア」の
#       本文の表に、測定方式と合わせて1行追記する。Issueが無ければ作成する。
#       毎月最初の定期の回と手動の回は、前の判定の回との差とカバレッジを調べ、
#       することがあるときだけ、台帳のIssueにコメントして所有者にメンションする。
#       ほかの週の定期の回は追記だけで、判定しない。
#
# することがあると判定するもの:
#   - スコアが、前に測れた判定の回から DROP_TENTHS(百分率の10倍)以上下がった。
#     3.0ポイントなのは、台帳の記録で、コードが増えただけの回の下がり幅が
#     1ポイントに届いておらず、それで知らせないためである
#   - backend か frontend を測れなかった
#   - カバレッジか、その基準値を読めなかった
#   カバレッジの値は判定しない。基準値を下回る変更は、PR の CI が止める。
#
# 終了コード:
#   0 = 追記した(することがあった回はコメントも済んだ。スコアを取得できなかった側は
#       「取得できず」として記録する)
#   2 = 台帳に書けなかった・コメントできなかった(引数・環境変数の不足、APIの失敗)
#
# 出力(環境変数 GITHUB_OUTPUT があるときだけ、追記のあとに書き足す):
#   missing=<測れなかった側>  backend / frontend / backend frontend / none(両方測れた)
#   追記した行の欄に「取得できず」がある側を、測れなかった側とする。
#   終了コードは 0 のままなので、測れなかったことで実行を失敗にするかは、
#   この出力を読む mutation-report.yaml が決める。
#
# なぜ台帳を測定側が書くのか:
#   月次の比較と半年ごとの見直し(.claude/skills/audit/notices.md)には過去の値が要るが、レポートの成果物は
#   保持期間が過ぎると消える。監査のワークフローは状態を持たないため、
#   記録は測定したワークフロー自身が行う。
#
# なぜ取得できなかった回も1行書くのか:
#   測定が止まったことを台帳の上で見えるようにするため。行を書かないと、
#   止まった週と記録を忘れた週の区別が付かない。
#
# なぜ測定方式を行ごとに残し、判定の回どうしで比べるのか:
#   判定は月に1回である。前の週の行と比べると、差は1週間の分だけになり、
#   その前の3週間の変化をどの回も判定しない。そのため、比べる相手は、前の判定の回の行に限り、
#   ほかの週の行(full-weekly)は飛ばす。
#   測定方式が「差分」の行は、frontend が前回の結果を使い回して一部だけを測った回である。
#   測り方が違うので、比較に使わない。
#   4列の古い表は測定方式を持たないため、比較に使わない。書き換えもしない。
#
# 台帳の本文:
#   見出し「## 記録(Java 版の削除後)」の下の5列の表に追記する。本文にこの見出しが
#   無ければ(Java 版を消す前の台帳)、末尾に見出しと表の頭を1回だけ足す。
#   Java 版を消す前の2つの表も、測定方式を持つので、比べる行を探すときに読む。
#   見出し「## 記録(Go 版つき)」の下の6列の表は、backend の Go 版(gremlins)の列を
#   backend の前回として読み、Java 版(PIT)の列は読まない。
#   見出し「## 記録(測定方式つき)」の下の5列の表の行には gremlins の記録が無いので、
#   backend の前回は「記録なし」とする。2つの表は書き換えない。
#   表を別に作るのは、列の数が違う行を同じ表に足すと、GitHub の表示が
#   表の頭と欄の数が合わない行を崩すためである。判定の回のカバレッジも、列を足さずに
#   「実行」の欄のリンクに続けて書く。
#
# 測定方式(環境変数 MUTATION_MODE。mutation-report.yaml が決める):
#   full-scheduled    全件(月初の定期)。判定する
#   full-manual       全件(手動)。判定する
#   full-weekly       全件(毎週の定期)。月初のほかの週の定期実行。判定しない
#
# スコアの定義(各ツールの表示と同じ):
#   frontend = (Killed + Timeout) / (Killed + Timeout + Survived + NoCoverage)
#              (Stryker の mutation score。CompileError / RuntimeError / Ignored は除く)
#   backend  = KILLED / (KILLED + LIVED)(gremlins の "Test efficacy")。
#              欄には続けて、変異のカバー (KILLED + LIVED) / (KILLED + LIVED + NOT COVERED)
#              (gremlins の "Mutator coverage")を書く。PR の make mutation-diff が
#              この2つの割合で止めるためである。TIMED OUT と NOT VIABLE は、gremlins の
#              表示と同じく数えない。数は報告の最上位の mutants_killed /
#              mutants_lived / mutants_not_covered から読む
# 差: 今回と前回の百分率の差(ポイント)。小数第1位、符号つき。0 は ±0.0。
#     backend は、欄の先頭の test efficacy で比べる
#
# テスト: .github/scripts/tests/test-record-mutation-metrics.sh
# 使い方: record-mutation-metrics.sh <mutation.json のパス> <gremlins の mutation-report.json のパス>
#   ファイルが無い場合もパスは渡す(「取得できず」として記録する)
#   環境変数 GH_TOKEN(必須) / GITHUB_REPOSITORY(必須) / GITHUB_REPOSITORY_OWNER(必須)
#   GITHUB_RUN_ID(必須) / MUTATION_MODE(必須。上の3値)
#   COVERAGE_FILE(任意。判定の回の行とコメントに入れるカバレッジの Markdown。
#   collect-coverage.sh の出力。無い・空なら「取得できず」)
#   GITHUB_SERVER_URL(任意) / GITHUB_OUTPUT(任意。上の出力の書き先) /
#   NOW_EPOCH(テスト用の時刻固定)
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

if [ "$#" -lt 2 ]; then
    echo "::error::引数は2個必要です: <mutation.json のパス> <gremlins の mutation-report.json のパス>"
    exit 2
fi
for v in GH_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_OWNER GITHUB_RUN_ID MUTATION_MODE; do
    if [ -z "${!v:-}" ]; then
        echo "::error::環境変数 ${v} が必要です"
        exit 2
    fi
done

WEEKLY_LABEL="全件(毎週の定期)"
case "$MUTATION_MODE" in
full-scheduled)
    MODE_LABEL="全件(月初の定期)"
    ;;
full-manual)
    MODE_LABEL="全件(手動)"
    ;;
full-weekly)
    MODE_LABEL="$WEEKLY_LABEL"
    ;;
*)
    echo "::error::MUTATION_MODE は full-scheduled / full-manual / full-weekly のいずれかで指定してください: ${MUTATION_MODE}"
    exit 2
    ;;
esac

STRYKER_JSON="$1"
GREMLINS_JSON="$2"
REPO="$GITHUB_REPOSITORY"
RUN_URL="${GITHUB_SERVER_URL:-https://github.com}/${REPO}/actions/runs/${GITHUB_RUN_ID}"
NOW_EPOCH="${NOW_EPOCH:-$(date -u +%s)}"
if ! [[ "$NOW_EPOCH" =~ ^[1-9][0-9]{0,11}$ ]]; then
    echo "::error::NOW_EPOCH はエポック秒(先頭0なし・12桁まで)で指定してください: ${NOW_EPOCH}"
    exit 2
fi
TITLE="メトリクス台帳: mutationスコア"
UNAVAILABLE="取得できず"
DROP_TENTHS=30
ASK_TEXT="/audit メトリクス台帳の知らせを片付けて"
HEADING="## 記録(Java 版の削除後)"
TABLE_HEADER="| 実行日(UTC) | 測定方式 | backend(gremlins) | frontend(Stryker) | 実行 |"
TABLE_SEPARATOR="|---|---|---|---|---|"
# Java 版を消す前の2つの見出し。この下の表は、比べる行を探すときだけ読む
GO_HEADING="## 記録(Go 版つき)"
MODE_HEADING="## 記録(測定方式つき)"

# shellcheck source=.github/scripts/lib-ledger-issue.sh
if ! self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) ||
    ! source "${self_dir}/lib-ledger-issue.sh"; then
    echo "::error::lib-ledger-issue.sh を読み込めません"
    exit 2
fi

WORKDIR=$(mktemp -d) || exit 2
trap 'rm -rf "$WORKDIR"' EXIT

# 分子と分母から「xx.x%(分子/分母)」を作る。分母が0なら取得できず扱い。
format_score() {
    local num="$1" den="$2"
    if [ "$den" -eq 0 ]; then
        echo "$UNAVAILABLE"
        return
    fi
    # 小数第1位まで(四捨五入)。整数演算で求める
    local tenths=$(((num * 1000 + den / 2) / den))
    echo "$((tenths / 10)).$((tenths % 10))%(${num}/${den})"
}

# 「xx.x%(分子/分母)」から、百分率を10倍した整数を出す。読めなければ何も出さない。
score_tenths() {
    if [[ "$1" =~ ^([0-9]+)\.([0-9])% ]]; then
        echo "$((10#${BASH_REMATCH[1]} * 10 + BASH_REMATCH[2]))"
    fi
}

# 今回と前回の欄から差を作る。どちらかが読めなければ「比較対象なし」。
format_diff() {
    local cur prev diff sign="+"
    cur=$(score_tenths "$1")
    prev=$(score_tenths "$2")
    if [ -z "$cur" ] || [ -z "$prev" ]; then
        echo "比較対象なし"
        return
    fi
    diff=$((cur - prev))
    if [ "$diff" -lt 0 ]; then
        sign="-"
        diff=$((-diff))
    elif [ "$diff" -eq 0 ]; then
        sign="±"
    fi
    echo "${sign}$((diff / 10)).$((diff % 10))ポイント"
}

# backend の欄から変異のカバーの部分を出す。無ければ何も出さない。
mutator_coverage() {
    if [[ "$1" == *"変異のカバー "* ]]; then
        echo "${1##*変異のカバー }"
    fi
}

ACTIONS=""
add_action() {
    ACTIONS+="- $1"$'\n'
}

# 使い方: judge_drop <名前> <今回の欄> <前に測れた欄> <前に測れた日>
judge_drop() {
    local cur prev
    cur=$(score_tenths "$2")
    prev=$(score_tenths "$3")
    if [ -n "$cur" ] && [ -n "$prev" ] && [ "$((prev - cur))" -ge "$DROP_TENTHS" ]; then
        add_action "$1が、$4 の ${3%%(*} から ${2%%(*} に下がりました"
    fi
}

# カバレッジの Markdown(collect-coverage.sh の出力)を1行にまとめる。
summarize_coverage() {
    awk -F ' *[|] *' '
        /^(frontend|backend):/ { side = $0; sub(/:.*/, "", side); next }
        side != "" && NF == 5 && $2 != "種別" && $2 !~ /^-+$/ {
            if (side != shown) { out = out (out == "" ? "" : "、") side; shown = side } else { out = out " /" }
            out = out " " $2 " " $3 "(基準値 " $4 ")"
        }
        END { print out }' "$1"
}

# mutation-testing-report-schema の JSON。files.<パス>.mutants[].status を数える。
frontend="$UNAVAILABLE"
if [ -r "$STRYKER_JSON" ]; then
    if counts=$(jq -er '
        [.files[]?.mutants[]?.status] as $s
        | ([$s[] | select(. == "Killed" or . == "Timeout")] | length) as $det
        | ([$s[] | select(. == "Survived" or . == "NoCoverage")] | length) as $und
        | "\($det) \($det + $und)"' "$STRYKER_JSON" 2>/dev/null); then
        frontend=$(format_score "${counts% *}" "${counts#* }")
    fi
fi

# gremlins v0.6.0 の --output の JSON。最上位の数を、0以上の整数のときだけ読む。
# test efficacy の分母が0でも、変異のカバーが出せればそれだけを書く。
backend="$UNAVAILABLE"
if [ -r "$GREMLINS_JSON" ]; then
    if counts=$(jq -er '
        [.mutants_killed, .mutants_lived, .mutants_not_covered]
        | if all(type == "number" and . >= 0 and . == floor) then "\(.[0]) \(.[1]) \(.[2])" else empty end' \
        "$GREMLINS_JSON" 2>/dev/null); then
        read -r killed lived not_covered <<<"$counts"
        mcover=$(format_score "$((killed + lived))" "$((killed + lived + not_covered))")
        if [ "$mcover" != "$UNAVAILABLE" ]; then
            backend="$(format_score "$killed" "$((killed + lived))")、変異のカバー ${mcover}"
        fi
    fi
fi

today=$(date -u -d "@${NOW_EPOCH}" +%Y-%m-%d)

# 渡されない・読めない・表の行が無いときは「取得できず」とする。
coverage_available=0
coverage_cell=""
if [ "$MUTATION_MODE" != "full-weekly" ]; then
    if [ -n "${COVERAGE_FILE:-}" ] && [ -f "$COVERAGE_FILE" ] && [ -r "$COVERAGE_FILE" ] &&
        grep -q '[^[:space:]]' "$COVERAGE_FILE" 2>/dev/null; then
        coverage_available=1
        coverage_summary=$(summarize_coverage "$COVERAGE_FILE")
    fi
    coverage_summary="${coverage_summary:-$UNAVAILABLE}"
    coverage_cell="、カバレッジ: ${coverage_summary}"
fi

row="| ${today} | ${MODE_LABEL} | ${backend} | ${frontend} | [実行](${RUN_URL})${coverage_cell} |"
echo "追記する行: ${row}"

# 新しく作る台帳は、最初から新しい見出しと表の頭を持つ(行は後で追記する)。
# ラベルは付けない(既存の台帳を変えないため)。
{
    echo "mutation testing のスコアの記録。\`mutation-report.yaml\` が実行のたびに1行追記する(#334)。"
    echo "人が編集しない。スコアの定義と測定方式は \`.github/scripts/record-mutation-metrics.sh\` の冒頭を参照する。"
    echo "毎月最初の定期の回と手動の回は、することがあるかを判定し、あるときだけこのIssueにコメントする。"
    echo ""
    echo "$HEADING"
    echo ""
    echo "$TABLE_HEADER"
    echo "$TABLE_SEPARATOR"
} >"${WORKDIR}/initial.md"
if ! number=$(ledger_find_or_create "$TITLE" "${WORKDIR}/initial.md" ""); then
    echo "::error::台帳のIssueを探せない、または作れませんでした。"
    exit 2
fi

if ! body=$(gh api "repos/${REPO}/issues/${number}" --jq '.body // ""' 2>/dev/null); then
    echo "::error::台帳のIssue #${number} の本文を取得できませんでした。"
    exit 2
fi

# 3つの見出しより後ろの行を、それぞれの表として読む。Web で編集された本文の CRLF も扱う。
# 今の表の列: 実行日 / 測定方式 / backend(gremlins) / frontend / 実行
# Go 版つきの表の列: 実行日 / 測定方式 / backend(PIT) / backend の Go 版 / frontend / 実行
# 測定方式つきの表の列: 実行日 / 測定方式 / backend(PIT) / frontend / 実行
row5_re='^[|] ([0-9]{4}-[0-9]{2}-[0-9]{2}) [|] ([^|]+) [|] ([^|]+) [|] ([^|]+) [|] .* [|]$'
row6_re='^[|] ([0-9]{4}-[0-9]{2}-[0-9]{2}) [|] ([^|]+) [|] ([^|]+) [|] ([^|]+) [|] ([^|]+) [|] .* [|]$'
has_heading=0
section=""
prev_date=""
prev_backend=""
prev_frontend=""
# 測れなかった行を飛ばした、最後に測れた値(下がったかの判定に使う)
base_backend=""
base_backend_date=""
base_mcover=""
base_mcover_date=""
base_frontend=""
base_frontend_date=""
remember_base() {
    if [ -n "$(score_tenths "$prev_backend")" ]; then
        base_backend="$prev_backend"
        base_backend_date="$prev_date"
    fi
    if [ -n "$(score_tenths "$(mutator_coverage "$prev_backend")")" ]; then
        base_mcover=$(mutator_coverage "$prev_backend")
        base_mcover_date="$prev_date"
    fi
    if [ -n "$(score_tenths "$prev_frontend")" ]; then
        base_frontend="$prev_frontend"
        base_frontend_date="$prev_date"
    fi
}
while IFS= read -r line || [ -n "$line" ]; do
    line="${line%$'\r'}"
    # コメントに失敗した実行を流し直すと、同じ実行の行がもうある。その行と比べると下がり幅が0になる
    if [[ "$line" == *"[実行](${RUN_URL})"* ]]; then
        continue
    fi
    case "$line" in
    "$HEADING")
        has_heading=1
        section=now
        continue
        ;;
    "$GO_HEADING")
        section=go
        continue
        ;;
    "$MODE_HEADING")
        section=mode
        continue
        ;;
    esac
    if [ "$section" = now ] && [[ "$line" =~ $row5_re ]] && [[ "${BASH_REMATCH[2]}" == 全件* ]] &&
        [ "${BASH_REMATCH[2]}" != "$WEEKLY_LABEL" ]; then
        prev_date="${BASH_REMATCH[1]}"
        prev_backend="${BASH_REMATCH[3]}"
        prev_frontend="${BASH_REMATCH[4]}"
        remember_base
    elif [ "$section" = go ] && [[ "$line" =~ $row6_re ]] && [[ "${BASH_REMATCH[2]}" == 全件* ]]; then
        prev_date="${BASH_REMATCH[1]}"
        prev_backend="${BASH_REMATCH[4]}"
        prev_frontend="${BASH_REMATCH[5]}"
        remember_base
    elif [ "$section" = mode ] && [[ "$line" =~ $row5_re ]] && [[ "${BASH_REMATCH[2]}" == 全件* ]]; then
        prev_date="${BASH_REMATCH[1]}"
        prev_backend="記録なし"
        prev_frontend="${BASH_REMATCH[4]}"
        remember_base
    fi
done <<<"$body"

# 見出しが無ければ、空行・見出し・表の頭を足してから行を足す。既存の本文は変えない。
{
    if [ "$has_heading" -eq 0 ]; then
        echo ""
        echo "$HEADING"
        echo ""
        echo "$TABLE_HEADER"
        echo "$TABLE_SEPARATOR"
    fi
    echo "$row"
} >"${WORKDIR}/append.md"
if ! ledger_append_body "$number" "${WORKDIR}/append.md"; then
    echo "::error::台帳のIssue #${number} に追記できませんでした。"
    exit 2
fi

missing=""
if [[ "$backend" == *"$UNAVAILABLE"* ]]; then
    missing="backend"
fi
if [[ "$frontend" == *"$UNAVAILABLE"* ]]; then
    missing="${missing:+${missing} }frontend"
fi
if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "missing=${missing:-none}" >>"$GITHUB_OUTPUT"
fi

if [ "$MUTATION_MODE" = "full-weekly" ]; then
    echo "月初のほかの週の定期実行のため、判定しません。"
    exit 0
fi

if [ -n "$missing" ]; then
    add_action "${missing/ / と } を測れませんでした"
fi
judge_drop "backend(gremlins)の test efficacy" "$backend" "$base_backend" "$base_backend_date"
judge_drop "backend(gremlins)の変異のカバー" "$(mutator_coverage "$backend")" "$base_mcover" "$base_mcover_date"
judge_drop "frontend(Stryker)のスコア" "$frontend" "$base_frontend" "$base_frontend_date"
if [[ "$coverage_summary" == *"$UNAVAILABLE"* || "$coverage_summary" == *読み取れず* ]]; then
    add_action "カバレッジか、その基準値を読めませんでした"
fi
if [ -z "$ACTIONS" ]; then
    echo "することが無いので、コメントしません。"
    exit 0
fi

if [ -n "$prev_date" ]; then
    prev_heading="前回(${prev_date})"
else
    prev_heading="前回"
    prev_backend="記録なし"
    prev_frontend="記録なし"
fi

# 1行目は説明の文にする(ledger_comment が1行目の頭にメンションを付けるため、
# 表から始めると表として表示されない)。
{
    echo "メトリクス台帳で、することが見つかりました(${today}、${MODE_LABEL})。Claude Code に次の文を送ってください。"
    echo ""
    echo '```text'
    echo "$ASK_TEXT"
    echo '```'
    echo ""
    echo "$ACTIONS"
    echo "| | 今回 | ${prev_heading} | 差 |"
    echo "|---|---|---|---|"
    echo "| backend(gremlins) | ${backend} | ${prev_backend} | $(format_diff "$backend" "$prev_backend") |"
    echo "| frontend(Stryker) | ${frontend} | ${prev_frontend} | $(format_diff "$frontend" "$prev_frontend") |"
    echo ""
    echo "差は、台帳の表にある、前の月初の定期の回か手動の回との比較です。backend は test efficacy で比べます。"
    echo ""
    echo "### カバレッジ"
    echo ""
    if [ "$coverage_available" -eq 1 ]; then
        cat "$COVERAGE_FILE"
    else
        echo "カバレッジ: ${UNAVAILABLE}(カバレッジの読み取りの結果がありません)"
    fi
    echo ""
    echo "実行: [実行](${RUN_URL})"
} >"${WORKDIR}/comment.md"
if ! ledger_comment "$number" "${WORKDIR}/comment.md"; then
    echo "::error::台帳のIssue #${number} にコメントできませんでした。"
    exit 2
fi
exit 0
