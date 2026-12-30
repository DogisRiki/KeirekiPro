#!/bin/bash
# =====================================================================
# 渡されたテストのスクリプトを同時に実行し、結果をまとめて出力する
#
# 使い方: bash .claude/scripts/parallel/run-tests.sh <テストの .sh>...
#   gate-guard のプログラムが保護するフォルダ(.claude/hooks/ など)のテストは、gate-work 用の worktree を開き、
#   次の形で実行する。上の形では、テストのパスが書き込み先かもしれないと判断されて、コマンドがブロックされる。
#   bash .claude/scripts/gate-work/gate-work.sh run .claude/scripts/parallel/run-tests.sh <テストの .sh>...
#
# 「run_test <テスト名> <関数>」の行が並び、KP_TEST_CASE で関数を選べるテストは、関数ごとに分けて実行する。
# test-guard.sh のように1つのファイルに長くかかるテストが多いと、ファイルごとに同時に実行しても
# 待ち時間が短くならないためである。ほかのテストは、ファイルごとに実行する。
#
# 関数の名前が perf か t_perf で始まるテストは、時間を測るテストとして扱い、ほかのテストがすべて終了したあとに
# 1つずつ実行する。ほかのテストと同時に実行すると、PC の混み具合で測った時間が長くなり、上限を超えるためである。
#
# 同時に実行する数は、CPU の数と10の小さいほうにする。31個を同時に実行したときに、
# 時間切れを確認する別のテストが失敗したためである。
#
# 成功したテストは1行にまとめ、失敗したテストは出力をすべて表示する。
# 終了コード: 0 はすべて成功、1 は失敗あり、2 は呼び方の間違いか、実行の準備の失敗
# 前提: bash 3.2 以上と、-0 と -P を使える xargs
# テスト: .claude/scripts/parallel/tests/test-run-tests.sh
# =====================================================================
set -uo pipefail

JOBS_MAX=10

die() {
    printf '[run-tests] %s\n' "$1" >&2
    exit 2
}

[ $# -gt 0 ] || die "使い方: bash .claude/scripts/parallel/run-tests.sh <テストの .sh>..."
# 受け取ると、選んでいないテストまで実行したか、選んだテストだけを実行したかが、結果から分からなくなる
[ -z "${KP_TEST_CASE:-}" ] || die "KP_TEST_CASE は使えません。関数を選ぶときは、テストのスクリプトを直接実行してください。"
unset KP_TEST_CASE
for f in "$@"; do
    case "$f" in
        *.sh) ;;
        *) die "実行できるのは .sh のファイルだけです: $f" ;;
    esac
    [ -f "$f" ] || die "ファイルがありません: $f"
done

cpus=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null) || cpus=4
jobs=$((cpus < JOBS_MAX ? cpus : JOBS_MAX))

# 関数ごとに分けられるファイルの関数の名前を、1行に1つ出力する。分けられないファイルでは何も出力しない。
# 名前を読み取れない run_test の呼び出しが1つでもあるファイルは、実行しないテストが出ないように、分けない。
# 「for …; do run_test …; done」のように、行の途中にある呼び出しも数える
split_cases() { # <ファイル>
    local names calls
    # KP_TEST_CASE で関数を選ぶ run_test を、自分で定義するテストか、共通の lib-run-test.sh から読み込むテストだけを分ける
    # shellcheck disable=SC2016 # テストのファイルに書かれた変数の名前をそのまま探す
    grep -qF 'case " $KP_TEST_CASE " in *" $fn "*)' "$1" || grep -qE '^\. .*/lib-run-test\.sh"$' "$1" || return 0
    names=$(sed -n 's/^run_test .*[[:space:]]\([A-Za-z_][A-Za-z0-9_]*\)$/\1/p' "$1")
    calls=$(grep -vE '^[[:space:]]*#' "$1" | grep -oE '(^|[^[:alnum:]_])run_test[[:space:]]' | grep -c .)
    [ "$(printf '%s\n' "$names" | grep -c .)" = "$calls" ] || return 0
    [ -z "$(printf '%s\n' "$names" | LC_ALL=C sort | uniq -d)" ] || return 0
    printf '%s\n' "$names"
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/kp-run-tests-XXXXXXXX") || die "一時フォルダを作れません。"
trap 'rm -rf "$tmp"' EXIT

# 1つの実行ごとに、ファイル、関数の名前(分けないときは空)、時間を測るテストかを、同じ番号の要素に入れる
job_file=()
job_case=()
job_alone=()
add_job() { # <ファイル> <関数の名前> <yes か no>
    job_file+=("$1")
    job_case+=("$2")
    job_alone+=("$3")
}
for f in "$@"; do
    cases=$(split_cases "$f")
    if [ -z "$cases" ]; then
        alone=no
        grep -qE '^[[:space:]]*run_test .*[[:space:]](t_)?perf[A-Za-z0-9_]*$' "$f" && alone=yes
        add_job "$f" "" "$alone"
        continue
    fi
    while IFS= read -r c; do
        case "$c" in
            perf* | t_perf*) add_job "$f" "$c" yes ;;
            *) add_job "$f" "$c" no ;;
        esac
    done <<<"$cases"
done

# 引数: <結果のフォルダ> <番号> <ファイル> <関数の名前>
cat >"$tmp/run-one.sh" <<'EOF'
[ -z "$4" ] || export KP_TEST_CASE="$4"
bash "$3" >"$1/$2.log" 2>&1 </dev/null
echo "$?" >"$1/$2.rc"
EOF

run_jobs() { # <yes か no> <同時に実行する数>
    local i
    for i in "${!job_file[@]}"; do
        [ "${job_alone[$i]}" = "$1" ] || continue
        printf '%s\0%s\0%s\0' "$i" "${job_file[$i]}" "${job_case[$i]}"
    done >"$tmp/queue"
    [ -s "$tmp/queue" ] || return 0
    xargs -0 -n 3 -P "$2" bash "$tmp/run-one.sh" "$tmp" <"$tmp/queue"
}
run_jobs no "$jobs"
run_jobs yes 1

job_passed() { # <番号>
    [ "$(cat "$tmp/$1.rc" 2>/dev/null)" = 0 ] || return 1
    # 関数を選ぶ処理が動作せず、0件か、選んでいないテストまで実行したときも、失敗にする
    [ -z "${job_case[$1]}" ] || [ "$(grep -c '^ok: ' "$tmp/$1.log")" = 1 ]
}

failed=0
for f in "$@"; do
    count=0
    bad=()
    for i in "${!job_file[@]}"; do
        [ "${job_file[$i]}" = "$f" ] || continue
        count=$((count + 1))
        if ! job_passed "$i"; then
            bad+=("$i")
        elif [ "${job_alone[$i]}" = yes ]; then
            cat "$tmp/$i.log"
        fi
    done
    if [ "${#bad[@]}" = 0 ]; then
        if [ "$count" = 1 ]; then echo "成功: $f"; else echo "成功: $f(${count}個に分けて実行)"; fi
        continue
    fi
    failed=$((failed + 1))
    for i in "${bad[@]}"; do
        echo "失敗: $f ${job_case[$i]}(終了コード $(cat "$tmp/$i.rc" 2>/dev/null || echo 不明))"
        cat "$tmp/$i.log" 2>/dev/null
    done
done
echo "結果: $# 個のファイルのうち $failed 個が失敗、${SECONDS}秒"
[ "$failed" = 0 ]
