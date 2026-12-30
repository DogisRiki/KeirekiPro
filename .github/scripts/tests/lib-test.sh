# shellcheck shell=bash
# =====================================================================
# .github/scripts/tests/ のテストが共通に使う処理
#
# 各テストは、作業の場所が要るところで、次の2行で読み込む。
#   # shellcheck source=.github/scripts/tests/lib-test.sh
#   . "$(dirname "$0")/lib-test.sh"
# 名前が test- で始まらないので、guardrails の CI はこのファイルを1本のテストとして流さない。
#
# 読み込むと、次のものができる。
#   WORK    : 作業の場所の一時フォルダ。テストが終わるときに消す
#   FAILED  : 失敗した確かめがあれば 1 になる
#   CASE    : 環境変数 KP_TEST_CASE の値。空でなければ、その名前の場合だけを流す
#   RAN     : 流した場合の数
# 同じ名前の関数をテストの中で定義し直すと、そのテストではテストの定義が使われる。
# =====================================================================

WORK=$(mktemp -d) || exit 1
[ -n "$WORK" ] && [ -d "$WORK" ] || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILED=0
CASE="${KP_TEST_CASE:-}"
RAN=0

ok() { echo "  ok: $1"; }
ng() { echo "  NG: $1" >&2; FAILED=1; }
# 使い方: expect_eq <名前> <実際の値> <期待する値>
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1(期待: [$3] 実際: [$2])"; fi; }
# fail の2つ目の引数は、括弧に入れて添える
pass() { echo "PASS: $1"; }
fail() {
    if [ "$#" -ge 2 ]; then
        echo "FAIL: $1 ($2)"
    else
        echo "FAIL: $1"
    fi
    FAILED=1
}

# 使い方: if want <場合の名前>; then ... fi
# CASE が空か、場合の名前と同じなら、RAN を1つ増やして 0 を返す。
# CASE_HOOK に関数の名前を入れておくと、流す場合ごとに、その関数を場合の名前を引数にして呼ぶ
want() {
    if [ -z "$CASE" ] || [ "$CASE" = "$1" ]; then
        RAN=$((RAN + 1))
        if [ -n "${CASE_HOOK:-}" ]; then
            "$CASE_HOOK" "$1"
        fi
        return 0
    fi
    return 1
}
# UTC の 0 時の前の <秒> 秒のうちに呼ばれたら、0 時を過ぎるまで待つ。秒を省くと 120 秒にする。
# テストが UTC の今日の日付を読み、テストが呼ぶスクリプトも呼ばれたときに今日の日付を読み直すテストは、
# 読み込みの直後にこの関数を呼ぶ。テストの途中で 0 時を過ぎると、テストが読んだ日付とスクリプトが読んだ日付が
# 1日ずれて、確かめが失敗するためである。120 秒は、この関数を呼ぶテストのどれもが流れ終わる時間より長い。
# 使い方: wait_past_utc_midnight [<秒>]
wait_past_utc_midnight() {
    local margin="${1:-120}" left
    left=$((86400 - $(date -u +%s) % 86400))
    if [ "$left" -le "$margin" ]; then
        echo "UTC の 0 時まで ${left} 秒なので、0 時を過ぎるまで待ってからテストを始めます。"
        sleep "$((left + 1))"
    fi
}

# CASE_HOOK に入れて使う
show_case() { echo "[$1]"; }

# 標準入力の JSON を d に読み、式の値を出力する。使い方: js '<式>'
js() { node -e 'const d = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

# PC の git の設定に名前と署名があっても同じ結果になるように、git を実行する
g() { git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

# 使い方: run_cases_in_parallel <テストのファイル>
# テストのファイルの「if want <名前>; then」の行から場合の名前を読み、場合ごとに KP_TEST_CASE を設定してテストを起動し、
# CPU の数だけ同時に実行する。出力は、すべての場合が終了してから、ファイルに書かれた順に表示する。
# RAN に場合の数を入れ、失敗で終了した場合があれば FAILED を 1 にする。
# 場合がそれぞれ、自分の一時フォルダだけに書き、ほかの場合の結果を使わないテストで使う。
# 名前を読み取れない want の呼び出しがあるテストでは、実行されない場合が出ないように、1つも起動せずに失敗にする
run_cases_in_parallel() {
    local self="$1" dir="$WORK/cases" names calls name
    names=$(sed -n 's/^if want \([A-Za-z0-9_]*\); then$/\1/p' "$self")
    calls=$(grep -vE '^[[:space:]]*#' "$self" | grep -cE '(^|[^[:alnum:]_])want[[:space:]]')
    if [ -z "$names" ] || [ "$(grep -c . <<<"$names")" != "$calls" ] || [ -n "$(LC_ALL=C sort <<<"$names" | uniq -d)" ]; then
        ng "場合の名前を読み取れない want の呼び出しか、同じ名前の場合があります"
        return 1
    fi
    if ! mkdir -p "$dir"; then
        ng "場合ごとの出力を書くフォルダを作れません"
        return 1
    fi
    # shellcheck disable=SC2016 # $1 から $3 は、xargs が起動する bash の引数である
    xargs -n 1 -P "$(nproc 2>/dev/null || echo 4)" bash -c '
        KP_TEST_CASE="$3" bash "$1" >"$2/$3.log" 2>&1 </dev/null
        echo "$?" >"$2/$3.rc"
    ' _ "$self" "$dir" <<<"$names"
    for name in $names; do
        RAN=$((RAN + 1))
        cat "$dir/$name.log" 2>/dev/null
        # 終了コードのファイルを書けなかった場合も、失敗として数える
        [ "$(cat "$dir/$name.rc" 2>/dev/null)" = 0 ] || ng "$name: 場合が失敗で終了しました"
    done
}

# テストの最後の行で呼ぶ。KP_TEST_CASE の名前に合う場合が無かったときと、失敗した確かめがあったときは 1 を返し、
# どちらも無ければ 0 を返す。テストは、最後の行の返した値を終了コードにして終わる。
# exit で終わらせないのは、shellcheck が、exit で必ず終わるスクリプトの、名前で呼ばれない関数
# (変数に入れた名前で呼ぶ関数)を、呼ばれない関数として警告するためである
finish_tests() {
    local name
    name=$(basename "$0")
    if [ -n "$CASE" ] && [ "$RAN" -eq 0 ]; then
        echo "FAIL: KP_TEST_CASE=${CASE} に当たる場合がありません"
        return 1
    fi
    if [ "$FAILED" -ne 0 ]; then
        echo "::error::${name} で失敗した確かめがあります。"
        return 1
    fi
    echo "${name}: すべての確かめが通りました。"
    return 0
}
