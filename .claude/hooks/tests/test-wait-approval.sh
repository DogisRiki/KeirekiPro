#!/bin/bash
# =====================================================================
# .claude/scripts/ship/wait-approval.sh(/ship-it の承認待ちで裏で動かすスクリプト)のテスト
#
# 実行: bash .claude/hooks/tests/test-wait-approval.sh
# このスクリプトは Stop フック check-ship-watch-before-stop.sh と組で動くので、テストをフックのテストと同じ場所に置く。
# 一時的な git のリポジトリを作り、PATH の先頭に偽の gh を置いて、gh pr view が呼ばれるたびに返す PR の状態を差し替える。
# 本物のリポジトリの記録(.claude/.state)と GitHub には触れない。
# 前提: bash・perl(JSON::PP)・git。ホストの Git Bash から流す。
# =====================================================================
set -u
# shellcheck source=.claude/scripts/gate-guard/tests/lib-run-test.sh
. "$(dirname "$0")/../../scripts/gate-guard/tests/lib-run-test.sh"
# shellcheck source=.claude/hooks/tests/lib-hook-test.sh
. "$(dirname "$0")/lib-hook-test.sh"

SCRIPT="$(cd "$(dirname "$0")/../.." && pwd)/scripts/ship/wait-approval.sh"
setup_wait_repo approval-wait-42

