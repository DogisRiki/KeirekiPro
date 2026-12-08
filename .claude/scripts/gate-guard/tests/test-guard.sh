#!/bin/bash
# =====================================================================
# 見張りのプログラム(.claude/scripts/gate-guard/guard.pl)のテスト
#
# 実行: bash .claude/scripts/gate-guard/tests/test-guard.sh
# 場合を選んで流す: KP_TEST_CASE='t_path_norm_windows' bash .claude/scripts/gate-guard/tests/test-guard.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# 場合ごとに、一時的なフォルダに bare の origin と clone を作り、origin の main に保護の一覧と見張りのプログラムを置く。
# 見張りのプログラムには、フックの入力の JSON を標準入力で渡し、終了コードと標準出力と標準エラーを受け取る。
# 本物の管理者の設定のフォルダと、このリポジトリの git の設定には触れない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.38 以上
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
GUARD="$ROOT/.claude/scripts/gate-guard/guard.pl"
LIST="$ROOT/.claude/scripts/gate-guard/protected.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git(Windows では Git for Windows)に渡すので、Windows ではドライブ文字の形にする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# 開発者の PC の git の設定と、テストを流す会話の環境を、テストに持ち込まない
: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset GIT_DIR GIT_WORK_TREE KP_GUARD_OS
G_PROJECT=""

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

# ---------------------------------------------------------------------
# テストの共通の準備の処理

# 場合ごとのフォルダに、bare の origin と clone を作る。
# origin の main には、保護の一覧と見張りのプログラムと、会話の設定とフックの見本を置く。
# 決める変数: CASE_DIR ORIGIN CLONE CLONE_GIT
setup_repo() { # <場合の名前>
    CASE_DIR="$WORK/$1"
    ORIGIN="$CASE_DIR/origin.git"
    CLONE="$CASE_DIR/clone"
    CLONE_GIT="$CLONE/.git"
    local seed="$CASE_DIR/seed"
    mkdir -p "$CASE_DIR" || return 1
    git init -q --bare -b main "$ORIGIN" || return 1
    git init -q -b main "$seed" || return 1
    mkdir -p "$seed/.claude/scripts/gate-guard" "$seed/.claude/hooks" || return 1
    cp "$LIST" "$seed/.claude/scripts/gate-guard/protected.json" || return 1
    cp "$GUARD" "$seed/.claude/scripts/gate-guard/guard.pl" || return 1
    printf '{}\n' >"$seed/.claude/settings.json"
    printf '#!/bin/bash\nexit 0\n' >"$seed/.claude/hooks/sample.sh"
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m seed || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    git clone -q "$ORIGIN" "$CLONE" || return 1
}

# clone に worktree を足す
add_worktree() { # <フォルダ> <ブランチ>
    git -C "$CLONE" worktree add -q "$1" -b "$2" || return 1
}

# 外の作業フォルダの記録を、設計の「データの形」の形で書く
write_gate_work_record() { # <記録の名前> <ブランチ> <外の作業フォルダ> <会話の作業フォルダ>
    mkdir -p "$CLONE_GIT/keirekipro-gate-work" || return 1
    perl -MJSON::PP -e '
        my ($file, $branch, $folder, $origin) = @ARGV;
        open my $fh, ">", $file or die "$file: $!";
        print $fh JSON::PP->new->canonical->encode({branch => $branch, folder => $folder,
            origin_folder => $origin, created_at => "2026-12-08T00:00:00Z"});
    ' "$CLONE_GIT/keirekipro-gate-work/$1.json" "$2" "$3" "$4"
}

# PreToolUse のフックの入力の JSON を出す。tool_input は <鍵> <値> の組で渡す
hook_input() { # <cwd> <ツールの名前> [<鍵> <値>]...
    perl -MJSON::PP -e '
        my ($cwd, $tool, %ti) = @ARGV;
        print JSON::PP->new->canonical->encode({session_id => "s1", cwd => $cwd,
            hook_event_name => "PreToolUse", tool_name => $tool, tool_input => {%ti}});
    ' "$@"
}

# 見張りのプログラムに JSON を渡して動かす。終了コードを G_RC に、標準出力と標準エラーを G_OUT と G_ERR のファイルに置く
run_guard() { # <イベント> <JSON>
    G_OUT="$CASE_DIR/out.txt"
    G_ERR="$CASE_DIR/err.txt"
    printf '%s' "$2" | CLAUDE_PROJECT_DIR="$G_PROJECT" perl "$GUARD" --event "$1" --clone "$CLONE_GIT" >"$G_OUT" 2>"$G_ERR"
    G_RC=$?
}

