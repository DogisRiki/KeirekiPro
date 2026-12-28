#!/bin/bash
# =====================================================================
# 組に分けた shellcheck のスクリプト(.claude/scripts/gate-work/shellcheck.sh)のテスト
#
# 実行: bash .claude/scripts/gate-work/tests/test-shellcheck.sh
#
# 場合ごとに一時的な git のリポジトリを作り、docker の代わりのスクリプトを PATH の先頭に置く。
# 代わりのスクリプトは、受け取った引数を呼び出しごとのファイルに書き、渡されたファイルの中の
# 「BAD」の行ごとに指摘を1件出力する。「STOP <数>」の行があれば、その終了コードで失敗する。
#
# 前提: bash 3.2 以上と perl と git
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
SCRIPT="$ROOT/.claude/scripts/gate-work/shellcheck.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
unset GIT_DIR GIT_WORK_TREE

mkdir "$WORK/bin" || exit 1
cat >"$WORK/bin/docker" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$CALLS/$$"
while [ "$1" != -- ]; do shift; done
shift
rc=0
for f in "$@"; do
    n=0
    while IFS= read -r line; do
        n=$((n + 1))
        case "$line" in
            *BAD*)
                echo "$f:$n:1: note: bad [SC0000]"
                [ "$rc" != 0 ] || rc=1
                ;;
            *STOP*) rc="${line##*STOP }" ;;
        esac
    done <"$f"
done
exit "$rc"
SH
chmod +x "$WORK/bin/docker" || exit 1
PATH="$WORK/bin:$PATH"

pass=0
fail=0

