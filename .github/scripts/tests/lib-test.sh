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

# 確かめの結果を出す。表示の形は2通りある。
# ok と ng は「ok:」と「NG:」の形で出す。ng は標準エラーに出す
ok() { echo "  ok: $1"; }
ng() { echo "  NG: $1" >&2; FAILED=1; }
# 使い方: expect_eq <名前> <実際の値> <期待する値>
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1(期待: [$3] 実際: [$2])"; fi; }
# pass と fail は「PASS:」と「FAIL:」の形で出す。fail の2つ目の引数は、括弧に入れて添える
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
# CASE_HOOK に入れて使う。流す場合の名前を [名前] の形で出す
show_case() { echo "[$1]"; }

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