# 見張りのプログラムを部品として読み込み、perl のコードを動かす。コードの中の @ARGV は残りの引数
guard_eval() { # <perl のコード> [<引数>]...
    local code="$1"
    shift
    CLAUDE_PROJECT_DIR="$G_PROJECT" perl -e "require shift @ARGV; $code" "$GUARD" "$@"
}

expect_rc() { # <期待する終了コード> <説明>
    if [ "$G_RC" -ne "$1" ]; then
        echo "$2: 終了コードが $1 でなく $G_RC だった"
        echo "--- 標準出力"
        cat "$G_OUT"
        echo "--- 標準エラー"
        cat "$G_ERR"
        return 1
    fi
}

# ---------------------------------------------------------------------
# パスの正規化

# 同じファイルを指す書き方ごとに「正規化したパス<タブ>属する worktree」を出し、
# 区切りと .. と . と相対のパスの違いで同じになることと、大文字と小文字の違いの扱いを、OS ごとに確かめる
path_norm_case() { # <KP_GUARD_OS の値> <大文字と小文字を同じに扱うか 1|0>
    local os="$1" fold="$2" wt lines first upper
    setup_repo "norm-$os" || return 1
    wt="$CLONE/.claude/worktrees/wt1"
    add_worktree "$wt" wt1 || return 1
    local back
    back=$(printf '%s' "$wt/.claude/settings.json" | tr '/' '\\')
    lines=$(KP_GUARD_OS="$os" guard_eval '
        my ($clone, $cwd, @paths) = @ARGV;
        my $ctx = load_context(clone => $clone, cwd => $cwd, project_dir => "");
        for my $p (@paths) {
            my $n = norm_path($p, $cwd);
            print $n, "\t", (worktree_of($ctx, $n) // "(無い)"), "\n";
        }
    ' "$CLONE_GIT" "$wt" \
        "$wt/.claude/settings.json" \
        "$back" \
        "$wt/.claude/hooks/../settings.json" \
        "$wt/./.claude//settings.json" \
        ".claude\\settings.json" \
        "$(printf '%s' "$wt/.CLAUDE/Settings.JSON" | tr 'a-z' 'A-Z')") || {
        echo "見張りのプログラムを部品として読み込めなかった"
        echo "$lines"
        return 1
    }
    echo "--- KP_GUARD_OS=$os の結果"
    echo "$lines"
    first=$(printf '%s\n' "$lines" | sed -n 1p)
    case "$first" in
        *"	(無い)") echo "worktree が決まらなかった"; return 1 ;;
    esac
    # worktree は、clone の本体のフォルダでなく、パスを含むもっとも長い wt1 になる
    case "$(printf '%s' "$first" | cut -f2)" in
        */wt1) ;;
        *) echo "もっとも長い worktree の wt1 にならなかった"; return 1 ;;
    esac
    if [ "$(printf '%s\n' "$lines" | sed -n 1,5p | sort -u | wc -l | tr -d ' ')" -ne 1 ]; then
        echo "区切りと .. と . と相対のパスの違いで、同じパスと worktree にならなかった"
        return 1
    fi
    upper=$(printf '%s\n' "$lines" | sed -n 6p)
    if [ "$fold" = 1 ] && [ "$upper" != "$first" ]; then
        echo "大文字と小文字を同じに扱わなかった"
        return 1
    fi
    if [ "$fold" = 0 ] && [ "$upper" = "$first" ]; then
        echo "大文字と小文字を区別しなかった"
        return 1
    fi
}

t_path_norm_windows() { path_norm_case cygwin 1; }
t_path_norm_macos() { path_norm_case darwin 1; }
t_path_norm_linux() { path_norm_case linux 0; }

# ---------------------------------------------------------------------
# 外の作業フォルダの見分け

# 見分けの結果を 1 か 0 で出す
is_outside() { # <パス> [<cwd>]
    guard_eval '
        my ($clone, $cwd, $path) = @ARGV;
        my $ctx = load_context(clone => $clone, cwd => $cwd, project_dir => $ENV{CLAUDE_PROJECT_DIR});
        print is_outside_folder($ctx, norm_path($path, $cwd)) ? 1 : 0;
    ' "$CLONE_GIT" "${2:-$CLONE}" "$1"
}

