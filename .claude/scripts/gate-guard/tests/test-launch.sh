#!/bin/bash
# =====================================================================
# 起動のプログラム(.claude/scripts/gate-guard/launcher/launch.sh)と
# 管理者の設定の雛形(.claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json)のテスト
#
# 実行: bash .claude/scripts/gate-guard/tests/test-launch.sh
# 場合を選んで流す: KP_TEST_CASE='t_template_json' bash .claude/scripts/gate-guard/tests/test-launch.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# 場合ごとに、一時的なフォルダに bare の origin と clone を作り、origin の main に偽の見張りのプログラムを置く。
# 偽の見張りのプログラムは、受け取った引数と入力を KP_FAKE_LOG のファイルに書き、KP_FAKE_RC の終了コードで終わる。
# 起動のプログラムと clones.txt は、KP_GATE_LAUNCHER_DIR の一時的なフォルダの keirekipro-gate-guard/ に置く。
# 本物の管理者の設定のフォルダと、このリポジトリの git の設定には触れない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)と git
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
LAUNCH_SRC="$ROOT/.claude/scripts/gate-guard/launcher/launch.sh"
TEMPLATE="$ROOT/.claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git(Windows では Git for Windows)に渡すので、Windows ではドライブ文字の形にする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# 開発者の PC の git の設定と、テストを流す会話の環境を、テストに持ち込まない
: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset GIT_DIR GIT_WORK_TREE CLAUDE_PROJECT_DIR KP_FAKE_RC KP_FAKE_STDOUT KP_FAKE_STDERR
L_PROJECT=""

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
        # 通った場合も、info: で始まる行(性能の場合の時間など)は出す
        printf '%s\n' "$out" | sed -n 's/^info: /    /p'
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

# ---------------------------------------------------------------------
# テストの共通の準備の処理

# 偽の見張りのプログラム。受け取った引数と入力を KP_FAKE_LOG に書き、KP_FAKE_STDOUT と KP_FAKE_STDERR を出し、
# KP_FAKE_RC の終了コードで終わる
IFS= read -r -d '' FAKE_GUARD <<'PERL' || true
use strict;
use warnings;
my $in = do { local $/; <STDIN> };
open my $fh, '>>', $ENV{KP_FAKE_LOG} or die "log: $!";
print $fh 'ARGS:', join(' ', @ARGV), "\n", 'INPUT:', (defined $in ? $in : ''), "\n";
close $fh;
print STDOUT $ENV{KP_FAKE_STDOUT} if defined $ENV{KP_FAKE_STDOUT};
print STDERR $ENV{KP_FAKE_STDERR} if defined $ENV{KP_FAKE_STDERR};
exit(defined $ENV{KP_FAKE_RC} ? $ENV{KP_FAKE_RC} : 0);
PERL

# 場合ごとのフォルダに、bare の origin と clone を作り、起動のプログラムと clones.txt を置く。
# 2つ目の引数に noguard を渡すと、origin の main に見張りのプログラムを置かない。
# 決める変数: CASE_DIR ORIGIN CLONE CLONE_GIT LDIR KP_GATE_LAUNCHER_DIR KP_FAKE_LOG
setup_case() { # <場合の名前> [noguard]
    CASE_DIR="$WORK/$1"
    ORIGIN="$CASE_DIR/origin.git"
    CLONE="$CASE_DIR/clone"
    local seed="$CASE_DIR/seed"
    mkdir -p "$CASE_DIR" || return 1
    git init -q --bare -b main "$ORIGIN" || return 1
    git init -q -b main "$seed" || return 1
    printf 'readme\n' >"$seed/README.md"
    if [ "${2:-}" != noguard ]; then
        mkdir -p "$seed/.claude/scripts/gate-guard" || return 1
        printf '%s' "$FAKE_GUARD" >"$seed/.claude/scripts/gate-guard/guard.pl" || return 1
    fi
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m seed || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    git clone -q "$ORIGIN" "$CLONE" || return 1
    CLONE_GIT=$(git -C "$CLONE" rev-parse --path-format=absolute --git-common-dir) || return 1
    export KP_GATE_LAUNCHER_DIR="$CASE_DIR/launcher"
    LDIR="$KP_GATE_LAUNCHER_DIR/keirekipro-gate-guard"
    mkdir -p "$LDIR" || return 1
    cp "$LAUNCH_SRC" "$LDIR/launch.sh" || return 1
    printf '%s\t%s\n' "$CLONE_GIT" "$CLONE" >"$LDIR/clones.txt"
    export KP_FAKE_LOG="$CASE_DIR/fake.log"
    rm -f "$KP_FAKE_LOG"
}

