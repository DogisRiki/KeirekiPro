# shellcheck shell=bash
# =====================================================================
# 確認を1つずつ ok と ng で数える、.claude/ のテストが共通に使う処理
#
# 各テストは、次の2行で読み込む。パスは、テストのあるフォルダからこのファイルへの相対のパスにする。
#   # shellcheck source=.claude/scripts/tests/lib-check.sh
#   . "$(dirname "$0")/../../tests/lib-check.sh"
# 名前が test- で始まらないので、CI はこのファイルを1本のテストとして実行しない。
# 場面ごとの関数を run_test で実行するテストは、.claude/scripts/gate-guard/tests/lib-run-test.sh を使う。
#
# 読み込むと、次のものが定義される。
#   pass, fail : 成功した確認の数と、失敗した確認の数
#   CASES      : addcase で登録した場面の名前。空白で区切る
# 同じ名前の関数をテストの中で定義し直すと、そのテストではテストの定義が使われる。
# =====================================================================

pass=0
fail=0
CASES=''

ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
# 使い方: ng <名前> [<理由>]
ng() { fail=$((fail + 1)); printf 'NG   %s\n' "$1${2:+ ($2)}"; }
# 使い方: check <名前> <実際の値> <期待する値>
check() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1" "want [$3] got [$2]"; fi; }
# 使い方: has <名前> <文字列> <含むはずの文字列>
has() { case "$2" in *"$3"*) ok "$1" ;; *) ng "$1" "[$3] が無い: [$2]" ;; esac; }
# 使い方: hasnt <名前> <文字列> <含まないはずの文字列>
hasnt() { case "$2" in *"$3"*) ng "$1" "[$3] がある: [$2]" ;; *) ok "$1" ;; esac; }

# 標準入力の JSON を $d に読み、perl の式を評価した値を出力する。値が無いときは <undef> を出力する。
# 使い方: pj '<perl の式>'
pj() {
    perl -MJSON::PP -e '
        my $d = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        binmode STDOUT, ":encoding(UTF-8)";
        # 引数はバイトの列で届く。文字に変換しないと、式の中の日本語が $d の文字列に一致しない
        my $expr = $ARGV[0];
        utf8::decode($expr);
        my $v = eval $expr;
        die $@ if $@;
        print defined $v ? $v : "<undef>";
    ' "$1"
}

# 場面の関数 case_<名前> を定義した直後に呼び、run_cases が実行する場面に登録する
addcase() { CASES="$CASES $1"; }

# 登録した場面の関数 case_<名前> を、登録した順に実行する。
# KP_TEST_CASE に空白で区切った名前があるときは、その場面だけを、書かれた順に実行する。
# 登録していない名前があれば、場面を1つも実行せずに終了コード2で終了する。
# 引数にコマンドを渡すと、場面の関数の前に毎回そのコマンドを実行する。
# 使い方: run_cases [<場面の前に実行するコマンド> [<引数>]...]
# shellcheck disable=SC2120 # 引数は省略できる
run_cases() {
    local c
    for c in ${KP_TEST_CASE:-}; do
        case " $CASES " in
            *" $c "*) ;;
            *)
                echo "どの場面にも合わない名前: $c(場面:$CASES)" >&2
                exit 2
                ;;
        esac
    done
    for c in ${KP_TEST_CASE:-$CASES}; do
        [ $# -eq 0 ] || "$@"
        "case_$c"
    done
}

# テストの最後の行で呼ぶ。失敗した確認が無ければ 0 を返し、テストはその値を終了コードにして終了する
finish_tests() {
    echo
    echo "$pass ok, $fail NG"
    [ "$fail" -eq 0 ]
}
