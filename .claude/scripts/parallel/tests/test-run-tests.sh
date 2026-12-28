#!/bin/bash
# =====================================================================
# run-tests.sh(テストのスクリプトを同時に実行するスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-run-tests.sh
# 場面を選んで実行する: KP_TEST_CASE='t_split t_failure' bash .claude/scripts/parallel/tests/test-run-tests.sh
# 一時的なフォルダに、実行されたことをファイルに書くだけの小さいテストのスクリプトを作り、run-tests.sh に渡す。
# 前提: bash 3.2 以上と xargs
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
RUNNER="$ROOT/.claude/scripts/parallel/run-tests.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

pass=0
fail=0

run_test() { # <テスト名> <関数>
    local name="$1" fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# 場面ごとに空のフォルダ $D を作る。小さいテストのスクリプトは、実行の記録を $D/ran に書く
setup() { # <名前>
    D="$TMP_ROOT/$1"
    mkdir -p "$D/running"
    : >"$D/ran"
    export D
}

# 引数の関数を run_test の行で並べた、関数ごとに分けられるテストを作る。
# 関数の内容は、標準入力に書いたものを使う
make_split() { # <ファイルの名前> <関数>...
    local file="$D/$1" fn
    shift
    {
        cat <<'EOF'
run_test() {
    local fn="$2" out
    if [ -n "${KP_TEST_CASE:-}" ]; then
        case " $KP_TEST_CASE " in *" $fn "*) ;; *) return 0 ;; esac
    fi
    echo "$fn" >>"$D/ran"
    if out=$("$fn" 2>&1); then echo "ok: $1"; else echo "FAIL: $1"; echo "$out"; bad=1; fi
}
EOF
        cat
        for fn in "$@"; do echo "run_test \"$fn のテスト\" $fn"; done
        # shellcheck disable=SC2016 # 作るファイルの中で展開する
        echo '[ -z "${bad:-}" ]'
    } >"$file"
}

run_runner() { # <引数>...
    unset KP_TEST_CASE
    OUT=$(bash "$RUNNER" "$@" 2>&1)
    RC=$?
}

expect_rc() { # <終了コード>
    [ "$RC" = "$1" ] && return 0
    echo "終了コードが $RC で、$1 ではない。出力:"
    echo "$OUT"
    return 1
}

expect_ran() { # <実行されるはずの名前>...
    local want got
    want=$(printf '%s\n' "$@" | LC_ALL=C sort)
    got=$(LC_ALL=C sort "$D/ran")
    [ "$got" = "$want" ] && return 0
    echo "実行された名前が違う。期待: $want"
    echo "実際: $got"
    return 1
}

t_split() {
    setup split
    # 2つが同時に実行されているときだけ、両方が相手のファイルを見つける
    make_split test-a.sh t_one t_two <<'EOF'
meet() { local i; : >"$D/running/$1"; for i in $(seq 100); do [ -e "$D/running/$2" ] && return 0; sleep 0.1; done; return 1; }
t_one() { meet one two; }
t_two() { meet two one; }
EOF
    run_runner "$D/test-a.sh"
    expect_rc 0 || return 1
    expect_ran t_one t_two || return 1
}

t_files_together() {
    setup together
    local pair
    for pair in "one two" "two one"; do
        # shellcheck disable=SC2086 # 2つの名前に分ける
        set -- $pair
        cat >"$D/test-$1.sh" <<EOF
echo "$1" >>"\$D/ran"
: >"\$D/running/$1"
for i in \$(seq 100); do [ -e "\$D/running/$2" ] && exit 0; sleep 0.1; done
exit 1
EOF
    done
    run_runner "$D/test-one.sh" "$D/test-two.sh"
    expect_rc 0 || return 1
    expect_ran one two || return 1
}