# PreToolUse のフックの入力の JSON を出す。tool_input は <鍵> <値> の組で渡す
hook_input() { # <cwd> <ツールの名前> [<鍵> <値>]...
    perl -MJSON::PP -e '
        my ($cwd, $tool, %ti) = @ARGV;
        print JSON::PP->new->canonical->encode({session_id => "s1", cwd => $cwd,
            hook_event_name => "PreToolUse", tool_name => $tool, tool_input => {%ti}});
    ' "$@"
}

# 起動のプログラムに JSON を渡して動かす。終了コードを L_RC に、標準出力と標準エラーを L_OUT と L_ERR のファイルに置く
run_launch() { # <イベント> <JSON>
    L_OUT="$CASE_DIR/out.txt"
    L_ERR="$CASE_DIR/err.txt"
    # このプロジェクトの会話の設定が効かない会話と同じく、Git Bash の引数の書き換えを止める設定が無い環境で動かす
    printf '%s' "$2" | env -u MSYS2_ARG_CONV_EXCL -u MSYS_NO_PATHCONV CLAUDE_PROJECT_DIR="$L_PROJECT" \
        bash "$LDIR/launch.sh" "$1" >"$L_OUT" 2>"$L_ERR"
    L_RC=$?
}

expect_rc() { # <終了コード> <説明>
    [ "$L_RC" = "$1" ] && return 0
    echo "$2: 終了コードが $L_RC で、$1 ではない"
    echo "標準出力:"
    cat "$L_OUT"
    echo "標準エラー:"
    cat "$L_ERR"
    return 1
}

expect_guard_ran() { # <説明>
    [ -s "$KP_FAKE_LOG" ] && return 0
    echo "$1: 見張りのプログラムが動かなかった"
    return 1
}

expect_guard_not_ran() { # <説明>
    [ ! -e "$KP_FAKE_LOG" ] && return 0
    echo "$1: 見張りのプログラムが動いた"
    cat "$KP_FAKE_LOG"
    return 1
}

# パスの区切りを \ にし、大文字にする(Windows の Claude Code の入力の書き方を真似る)
win_upper() { # <パス>
    perl -e 'my $p = shift; $p =~ tr{/}{\\}; print uc $p' "$1"
}

# ---------------------------------------------------------------------
# 場合

t_template_json() {
    perl -MJSON::PP -e '
        my $file = shift;
        open my $fh, "<:raw", $file or die "$file: $!\n";
        my $j = JSON::PP->new->utf8->decode(do { local $/; <$fh> });
        my %want = (PreToolUse => "*", UserPromptSubmit => undef, ConfigChange => "project_settings");
        for my $event (sort keys %want) {
            my $groups = $j->{hooks}{$event} or die "$event のフックが無い\n";
            die "$event のフックの組が1つでない\n" unless @$groups == 1;
            my $g = $groups->[0];
            if (defined $want{$event}) {
                die "$event の matcher が $want{$event} でない\n" unless defined $g->{matcher} && $g->{matcher} eq $want{$event};
            } else {
                die "$event に matcher がある\n" if exists $g->{matcher};
            }
            die "$event のフックが1つでない\n" unless @{ $g->{hooks} } == 1;
            my $h = $g->{hooks}[0];
            die "$event のフックが command でない\n" unless $h->{type} eq "command";
            die "$event のフックの時間の上限が30秒でない\n" unless $h->{timeout} == 30;
            my $cmd = qq{bash "\@\@LAUNCHER_DIR\@\@/keirekipro-gate-guard/launch.sh" $event};
            die "$event のコマンドが違う: $h->{command}\n" unless $h->{command} eq $cmd;
        }
        die "知らないイベントのフックがある\n" unless keys %{ $j->{hooks} } == 3;
    ' "$TEMPLATE"
}

