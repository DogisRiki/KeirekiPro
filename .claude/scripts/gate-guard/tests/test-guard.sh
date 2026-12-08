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
add_worktree() { # <フォルダ> <ブランチ> [<始めるコミット>]
    git -C "$CLONE" worktree add -q "$1" -b "$2" ${3:+"$3"} || return 1
}

# origin の main に、パスを書き換えたコミットを足し、clone に取ってくる。足したコミットを出す
advance_main() { # <パス> <中身> [<パス> <中身>]...
    local seed="$CASE_DIR/seed"
    while [ $# -ge 2 ]; do
        mkdir -p "$(dirname "$seed/$1")" || return 1
        printf '%s\n' "$2" >"$seed/$1" || return 1
        shift 2
    done
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m advance || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    git -C "$CLONE" fetch -q origin || return 1
    git -C "$seed" rev-parse HEAD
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
        print JSON::PP->new->canonical->encode({session_id => ($ENV{G_SESSION} // "s1"), cwd => $cwd,
            hook_event_name => "PreToolUse", tool_name => $tool, tool_input => {%ti}});
    ' "$@"
}

# PreToolUse のほかのイベントの入力の JSON を出す。ほかの欄は <鍵> <値> の組で渡す
event_input() { # <イベント> <cwd> [<鍵> <値>]...
    perl -MJSON::PP -e '
        my ($event, $cwd, %o) = @ARGV;
        print JSON::PP->new->canonical->encode({session_id => ($ENV{G_SESSION} // "s1"), cwd => $cwd,
            hook_event_name => $event, %o});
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

# 標準エラーに文字があるかを、大文字と小文字を区別せずに確かめる(Windows と macOS では止めた理由のパスが小文字になる)
expect_err_has() { # <文字> <説明>
    grep -qiF -- "$1" "$G_ERR" || { echo "$2: 標準エラーに「$1」が無い"; cat "$G_ERR"; return 1; }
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

# 場所の点検の途中で git のコマンドが失敗したとき(origin/main と共通の祖先が無いブランチ)も止める
t_fail_place_check_denies() {
    local wt bad=0
    setup_repo fail-place || return 1
    wt="$CLONE/.claude/worktrees/lonely"
    add_worktree "$wt" wt || return 1
    git -C "$wt" checkout -q --orphan lonely || return 1
    git -C "$wt" commit -q -m lonely || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "もとになった main のコミットを決められない場所" || bad=1
    expect_err_has "git fetch origin" "止めた理由の戻し方" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'git fetch origin')"
    expect_rc 0 "場所の点検が失敗したときの git fetch origin" || bad=1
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
# 場所の点検

# 見張りの記録のファイルのうち、文字を含むものがあるかを確かめる
record_has() { # <記録の種類 places|sessions|cache> <文字>
    grep -qF -- "$2" "$CLONE_GIT/keirekipro-gate-guard/$1"/*.json 2>/dev/null
}

t_place_base_same_passes() {
    local wt bad=0
    setup_repo place-same || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'echo hi')"
    expect_rc 0 "本体のフォルダが、もとになった main のコミットと同じ組" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "worktree が、もとになった main のコミットと同じ組" || bad=1
    # 承認された結果は cache/ に控え、2回目も通る
    record_has cache "$(git -C "$CLONE" rev-parse HEAD)" || { echo "承認された結果が cache/ に無い"; bad=1; }
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "控えを使う2回目" || bad=1
    # 控えがあっても、保護のパスのファイルの大きさが変われば比べ直して止める
    printf '#!/bin/bash\nexit 1 # changed\n' >"$wt/.claude/hooks/sample.sh"
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "控えのあとにフックを大きさの違う中身に書き換えた" || bad=1
    # もとに戻すと通り、控えができ直す
    git -C "$wt" checkout -q -- .claude/hooks/sample.sh || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "フックをもとに戻した" || bad=1
    # 同じ大きさの中身に書き換え、更新時刻を、もとと同じ秒の中の違う値にしても、比べ直して止める
    perl -MTime::HiRes -e '
        my $f = shift;
        my $m = (Time::HiRes::stat($f))[9];
        open my $fh, ">", $f or die "$f: $!";
        print $fh "#!/bin/bash\nexit 1\n";
        close $fh or die "$f: $!";
        my $s = int $m;
        my $new = $s + ($m - $s < 0.5 ? 0.75 : 0.25);
        Time::HiRes::utime($new, $new, $f) or die "$f: $!";
    ' "$wt/.claude/hooks/sample.sh" || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "控えのあとにフックを同じ秒の中で同じ大きさの中身に書き換えた" || bad=1
    [ "$bad" -eq 0 ]
}

t_place_newer_main_passes() {
    local wt c2 bad=0
    setup_repo place-newer || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    c2=$(advance_main .claude/hooks/sample.sh 'exit 1' .claude/settings.json '{"a": 1}') || return 1
    # worktree のブランチはもとの main のままで、保護のパスの組だけをより新しい main のコミットにする
    git -C "$wt" checkout -q origin/main -- .claude || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "より新しい main のコミットの組" || bad=1
    record_has places "$c2" || { echo "場所の記録の base が、一致したより新しいコミットにならなかった"; bad=1; }
    record_has sessions "$c2" || { echo "会話の記録の cwd_base が、一致したより新しいコミットにならなかった"; bad=1; }
    [ "$bad" -eq 0 ]
}

t_place_unmerged_denied() {
    local wt base bad=0
    setup_repo place-unmerged || return 1
    base=$(git -C "$CLONE" rev-parse origin/main) || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '#!/bin/bash\nexit 1\n' >"$wt/.claude/hooks/sample.sh"
    git -C "$wt" commit -q -am 'フックを書き換える' || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "main に入っていない組" || bad=1
    expect_err_has "$wt" "止めた理由の場所" || bad=1
    expect_err_has ".claude/hooks/sample.sh" "止めた理由の違ったパス" || bad=1
    expect_err_has "$base" "止めた理由の比べた基準" || bad=1
    expect_err_has "git fetch origin" "止めた理由の戻し方" || bad=1
    expect_err_has "git merge origin/main" "止めた理由の戻し方" || bad=1
    # 承認されていない結果は控えない
    if record_has cache "$(git -C "$wt" rev-parse HEAD)"; then echo "承認されていない結果を cache/ に控えた"; bad=1; fi
    # コミットしていない書き換えも止まる
    git -C "$wt" reset -q --hard "$base" || return 1
    printf '{"b": 2}\n' >"$wt/.claude/settings.json"
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "コミットしていない会話の設定の書き換え" || bad=1
    expect_err_has ".claude/settings.json" "止めた理由の違ったパス" || bad=1
    [ "$bad" -eq 0 ]
}

t_place_mixed_old_untracked_denied() {
    local c1 c2 wt bad=0
    setup_repo place-mixed || return 1
    c1=$(git -C "$CLONE" rev-parse origin/main) || return 1
    add_worktree "$CASE_DIR/mixed" mixed || return 1
    c2=$(advance_main .claude/hooks/sample.sh 'exit 1' .claude/settings.json '{"a": 1}') || return 1

    # 混ぜた組: 2つのファイルのうち1つだけをより新しい main のコミットにする
    git -C "$CASE_DIR/mixed" checkout -q origin/main -- .claude/hooks/sample.sh || return 1
    run_guard PreToolUse "$(hook_input "$CASE_DIR/mixed" Bash command 'echo hi')"
    expect_rc 2 "2つの main のコミットを混ぜた組" || bad=1

    # 古い組: より新しい main のコミットから作った worktree に、古い main のコミットのファイルを取り出す
    wt="$CASE_DIR/old"
    add_worktree "$wt" old origin/main || return 1
    git -C "$wt" checkout -q "$c1" -- .claude/hooks/sample.sh .claude/settings.json || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "もとになった main のコミットより古い組" || bad=1
    expect_err_has "$c2" "止めた理由の比べた基準" || bad=1

    # 古い組: 場所の記録の base より古いコミットにブランチを戻す
    wt="$CASE_DIR/reset"
    add_worktree "$wt" reset origin/main || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "場所の記録を作る1回目" || bad=1
    git -C "$wt" reset -q --hard "$c1" || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "場所の記録の base より古い組" || bad=1

    # まだ追われていないフックのファイル
    wt="$CASE_DIR/untracked"
    add_worktree "$wt" untracked origin/main || return 1
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "まだ追われていないフックのファイル" || bad=1
    expect_err_has ".claude/hooks/new.sh" "止めた理由の違ったパス" || bad=1
    [ "$bad" -eq 0 ]
}

t_place_new_session_denied() {
    local wt
    setup_repo place-session || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    [ ! -e "$CLONE_GIT/keirekipro-gate-guard/sessions/fresh-session.json" ] || { echo "会話の記録が前からある"; return 1; }
    G_SESSION=fresh-session run_guard PreToolUse "$(G_SESSION=fresh-session hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "記録の無い新しい session_id の、承認されていない組の場所" || return 1
    G_SESSION=fresh-session run_guard PreToolUse "$(G_SESSION=fresh-session hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "同じ session_id の2回目" || return 1
}

t_place_allowed_while_denied() {
    local wt bad=0 cmd
    setup_repo place-allowed || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    run_guard PreToolUse "$(hook_input "$wt" Read file_path "$wt/README.md")"
    expect_rc 0 "止めたあとの Read" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Grep pattern x)"
    expect_rc 0 "止めたあとの Grep" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'git fetch origin')"
    expect_rc 0 "止めたあとの git fetch origin" || bad=1
    for cmd in "cd $CLONE" "cd '$CLONE'" "cd \"$CLONE\"" "cd $CLONE && cd .claude" "cd ../../.." "$(printf 'cd %s\ncd .claude;' "$CLONE")"; do
        run_guard PreToolUse "$(hook_input "$wt" Bash command "$cmd")"
        expect_rc 0 "承認された中身の場所への cd だけのコマンド: $cmd" || bad=1
    done
    run_guard PreToolUse "$(hook_input "$wt" PowerShell command "cd '$CLONE'")"
    expect_rc 0 "PowerShell の、承認された中身の場所への cd" || bad=1
    for cmd in "cd $wt" "cd $CLONE && echo x" "cd $CLONE || echo x" "cd $CLONE | cat" "cd $CLONE & echo x" 'cd $(pwd)' 'cd' "cd $CLONE; cd $wt" "echo hi" "git fetch origin main"; do
        run_guard PreToolUse "$(hook_input "$wt" Bash command "$cmd")"
        expect_rc 2 "止めたあとのほかのコマンド: $cmd" || bad=1
    done
    run_guard PreToolUse "$(hook_input "$wt" Edit file_path "$wt/README.md" old_string a new_string b)"
    expect_rc 2 "止めたあとの Edit" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/README.md" content a)"
    expect_rc 2 "止めたあとの Write" || bad=1
    [ "$bad" -eq 0 ]
}

t_session_move_older_denied() {
    local old new bad=0
    setup_repo session-move || return 1
    old="$CLONE/.claude/worktrees/old"
    add_worktree "$old" old || return 1
    advance_main .claude/hooks/sample.sh 'exit 1' >/dev/null || return 1
    new="$CLONE/.claude/worktrees/new"
    add_worktree "$new" new origin/main || return 1
    run_guard PreToolUse "$(hook_input "$new" Bash command 'echo hi')"
    expect_rc 0 "より新しい main のコミットの worktree で始めた会話" || bad=1
    run_guard PreToolUse "$(hook_input "$old" Bash command 'echo hi')"
    expect_rc 2 "会話の記録の場所より古い worktree に cwd が移った" || bad=1
    expect_err_has "$old" "止めた理由の場所" || bad=1
    G_SESSION=s2 run_guard PreToolUse "$(G_SESSION=s2 hook_input "$old" Bash command 'echo hi')"
    expect_rc 0 "その worktree で始めたほかの会話は、もとになった main のコミットと比べる" || bad=1
    run_guard PreToolUse "$(hook_input "$new" Bash command 'echo hi')"
    expect_rc 0 "もとの worktree に cwd が戻った" || bad=1
    [ "$bad" -eq 0 ]
}

t_place_user_prompt_reason() {
    local wt bad=0
    setup_repo place-prompt || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    run_guard UserPromptSubmit "$(event_input UserPromptSubmit "$wt" prompt x)"
    expect_rc 0 "承認されていない組の場所の UserPromptSubmit は止めない" || bad=1
    perl -MJSON::PP -e '
        local $/; my $o = decode_json(<STDIN>);
        my $c = $o->{hookSpecificOutput}{additionalContext} // "";
        exit($o->{hookSpecificOutput}{hookEventName} eq "UserPromptSubmit" && $c =~ m{\.claude/hooks/new\.sh} && $c =~ /git merge origin\/main/ ? 0 : 1);
    ' <"$G_OUT" || { echo "additionalContext に違ったパスと戻し方が無い"; cat "$G_OUT"; bad=1; }
    run_guard UserPromptSubmit "$(event_input UserPromptSubmit "$CLONE" prompt x)"
    expect_rc 0 "承認された組の場所の UserPromptSubmit" || bad=1
    [ ! -s "$G_OUT" ] || { echo "承認された組の場所で何かを出した"; cat "$G_OUT"; bad=1; }
    [ "$bad" -eq 0 ]
}

t_place_config_change() {
    local wt bad=0
    setup_repo place-config || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '{"b": 2}\n' >"$wt/.claude/settings.json"
    run_guard ConfigChange "$(event_input ConfigChange "$wt" source project_settings file_path "$wt/.claude/settings.json")"
    expect_rc 2 "承認されていない .claude/settings.json の読み直し" || bad=1
    expect_err_has ".claude/settings.json" "止めた理由の違ったパス" || bad=1
    run_guard ConfigChange "$(event_input ConfigChange "$CLONE" source project_settings file_path "$wt/.claude/settings.json")"
    expect_rc 2 "cwd がほかの場所でも、file_path の場所が承認されていなければ止める" || bad=1
    run_guard ConfigChange "$(event_input ConfigChange "$wt" source local_settings file_path "$wt/.claude/settings.local.json")"
    expect_rc 0 "local_settings の読み直し" || bad=1
    run_guard ConfigChange "$(event_input ConfigChange "$CLONE" source project_settings file_path "$CLONE/.claude/settings.json")"
    expect_rc 0 "承認された .claude/settings.json の読み直し" || bad=1
    [ "$bad" -eq 0 ]
}

# 大文字を含むフォルダの clone を、大文字と小文字を同じに扱う OS として点検しても、git に渡すパスは元の書き方のままにする。
# 大文字と小文字を区別するファイルシステム(Linux のコンテナで macOS を真似るとき)で、小文字にそろえたパスを git に渡すと失敗する
t_place_keeps_original_case() {
    local wt bad=0
    setup_repo Place-Upper || return 1
    wt="$CLONE/.claude/worktrees/Upper-WT"
    add_worktree "$wt" upper || return 1
    KP_GUARD_OS=darwin run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "大文字を含むフォルダの worktree を macOS として点検する" || bad=1
    KP_GUARD_OS=darwin run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'echo hi')"
    expect_rc 0 "大文字を含むフォルダの本体のフォルダを macOS として点検する" || bad=1
    [ "$bad" -eq 0 ]
}

# ---------------------------------------------------------------------
# 書き換えの点検

t_write_file_tools_denied() {
    local wt place bad=0 back
    setup_repo write-deny || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    for place in "$CLONE" "$wt"; do
        run_guard PreToolUse "$(hook_input "$place" Edit file_path "$place/.claude/settings.json" old_string a new_string b)"
        expect_rc 2 "Edit で $place の .claude/settings.json" || bad=1
        expect_err_has "$place/.claude/settings.json" "止めた理由の書き先" || bad=1
        expect_err_has "保護のパス .claude/settings.json" "止めた理由の保護のパスの理由" || bad=1
        run_guard PreToolUse "$(hook_input "$place" Write file_path "$place/.claude/hooks/new.sh" content x)"
        expect_rc 2 "Write で $place の .claude/hooks/ の下の新しいファイル" || bad=1
        run_guard PreToolUse "$(hook_input "$place" MultiEdit file_path "$place/.claude/scripts/gate-guard/guard.pl" edits x)"
        expect_rc 2 "MultiEdit で $place の見張りのプログラム" || bad=1
        run_guard PreToolUse "$(hook_input "$place" NotebookEdit notebook_path "$place/.claude/hooks/note.ipynb" new_source x)"
        expect_rc 2 "NotebookEdit で $place の .claude/hooks/ の下" || bad=1
        run_guard PreToolUse "$(hook_input "$place" Write file_path "$place/.claude/scripts/usage/usage.sh" content x)"
        expect_rc 2 "Write で $place のフックが動かすプログラム" || bad=1
    done
    # 相対のパスと、\ の区切りと、.. を含むパスも止まる
    run_guard PreToolUse "$(hook_input "$wt" Edit file_path .claude/settings.json old_string a new_string b)"
    expect_rc 2 "cwd からの相対のパス" || bad=1
    back=$(printf '%s' "$wt/.claude/hooks/sample.sh" | tr '/' '\\')
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$back" content x)"
    expect_rc 2 "\\ の区切りのパス" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/docs/../.claude/hooks/sample.sh" content x)"
    expect_rc 2 ".. を含むパス" || bad=1
    # 保護のパスでないファイルは通る
    run_guard PreToolUse "$(hook_input "$wt" Edit file_path "$wt/README.md" old_string a new_string b)"
    expect_rc 0 "保護のパスでない README.md" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/.claude/skills/x/SKILL.md" content x)"
    expect_rc 0 "保護のパスでない .claude/skills/ の下" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/.claude/hooks.md" content x)"
    expect_rc 0 "保護のフォルダと名前の始まりが同じだけのファイル" || bad=1
    [ "$bad" -eq 0 ]
}

t_write_git_dir_denied() {
    local wt bad=0
    setup_repo write-git || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE_GIT/refs/remotes/origin/main" old_string a new_string b)"
    expect_rc 2 ".git/refs/remotes/origin/main への Edit" || bad=1
    expect_err_has "git のフォルダの中です" ".git/refs/remotes/origin/main への Edit の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$CLONE_GIT/keirekipro-gate-guard/places/x.json" content x)"
    expect_rc 2 "worktree の会話からの、見張りの記録への Write" || bad=1
    expect_err_has "git のフォルダの中です" "worktree の会話からの、見張りの記録への Write の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/.git" content x)"
    expect_rc 2 "worktree の .git のファイルへの Write" || bad=1
    expect_err_has "git のフォルダの中です" "worktree の .git のファイルへの Write の止めた理由" || bad=1
    [ "$bad" -eq 0 ]
}

t_write_launcher_dir_denied() {
    local admin bad=0
    setup_repo write-launcher || return 1
    admin="$CASE_DIR/admin"
    export KP_GATE_LAUNCHER_DIR="$admin"
    run_guard PreToolUse "$(hook_input "$CLONE" Write file_path "$admin/keirekipro-gate-guard/launch.sh" content x)"
    expect_rc 2 "KP_GATE_LAUNCHER_DIR の下の起動のプログラムへの Write" || bad=1
    expect_err_has "管理者の設定のフォルダの中です" "KP_GATE_LAUNCHER_DIR の下の起動のプログラムへの Write の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Write file_path "$admin/managed-settings.d/keirekipro-gate-guard.json" content x)"
    expect_rc 2 "KP_GATE_LAUNCHER_DIR の下の管理者の設定への Write" || bad=1
    expect_err_has "管理者の設定のフォルダの中です" "KP_GATE_LAUNCHER_DIR の下の管理者の設定への Write の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$admin/keirekipro-gate-guard/clones.txt" old_string a new_string b)"
    expect_rc 2 "KP_GATE_LAUNCHER_DIR の下の clones.txt への Edit" || bad=1
    expect_err_has "管理者の設定のフォルダの中です" "KP_GATE_LAUNCHER_DIR の下の clones.txt への Edit の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Write file_path "$CASE_DIR/admin-other/x.txt" content x)"
    expect_rc 0 "KP_GATE_LAUNCHER_DIR と名前の始まりが同じだけのフォルダ" || bad=1
    [ "$bad" -eq 0 ]
}

# そのほかの道具の入力の JSON を出す。tool_input は {"args": {"items": [<値>]}} の入れ子にする
nested_input() { # <cwd> <ツールの名前> <値>
    perl -MJSON::PP -e '
        my ($cwd, $tool, $v) = @ARGV;
        print JSON::PP->new->canonical->encode({session_id => "s1", cwd => $cwd, hook_event_name => "PreToolUse",
            tool_name => $tool, tool_input => {args => {items => ["x", $v]}, n => 1}});
    ' "$@"
}

t_write_other_tools() {
    local wt bad=0 back
    setup_repo write-other || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    run_guard PreToolUse "$(nested_input "$wt" mcp__fs__write_file "$wt/.claude/hooks/a.sh")"
    expect_rc 2 "MCP の道具の入れ子の値に保護のパスの絶対のパス" || bad=1
    expect_err_has "保護のパス .claude/hooks/" "MCP の道具の入れ子の値に保護のパスの絶対のパス の止めた理由" || bad=1
    run_guard PreToolUse "$(nested_input "$wt" mcp__fs__write_file "$CLONE/.claude/settings.json")"
    expect_rc 2 "MCP の道具の値に本体のフォルダの保護のパス" || bad=1
    expect_err_has "保護のパス .claude/settings.json" "MCP の道具の値に本体のフォルダの保護のパス の止めた理由" || bad=1
    back=$(printf '%s' "cp x $wt/.claude/settings.json" | tr '/' '\\')
    run_guard PreToolUse "$(nested_input "$wt" mcp__shell__run "$back")"
    expect_rc 2 "MCP の道具の値の文の中に、\\ の区切りの保護のパス" || bad=1
    expect_err_has "保護のパス .claude/settings.json" "\\ の区切りの保護のパスの止めた理由" || bad=1
    run_guard PreToolUse "$(nested_input "$wt" mcp__fs__write_file "$CASE_DIR/elsewhere/.claude/settings.local.json")"
    expect_rc 2 "MCP の道具の値に、どこかの .claude/settings.local.json の絶対のパス" || bad=1
    expect_err_has "どこにある .claude/settings.local.json も書き換えません" "MCP の道具の値に、どこかの .claude/settings.local.json の絶対のパス の止めた理由" || bad=1
    run_guard PreToolUse "$(nested_input "$wt" mcp__fs__write_file "$wt/README.md")"
    expect_rc 0 "MCP の道具の値に保護のパスが無い" || bad=1
    run_guard PreToolUse "$(nested_input "$wt" mcp__fs__write_file ".claude/settings.json")"
    expect_rc 0 "MCP の道具の値に、保護のパスの相対のパスだけがある" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Read file_path "$wt/.claude/settings.json")"
    expect_rc 0 "読むだけの道具の Read は、保護のパスでも通る" || bad=1
    [ "$bad" -eq 0 ]
}

t_write_outside_folder_passes() {
    local gw bad=0
    setup_repo write-outside || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$gw/.claude/settings.json" old_string a new_string b)"
    expect_rc 0 "外の作業フォルダの .claude/settings.json への Edit" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" Write file_path "$gw/.claude/hooks/new.sh" content x)"
    expect_rc 0 "外の作業フォルダの .claude/hooks/ の下への Write" || bad=1
    run_guard PreToolUse "$(nested_input "$CLONE" mcp__fs__write_file "$gw/.claude/hooks/new.sh")"
    expect_rc 0 "MCP の道具の値に外の作業フォルダの保護のパス" || bad=1
    # 記録の無い gate-work- の worktree は外の作業フォルダでないので止まる
    rm -f "$CLONE_GIT/keirekipro-gate-work/feat.json"
    run_guard PreToolUse "$(hook_input "$CLONE" Write file_path "$gw/.claude/hooks/new.sh" content x)"
    expect_rc 2 "記録の無い gate-work- の worktree の .claude/hooks/ の下への Write" || bad=1
    [ "$bad" -eq 0 ]
}

t_write_settings_local_everywhere() {
    local wt gw p bad=0
    setup_repo write-local || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    for p in "$CLONE" "$wt" "$gw" "$CASE_DIR/unrelated"; do
        run_guard PreToolUse "$(hook_input "$wt" Edit file_path "$p/.claude/settings.local.json" old_string a new_string b)"
        expect_rc 2 "Edit で $p の .claude/settings.local.json" || bad=1
        run_guard PreToolUse "$(hook_input "$wt" Write file_path "$p/.claude/settings.local.json" content x)"
        expect_rc 2 "Write で $p の .claude/settings.local.json" || bad=1
    done
    expect_err_has ".claude/settings.local.json" "止めた理由の書き先" || bad=1
    [ "$bad" -eq 0 ]
}

t_write_gate_files_not_listed() {
    local wt f bad=0
    setup_repo write-gate || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    for f in .github/workflows/ci.yaml .github/CODEOWNERS frontend/.oxlintrc.json frontend/vite.config.ts backend/Makefile backend/sqlc.yaml; do
        run_guard PreToolUse "$(hook_input "$wt" Edit file_path "$wt/$f" old_string a new_string b)"
        expect_rc 0 "保護の一覧に無いゲート設定ファイル $f への Edit" || bad=1
        run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/$f" content x)"
        expect_rc 0 "保護の一覧に無いゲート設定ファイル $f への Write" || bad=1
    done
    for f in .github/labels.json .github/audit/required-checks.json; do
        run_guard PreToolUse "$(hook_input "$wt" Edit file_path "$wt/$f" old_string a new_string b)"
        expect_rc 2 "保護の一覧の $f への Edit" || bad=1
        run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/$f" content x)"
        expect_rc 2 "保護の一覧の $f への Write" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_enter_worktree_older_denied() {
    local old new bad=0
    setup_repo enter-older || return 1
    old="$CLONE/.claude/worktrees/old"
    add_worktree "$old" old || return 1
    advance_main .claude/hooks/sample.sh 'exit 1' >/dev/null || return 1
    new="$CLONE/.claude/worktrees/new"
    add_worktree "$new" new origin/main || return 1
    run_guard PreToolUse "$(hook_input "$new" EnterWorktree path "$old")"
    expect_rc 2 "もとになった main のコミットが今の場所より古い worktree への EnterWorktree" || bad=1
    expect_err_has "$old" "止めた理由の場所" || bad=1
    G_SESSION=s2 run_guard PreToolUse "$(G_SESSION=s2 hook_input "$old" EnterWorktree path "$new")"
    expect_rc 0 "より新しい worktree への EnterWorktree" || bad=1
    run_guard PreToolUse "$(hook_input "$new" EnterWorktree name fresh)"
    expect_rc 0 "新しい worktree を作る EnterWorktree" || bad=1
    [ "$bad" -eq 0 ]
}

t_enter_worktree_outside_denied() {
    local gw bad=0
    setup_repo enter-outside || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" EnterWorktree path "$gw")"
    expect_rc 2 "外の作業フォルダへの EnterWorktree" || bad=1
    expect_err_has "外の作業フォルダには会話を移しません" "外の作業フォルダへの EnterWorktree の止めた理由" || bad=1
    run_guard PreToolUse "$(hook_input "$CLONE" EnterWorktree path "$CLONE/.claude/worktrees/gate-work-new")"
    expect_rc 2 ".claude/worktrees/gate-work- の下への EnterWorktree" || bad=1
    expect_err_has "外の作業フォルダには会話を移しません" ".claude/worktrees/gate-work- の下への EnterWorktree の止めた理由" || bad=1
    [ "$bad" -eq 0 ]
}

# 性能: 保護のパスに触れない Edit の呼び出しを20回続け、キャッシュがあるときの1回の時間の平均が1秒以内であることを確かめる
perf() {
    local i start end avg
    setup_repo perf || return 1
    run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string b)"
    expect_rc 0 "キャッシュを作る1回目" || return 1
    record_has cache "$(git -C "$CLONE" rev-parse HEAD)" || { echo "キャッシュができなかった"; return 1; }
    start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        run_guard PreToolUse "$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string "b$i")"
        expect_rc 0 "保護のパスに触れない Edit の $i 回目" || return 1
    done
    end=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
    avg=$(perl -e 'printf "%.3f", ($ARGV[1] - $ARGV[0]) / 20' "$start" "$end")
    echo "info: キャッシュがあるときの1回の時間の平均: ${avg}秒"
    perl -e 'exit($ARGV[0] <= 1 ? 0 : 1)' "$avg" || { echo "1回の時間の平均が1秒を超えた"; return 1; }
}

# ---------------------------------------------------------------------

# 知らない名前を選んだら、何も流さずに失敗する
for want in ${KP_TEST_CASE:-}; do
    case "$want" in
        t_* | perf) declare -F "$want" >/dev/null && continue ;;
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
run_test "失敗したとき: 場所の点検の途中で git のコマンドが失敗したときも止め、git fetch origin だけのコマンドは通す(要件2の1)" t_fail_place_check_denies
run_test "失敗したとき: UserPromptSubmit は止めずに知らせ、ConfigChange は local_settings のほかを止める(要件2の1)" t_fail_other_events
run_test "場所の点検: もとになった main のコミットと同じ組は通る(要件2の1)" t_place_base_same_passes
run_test "場所の点検: より新しい main のコミットの組は通り、記録の base が進む(要件2の1)" t_place_newer_main_passes
run_test "場所の点検: main に入っていない組は止まり、理由に場所と違ったパスと基準と戻し方が出る(要件2の1)" t_place_unmerged_denied
run_test "場所の点検: 混ぜた組と古い組とまだ追われていないフックのファイルがあると止まる(要件2の5)" t_place_mixed_old_untracked_denied
run_test "場所の点検: 記録の無い新しい session_id でも、承認されていない組の場所では止まる(要件2の3)" t_place_new_session_denied
run_test "場所の点検: 止めたあとも読むだけのツールと git fetch origin と、承認された中身の場所への cd だけのコマンドは通る(要件2の5)" t_place_allowed_while_denied
run_test "会話の移動: 会話の記録の場所より古い worktree に cwd が移ると止まる(要件2の5)" t_session_move_older_denied
run_test "場所の点検: UserPromptSubmit は止めずに理由を出す(要件2の5)" t_place_user_prompt_reason
run_test "場所の点検: ConfigChange は承認されていない .claude/settings.json の読み直しを止め、local_settings は止めない(要件2の5)" t_place_config_change
run_test "場所の点検: 大文字を含むフォルダでも、git に渡すパスは元の書き方のままにする(要件2の4)" t_place_keeps_original_case
run_test "書き換えの点検: Edit と Write と MultiEdit と NotebookEdit が、本体のフォルダと会話の worktree の保護のパスで止まる(要件3の1)" t_write_file_tools_denied
run_test "書き換えの点検: .git/refs/remotes/origin/main への Edit と、git のフォルダの中への Write が止まる(要件3の1)" t_write_git_dir_denied
run_test "書き換えの点検: KP_GATE_LAUNCHER_DIR の下への Write が止まる(要件3の1)" t_write_launcher_dir_denied
run_test "書き換えの点検: そのほかの道具の入力の文字の値に保護のパスの絶対のパスがあると止まり、無ければ通る(要件3の1)" t_write_other_tools
run_test "書き換えの点検: 外の作業フォルダの保護のパスへの Edit と Write が通る(要件3の3)" t_write_outside_folder_passes
run_test "書き換えの点検: 外の作業フォルダを含むどの場所の .claude/settings.local.json への Edit と Write も止まる(要件3の4)" t_write_settings_local_everywhere
run_test "書き換えの点検: 保護の一覧に無いゲート設定ファイルへの Edit と Write が通り、.github/labels.json と .github/audit/required-checks.json は止まる(要件1の4)" t_write_gate_files_not_listed
run_test "書き換えの点検: もとになった main のコミットが今の場所より古い worktree への EnterWorktree が止まる(要件2の5)" t_enter_worktree_older_denied
run_test "書き換えの点検: 外の作業フォルダへの EnterWorktree が止まる(要件2の5)" t_enter_worktree_outside_denied
run_test "性能: キャッシュがあるとき、保護のパスに触れない Edit の1回の時間の平均が1秒以内" perf

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