t_measured_alone() {
    setup alone
    # 実行中のほかのテストがあるときと、測るテストの実行中にほかのテストが開始したときに、失敗する
    make_split test-a.sh perf t_perf_two t_one t_two <<'EOF'
alone() { : >"$D/running/$1"; sleep 1; set -- "$1" "$D"/running/*; rm "$D/running/$1"; [ $# = 2 ]; }
normal() { : >"$D/running/$1"; sleep 1; rm "$D/running/$1"; }
perf() { alone perf; }
t_perf_two() { alone perf_two; }
t_one() { normal one; }
t_two() { normal two; }
EOF
    # shellcheck disable=SC2016 # 作るファイルの中で展開する
    echo 'echo whole >>"$D/ran"; : >"$D/running/whole"; sleep 2; rm "$D/running/whole"' >"$D/test-whole.sh"
    run_runner "$D/test-a.sh" "$D/test-whole.sh"
    expect_rc 0 || return 1
    expect_ran perf t_perf_two t_one t_two whole || return 1
}

t_failure() {
    setup failure
    make_split test-a.sh t_good t_bad <<'EOF'
t_good() { :; }
t_bad() { echo reason-of-bad; return 1; }
EOF
    printf 'echo output-of-whole\nexit 3\n' >"$D/test-whole.sh"
    printf 'echo output-of-quiet\n' >"$D/test-quiet.sh"
    run_runner "$D/test-a.sh" "$D/test-whole.sh" "$D/test-quiet.sh"
    expect_rc 1 || return 1
    if ! grep -q "^失敗: $D/test-a.sh t_bad" <<<"$OUT" || ! grep -q reason-of-bad <<<"$OUT"; then
        echo "失敗した関数の名前と出力が無い"
        echo "$OUT"
        return 1
    fi
    grep -q output-of-whole <<<"$OUT" || { echo "失敗したファイルの出力が無い"; echo "$OUT"; return 1; }
    if grep -qE "t_good|output-of-quiet" <<<"$OUT"; then echo "成功したテストの出力がある"; echo "$OUT"; return 1; fi
}

t_unreadable_name_not_split() {
    setup unreadable
    make_split test-a.sh t_one t_two <<'EOF'
t_one() { :; }
t_two() { :; }
t_loop() { :; }
for n in 1; do
    run_test "名前を読み取れない行" "t_loop"
done
EOF
    run_runner "$D/test-a.sh"
    expect_rc 0 || return 1
    expect_ran t_loop t_one t_two || return 1

    setup unreadable_same_line
    make_split test-a.sh t_one <<'EOF'
t_one() { :; }
t_loop() { return 1; }
for n in 1; do run_test "行の途中の呼び出し" t_loop; done
EOF
    run_runner "$D/test-a.sh"
    expect_rc 1 || return 1
    expect_ran t_loop t_one || return 1

    setup unreadable_two_calls
    make_split test-a.sh t_one <<'EOF'
t_one() { :; }
t_two() { :; }
t_three() { :; }
run_test "1つ目の呼び出し" t_two; run_test "2つ目の呼び出し" t_three
EOF
    run_runner "$D/test-a.sh"
    expect_rc 0 || return 1
    expect_ran t_one t_three t_two || return 1
}

t_selection_ignored() {
    setup ignored
    make_split test-a.sh t_one t_two <<'EOF'
unset KP_TEST_CASE
t_one() { :; }
t_two() { :; }
EOF
    run_runner "$D/test-a.sh"
    expect_rc 1 || return 1
}

t_bad_args() {
    setup bad_args
    # shellcheck disable=SC2016 # 作るファイルの中で展開する
    echo 'echo ran >>"$D/ran"' >"$D/test-a.sh"
    run_runner
    expect_rc 2 || return 1
    run_runner "$D/test-a.sh" "$D/test-missing.sh"
    expect_rc 2 || return 1
    run_runner "$D/test-a.sh" "$D"
    expect_rc 2 || return 1
    OUT=$(KP_TEST_CASE=t_one bash "$RUNNER" "$D/test-a.sh" 2>&1)
    RC=$?
    expect_rc 2 || return 1
    [ ! -s "$D/ran" ] || { echo "呼び方の間違いなのに、テストを実行した"; return 1; }
}

for want in ${KP_TEST_CASE:-}; do
    case "$want" in t_*) declare -F "$want" >/dev/null && continue ;; esac
    echo "知らない場面の名前: $want" >&2
    exit 2
done

run_test "1つのファイルの関数を、分けて同時に1回ずつ実行する" t_split
run_test "2つのファイルを同時に実行する" t_files_together
run_test "時間を測るテストを、ほかのテストと同時に実行しない" t_measured_alone
run_test "失敗したテストの出力だけを表示し、終了コード1で終了する" t_failure
run_test "名前を読み取れない run_test の行があるファイルは、分けずに全部を実行する" t_unreadable_name_not_split
run_test "関数を選べないテストを分けて実行したときは、失敗にする" t_selection_ignored
run_test "引数が無いときと、実行できないファイルと、KP_TEST_CASE があるときは、何も実行せずに終了コード2で終了する" t_bad_args

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