t_registered_cwd_runs_guard() {
    setup_case registered || return 1
    local input
    input=$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string b)
    KP_FAKE_RC=0 KP_FAKE_STDOUT='fake-out' KP_FAKE_STDERR='fake-err' run_launch PreToolUse "$input"
    expect_rc 0 "見張りが0で終わったとき" || return 1
    [ "$(cat "$L_OUT")" = fake-out ] || { echo "標準出力をそのまま返していない: $(cat "$L_OUT")"; return 1; }
    [ "$(cat "$L_ERR")" = fake-err ] || { echo "標準エラーをそのまま返していない: $(cat "$L_ERR")"; return 1; }
    grep -Fqx "ARGS:--event PreToolUse --clone $CLONE_GIT" "$KP_FAKE_LOG" ||
        { echo "見張りに渡した引数が違う"; cat "$KP_FAKE_LOG"; return 1; }
    grep -Fqx "INPUT:$input" "$KP_FAKE_LOG" || { echo "見張りに渡した入力が違う"; cat "$KP_FAKE_LOG"; return 1; }

    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=2 KP_FAKE_STDERR='fake-deny' run_launch PreToolUse "$input"
    expect_rc 2 "見張りが2で終わったとき" || return 1
    [ "$(cat "$L_ERR")" = fake-deny ] || { echo "止めた理由をそのまま返していない: $(cat "$L_ERR")"; return 1; }

    # 本体のフォルダの外の worktree が cwd でも、共通の git のフォルダで当たる
    git -C "$CLONE" worktree add -q "$CASE_DIR/wt" -b wt || return 1
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=0 run_launch PreToolUse "$(hook_input "$CASE_DIR/wt" Edit file_path "$CASE_DIR/wt/x.txt")"
    expect_rc 0 "cwd が worktree のとき" || return 1
    expect_guard_ran "cwd が worktree のとき" || return 1

    # 見張りのプログラムが異常に終わったときは止める
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=255 run_launch PreToolUse "$input"
    expect_rc 2 "見張りが異常に終わったとき" || return 1
    grep -q '異常に終わった' "$L_ERR" || { echo "異常に終わった理由が無い"; cat "$L_ERR"; return 1; }

    # cwd が外でも、CLAUDE_PROJECT_DIR が登録した clone の中なら動かす
    mkdir -p "$CASE_DIR/other" || return 1
    rm -f "$KP_FAKE_LOG"
    L_PROJECT="$CLONE"
    KP_FAKE_RC=0 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Bash command 'echo x')"
    L_PROJECT=""
    expect_rc 0 "CLAUDE_PROJECT_DIR だけが登録した clone の中のとき" || return 1
    expect_guard_ran "CLAUDE_PROJECT_DIR だけが登録した clone の中のとき" || return 1
}

t_non_ascii_path() {
    setup_case ascii || return 1
    # 日本語を含むフォルダの clone を登録する
    local jp="$CASE_DIR/山田" jp_git
    mkdir -p "$jp" "$CASE_DIR/other" || return 1
    git clone -q "$ORIGIN" "$jp/clone" || return 1
    git -C "$jp/clone" worktree add -q "$jp/wt" -b wt || return 1
    jp_git=$(git -C "$jp/clone" rev-parse --path-format=absolute --git-common-dir) || return 1
    printf '%s\t%s\n' "$jp_git" "$jp/clone" >"$LDIR/clones.txt"
    mkdir -p "$jp_git/keirekipro-gate-guard" || return 1
    printf '%s\n' "$jp/wt" >"$jp_git/keirekipro-gate-guard/worktrees.txt"
    L_PROJECT="$CASE_DIR/other"

    # cwd が外の会話から、worktree の保護のパスを \ の区切りと大文字で書いた入力
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Write file_path "$(win_upper "$jp/wt/.claude/settings.json")" content x)"
    expect_rc 2 "入力に日本語を含む worktree のパスがあるとき" || return 1
    expect_guard_ran "入力に日本語を含む worktree のパスがあるとき" || return 1

    # 本体のフォルダのパス
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Bash command "echo x > '$jp/clone/.claude/settings.json'")"
    expect_rc 2 "入力に日本語を含む本体のフォルダのパスがあるとき" || return 1
    expect_guard_ran "入力に日本語を含む本体のフォルダのパスがあるとき" || return 1

    # cwd が日本語を含む clone の中
    rm -f "$KP_FAKE_LOG"
    L_PROJECT=""
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$jp/clone" Bash command 'echo x')"
    expect_rc 2 "cwd が日本語を含む clone の中のとき" || return 1
    expect_guard_ran "cwd が日本語を含む clone の中のとき" || return 1
}