# --vuln が呼ぶ vuln-findings.sh を、n 回目の呼び出しで fixture の vuln.<n> を出す偽物に替えるため、写したスクリプトを動かす
mkdir -p "$WORK/ship"
cp "$SCRIPT" "$WORK/ship/wait-approval.sh"
cp "${SCRIPT%/*}/lib-ship-wait.sh" "$WORK/ship/"
SCRIPT="$WORK/ship/wait-approval.sh"
cat >"$WORK/ship/vuln-findings.sh" <<'VULN'
[ "$1 $2" = "operated 42" ] || exit 64
n=$(( $(cat "$FAKE_GH_DIR/vuln-count" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$FAKE_GH_DIR/vuln-count"
while [ "$n" -gt 1 ] && [ ! -f "$FAKE_GH_DIR/vuln.$n" ]; do n=$((n - 1)); done
cat "$FAKE_GH_DIR/vuln.$n" 2>/dev/null
VULN

# 偽の gh: n 回目の呼び出しで fixture の pr.<n>.json を出す。無ければ、n より前で最後に置いた番号のファイルを出す。
# pr.<n>.exit があればその終了コードで終わる。呼ばれたときの心拍のファイルの中身を beats.txt に残す
cat >"$BIN/gh" <<'GH'
#!/bin/bash
n=$(( $(cat "$FAKE_GH_DIR/count" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$FAKE_GH_DIR/count"
printf '%s\n' "$*" >>"$FAKE_GH_DIR/calls.txt"
printf '%s\n' "$(cat "$FAKE_BEAT" 2>/dev/null)" >>"$FAKE_GH_DIR/beats.txt"
k=$n
while [ "$k" -gt 1 ] && [ ! -f "$FAKE_GH_DIR/pr.$k.json" ] && [ ! -f "$FAKE_GH_DIR/pr.$k.exit" ]; do k=$((k - 1)); done
[ -f "$FAKE_GH_DIR/pr.$k.json" ] && cat "$FAKE_GH_DIR/pr.$k.json"
code=0
[ -f "$FAKE_GH_DIR/pr.$k.exit" ] && code=$(cat "$FAKE_GH_DIR/pr.$k.exit")
exit "$code"
GH
use_stub_gh

reset_state() { rm -rf "${FIX:?}"/* "$REPO/.claude"; }
RUN_TEST_SETUP=reset_state

# n 回目の gh pr view が返す PR を書く
set_pr() { # <n> <state> [<head>] [<レビューの状態をカンマ区切り>] [<コメントの数>]
    perl -MJSON::PP -e '
        my ($state, $head, $reviews, $comments) = @ARGV;
        print JSON::PP->new->canonical->encode({
            state => $state, headRefOid => $head,
            reviews => [ map { { state => $_, author => { login => "owner" } } } grep { length } split /,/, $reviews ],
            comments => [ map { { body => "c$_" } } 1 .. $comments ],
        });
    ' -- "$2" "${3:-aaa111}" "${4-}" "${5:-0}" >"$FIX/pr.$1.json"
}

expect_count() { # <期待する gh の呼び出しの回数> <説明>
    [ "$(cat "$FIX/count")" = "$1" ] || die "$2: gh を呼んだ回数が $(cat "$FIX/count") で、$1 ではない"
}

t_approved() {
    set_pr 1 OPEN aaa111 "COMMENTED"
    set_pr 3 OPEN aaa111 "COMMENTED,APPROVED"
    run_script 42
    expect_rc 0 "承認された"
    expect_out "PR #42 が承認された。"
    expect_count 3 "3回目で承認された"
    grep -q 'pr view 42 --json state,headRefOid,reviews,comments' "$FIX/calls.txt" || die "gh pr view の呼び方が違う: $(cat "$FIX/calls.txt")"
    expect_beat_removed
}

t_beat_written_while_waiting() {
    set_pr 1 OPEN
    set_pr 2 OPEN aaa111 "APPROVED"
    export STUB_SLEEP_WAIT=1.1
    run_script 42
    expect_rc 0 "承認された"
    expect_fresh_beats
    expect_beat_removed
}

t_already_approved_waits_for_new_approval() {
    set_pr 1 OPEN aaa111 "APPROVED"
    set_pr 3 OPEN aaa111 "APPROVED,APPROVED"
    run_script 42
    expect_rc 0 "前の承認のあとに承認し直された"
    expect_out "PR #42 が承認された。"
    expect_count 3 "前からあった承認では終わらない"
}

t_merged() {
    set_pr 1 OPEN
    set_pr 2 MERGED
    run_script 42
    expect_rc 0 "マージされた"
    expect_out "PR #42 がマージされた。"
    expect_beat_removed
}

t_merged_at_start() {
    set_pr 1 MERGED
    run_script 42
    expect_rc 0 "動かしたときにマージ済み"
    expect_out "PR #42 がマージされた。"
    expect_count 1 "すぐ終わる"
}

t_closed() {
    set_pr 1 OPEN
    set_pr 2 CLOSED
    run_script 42
    expect_rc 0 "閉じられた"
    expect_out "PR #42 が閉じられた。"
}

t_changes_requested() {
    set_pr 1 OPEN
    set_pr 2 OPEN aaa111 "CHANGES_REQUESTED"
    run_script 42
    expect_rc 0 "変更を求めるレビュー"
    expect_out "PR #42 に承認のほかのレビューが付いた。"
}

t_comment() {
    set_pr 1 OPEN aaa111 "" 1
    set_pr 2 OPEN aaa111 "" 2
    run_script 42
    expect_rc 0 "コメントが付いた"
    expect_out "PR #42 にコメントが付いた。"
}

t_head_changed() {
    set_pr 1 OPEN aaa111
    set_pr 2 OPEN bbb222
    run_script 42
    expect_rc 0 "head が変わった"
    expect_out "PR #42 の head が変わった。"
}

t_transient_failure_continues() {
    set_pr 1 OPEN
    echo 1 >"$FIX/pr.2.exit"
    set_pr 3 OPEN aaa111 "APPROVED"
    run_script 42
    expect_rc 0 "1回読めなかったあとに承認された"
    expect_out "PR #42 が承認された。"
}

t_repeated_failure_stops() {
    echo 1 >"$FIX/pr.1.exit"
    run_script 42
    expect_rc 1 "続けて読めない"
    expect_out "PR #42 の状態を続けて5回読めなかった。"
    expect_count 5 "5回で諦める"
    expect_beat_removed
}

t_default_interval() {
    set_pr 1 OPEN
    set_pr 3 MERGED
    run_script_default_interval 42
    expect_rc 0 "マージされた"
    [ "$SLEEPS" = "60 60" ] || die "読み直しの前に待った秒数が「$SLEEPS」で、「60 60」ではない"
}

t_vuln_operated() {
    set_pr 1 OPEN
    echo "T1 -" >"$FIX/vuln.1"
    echo "T1 T2" >"$FIX/vuln.3"
    run_script 42 --vuln
    expect_rc 0 "指摘の Issue が操作された"
    expect_out "PR #42 の脆弱性の指摘の Issue が、開発者に操作された。"
    expect_count 3 "3回目で操作された"
}

t_vuln_new_result() {
    set_pr 1 OPEN
    echo "T1 -" >"$FIX/vuln.1"
    echo "T3 -" >"$FIX/vuln.2"
    run_script 42 --vuln
    expect_rc 0 "審査の結果が新しくなった"
    expect_out "PR #42 の脆弱性の審査の結果が新しくなった。"
}

t_vuln_unreadable() {
    set_pr 1 OPEN
    run_script 42 --vuln
    expect_rc 1 "指摘の Issue を続けて読めない"
}

t_vuln_not_read_without_option() {
    set_pr 1 OPEN
    set_pr 2 MERGED
    run_script 42
    expect_rc 0 "マージされた"
    [ ! -e "$FIX/vuln-count" ] || die "--vuln が無いのに指摘の Issue を読んだ"
}

t_bad_argument() {
    run_script abc
    expect_rc 64 "PR番号でない引数"
    [ ! -f "$FIX/count" ] || die "引数が誤っているのに gh を呼んだ"
    run_script
    expect_rc 64 "引数が無い"
    run_script 42 7
    expect_rc 64 "知らない引数"
}

check_case_names

run_test "承認のレビューが新しく付いたら終わる" t_approved
run_test "待っている間は心拍のファイルに時刻を書き、終わったら消す" t_beat_written_while_waiting
run_test "前からある承認では終わらず、新しい承認で終わる" t_already_approved_waits_for_new_approval
run_test "マージされたら終わる" t_merged
run_test "動かしたときにマージ済みならすぐ終わる" t_merged_at_start
run_test "閉じられたら終わる" t_closed
run_test "変更を求めるレビューが付いたら終わる" t_changes_requested
run_test "コメントが付いたら終わる" t_comment
run_test "head が変わったら終わる" t_head_changed
run_test "1回読めなくても待ち続ける" t_transient_failure_continues
run_test "続けて5回読めなければ 1 で終わる" t_repeated_failure_stops
run_test "間隔を指定しなければ、60秒ごとに読み直す" t_default_interval
run_test "--vuln を付けると、指摘の Issue が操作されたら終わる" t_vuln_operated
run_test "--vuln を付けると、審査の結果が新しくなったら終わる" t_vuln_new_result
run_test "--vuln を付けて、指摘の Issue を続けて読めなければ 1 で終わる" t_vuln_unreadable
run_test "--vuln が無ければ、指摘の Issue を読まない" t_vuln_not_read_without_option
run_test "PR番号でない引数は 64 で終わる" t_bad_argument

finish_tests
