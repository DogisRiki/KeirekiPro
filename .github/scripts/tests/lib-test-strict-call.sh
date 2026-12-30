# shellcheck shell=bash
# =====================================================================
# ライブラリ $LIB の関数を、呼び出し側のスクリプトと同じ厳しい設定のシェルで呼ぶテストが共通に使う処理
#
# test-lib-ledger-issue.sh と test-lib-notice-comment.sh が、LIB を設定し、lib-test.sh を読み込んだあとに読み込む。
# gh のスタブは、テストが $WORK/bin/gh に置き、スタブが読む環境変数はテストが export する。
#
# 読み込むと、次のものができる。
#   CALLS     : gh のスタブが呼び出しを1行1件で記録するファイル
#   OUT       : 直前の実行の標準出力のファイル
#   ERR_OUT   : 直前の実行の標準エラーのファイル
#   LAST_EXIT : 直前の実行の終了コード
#   run_strict・run_rc・check_source_only と、結果を確認する check_* の関数
# =====================================================================

CALLS="$WORK/calls.log"
OUT="$WORK/out.txt"
ERR_OUT="$WORK/err.txt"
LAST_EXIT=0

# 使い方: run_shell <bash の文> [<引数>...]。文の中では、$1 がライブラリのパス、$2 からが引数になる
run_shell() {
    local code="$1"
    shift
    PATH="$WORK/bin:$PATH" bash -c "$code" _ "$LIB" "$@" >"$OUT" 2>"$ERR_OUT"
    LAST_EXIT=$?
}

# 使い方: run_strict <関数名> <引数...>
# 呼び出し側と同じ厳しい設定で source し、関数をそのまま呼ぶ。関数が 0 以外を
# 返すか、関数の中の失敗が trap に漏れると、終了コード 90 で止まる。
# 止まらなければ、最後に「呼び出し元が続く」を標準エラーに出す
run_strict() {
    # shellcheck disable=SC2016 # $1 と $@ は、起動する bash の中で展開させる
    run_shell 'set -Eeuo pipefail; trap "exit 90" ERR; source "$1"; shift; "$@"; echo "呼び出し元が続く" >&2' "$@"
}

# 使い方: run_rc <関数名> <引数...>
# 関数の戻り値をそのまま終了コードにする(失敗の戻り値を確かめるため)。
run_rc() {
    # shellcheck disable=SC2016 # $1 と $@ は、起動する bash の中で展開させる
    run_shell 'set -uo pipefail; source "$1"; shift; "$@"' "$@"
}

# 使い方: check_exit <期待する終了コード> <説明>
check_exit() {
    if [ "$LAST_EXIT" -eq "$1" ]; then
        pass "$2"
    else
        fail "$2 (期待 $1 / 実際 ${LAST_EXIT})"
        sed 's/^/     | /' "$OUT" "$ERR_OUT"
    fi
}

# 使い方: check_out <期待する標準出力> <説明>
check_out() {
    local got
    got=$(cat "$OUT")
    if [ "$got" = "$1" ]; then
        pass "$2"
    else
        fail "$2 (期待 '$1' / 実際 '${got}')"
    fi
}

# 使い方: check_called <正規表現> <説明>  /  check_not_called <正規表現> <説明>
check_called() {
    if grep -qE -- "$1" "$CALLS"; then
        pass "$2"
    else
        fail "$2 (呼び出しが無い: $1)"
        echo "     実際: $(tr '\n' '|' <"$CALLS")"
    fi
}
check_not_called() {
    if grep -qE -- "$1" "$CALLS"; then
        fail "$2 (呼ばれた: $(grep -E -- "$1" "$CALLS" | tr '\n' '|'))"
    else
        pass "$2"
    fi
}

# ライブラリを読み込んだだけでは何も変わらないことを確認する。テストが定義した reset を先に呼ぶ
check_source_only() {
    echo "--- source しただけでは何もしない ---"
    reset
    # shellcheck disable=SC2016 # $1 などは、起動する bash の中で展開させる
    run_shell 'set -Eeuo pipefail; before="$-|$(shopt -po)|$(trap -p)"; source "$1"; after="$-|$(shopt -po)|$(trap -p)"; [ "$before" = "$after" ]'
    check_exit 0 "source してもシェルの設定と trap を変えない"
    if [ ! -s "$OUT" ] && [ ! -s "$ERR_OUT" ] && [ ! -s "$CALLS" ]; then
        pass "source しただけでは出力も gh の呼び出しも無い"
    else
        fail "source しただけでは出力も gh の呼び出しも無い"
    fi
}
