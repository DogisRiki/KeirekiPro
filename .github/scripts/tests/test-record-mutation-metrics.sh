#!/usr/bin/env bash
# =====================================================================
# record-mutation-metrics.sh の自動テスト(mutation-report CI から実行)
#
# gh をスタブし、スコアの計算・測定方式の記録・台帳のIssueの作成と追記・
# 判定の回の差とコメント・測れなかった側の出力・失敗時の終了コードを検証する。
#   0 = 追記した(することがあった回はコメントも済んだ) / 2 = 台帳に書けなかった
#
# gh のスタブは実APIの形のJSONを返し、--jq の指定は実 jq で評価する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 時刻は NOW_EPOCH で固定する。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/record-mutation-metrics.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
# KP_TEST_CASE に場合の名前(append mode full judge nocompare coverage weekly score unavailable missing create fail args gremlins)を
# 入れると、その場合だけを流す。空なら全部を流す

# 2026-01-10T00:00:00Z
NOW=1768003200
TITLE="メトリクス台帳: mutationスコア"
HEADING="## 記録(Java 版の削除後)"
NEW_HEADER="| 実行日(UTC) | 測定方式 | backend(gremlins) | frontend(Stryker) | 実行 |"
NEW_SEPARATOR="|---|---|---|---|---|"
# Go 版の列のある見出しと、6列の表の頭
GO_HEADING="## 記録(Go 版つき)"
GO_HEADER="| 実行日(UTC) | 測定方式 | backend(PIT) | backend Go 版(gremlins) | frontend(Stryker) | 実行 |"
GO_SEPARATOR="|---|---|---|---|---|---|"
# 測定方式つきの見出しと、5列の表の頭
MODE_HEADING="## 記録(測定方式つき)"
MODE_HEADER="| 実行日(UTC) | 測定方式 | backend(PIT) | frontend(Stryker) | 実行 |"
# reset の gremlins の報告(KILLED 17、LIVED 3、NOT COVERED 2、TIMED OUT 1、NOT VIABLE 1)の欄
GO="85.0%(17/20)、変異のカバー 90.9%(20/22)"

mkdir -p "$WORK/bin"

# gh のスタブ
#   api --paginate repos/…/issues?…  → $STUB_ISSUES を返す(STUB_LIST_FAIL で失敗)
#   api repos/…/issues/<N> --jq <式> → $STUB_ISSUE に式を適用する(STUB_GET_FAIL で失敗)
#   api -X POST …/assignees          → 所有者が付いた Issue を返す
#   issue create … --body-file <F>   → F を $WORK/created.md に写し、作ったIssueのURLを出す。
#                                      以後の本文の取得は F の中身を返す(STUB_CREATE_FAIL で失敗)
#   issue edit <N> … --body-file <F> → F を $WORK/edited.md に写し、N を記録する(STUB_EDIT_FAIL で失敗)
#   issue comment <N> … --body-file <F> → F を $WORK/commented.md に写す(STUB_COMMENT_FAIL で失敗)
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
body_file=""
jq_prog=""
prev=""
for a in "$@"; do
    [ "$prev" = "--body-file" ] && body_file="$a"
    [ "$prev" = "--jq" ] && jq_prog="$a"
    prev="$a"
done
case "$1 $2" in
"api --paginate")
    [ -n "${STUB_LIST_FAIL:-}" ] && exit 1
    cat "${STUB_ISSUES:?}"
    ;;
"api -X")
    printf '{"number":7,"assignees":[{"login":"owner"}]}'
    ;;