t_outside_folder_all_conditions() {
    local gw r
    setup_repo outside-ok || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    r=$(is_outside "$gw") || return 1
    [ "$r" = 1 ] || { echo "4つの条件を満たす worktree を外の作業フォルダとして扱わなかった: $r"; return 1; }
}

t_outside_folder_missing_condition() {
    local gw other plain r bad=0
    setup_repo outside-ng || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1

    # 1つ目: 外の作業フォルダの記録が無い
    r=$(is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "記録が無いのに外の作業フォルダとして扱った"; bad=1; }

    # 1つ目: 記録の folder がほかのフォルダを指す
    write_gate_work_record feat feat "$CLONE/.claude/worktrees/gate-work-other" "$CLONE" || return 1
    r=$(is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "記録の folder が違うのに外の作業フォルダとして扱った"; bad=1; }

    # 2つ目: 記録の origin_folder の .claude/worktrees/gate-work- の下に無い
    other="$CASE_DIR/elsewhere/gate-work-feat2"
    add_worktree "$other" feat2 || return 1
    write_gate_work_record feat2 feat2 "$other" "$CLONE" || return 1
    r=$(is_outside "$other") || return 1
    [ "$r" = 0 ] || { echo "gate-work- の下に無いのに外の作業フォルダとして扱った"; bad=1; }

    # 3つ目: git に登録された worktree でない
    plain="$CLONE/.claude/worktrees/gate-work-plain"
    mkdir -p "$plain" || return 1
    write_gate_work_record plain plain "$plain" "$CLONE" || return 1
    r=$(is_outside "$plain") || return 1
    [ "$r" = 0 ] || { echo "git に登録されていないフォルダを外の作業フォルダとして扱った"; bad=1; }

    # 4つ目: 会話の場所である(cwd と CLAUDE_PROJECT_DIR のそれぞれ)
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    r=$(is_outside "$gw" "$gw") || return 1
    [ "$r" = 0 ] || { echo "cwd の場所を外の作業フォルダとして扱った"; bad=1; }
    r=$(G_PROJECT="$gw" is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "CLAUDE_PROJECT_DIR の場所を外の作業フォルダとして扱った"; bad=1; }

    # 4つ目: 本体のフォルダである。1つ目から3つ目の条件を満たすように、本体のフォルダが
    # <host>/.claude/worktrees/gate-work-main の形になる別の clone を作り、cwd をその clone のほかの worktree にする
    local host="$CASE_DIR/host" main_clone side
    main_clone="$host/.claude/worktrees/gate-work-main"
    git clone -q "$ORIGIN" "$main_clone" || return 1
    side="$CASE_DIR/side"
    git -C "$main_clone" worktree add -q "$side" -b side || return 1
    r=$(
        CLONE="$main_clone"
        CLONE_GIT="$main_clone/.git"
        write_gate_work_record main main "$main_clone" "$host" || exit 1
        is_outside "$main_clone" "$side"
    ) || return 1
    [ "$r" = 0 ] || { echo "本体のフォルダを外の作業フォルダとして扱った"; bad=1; }

    [ "$bad" -eq 0 ]
}

# ---------------------------------------------------------------------
# 見張りの記録

t_records_written() {
    local rec
    setup_repo records || return 1
    rec="$CLONE_GIT/keirekipro-gate-guard"
    # 10秒より古い錠は壊れたものとして消される
    mkdir -p "$rec/lock" || return 1
    perl -e 'utime time - 60, time - 60, $ARGV[0] or die' "$rec/lock" || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Read file_path "$CLONE/README.md")"
    expect_rc 0 "保護の一覧を読めるときの Read" || return 1
    [ -f "$rec/worktrees.txt" ] || { echo "worktrees.txt が無い"; return 1; }
    [ -f "$rec/read-only-tools.txt" ] || { echo "read-only-tools.txt が無い"; return 1; }
    [ ! -d "$rec/lock" ] || { echo "錠が残っている"; return 1; }
    grep -qx "$CLONE" "$rec/worktrees.txt" || { echo "worktrees.txt に本体のフォルダが無い"; cat "$rec/worktrees.txt"; return 1; }
    grep -qx 'Read' "$rec/read-only-tools.txt" || { echo "read-only-tools.txt に Read が無い"; cat "$rec/read-only-tools.txt"; return 1; }
    grep -qx 'mcp__ccd_turn__wrap_up' "$rec/read-only-tools.txt" || { echo "read-only-tools.txt に一覧の最後の道具が無い"; return 1; }
}

# ---------------------------------------------------------------------
# 失敗したとき