t_other_events_and_bad_input() {
    setup_case events noguard || return 1
    # 見張りのプログラムを取り出せないとき、ConfigChange は local_settings のほかを止める
    run_launch ConfigChange "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\",\"hook_event_name\":\"ConfigChange\",\"source\":\"project_settings\"}"
    expect_rc 2 "見張りのプログラムが無いときの ConfigChange の project_settings" || return 1
    run_launch ConfigChange "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\",\"hook_event_name\":\"ConfigChange\",\"source\":\"local_settings\"}"
    expect_rc 0 "見張りのプログラムが無いときの ConfigChange の local_settings" || return 1

    # UserPromptSubmit は依頼を止めず、理由と戻し方を会話の文脈に足す
    run_launch UserPromptSubmit "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"x\"}"
    expect_rc 0 "見張りのプログラムが無いときの UserPromptSubmit" || return 1
    grep -q 'git fetch origin' "$L_OUT" || { echo "UserPromptSubmit の出力に git fetch origin の案内が無い"; cat "$L_OUT"; return 1; }

    # 知らないイベントは止める
    run_launch Stop "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\"}"
    expect_rc 2 "知らないイベント" || return 1

    # JSON として読めない入力は、登録したすべての clone で見張りを動かす
    setup_case events_bad || return 1
    KP_FAKE_RC=2 run_launch PreToolUse 'not json'
    expect_rc 2 "JSON として読めない入力" || return 1
    expect_guard_ran "JSON として読めない入力" || return 1
}

t_user_prompt_merge() {
    setup_case merge || return 1
    local b="$CASE_DIR/clone-b" b_git
    git clone -q "$ORIGIN" "$b" || return 1
    b_git=$(git -C "$b" rev-parse --path-format=absolute --git-common-dir) || return 1
    printf '%s\t%s\n' "$b_git" "$b" >>"$LDIR/clones.txt"
    # cwd の clone と、入力の文字に本体のフォルダがある clone の、2つで見張りが動く
    KP_FAKE_RC=0 KP_FAKE_STDOUT='{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"ctx"}}' \
        run_launch UserPromptSubmit "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"$b\"}"
    expect_rc 0 "2つの clone の UserPromptSubmit" || return 1
    [ "$(grep -c '^ARGS:' "$KP_FAKE_LOG")" = 2 ] || { echo "見張りが2回動いていない"; cat "$KP_FAKE_LOG"; return 1; }
    perl -MJSON::PP -e '
        my $raw = do { local $/; <STDIN> };
        my $j = JSON::PP->new->utf8->decode($raw);
        my $ctx = $j->{hookSpecificOutput}{additionalContext};
        die "hookEventName が違う\n" unless $j->{hookSpecificOutput}{hookEventName} eq "UserPromptSubmit";
        die "2つの出力の文が1つにまとまっていない: $ctx\n" unless $ctx eq "ctx\n\nctx";
    ' <"$L_OUT" || { echo "出力:"; cat "$L_OUT"; return 1; }

    # 片方の clone の origin の main に見張りのプログラムが無いときも、依頼は止めずに、
    # もう片方の見張りの出力と、取り出せなかった理由の両方を1つの JSON にまとめる
    git -C "$b" update-ref refs/remotes/origin/main "$(git -C "$b" commit-tree "$(git -C "$b" mktree </dev/null)" -m empty)" || return 1
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=0 KP_FAKE_STDOUT='{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"ctx"}}' \
        run_launch UserPromptSubmit "{\"session_id\":\"s1\",\"cwd\":\"$CLONE\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"$b\"}"
    expect_rc 0 "片方の clone に見張りのプログラムが無い UserPromptSubmit" || return 1
    perl -MJSON::PP -e '
        my $raw = do { local $/; <STDIN> };
        my $ctx = JSON::PP->new->utf8->decode($raw)->{hookSpecificOutput}{additionalContext};
        die "見張りの出力が無い: $ctx\n" unless $ctx =~ /\Actx\n\n/;
        die "取り出せなかった理由が無い: $ctx\n" unless $ctx =~ /git fetch origin/;
    ' <"$L_OUT" || { echo "出力:"; cat "$L_OUT"; return 1; }
}

