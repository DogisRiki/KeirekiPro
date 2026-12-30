# shellcheck shell=bash
# =====================================================================
# 場面ごとの関数を run_test で1つずつ実行する、.claude/ のテストが共通に使う処理
#
# 各テストは、次の2行で読み込む。パスは、テストのあるフォルダからこのファイルへの相対のパスにする。
#   # shellcheck source=.claude/scripts/gate-guard/tests/lib-run-test.sh
#   . "$(dirname "$0")/lib-run-test.sh"
# このファイルを .claude/scripts/gate-guard/ の下に置くのは、gate-guard のテストの合否を決める処理の変更に、
# CODEOWNERS が所有者の承認を求めるためである。
# 名前が test- で始まらないので、CI はこのファイルを1本のテストとして実行しない。
# .claude/scripts/parallel/run-tests.sh は、このファイルを読み込むテストを、関数ごとに分けて同時に実行する。
#
# 読み込むと、次のものが定義される。
#   pass, fail     : 成功した関数の数と、失敗した関数の数
#   RUN_TEST_SETUP : 関数の名前を入れると、run_test が、場面の関数を実行する前に毎回その関数を呼ぶ
# 同じ名前の関数をテストの中で定義し直すと、そのテストではテストの定義が使われる。
# =====================================================================

pass=0
fail=0

# 場面の関数の中で、理由を出力して、その場面を失敗にする
die() {
    printf '%s\n' "$*"
    exit 1
}

# 場面の関数をサブシェルで実行し、終了コードで成功か失敗かを数える。
# KP_TEST_CASE に空白で区切った関数の名前があるときは、その関数だけを実行する。
# RUN_TEST_SETUP の関数は、サブシェルの外で呼ぶ。その関数が設定した変数を、場面の関数が読むためである。
# 成功したときも、info: で始まる行(測った時間など)は表示する
run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    [ -z "${RUN_TEST_SETUP:-}" ] || "$RUN_TEST_SETUP"
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
        printf '%s\n' "$out" | sed -n 's/^info: /    /p'
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# KP_TEST_CASE に、定義されていない関数の名前があれば、関数を1つも実行せずに終了コード2で終了する。
# 場面の関数をすべて定義したあと、最初の run_test の前に呼ぶ
check_case_names() {
    local want
    for want in ${KP_TEST_CASE:-}; do
        case "$want" in
            t_* | perf*) declare -F "$want" >/dev/null && continue ;;
        esac
        echo "どの場面にも合わない名前: $want" >&2
        exit 2
    done
}

# テストの最後の行で呼ぶ。失敗した関数が無ければ 0 を返し、テストはその値を終了コードにして終了する
finish_tests() {
    echo
    echo "結果: 成功 $pass / 失敗 $fail"
    [ "$fail" -eq 0 ]
}

# 開発者の PC の git の設定と、テストを実行するセッションの git の環境変数を、テストに持ち込まない。
# 使い方: use_empty_git_config <空の設定のファイルを作るフォルダ>
use_empty_git_config() {
    : >"$1/gitconfig"
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$1/gitconfig"
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
    unset GIT_DIR GIT_WORK_TREE
}