api\ repos/*)
    [ -n "${STUB_GET_FAIL:-}" ] && exit 1
    jq -r "$jq_prog" "${STUB_ISSUE:?}"
    ;;
"issue create")
    [ -n "${STUB_CREATE_FAIL:-}" ] && exit 1
    cp "$body_file" "${STUB_DIR:?}/created.md"
    jq -n --rawfile b "$body_file" '{number: 100, body: $b}' >"${STUB_ISSUE:?}"
    echo "https://github.com/owner/repo/issues/100"
    ;;
"issue edit")
    [ -n "${STUB_EDIT_FAIL:-}" ] && exit 1
    cp "$body_file" "${STUB_DIR:?}/edited.md"
    echo "$3" >"${STUB_DIR:?}/edited-number"
    ;;
"issue comment")
    [ -n "${STUB_COMMENT_FAIL:-}" ] && exit 1
    cp "$body_file" "${STUB_DIR:?}/commented.md"
    echo "$3" >"${STUB_DIR:?}/commented-number"
    ;;
*)
    echo "stub: unexpected call: $*" >&2
    exit 1
    ;;
esac
STUB
chmod +x "$WORK/bin/gh"

# 使い方: stryker <status をカンマ区切りで並べたもの>(2ファイルに分けて置く)
stryker() {
    jq -n --arg s "$1" '
        ($s | split(",")) as $all
        | ($all | length) as $n
        | {schemaVersion: "1", thresholds: {high: 80, low: 60},
           files: {
             "src/a.ts": {language: "typescript", source: "",
                          mutants: [$all[0:($n / 2 | floor)][] | {id: "x", mutatorName: "m", location: {}, status: .}]},
             "src/b.ts": {language: "typescript", source: "",
                          mutants: [$all[($n / 2 | floor):][] | {id: "y", mutatorName: "m", location: {}, status: .}]}
           }}' >"$WORK/mutation.json"
}

# 使い方: gremlins <KILLED数> <LIVED数> <NOT COVERED数> <TIMED OUT数> <NOT VIABLE数>
# gremlins v0.6.0 の --output の形(internal/report/internal/structure.go)で置く。
# 最上位の数と割合は、gremlins と同じ式で入れる(mutants_total は KILLED + LIVED + NOT VIABLE)
gremlins() {
    jq -nc --argjson k "$1" --argjson l "$2" --argjson n "$3" --argjson t "$4" --argjson v "$5" '
        def ms($c; $s): [range($c) | {type: "CONDITIONALS_NEGATION", status: $s, line: 1, column: 1}];
        {go_module: "github.com/owner/keirekipro",
         files: [{file_name: "internal/a/a.go",
                  mutations: (ms($k; "KILLED") + ms($l; "LIVED") + ms($n; "NOT COVERED") + ms($t; "TIMED OUT") + ms($v; "NOT VIABLE"))}],
         test_efficacy: (if $k > 0 then $k / ($k + $l) * 100 else 0 end),
         mutations_coverage: (if $k + $l > 0 then ($k + $l) / ($k + $l + $n) * 100 else 0 end),
         mutants_total: ($k + $l + $v), mutants_killed: $k, mutants_lived: $l,
         mutants_not_viable: $v, mutants_not_covered: $n,
         elapsed_time: 12.5, mutator_statistics: {conditionals_negation: ($k + $l + $n + $t + $v)}}' >"$WORK/gremlins.json"
}

# 使い方: issues <JSON配列>  /  issue_body <本文>
issues() { printf '%s' "$1" >"$WORK/issues.json"; }
issue_body() { jq -n --arg b "$1" '{number: 7, body: $b}' >"$WORK/issue.json"; }

# 測定方式の列が無い台帳(4列の表だけ)
LEDGER_BODY="説明

| 実行日(UTC) | backend(PIT) | frontend(Stryker) | 実行 |
|---|---|---|---|
| 2026-01-03 | 70.0%(7/10) | 取得できず | [実行](https://github.com/owner/repo/actions/runs/1) |"

# 4列の表と、測定方式つきの5列の表を持つ台帳。古い4列の表の行(2025-12-27)は
# 全件の比較に使わない。2026-01-03 は全件、2026-01-08 は差分(値を大きく変えてあり、比較に使うと差が変わる)
LEDGER_WITH_MODE="説明

| 実行日(UTC) | backend(PIT) | frontend(Stryker) | 実行 |
|---|---|---|---|
| 2025-12-27 | 10.0%(1/10) | 10.0%(1/10) | [実行](https://github.com/owner/repo/actions/runs/1) |

${MODE_HEADING}

${MODE_HEADER}
|---|---|---|---|---|
| 2026-01-03 | 全件(月初の定期) | 68.0%(68/100) | 82.5%(33/40) | [実行](https://github.com/owner/repo/actions/runs/2) |
| 2026-01-08 | 差分 | 99.0%(99/100) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/3) |"

# Go 版の列のある6列の表を持つ台帳。5列の表の全件の行(2026-01-03)より後に、
# 6列の表の全件の行(2026-01-04)と差分の行(2026-01-05)がある。6列の表の PIT の列(68.0%)は
# Go 版の列(80.0%)と値を変えてあり、PIT の列を backend の前回として読むと差が変わる
LEDGER_WITH_GO="${LEDGER_WITH_MODE}

${GO_HEADING}

${GO_HEADER}
${GO_SEPARATOR}
| 2026-01-04 | 全件(手動) | 68.0%(68/100) | 80.0%(16/20)、変異のカバー 100.0%(20/20) | 82.5%(33/40) | [実行](https://github.com/owner/repo/actions/runs/4) |
| 2026-01-05 | 差分 | 99.0%(99/100) | 99.0%(99/100)、変異のカバー 99.0%(100/101) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/5) |"

# HEADING の5列の表を持つ台帳。6列の表の全件の行(2026-01-04)より後に、
# 5列の表の全件の行(2026-01-07)と差分の行(2026-01-09)がある
LEDGER_WITH_NEW="${LEDGER_WITH_GO}

${HEADING}

${NEW_HEADER}
${NEW_SEPARATOR}
| 2026-01-07 | 全件(手動) | 80.0%(16/20)、変異のカバー 100.0%(20/20) | 82.5%(33/40) | [実行](https://github.com/owner/repo/actions/runs/6) |
| 2026-01-09 | 差分 | 99.0%(99/100)、変異のカバー 99.0%(100/101) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/7) |"

# HEADING の表に差分の行しか無い台帳
LEDGER_NEW_INCREMENTAL_ONLY="説明

| 実行日(UTC) | backend(PIT) | frontend(Stryker) | 実行 |
|---|---|---|---|
| 2026-01-03 | 50.0%(5/10) | 50.0%(5/10) | [実行](https://github.com/owner/repo/actions/runs/1) |

${HEADING}

${NEW_HEADER}
${NEW_SEPARATOR}
| 2026-01-08 | 差分 | 60.0%(6/10)、変異のカバー 60.0%(6/10) | 60.0%(6/10) | [実行](https://github.com/owner/repo/actions/runs/3) |"

reset() {
    gremlins 17 3 2 1 1
    stryker "Killed,Killed,Killed,Survived,Timeout,CompileError,Ignored,RuntimeError"
    issues "[{\"number\": 3, \"title\": \"別のIssue\"}, {\"number\": 7, \"title\": \"${TITLE}\"}]"
    issue_body "$LEDGER_BODY"
    rm -f "$WORK/coverage.md"
    MODE="full-weekly"
    COVERAGE=""
    unset STUB_LIST_FAIL STUB_GET_FAIL STUB_CREATE_FAIL STUB_EDIT_FAIL STUB_COMMENT_FAIL
}

# 使い方: run [strykerのパス] [gremlinsのパス]
# 測定方式は MODE、カバレッジのファイルは COVERAGE(空なら渡さない)で指定する
run() {
    : >"$WORK/calls.log"
    : >"$WORK/output"
    rm -f "$WORK/created.md" "$WORK/edited.md" "$WORK/edited-number" "$WORK/commented.md" "$WORK/commented-number"
    local -a cov=()
    if [ -n "$COVERAGE" ]; then
        cov=(COVERAGE_FILE="$COVERAGE")
    fi
    env PATH="$WORK/bin:$PATH" \
        STUB_CALLS="$WORK/calls.log" STUB_DIR="$WORK" \
        STUB_ISSUES="$WORK/issues.json" STUB_ISSUE="$WORK/issue.json" \
        GITHUB_REPOSITORY="owner/repo" GITHUB_REPOSITORY_OWNER="owner" GITHUB_RUN_ID="99" \
        GITHUB_OUTPUT="$WORK/output" GH_TOKEN="dummy" NOW_EPOCH="$NOW" MUTATION_MODE="$MODE" "${cov[@]}" \
        bash "$SCRIPT" "${1-$WORK/mutation.json}" "${2-$WORK/gremlins.json}" >"$WORK/out.log" 2>&1
}

check() {
    local want="$1" name="$2" got
    shift 2
    run "$@"
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        sed 's/^/    | /' "$WORK/out.log"
        FAILED=1
    fi
}

check_file_has() {
    if [ -f "$WORK/$1" ] && grep -qF -- "$2" "$WORK/$1"; then
        echo "PASS: $3"
    else
        echo "FAIL: $3 ($1 に '$2' が無い)"
        FAILED=1
    fi
}

check_file_lacks() {
    if [ -f "$WORK/$1" ] && ! grep -qF -- "$2" "$WORK/$1"; then
        echo "PASS: $3"
    else
        echo "FAIL: $3 ($1 が無いか、'$2' を含む)"
        FAILED=1
    fi
}

check_no_file() {
    if [ ! -e "$WORK/$1" ]; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 ($1 が作られた)"
        FAILED=1
    fi
}

# 使い方: check_count <ファイル> <固定文字列の行> <期待する行数> <説明>
check_count() {
    local got=0
    if [ -f "$WORK/$1" ]; then
        got=$(grep -cxF -- "$2" "$WORK/$1")
    fi
    if [ "$got" -eq "$3" ]; then
        echo "PASS: $4"
    else
        echo "FAIL: $4 ('$2' が $got 行。期待は $3 行)"
        FAILED=1
    fi
}

# 使い方: check_prefix <ファイル> <本文> <説明>
# ファイルの先頭が、本文(末尾に改行1つ)とバイト単位で一致すること
check_prefix() {
    local want="$WORK/prefix-want" n
    printf '%s\n' "$2" >"$want"
    n=$(wc -c <"$want" | tr -d ' ')
    if [ -f "$WORK/$1" ] && head -c "$n" "$WORK/$1" | cmp -s - "$want"; then
        echo "PASS: $3"
    else
        echo "FAIL: $3 ($1 の先頭が元の本文と一致しない)"
        FAILED=1
    fi
}

check_last_line() {
    local got=""
    if [ -f "$WORK/$1" ]; then
        got=$(tail -n 1 "$WORK/$1")
    fi
    if [ "$got" = "$2" ]; then
        echo "PASS: $3"
    else
        echo "FAIL: $3 (最後の行: '$got')"
        FAILED=1
    fi
}

ROW_DATE="| 2026-01-10 | 全件(毎週の定期) |"
RUN_LINK="[実行](https://github.com/owner/repo/actions/runs/99)"
NO_COVERAGE="${RUN_LINK}、カバレッジ: 取得できず"

# 使い方: good_coverage
# collect-coverage.sh の出力の形で、読めたカバレッジを置く
good_coverage() {
    cat >"$WORK/coverage.md" <<'MD'
frontend: [CI の実行](https://github.com/owner/repo/actions/runs/50)

| 種別 | 実測 | 基準値 |
|---|---|---|
| statements | 96.6% | 79% |
| branches | 90.1% | 75% |

backend: [CI の実行](https://github.com/owner/repo/actions/runs/51)

| 種別 | 実測 | 基準値 |
|---|---|---|
| 全体 | 88.0% | 80.0% |
MD
    COVERAGE="$WORK/coverage.md"
}
COVERAGE_SUMMARY="frontend statements 96.6%(基準値 79%) / branches 90.1%(基準値 75%)、backend 全体 88.0%(基準値 80.0%)"

if want append; then
echo "--- 既存の台帳への追記 ---"
reset
check 0 "台帳があれば追記して0を返す"
check_file_has edited.md "$ROW_DATE ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "両方のスコアと実行へのリンクが1行で追記される"
check_file_has edited.md "| 2026-01-03 | 70.0%(7/10) |" "既存の行を残す"
check_file_has edited-number "7" "タイトルが完全一致するIssueに追記する"
check_no_file created.md "台帳があれば新しく作らない"
if [ "$(grep -c '^| 20' "$WORK/edited.md")" -eq 2 ]; then
    echo "PASS: 追記は1行だけ"
else
    echo "FAIL: 追記は1行だけ"
    FAILED=1
fi

fi
if want mode; then
echo "--- 測定方式の記録 ---"
reset
check 0 "新しい見出しが無い本文にも追記して0を返す"
check_prefix edited.md "$LEDGER_BODY" "既存の4列の表はバイト単位で変わらない"
check_count edited.md "$HEADING" 1 "新しい見出しを1つ足す"
check_count edited.md "$NEW_HEADER" 1 "Java 版を消したあとの表の頭を1つ足す"
check_count edited.md "$NEW_SEPARATOR" 1 "Java 版を消したあとの表の区切りを1つ足す"
if [ -f "$WORK/edited.md" ] &&
    [ "$(grep -nxF -- "$HEADING" "$WORK/edited.md" | cut -d: -f1)" -lt "$(grep -nxF -- "$NEW_HEADER" "$WORK/edited.md" | cut -d: -f1)" ] 2>/dev/null; then
    echo "PASS: 見出しの下に表の頭を置く"
else
    echo "FAIL: 見出しの下に表の頭を置く"
    FAILED=1
fi
check_last_line edited.md "| 2026-01-10 | 全件(毎週の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "行は新しい表の末尾に入る"

reset
issue_body "$LEDGER_WITH_MODE"
check 0 "Go 版の列ができる前の5列の表だけの本文にも追記して0を返す"
check_prefix edited.md "$LEDGER_WITH_MODE" "既存の5列の表はバイト単位で変わらない"
check_count edited.md "$MODE_HEADING" 1 "測定方式つきの表の見出しを残す"
check_count edited.md "$MODE_HEADER" 1 "測定方式つきの表の頭を残す"
check_count edited.md "$HEADING" 1 "Java 版を消したあとの表の見出しを1つ足す"
check_count edited.md "$NEW_HEADER" 1 "Java 版を消したあとの表の頭を足す"
if [ -f "$WORK/edited.md" ] &&
    [ "$(grep -nxF -- "$MODE_HEADING" "$WORK/edited.md" | cut -d: -f1)" -lt "$(grep -nxF -- "$HEADING" "$WORK/edited.md" | cut -d: -f1)" ] 2>/dev/null; then
    echo "PASS: Java 版を消したあとの表は測定方式つきの表より後ろに置く"
else
    echo "FAIL: Java 版を消したあとの表は測定方式つきの表より後ろに置く"
    FAILED=1
fi
check_last_line edited.md "| 2026-01-10 | 全件(毎週の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "行は Java 版を消したあとの表の末尾に入る"

reset
issue_body "$LEDGER_WITH_GO"
check 0 "Java 版を消す前の6列の表がある本文にも追記して0を返す"
check_prefix edited.md "$LEDGER_WITH_GO" "既存の6列の表はバイト単位で変わらない"
check_count edited.md "$GO_HEADING" 1 "6列の表の見出しを残す"
check_count edited.md "$GO_HEADER" 1 "6列の表の頭を残す"
check_count edited.md "$HEADING" 1 "Java 版を消したあとの表の見出しを1つ足す"
check_count edited.md "$NEW_HEADER" 1 "Java 版を消したあとの表の頭を足す"
if [ -f "$WORK/edited.md" ] &&
    [ "$(grep -nxF -- "$GO_HEADING" "$WORK/edited.md" | cut -d: -f1)" -lt "$(grep -nxF -- "$HEADING" "$WORK/edited.md" | cut -d: -f1)" ] 2>/dev/null; then
    echo "PASS: Java 版を消したあとの表は6列の表より後ろに置く"
else
    echo "FAIL: Java 版を消したあとの表は6列の表より後ろに置く"
    FAILED=1
fi
check_last_line edited.md "| 2026-01-10 | 全件(毎週の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "行は6列の表ではなく、Java 版を消したあとの表の末尾に入る"

reset
issue_body "$LEDGER_WITH_NEW"
check 0 "新しい見出しがある本文に追記して0を返す"
check_prefix edited.md "$LEDGER_WITH_NEW" "既存の本文は変わらない"
check_count edited.md "$HEADING" 1 "見出しを重ねて足さない"
check_count edited.md "$NEW_HEADER" 1 "表の頭を重ねて足さない"
check_last_line edited.md "| 2026-01-10 | 全件(毎週の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "新しい表の末尾に1行足す"
if [ "$(grep -c '^| 20' "$WORK/edited.md")" -eq 8 ]; then
    echo "PASS: 新しい表への追記も1行だけ"
else
    echo "FAIL: 新しい表への追記も1行だけ"
    FAILED=1
fi

# 使い方: check_mode <MUTATION_MODE> <測定方式の列の値>
check_mode() {
    reset
    issue_body "$LEDGER_WITH_NEW"
    MODE="$1"
    check 0 "${1} を記録して0を返す"
    check_last_line edited.md "| 2026-01-10 | ${2} | ${GO} | 80.0%(4/5) | ${3} |" "${1} は測定方式の列に「${2}」と書く"
}
check_mode full-scheduled "全件(月初の定期)" "$NO_COVERAGE"
check_mode full-manual "全件(手動)" "$NO_COVERAGE"
check_mode full-weekly "全件(毎週の定期)" "$RUN_LINK"

fi
if want full; then
echo "--- 全件の回の差とコメント ---"
reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
check 0 "全件の回は記録とコメントをして0を返す"
check_file_has commented-number "7" "台帳のIssueにコメントする"
check_file_has commented.md "前回(2026-01-07)" "比較する前回は直前の全件の行(差分の行と古い表の行は使わない)"
check_file_has commented.md "| backend(gremlins) | ${GO} | 80.0%(16/20)、変異のカバー 100.0%(20/20) | +5.0ポイント |" "backend の差は test efficacy で比べる(符号つき、小数第1位)"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 82.5%(33/40) | -2.5ポイント |" "frontend の差は下がれば負の符号"
check_file_lacks commented.md "backend(PIT)" "Java 版(PIT)の行を書かない"
check_file_has commented.md "2026-01-10、全件(月初の定期)" "どの回の知らせかを書く(月初の定期)"
check_file_has commented.md "$RUN_LINK" "実行へのリンクを書く"
if [ -f "$WORK/commented.md" ] && grep -q '^@owner [^|[:space:]]' < <(head -n 1 "$WORK/commented.md"); then
    echo "PASS: 1行目は所有者へのメンションと説明の文(表から始めない)"
else
    echo "FAIL: 1行目は所有者へのメンションと説明の文(表から始めない)"
    FAILED=1
fi
if grep -q 'assignees' "$WORK/calls.log"; then
    echo "PASS: 所有者を担当者に割り当てる"
else
    echo "FAIL: 所有者を担当者に割り当てる"
    FAILED=1
fi
if [ "$(grep -n 'issue edit' "$WORK/calls.log" | cut -d: -f1)" -lt "$(grep -n 'issue comment' "$WORK/calls.log" | cut -d: -f1)" ] 2>/dev/null; then
    echo "PASS: 台帳への記録の後にコメントする"
else
    echo "FAIL: 台帳への記録の後にコメントする"
    FAILED=1
fi

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-manual"
check 0 "手動の全件も判定して0を返す"
check_file_has commented.md "2026-01-10、全件(手動)" "どの回の知らせかを書く(手動)"

reset
issue_body "${LEDGER_WITH_NEW}
| 2026-01-09 | 全件(毎週の定期) | 99.0%(99/100)、変異のカバー 99.0%(100/101) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/8) |"
MODE="full-scheduled"
check 0 "月初の回のあとに、毎週の回の行がある台帳"
check_file_has commented.md "前回(2026-01-07)" "毎週の回の行は飛ばし、前の判定の回の行と比べる"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 82.5%(33/40) | -2.5ポイント |" "差も前の判定の回の行から出す"

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
gremlins 16 4 0 0 0
stryker "Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Killed,Survived,Survived,Survived,Survived,Survived,Survived,Survived"
check 0 "スコアが変わらない全件の回"
check_file_has commented.md "| backend(gremlins) | 80.0%(16/20)、変異のカバー 100.0%(20/20) | 80.0%(16/20)、変異のカバー 100.0%(20/20) | ±0.0ポイント |" "差が0のときは ±0.0"
check_file_has commented.md "| frontend(Stryker) | 82.5%(33/40) | 82.5%(33/40) | ±0.0ポイント |" "frontend も差が0なら ±0.0"

reset
issue_body "$LEDGER_WITH_GO"
MODE="full-scheduled"
check 0 "Java 版を消したあとの表が無く、6列の表に全件の行がある台帳の全件の回"
check_file_has commented.md "前回(2026-01-04)" "6列の表の全件の行も直前の全件の行として読む"
check_file_has commented.md "| backend(gremlins) | ${GO} | 80.0%(16/20)、変異のカバー 100.0%(20/20) | +5.0ポイント |" "6列の表の行は Go 版の列を backend の前回として読む(PIT の列は読まない)"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 82.5%(33/40) | -2.5ポイント |" "6列の表の行と frontend の差を出す"

reset
issue_body "${LEDGER_WITH_GO}

${HEADING}

${NEW_HEADER}
${NEW_SEPARATOR}
| 2026-01-09 | 差分 | 99.0%(99/100)、変異のカバー 99.0%(100/101) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/7) |"
MODE="full-manual"
check 0 "Java 版を消したあとの表に差分の行しか無く、6列の表に全件の行がある台帳の全件の回"
check_file_has commented.md "前回(2026-01-04)" "Java 版を消したあとの表の差分の行は使わず、6列の表の全件の行と比べる"
check_file_has commented.md "| backend(gremlins) | ${GO} | 80.0%(16/20)、変異のカバー 100.0%(20/20) | +5.0ポイント |" "6列の表の Go 版の列と比べる"

reset
issue_body "$LEDGER_WITH_MODE"
MODE="full-scheduled"
check 0 "Go 版の列ができる前の5列の表だけの台帳の全件の回"
check_file_has commented.md "前回(2026-01-03)" "測定方式つきの表の全件の行も直前の全件の行として読む"
check_file_has commented.md "| backend(gremlins) | ${GO} | 記録なし | 比較対象なし |" "測定方式つきの表の行には gremlins の記録が無い(PIT の列は読まない)"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 82.5%(33/40) | -2.5ポイント |" "測定方式つきの表の行と frontend の差を出す"

reset
issue_body "${LEDGER_WITH_MODE}

${GO_HEADING}

${GO_HEADER}
${GO_SEPARATOR}
| 2026-01-09 | 差分 | 99.0%(99/100) | 99.0%(99/100)、変異のカバー 99.0%(100/101) | 99.0%(99/100) | [実行](https://github.com/owner/repo/actions/runs/5) |"
MODE="full-manual"
check 0 "6列の表に差分の行しか無く、5列の表に全件の行がある台帳の全件の回"
check_file_has commented.md "前回(2026-01-03)" "6列の表の差分の行は使わず、測定方式つきの表の全件の行と比べる"
check_file_has commented.md "| backend(gremlins) | ${GO} | 記録なし | 比較対象なし |" "差分の行の Go 版は比べない"

fi
if want judge; then
echo "--- することがあるかの判定 ---"
# 使い方: check_quiet <場合の説明>  /  check_actions <場合の説明> <することの行...>
check_quiet() {
    check 0 "$1"
    check_no_file commented.md "$1: コメントしない"
    if grep -q 'issue comment\|assignees' "$WORK/calls.log"; then
        echo "FAIL: $1: 担当者の割り当ても呼ばない"
        FAILED=1
    else
        echo "PASS: $1: 担当者の割り当ても呼ばない"
    fi
}
check_actions() {
    local name="$1" want got
    shift
    check 0 "$name"
    want=$(printf -- '- %s\n' "$@")
    got=$(grep '^- ' "$WORK/commented.md" 2>/dev/null)
    if [ "$got" = "$want" ]; then
        echo "PASS: $name: することの行"
    else
        echo "FAIL: $name: することの行(実際: ${got})"
        FAILED=1
    fi
}
# 使い方: judge_case <前の行を足した本文>  カバレッジを読めた月初の回にする
judge_case() {
    reset
    issue_body "$1"
    MODE="full-scheduled"
    good_coverage
}
now_row() { printf '| %s | %s | %s | %s | [実行](https://github.com/owner/repo/actions/runs/8) |' "$@"; }

judge_case "$LEDGER_WITH_GO"
check_actions "変異のカバーだけが3.0ポイント以上下がった" \
    "backend(gremlins)の変異のカバーが、2026-01-04 の 100.0% から 90.9% に下がりました"
check_file_has commented.md "/audit メトリクス台帳の知らせを片付けて" "Claude に送る文を書く"
check_file_has commented.md "| statements | 96.6% | 79% |" "カバレッジの Markdown をコメントに入れる"
check_last_line edited.md "| 2026-01-10 | 全件(月初の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK}、カバレッジ: ${COVERAGE_SUMMARY} |" "カバレッジを1行にまとめて台帳に残す"

base="$LEDGER_WITH_NEW
"
judge_case "${base}$(now_row 2026-01-09 '全件(手動)' '87.9%(1/1)、変異のカバー 93.8%(1/1)' '82.9%(1/1)')"
check_quiet "どれも2.9ポイントだけ下がった"
judge_case "${base}$(now_row 2026-01-09 '全件(手動)' '88.0%(1/1)、変異のカバー 93.9%(1/1)' '83.0%(1/1)')"
check_actions "どれも3.0ポイント下がった" \
    "backend(gremlins)の test efficacyが、2026-01-09 の 88.0% から 85.0% に下がりました" \
    "backend(gremlins)の変異のカバーが、2026-01-09 の 93.9% から 90.9% に下がりました" \
    "frontend(Stryker)のスコアが、2026-01-09 の 83.0% から 80.0% に下がりました"
judge_case "${base}$(now_row 2026-01-09 '全件(手動)' '50.0%(1/1)、変異のカバー 50.0%(1/1)' '50.0%(1/1)')"
check_quiet "どれも上がった"
judge_case "${base}$(now_row 2026-01-08 '全件(手動)' '85.0%(1/1)、変異のカバー 90.9%(1/1)' '90.0%(1/1)')
$(now_row 2026-01-09 '全件(月初の定期)' '85.0%(1/1)、変異のカバー 90.9%(1/1)' '取得できず')"
check_actions "前の判定の回が測れなかったときは、その前に測れた回と比べる" \
    "frontend(Stryker)のスコアが、2026-01-08 の 90.0% から 80.0% に下がりました"
judge_case "${base}$(now_row 2026-01-08 '全件(手動)' '85.0%(1/1)、変異のカバー 90.9%(1/1)' '90.0%(1/1)')
| 2026-01-10 | 全件(月初の定期) | ${GO} | 80.0%(4/5) | ${RUN_LINK}、カバレッジ: ${COVERAGE_SUMMARY} |"
check_actions "コメントに失敗した実行を流し直したときは、同じ実行の行と比べない" \
    "frontend(Stryker)のスコアが、2026-01-08 の 90.0% から 80.0% に下がりました"
judge_case "$LEDGER_BODY"
check_quiet "比べる回が無い台帳"

same="${base}$(now_row 2026-01-09 '全件(手動)' "$GO" '80.0%(4/5)')"
judge_case "$same"
check_quiet "前の回と変わらない"
judge_case "$same"
COVERAGE=""
check_actions "カバレッジを読めなかった" "カバレッジか、その基準値を読めませんでした"
judge_case "$same"
sed -i 's/| 79% |/| 読み取れず |/' "$WORK/coverage.md"
check_actions "カバレッジの基準値を読めなかった" "カバレッジか、その基準値を読めませんでした"
judge_case "$same"
rm -f "$WORK/mutation.json" "$WORK/gremlins.json"
check_actions "両方を測れなかった" "backend と frontend を測れませんでした"

fi
if want nocompare; then
echo "--- 比較対象なし ---"
reset
MODE="full-scheduled"
check 0 "新しい表が無い台帳の全件の回"
check_file_has commented.md "| backend(gremlins) | ${GO} | 記録なし | 比較対象なし |" "直前の全件の行が無ければ backend は比較対象なし(古い表の行は使わない)"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 記録なし | 比較対象なし |" "直前の全件の行が無ければ frontend は比較対象なし"

reset
issue_body "$LEDGER_NEW_INCREMENTAL_ONLY"
MODE="full-manual"
check 0 "新しい表に差分の行しか無い台帳の全件の回"
check_file_has commented.md "| backend(gremlins) | ${GO} | 記録なし | 比較対象なし |" "差分の行は比較に使わない"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 記録なし | 比較対象なし |" "差分の行の frontend も比較に使わない"

reset
issue_body "$(printf '%s\n%s' "$LEDGER_WITH_NEW" "| 2026-01-09 | 全件(手動) | 取得できず、変異のカバー 0.0%(0/4) | 75.0%(3/4) | [実行](https://github.com/owner/repo/actions/runs/8) |")"
MODE="full-scheduled"
check 0 "直前の全件の行の一部が取得できずの全件の回"
check_file_has commented.md "前回(2026-01-09)" "直前の全件の行は最後のもの"
check_file_has commented.md "| backend(gremlins) | ${GO} | 取得できず、変異のカバー 0.0%(0/4) | 比較対象なし |" "前回の test efficacy が取得できずなら backend は比較対象なし"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 75.0%(3/4) | +5.0ポイント |" "もう片方は差を出す"

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
check 0 "今回の一部が取得できずの全件の回" "$WORK/mutation.json" "$WORK/missing-go.json"
check_file_has commented.md "| backend(gremlins) | 取得できず | 80.0%(16/20)、変異のカバー 100.0%(20/20) | 比較対象なし |" "今回が取得できずの側は比較対象なし"
check_file_has commented.md "| frontend(Stryker) | 80.0%(4/5) | 82.5%(33/40) | -2.5ポイント |" "もう片方の報告は続ける"

fi
if want coverage; then
echo "--- カバレッジ ---"
reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
good_coverage
check 0 "カバレッジのファイルを渡した全件の回"
check_file_has commented.md "| statements | 96.6% | 79% |" "カバレッジの Markdown をそのままコメントに入れる"
check_file_lacks commented.md "カバレッジ: 取得できず" "カバレッジがあるときは取得できずと書かない"

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
check 0 "カバレッジのファイルを渡さない全件の回"
check_file_has commented.md "カバレッジ: 取得できず" "COVERAGE_FILE が無ければ取得できず"

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
COVERAGE="$WORK/missing-coverage.md"
check 0 "カバレッジのファイルが存在しない全件の回"
check_file_has commented.md "カバレッジ: 取得できず" "ファイルが無ければ取得できず"

reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
printf '\n  \n' >"$WORK/coverage.md"
COVERAGE="$WORK/coverage.md"
check 0 "カバレッジのファイルが空の全件の回"
check_file_has commented.md "カバレッジ: 取得できず" "空のファイルは取得できず"

fi
if want weekly; then
echo "--- 月初のほかの週の定期の回 ---"
reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-weekly"
printf 'カバレッジ\n' >"$WORK/coverage.md"
COVERAGE="$WORK/coverage.md"
check 0 "毎週の回は記録だけして0を返す"
check_no_file commented.md "毎週の回はコメントしない"
if grep -q 'issue comment\|assignees' "$WORK/calls.log"; then
    echo "FAIL: 毎週の回はコメントも担当者の割り当ても呼ばない"
    FAILED=1
else
    echo "PASS: 毎週の回はコメントも担当者の割り当ても呼ばない"
fi

fi
if want score; then
echo "--- スコアの計算 ---"
reset
stryker "Killed,Timeout,Survived,NoCoverage,CompileError,RuntimeError,Ignored,Killed"
check 0 "Stryker は CompileError / RuntimeError / Ignored を分母から除く"
check_file_has edited.md "60.0%(3/5)" "Strykerのスコアは (Killed+Timeout)/(Killed+Timeout+Survived+NoCoverage)"

reset
stryker "Killed,Killed,Survived"
check 0 "小数第1位で四捨五入する"
check_file_has edited.md "66.7%(2/3)" "2/3 は 66.7%"

fi
if want unavailable; then
echo "--- 取得できない側 ---"
reset
check 0 "Strykerのレポートが無くても追記して0を返す" "$WORK/missing.json" "$WORK/gremlins.json"
check_file_has edited.md "$ROW_DATE ${GO} | 取得できず |" "無い側は「取得できず」と記録する"

reset
check 0 "2つとも無くても1行記録して0を返す" "$WORK/missing.json" "$WORK/missing-go.json"
check_file_has edited.md "$ROW_DATE 取得できず | 取得できず | ${RUN_LINK} |" "止まったことが台帳に残る"

reset
printf 'not json' >"$WORK/mutation.json"
check 0 "StrykerのJSONを解釈できなければ「取得できず」とする"
check_file_has edited.md "| 取得できず | ${RUN_LINK}" "解釈できない側は「取得できず」"

fi
if want missing; then
echo "--- 測れなかった側の出力 ---"
reset
check 0 "両方測れた"
check_count output "missing=none" 1 "両方測れたら none"

reset
check 0 "backend だけ測れない" "$WORK/mutation.json" "$WORK/missing-go.json"
check_count output "missing=backend" 1 "backend だけ測れなければ backend"

reset
check 0 "frontend だけ測れない" "$WORK/missing.json" "$WORK/gremlins.json"
check_count output "missing=frontend" 1 "frontend だけ測れなければ frontend"

reset
check 0 "両方測れない" "$WORK/missing.json" "$WORK/missing-go.json"
check_count output "missing=backend frontend" 1 "両方測れなければ backend frontend"

reset
gremlins 0 0 4 0 0
check 0 "test efficacy だけ測れない"
check_count output "missing=backend" 1 "欄の一部が「取得できず」でも、測れなかった側に数える"

reset
MODE="full-scheduled"
check 0 "全件の回で backend だけ測れない" "$WORK/mutation.json" "$WORK/missing-go.json"
check_count output "missing=backend" 1 "全件の回も出力する"
check_file_has commented.md "| backend(gremlins) | 取得できず |" "測れなくても全件の回のコメントは送る"

reset
export STUB_EDIT_FAIL=1
check 2 "台帳に書けない"
check_file_lacks output "missing=" "台帳に書けなければ出力しない"

fi
if want gremlins; then
echo "--- backend(gremlins)の報告 ---"
reset
check 0 "gremlins の報告から割合を読む"
check_file_has edited.md "$ROW_DATE 85.0%(17/20)、変異のカバー 90.9%(20/22) | 80.0%(4/5) | ${RUN_LINK} |" "test efficacy は KILLED/(KILLED+LIVED)、変異のカバーは (KILLED+LIVED)/(KILLED+LIVED+NOT COVERED)。TIMED OUT と NOT VIABLE は数えない"

reset
gremlins 2 1 0 0 0
check 0 "gremlins も小数第1位で四捨五入する"
check_file_has edited.md "| 66.7%(2/3)、変異のカバー 100.0%(3/3) |" "2/3 は 66.7%"

reset
gremlins 0 0 4 0 0
check 0 "テストが通る変異が無くても変異のカバーは記録する"
check_file_has edited.md "$ROW_DATE 取得できず、変異のカバー 0.0%(0/4) | 80.0%(4/5) |" "test efficacy の分母が0なら、test efficacy だけを取得できずにする"

reset
gremlins 0 0 0 3 2
check 0 "数える変異が0件なら backend は「取得できず」とする(0除算しない)"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "0件は「取得できず」"

reset
check 0 "gremlins の報告が無くても追記して0を返す" "$WORK/mutation.json" "$WORK/missing-go.json"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "無い側は「取得できず」と記録する"

reset
printf 'not json' >"$WORK/gremlins.json"
check 0 "gremlins の JSON を解釈できなければ「取得できず」とする"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "解釈できない側は「取得できず」"

reset
jq -n '{mutants_killed: 17, mutants_lived: 3}' >"$WORK/gremlins.json"
check 0 "gremlins の数が欠けていれば「取得できず」とする"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "NOT COVERED の数が無ければ「取得できず」"

reset
jq -n '{mutants_killed: "17", mutants_lived: 3, mutants_not_covered: 2}' >"$WORK/gremlins.json"
check 0 "gremlins の数が数でなければ「取得できず」とする"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "文字列の数は読まない"

reset
jq -n '{mutants_killed: 1.5, mutants_lived: -1, mutants_not_covered: 2}' >"$WORK/gremlins.json"
check 0 "gremlins の数が0以上の整数でなければ「取得できず」とする"
check_file_has edited.md "$ROW_DATE 取得できず | 80.0%(4/5) |" "小数と負の数は読まない"

fi
if want create; then
echo "--- 台帳の新規作成 ---"
reset
issues '[{"number": 3, "title": "メトリクス台帳: mutationスコア(旧)"}]'
check 0 "タイトルが完全一致するIssueが無ければ作成して0を返す"
check_count created.md "$HEADING" 1 "新しい台帳は最初から新しい見出しを持つ"
check_count created.md "$NEW_HEADER" 1 "新しい台帳は最初から5列の表の頭を持つ"
check_file_lacks created.md "| 実行日(UTC) | backend(PIT) | frontend(Stryker) | 実行 |" "新しい台帳に4列の表を作らない"
check_file_lacks created.md "$MODE_HEADING" "新しい台帳に測定方式つきの表の見出しを作らない"
check_file_lacks created.md "$GO_HEADING" "新しい台帳に Go 版つきの表の見出しを作らない"
check_file_has edited-number "100" "作成したIssueの番号に追記する"
check_count edited.md "$HEADING" 1 "作成した台帳に見出しを重ねて足さない"
check_last_line edited.md "$ROW_DATE ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "最初の行を書く"
if grep -qF -- "--title ${TITLE}" "$WORK/calls.log"; then
    echo "PASS: 固定タイトルで作成する"
else
    echo "FAIL: 固定タイトルで作成する"
    FAILED=1
fi
if grep -q -- '--label' < <(grep 'issue create' "$WORK/calls.log"); then
    echo "FAIL: mutation の台帳にはラベルを付けない"
    FAILED=1
else
    echo "PASS: mutation の台帳にはラベルを付けない"
fi

reset
issues "[{\"number\": 5, \"title\": \"${TITLE}\", \"pull_request\": {}}]"
check 0 "同じタイトルのPRは台帳として扱わない"
check_file_has created.md "$HEADING" "PRしか無ければ新しく作る"
check_last_line edited.md "$ROW_DATE ${GO} | 80.0%(4/5) | ${RUN_LINK} |" "作った台帳に行を書く"

fi
if want fail; then
echo "--- 台帳に書けない ---"
reset
export STUB_LIST_FAIL=1
check 2 "Issue一覧を取得できなければ2を返す"
reset
printf 'not json' >"$WORK/issues.json"
check 2 "Issue一覧を解釈できなければ2を返す"
reset
export STUB_GET_FAIL=1
check 2 "台帳の本文を取得できなければ2を返す"
check_no_file edited.md "本文を取得できなければ台帳を書き換えない"
reset
export STUB_EDIT_FAIL=1
check 2 "追記に失敗したら2を返す"
reset
issues '[]'
export STUB_CREATE_FAIL=1
check 2 "作成に失敗したら2を返す"
reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
export STUB_COMMENT_FAIL=1
check 2 "全件の回のコメントに失敗したら2を返す"
check_file_has edited.md "| 2026-01-10 | 全件(月初の定期) |" "コメントに失敗しても記録は残る"
reset
issue_body "$LEDGER_WITH_NEW"
MODE="full-scheduled"
export STUB_EDIT_FAIL=1
check 2 "全件の回で追記に失敗したら2を返す"
check_no_file commented.md "記録できなかった回はコメントしない"

fi
if want args; then
echo "--- 引数と環境変数 ---"
reset
rm -f "$WORK/created.md" "$WORK/edited.md"
: >"$WORK/calls.log"
# 使い方: check_args <説明> <コマンド...>
# gh の呼び出しの記録は消さずに積み重ね、最後にどの場合も呼ばなかったことを確かめる
check_args() {
    local name="$1" got
    shift
    PATH="$WORK/bin:$PATH" STUB_CALLS="$WORK/calls.log" "$@" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq 2 ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit 2, got $got)"
        FAILED=1
    fi
}
check_args "引数が足りなければ2を返す" env GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=full-weekly bash "$SCRIPT" "$WORK/mutation.json"
check_args "GH_TOKEN が無ければ2を返す" env -u GH_TOKEN GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 MUTATION_MODE=full-weekly bash "$SCRIPT" a b
check_args "GITHUB_RUN_ID が無ければ2を返す" env -u GITHUB_RUN_ID GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GH_TOKEN=x MUTATION_MODE=full-weekly bash "$SCRIPT" a b
check_args "GITHUB_REPOSITORY_OWNER が無ければ2を返す" env -u GITHUB_REPOSITORY_OWNER GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=full-weekly bash "$SCRIPT" a b
check_args "MUTATION_MODE が無ければ2を返す" env -u MUTATION_MODE GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x bash "$SCRIPT" a b
check_args "MUTATION_MODE が3値以外なら2を返す" env GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=full bash "$SCRIPT" a b
check_args "MUTATION_MODE の大文字違いも2を返す" env GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=Full-weekly bash "$SCRIPT" a b
check_args "使わなくなった値も2を返す" env GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=incremental bash "$SCRIPT" a b
check_args "NOW_EPOCH の形が不正なら2を返す" env GITHUB_REPOSITORY=o/r GITHUB_REPOSITORY_OWNER=o GITHUB_RUN_ID=1 GH_TOKEN=x MUTATION_MODE=full-weekly NOW_EPOCH=abc bash "$SCRIPT" a b
if [ -s "$WORK/calls.log" ]; then
    echo "FAIL: 引数・環境変数の不足では gh を呼ばない"
    FAILED=1
else
    echo "PASS: 引数・環境変数の不足では gh を呼ばない"
fi
check_no_file created.md "引数・環境変数の不足では台帳を作らない"
check_no_file edited.md "引数・環境変数の不足では台帳に書かない"

fi
finish_tests