t_outside_text_match() {
    setup_case text || return 1
    mkdir -p "$CASE_DIR/other" || return 1
    git -C "$CLONE" worktree add -q "$CASE_DIR/wt" -b wt || return 1
    mkdir -p "$CLONE_GIT/keirekipro-gate-guard" || return 1
    # 本体のフォルダは worktrees.txt に書かない。本体のフォルダは clones.txt の2つ目の列だけで当てる
    printf '%s\n' "$CASE_DIR/wt" >"$CLONE_GIT/keirekipro-gate-guard/worktrees.txt"
    L_PROJECT="$CASE_DIR/other"

    # worktrees.txt の worktree のパスを、区切りを \ にして大文字で書いた入力
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Write file_path "$(win_upper "$CASE_DIR/wt/.claude/settings.json")" content x)"
    expect_rc 2 "入力に worktree のパスがあるとき" || return 1
    expect_guard_ran "入力に worktree のパスがあるとき" || return 1

    # clones.txt の本体のフォルダのパスがコマンドの中にある入力
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=0 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Bash command "echo x > '$(win_upper "$CLONE")/.claude/settings.json'")"
    expect_rc 0 "入力に本体のフォルダのパスがあるとき" || return 1
    expect_guard_ran "入力に本体のフォルダのパスがあるとき" || return 1

    # 区切りを2つ続けて書いた worktree のパスも当てる
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Bash command "echo x > \"$(win_upper "$CASE_DIR/wt/.claude/settings.json" | sed 's/\\/\\\\/g')\"")"
    expect_rc 2 "入力に区切りを2つ続けた worktree のパスがあるとき" || return 1
    expect_guard_ran "入力に区切りを2つ続けた worktree のパスがあるとき" || return 1

    # Windows では、Git Bash の /c/... の書き方の worktree のパスも当てる
    case "$CASE_DIR" in
        [A-Za-z]:/*)
            local msys
            msys=$(perl -e 'my $p = shift; $p =~ s{\A([A-Za-z]):}{"/" . lc $1}e; print $p' "$CASE_DIR/wt")
            rm -f "$KP_FAKE_LOG"
            KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Bash command "echo x > $msys/.claude/settings.json")"
            expect_rc 2 "入力に /c/... の書き方の worktree のパスがあるとき" || return 1
            expect_guard_ran "入力に /c/... の書き方の worktree のパスがあるとき" || return 1
            ;;
    esac

    # 登録した clone のパスが無い入力では動かさない
    rm -f "$KP_FAKE_LOG"
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/other" Write file_path "$CASE_DIR/other/x.txt" content x)"
    expect_rc 0 "入力に登録した clone のパスが無いとき" || return 1
    expect_guard_not_ran "入力に登録した clone のパスが無いとき" || return 1
}

t_no_guard_on_origin_blocks() {
    setup_case noguard noguard || return 1
    run_launch PreToolUse "$(hook_input "$CLONE" Bash command 'echo hello')"
    expect_rc 2 "見張りのプログラムが無いときのほかのコマンド" || return 1
    grep -q 'git fetch origin' "$L_ERR" || { echo "git fetch origin の案内が無い"; cat "$L_ERR"; return 1; }
    run_launch PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string b)"
    expect_rc 2 "見張りのプログラムが無いときの Edit" || return 1
    run_launch PreToolUse "$(hook_input "$CLONE" Bash command 'git fetch origin')"
    expect_rc 0 "見張りのプログラムが無いときの git fetch origin" || return 1
    run_launch PreToolUse "$(hook_input "$CLONE" Bash command 'git fetch origin && echo x')"
    expect_rc 2 "見張りのプログラムが無いときの git fetch origin のあとにコマンドを続けたもの" || return 1
}

t_unregistered_and_read_only_pass() {
    setup_case unregistered || return 1
    git clone -q "$ORIGIN" "$CASE_DIR/another" || return 1
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CASE_DIR/another" Edit file_path "$CASE_DIR/another/.claude/settings.json" old_string a new_string b)"
    expect_rc 0 "登録していない clone の会話" || return 1
    expect_guard_not_ran "登録していない clone の会話" || return 1

    mkdir -p "$CLONE_GIT/keirekipro-gate-guard" || return 1
    printf 'Read\nGrep\n' >"$CLONE_GIT/keirekipro-gate-guard/read-only-tools.txt"
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CLONE" Read file_path "$CLONE/.claude/settings.json")"
    expect_rc 0 "登録した clone の会話の読むだけのツール" || return 1
    expect_guard_not_ran "登録した clone の会話の読むだけのツール" || return 1

    # 読むだけのツールでなければ、同じ会話で見張りを動かす
    KP_FAKE_RC=2 run_launch PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE/.claude/settings.json" old_string a new_string b)"
    expect_rc 2 "登録した clone の会話の Edit" || return 1
    expect_guard_ran "登録した clone の会話の Edit" || return 1
}

t_perf_unregistered() {
    setup_case perf || return 1
    git clone -q "$ORIGIN" "$CASE_DIR/another" || return 1
    mkdir -p "$CLONE_GIT/keirekipro-gate-guard" || return 1
    printf '%s\n' "$CLONE" >"$CLONE_GIT/keirekipro-gate-guard/worktrees.txt"
    printf 'Read\n' >"$CLONE_GIT/keirekipro-gate-guard/read-only-tools.txt"
    local input start end avg i
    input=$(hook_input "$CASE_DIR/another" Edit file_path "$CASE_DIR/another/README.md" old_string a new_string b)
    start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        run_launch PreToolUse "$input"
        expect_rc 0 "登録していない clone の会話の $i 回目" || return 1
    done
    end=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
    expect_guard_not_ran "登録していない clone の会話" || return 1
    avg=$(perl -e 'printf "%.3f", ($ARGV[1] - $ARGV[0]) / 20' "$start" "$end")
    echo "info: 登録していない clone の会話での1回の時間の平均: ${avg}秒"
    perl -e 'exit($ARGV[0] <= 1 ? 0 : 1)' "$avg" || { echo "1回の時間の平均が1秒を超えた"; return 1; }
}

# ---------------------------------------------------------------------

# 知らない名前を選んだら、何も流さずに失敗する
for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_*) declare -F "$want" >/dev/null && continue ;;
    esac
    echo "どの場合にも合わない名前: $want" >&2
    exit 2
done

run_test "管理者の設定の雛形: JSON として読め、PreToolUse と UserPromptSubmit と ConfigChange のフックが目印 @@LAUNCHER_DIR@@ の起動のプログラムを動かす" t_template_json
run_test "cwd が登録した clone の中なら見張りを動かし、終了コードと出力をそのまま返す(要件2の2)" t_registered_cwd_runs_guard
run_test "cwd と CLAUDE_PROJECT_DIR が登録した clone の外でも、入力の文字に登録した clone の worktree のパスがあれば見張りを動かす(要件2の2)" t_outside_text_match
run_test "origin の main に見張りのプログラムが無いと、git fetch origin だけのコマンドのほかは止まる(要件2の1)" t_no_guard_on_origin_blocks
run_test "登録していない clone の会話と読むだけのツールでは、見張りを動かさずに終了コード0で終わる(要件3の1)" t_unregistered_and_read_only_pass
run_test "日本語を含むフォルダの clone も、cwd と入力の文字で当てて見張りを動かす(要件2の2)" t_non_ascii_path
run_test "見張りのプログラムが無いとき、ConfigChange は local_settings のほかを止め、UserPromptSubmit は止めずに理由を足す。知らないイベントは止め、読めない入力は見張りに渡す(要件2の1)" t_other_events_and_bad_input
run_test "UserPromptSubmit で2つの clone の見張りが動くと、出力を1つの JSON にまとめる" t_user_prompt_merge
run_test "性能:登録していない clone の会話で、起動のプログラムの1回の時間の平均が1秒以内である" t_perf_unregistered

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