# 手元の origin/main を消して、保護の一覧を読めなくする
break_list() {
    git -C "$CLONE" update-ref -d refs/remotes/origin/main || return 1
}

t_fail_unreadable_list_denies() {
    setup_repo fail-list || return 1
    break_list || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string b)"
    expect_rc 2 "保護の一覧を読めないときの Edit" || return 1
    grep -q 'git fetch origin' "$G_ERR" || { echo "理由に git fetch origin が無い"; cat "$G_ERR"; return 1; }
    grep -q 'install-launcher.sh install' "$G_ERR" || { echo "理由に起動の部品の入れ直しが無い"; cat "$G_ERR"; return 1; }
}

t_fail_fetch_origin_passes() {
    local bad=0
    setup_repo fail-fetch || return 1
    break_list || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'git fetch origin')"
    expect_rc 0 "保護の一覧を読めないときの git fetch origin" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" PowerShell command '  git fetch origin  ')"
    expect_rc 0 "保護の一覧を読めないときの PowerShell の git fetch origin" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'git fetch origin && git merge origin/main')"
    expect_rc 2 "git fetch origin だけでないコマンド" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Bash command "$(printf 'git fetch\norigin')")"
    expect_rc 2 "改行で区切った git fetch と origin" || bad=1
    run_guard PreToolUse '{"tool_name": "Bash", "tool_input": {"command": "git fetch origin"'
    expect_rc 2 "JSON として読めない入力" || bad=1
    [ "$bad" -eq 0 ]
}

t_fail_other_events() {
    local bad=0
    setup_repo fail-events || return 1
    break_list || return 1
    run_guard UserPromptSubmit "{\"session_id\": \"s1\", \"cwd\": \"$CLONE\", \"hook_event_name\": \"UserPromptSubmit\", \"prompt\": \"x\"}"
    expect_rc 0 "UserPromptSubmit は止めない" || bad=1
    perl -MJSON::PP -e '
        local $/; my $o = decode_json(<STDIN>);
        my $c = $o->{hookSpecificOutput}{additionalContext} // "";
        exit($o->{hookSpecificOutput}{hookEventName} eq "UserPromptSubmit" && $c =~ /git fetch origin/ ? 0 : 1);
    ' <"$G_OUT" || { echo "UserPromptSubmit の標準出力に、git fetch origin を書いた additionalContext が無い"; cat "$G_OUT"; bad=1; }
    run_guard ConfigChange "{\"session_id\": \"s1\", \"cwd\": \"$CLONE\", \"hook_event_name\": \"ConfigChange\", \"source\": \"project_settings\", \"file_path\": \"$CLONE/.claude/settings.json\"}"
    expect_rc 2 "ConfigChange の project_settings は止める" || bad=1
    run_guard ConfigChange "{\"session_id\": \"s1\", \"cwd\": \"$CLONE\", \"hook_event_name\": \"ConfigChange\", \"source\": \"local_settings\", \"file_path\": \"$CLONE/.claude/settings.local.json\"}"
    expect_rc 0 "ConfigChange の local_settings は止めない" || bad=1
    [ "$bad" -eq 0 ]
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

run_test "パスの正規化: Windows で、区切りと .. と大文字と小文字の違いが同じ worktree の同じパスになる(要件2の4)" t_path_norm_windows
run_test "パスの正規化: macOS で、区切りと .. と大文字と小文字の違いが同じ worktree の同じパスになる(要件2の4)" t_path_norm_macos
run_test "パスの正規化: Linux で、区切りと .. の違いが同じパスになり、大文字と小文字は区別する(要件2の4)" t_path_norm_linux
run_test "外の作業フォルダ: 4つの条件をすべて満たす worktree を外の作業フォルダとして扱う(要件3の3)" t_outside_folder_all_conditions
run_test "外の作業フォルダ: 4つの条件のうち1つでも欠けると、外の作業フォルダとして扱わない(要件3の3)" t_outside_folder_missing_condition
run_test "見張りの記録: 動いたあと worktrees.txt と read-only-tools.txt があり、古い錠は消える" t_records_written
run_test "失敗したとき: 保護の一覧を読めないときは止め、理由に戻し方を書く(要件2の1)" t_fail_unreadable_list_denies
run_test "失敗したとき: git fetch origin だけのコマンドは通し、ほかと JSON として読めない入力は止める(要件2の1)" t_fail_fetch_origin_passes
run_test "失敗したとき: UserPromptSubmit は止めずに知らせ、ConfigChange は local_settings のほかを止める(要件2の1)" t_fail_other_events

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