run_test() { # <テスト名> <関数>
    local out
    if out=$("$2" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$1"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# 空のリポジトリを作って、その中に移る。決める変数: REPO CALLS
setup() { # <場合の名前>
    REPO="$WORK/$1/repo"
    export CALLS="$WORK/$1/calls"
    mkdir -p "$REPO" "$CALLS" || return 1
    cd "$REPO" && git init -q . || return 1
}

run_script() { # <期待する終了コード> [<引数>]...
    local want="$1"
    shift
    RC=0
    bash "$SCRIPT" "$@" >"$CALLS.out" 2>"$CALLS.err" || RC=$?
    [ "$RC" = "$want" ] && return 0
    echo "終了コードが $RC で、$want ではない"
    cat "$CALLS.out" "$CALLS.err"
    return 1
}

# 呼び出しごとに渡されたファイルの名前を、1行に1つ出す
passed_files() { # <呼び出しの記録のファイル>...
    local f
    for f in "$@"; do sed '1,/^--$/d' "$f"; done
}

expect_files() { # <期待するファイル。1行に1つ>
    local got
    got=$(passed_files "$CALLS"/* | LC_ALL=C sort)
    [ "$got" = "$1" ] && return 0
    printf '渡されたファイルが違う\n期待:\n%s\n実際:\n%s\n' "$1" "$got"
    return 1
}

expect_out() { # <期待する標準出力>
    [ "$(cat "$CALLS.out")" = "$1" ] && return 0
    printf '標準出力が違う\n期待:\n%s\n実際:\n%s\n' "$1" "$(cat "$CALLS.out")"
    return 1
}

# <読み込む側> を渡した呼び出しのどれにも、<読み込まれる側> があるか
expect_together() { # <読み込む側> <読み込まれる側>
    local f found=0
    for f in "$CALLS"/*; do
        passed_files "$f" | grep -Fx -- "$1" >/dev/null || continue
        found=1
        passed_files "$f" | grep -Fx -- "$2" >/dev/null && continue
        echo "$1 と同じ組に $2 が無い"
        return 1
    done
    [ "$found" = 1 ] || { echo "$1 がどの組にも無い"; return 1; }
}

t_passes_every_file_once() {
    setup every_file || return 1
    local i
    mkdir sub
    for i in 1 2 3 4 5 6 7 8 9; do echo "echo $i" >"sub/t$i.sh"; done
    echo 'echo gone' >gone.sh
    echo 'ignored.sh' >.gitignore
    git add -A || return 1
    rm -f gone.sh
    echo 'echo new' >'new file.sh'
    echo 'echo ignored' >ignored.sh
    echo 'text' >note.txt
    cd sub || return 1
    run_script 0 || return 1
    expect_out "" || return 1
    expect_files "new file.sh
$(printf 'sub/t%s.sh\n' 1 2 3 4 5 6 7 8 9)" || return 1
    set -- "$CALLS"/*
    [ $# = 6 ] || { echo "docker の呼び出しが $# 回で、6回ではない"; return 1; }
    [ "$(sed '/^--$/q' "$1")" = "run
--rm
-v
$(cd "$REPO" && { pwd -W 2>/dev/null || pwd; }):/mnt
$(image_of "$SCRIPT")
-f
gcc
--" ] || { echo "docker の引数が違う"; cat "$1"; return 1; }
}

t_keeps_sourced_files_together() {
    setup sourced || return 1
    mkdir a b
    local i
    # 組の数より多くのファイルを置き、読み込むファイルが偶然同じ組に入ることを防ぐ
    for i in 1 2 3 4 5 6 7 8; do printf 'echo %s\n%0200d\n' "$i" 0 >"fill$i.sh"; done
    echo 'echo deep' >b/deep.sh
    cat >b/lib.sh <<'SH'
. "$DIR/deep.sh"
SH
    cat >a/directive.sh <<'SH'
# shellcheck source=b/lib.sh
. "$LIB"
SH
    cat >a/after-and.sh <<'SH'
true && . "$(dirname "$0")/../b/lib.sh"
SH
    printf 'source \\\n    ../b/lib.sh\n' >a/continued.sh
    printf '    . ./same.sh || exit 1\n' >a/indented.sh
    echo 'echo a' >a/same.sh
    echo 'echo space' >'a/with space.sh'
    echo '. "./with space.sh"' >a/quoted.sh
    printf '. ./with\\ space.sh\n' >a/escaped.sh
    echo 'echo quote' >"a/it's.sh"
    echo ". \"./it's.sh\"" >a/apostrophe.sh
    echo 'source>/dev/null ./same.sh' >a/redirect.sh
    printf '. ./sa\\\nme.sh\n' >a/split-name.sh
    echo '. ./cycle2.sh' >a/cycle1.sh
    echo '. ./cycle1.sh' >a/cycle2.sh
    git add -A || return 1
    run_script 0 || return 1
    for i in directive after-and continued; do
        expect_together "a/$i.sh" b/lib.sh || return 1
        expect_together "a/$i.sh" b/deep.sh || return 1
    done
    expect_together a/indented.sh a/same.sh || return 1
    expect_together a/quoted.sh "a/with space.sh" || return 1
    expect_together a/escaped.sh "a/with space.sh" || return 1
    expect_together a/apostrophe.sh "a/it's.sh" || return 1
    expect_together a/redirect.sh a/same.sh || return 1
    expect_together a/split-name.sh a/same.sh || return 1
    expect_together a/cycle1.sh a/cycle2.sh || return 1
    expect_together a/cycle2.sh a/cycle1.sh || return 1
}

t_one_finding_fails() {
    setup one_finding || return 1
    local i
    for i in 1 2 3 4 5 6 7 8; do echo "echo $i" >"t$i.sh"; done
    echo 'BAD' >>t5.sh
    git add -A || return 1
    run_script 1 || return 1
    expect_out "t5.sh:2:1: note: bad [SC0000]" || return 1
}

t_shared_finding_shown_once() {
    setup shared_finding || return 1
    local i
    printf 'BAD\necho\nBAD\n' >lib.sh
    for i in 1 2 3 4 5 6 7 8; do printf '. ./lib.sh\n' >"t$i.sh"; done
    git add -A || return 1
    run_script 1 || return 1
    [ "$(passed_files "$CALLS"/* | grep -cFx lib.sh)" -gt 1 ] || { echo "lib.sh が2つ以上の組に入っていない"; return 1; }
    expect_out "lib.sh:1:1: note: bad [SC0000]
lib.sh:3:1: note: bad [SC0000]" || return 1
}

t_failure_to_run_is_not_a_finding() {
    setup run_failure || return 1
    echo 'STOP 125' >a.sh
    echo 'BAD' >b.sh
    git add -A || return 1
    run_script 2 || return 1
    expect_out "b.sh:1:1: note: bad [SC0000]" || return 1
    # 指摘の出力が無い 1 は、docker のコマンドの失敗とする
    echo 'STOP 1' >a.sh
    run_script 2 || return 1
}

t_rejects_nothing_to_check() {
    setup nothing || return 1
    run_script 2 || return 1
    echo 'echo a' >a.sh
    run_script 2 a.sh || return 1
    mkdir "$WORK/nothing/plain" && cd "$WORK/nothing/plain" || return 1
    echo 'echo a' >a.sh
    GIT_CEILING_DIRECTORIES="$WORK" run_script 2 || return 1
    set -- "$CALLS"/*
    [ ! -e "$1" ] || { echo "検査できないのに docker を実行した"; return 1; }
}

image_of() { # <ファイル>
    grep -oE 'koalaman/shellcheck:[A-Za-z0-9._@:-]+' "$1" | sort -u
}

t_same_version_as_ci() {
    local here ci
    here=$(image_of "$SCRIPT")
    ci=$(image_of "$ROOT/.github/workflows/guardrails.yaml")
    [ -n "$here" ] && [ "$here" = "$ci" ] && return 0
    echo "ローカルのイメージ: $here"
    echo "CI のイメージ: $ci"
    return 1
}

run_test "git が管理している .sh とまだ git に入れていない .sh を、6つのコンテナに1回ずつ渡す" t_passes_every_file_once
run_test "読み込むファイルを、その先で読み込むファイルまで同じ組に入れる" t_keeps_sourced_files_together
run_test "1つのファイルにだけ指摘があるとき、指摘を出力して1で終了する" t_one_finding_fails
run_test "2つ以上の組に入ったファイルの指摘を、1回だけ出力する" t_shared_finding_shown_once
run_test "docker を実行できなかった組があるとき、指摘ありと区別して2で終了する" t_failure_to_run_is_not_a_finding
run_test "検査するファイルが無いとき、引数があるとき、git のリポジトリの外のとき、2で終了する" t_rejects_nothing_to_check
run_test "shellcheck のイメージが、CI のジョブと同じバージョンである" t_same_version_as_ci

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
