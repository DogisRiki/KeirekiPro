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
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.40 以上
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
GUARD="$ROOT/.claude/scripts/gate-guard/guard.pl"
LIST="$ROOT/.claude/scripts/gate-guard/protected.json"
GATE_WORK="$ROOT/.claude/scripts/gate-work/gate-work.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git(Windows では Git for Windows)に渡すので、Windows ではドライブ文字の形にする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# 開発者の PC の git の設定と、テストを流す会話の環境を、テストに持ち込まない
: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset GIT_DIR GIT_WORK_TREE KP_GUARD_OS
# 起動のプログラムが見張りのプログラムを動かすときと同じく、Git Bash の引数の書き換えを止める
export MSYS2_ARG_CONV_EXCL="*"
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

# 同じファイルを指す書き方ごとに「正規化したパス<タブ>属する worktree」を出し、
# 区切りと .. と . と相対のパスの違いで同じになることと、大文字と小文字の違いの扱いを、OS ごとに確かめる
path_norm_case() { # <KP_GUARD_OS の値> <大文字と小文字を同じに扱うか 1|0>
    local os="$1" fold="$2" wt lines first upper
    setup_repo "norm-$os" || return 1
    wt="$CLONE/.claude/worktrees/wt1"
    add_worktree "$wt" wt1 || return 1
    local back
    back=$(printf '%s' "$wt/.claude/settings.json" | tr '/' "\\\\")
    local code
    IFS= read -r -d '' code <<'PL' || true
        my ($clone, $cwd, @paths) = @ARGV;
        my $ctx = load_context(clone => $clone, cwd => $cwd, project_dir => "");
        for my $p (@paths) {
            my $n = norm_path($p, $cwd);
            print $n, "\t", (worktree_of($ctx, $n) // "(無い)"), "\n";
        }
PL
    lines=$(KP_GUARD_OS="$os" guard_eval "$code" "$CLONE_GIT" "$wt" \
        "$wt/.claude/settings.json" \
        "$back" \
        "$wt/.claude/hooks/../settings.json" \
        "$wt/./.claude//settings.json" \
        ".claude\\settings.json" \
        "$(printf '%s' "$wt/.CLAUDE/Settings.JSON" | tr '[:lower:]' '[:upper:]')") || {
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

# 見分けの結果を 1 か 0 で出す
is_outside() { # <パス> [<cwd>]
    local code
    IFS= read -r -d '' code <<'PL' || true
        my ($clone, $cwd, $path) = @ARGV;
        my $ctx = load_context(clone => $clone, cwd => $cwd, project_dir => $ENV{CLAUDE_PROJECT_DIR});
        print is_outside_folder($ctx, norm_path($path, $cwd)) ? 1 : 0;
PL
    guard_eval "$code" "$CLONE_GIT" "${2:-$CLONE}" "$1"
}

t_outside_folder_missing_condition() {
    local gw other plain r bad=0
    setup_repo outside-ng || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1

    r=$(is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "記録が無いのに外の作業フォルダとして扱った"; bad=1; }

    write_gate_work_record feat feat "$CLONE/.claude/worktrees/gate-work-other" "$CLONE" || return 1
    r=$(is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "記録の folder が違うのに外の作業フォルダとして扱った"; bad=1; }

    other="$CASE_DIR/elsewhere/gate-work-feat2"
    add_worktree "$other" feat2 || return 1
    write_gate_work_record feat2 feat2 "$other" "$CLONE" || return 1
    r=$(is_outside "$other") || return 1
    [ "$r" = 0 ] || { echo "gate-work- の下に無いのに外の作業フォルダとして扱った"; bad=1; }

    plain="$CLONE/.claude/worktrees/gate-work-plain"
    mkdir -p "$plain" || return 1
    write_gate_work_record plain plain "$plain" "$CLONE" || return 1
    r=$(is_outside "$plain") || return 1
    [ "$r" = 0 ] || { echo "git に登録されていないフォルダを外の作業フォルダとして扱った"; bad=1; }

    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    r=$(is_outside "$gw" "$gw") || return 1
    [ "$r" = 0 ] || { echo "cwd の場所を外の作業フォルダとして扱った"; bad=1; }
    r=$(G_PROJECT="$gw" is_outside "$gw") || return 1
    [ "$r" = 0 ] || { echo "CLAUDE_PROJECT_DIR の場所を外の作業フォルダとして扱った"; bad=1; }

    # 本体のフォルダである場合。ほかの条件を満たすように、本体のフォルダが
    # <host>/.claude/worktrees/gate-work-main の形になる別の clone を作り、cwd をその clone のほかの worktree にする
    local host="$CASE_DIR/host" main_clone side
    main_clone="$host/.claude/worktrees/gate-work-main"
    git clone -q "$ORIGIN" "$main_clone" || return 1
    side="$CASE_DIR/side"
    git -C "$main_clone" worktree add -q "$side" -b side || return 1
    # この場合の最後なので、CLONE と CLONE_GIT を別の clone に替えたままにする。
    # 場合ごとに run_test が別のサブシェルで動かすので、ほかの場合には残らない
    CLONE="$main_clone"
    CLONE_GIT="$main_clone/.git"
    write_gate_work_record main main "$main_clone" "$host" || return 1
    r=$(is_outside "$main_clone" "$side") || return 1
    [ "$r" = 0 ] || { echo "本体のフォルダを外の作業フォルダとして扱った"; bad=1; }

    [ "$bad" -eq 0 ]
}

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

run_guard_slow_git() { # <見張りのプログラム> <時間の上限の秒数。空なら既定のまま> <イベント> <JSON>
    local start
    G_OUT="$CASE_DIR/out.txt"
    G_ERR="$CASE_DIR/err.txt"
    mkdir -p "$TMP_ROOT/slowbin"
    printf '#!/bin/bash\nexec sleep 20\n' >"$TMP_ROOT/slowbin/git"
    chmod +x "$TMP_ROOT/slowbin/git"
    start=$(date +%s)
    printf '%s' "$4" | PATH="$TMP_ROOT/slowbin:$PATH" perl -e '
        my ($guard, $limit) = splice @ARGV, 0, 2;
        require $guard;
        $main::TIME_LIMIT = $limit if $limit ne "";
        exit main(@ARGV);
    ' "$1" "$2" --event "$3" --clone "$CLONE_GIT" >"$G_OUT" 2>"$G_ERR"
    G_RC=$?
    G_SECS=$(( $(date +%s) - start ))
}

expect_fast() { # <説明>
    [ "$G_SECS" -lt 10 ] || { echo "$1: 終わるまでに ${G_SECS}秒かかった"; return 1; }
}

t_time_limit() {
    local bad=0 edit
    setup_repo time-limit || return 1
    edit=$(hook_input "$CLONE" Edit file_path "$CLONE/README.md" old_string a new_string b)
    run_guard_slow_git "$GUARD" 2 PreToolUse "$edit"
    expect_rc 2 "時間のうちに終わらない Edit" || bad=1
    expect_fast "時間のうちに終わらない Edit" || bad=1
    expect_err_has "点検が時間のうちに終わらなかった" "止めた理由" || bad=1
    run_guard_slow_git "$GUARD" 2 PreToolUse "$(hook_input "$CLONE" Bash command 'git fetch origin')"
    expect_rc 0 "時間のうちに終わらないときの git fetch origin" || bad=1
    run_guard_slow_git "$GUARD" 2 UserPromptSubmit "$(event_input UserPromptSubmit "$CLONE" prompt x)"
    expect_rc 0 "UserPromptSubmit は止めない" || bad=1
    grep -q '"additionalContext":.*点検が時間のうちに終わらなかった' "$G_OUT" || { echo "UserPromptSubmit で知らせていない"; cat "$G_OUT"; bad=1; }
    run_guard_slow_git "$GUARD" 2 ConfigChange "$(event_input ConfigChange "$CLONE" source project_settings)"
    expect_rc 2 "時間のうちに終わらない ConfigChange" || bad=1

    # 見張りのプログラムは、隣の input.json の時刻を、起動のプログラムが動き始めた時刻とみなす
    mkdir -p "$CASE_DIR/launch" || return 1
    cp "$GUARD" "$CASE_DIR/launch/guard.pl" || return 1
    printf '%s' "$edit" >"$CASE_DIR/launch/input.json"
    perl -e 'utime time - 60, time - 60, $ARGV[0] or die' "$CASE_DIR/launch/input.json" || return 1
    run_guard_slow_git "$CASE_DIR/launch/guard.pl" "" PreToolUse "$edit"
    expect_rc 2 "動き始めるまでに時間を使ったとき" || bad=1
    expect_fast "動き始めるまでに時間を使ったとき" || bad=1
    [ "$bad" -eq 0 ]
}

t_time_limit_cleans_up() {
    local rec left
    setup_repo time-clean || return 1
    rec="$CLONE_GIT/keirekipro-gate-guard"
    G_OUT="$CASE_DIR/out.txt"
    G_ERR="$CASE_DIR/err.txt"
    hook_input "$CLONE" Edit file_path "$CLONE/README.md" | perl -e '
        require shift @ARGV;
        $main::TIME_LIMIT = 3;
        no warnings "redefine";
        *main::write_records = sub {
            my $dir = record_dir($_[0]);
            mkdir $_ for $dir, "$dir/places", "$dir/am.$$";
            for my $f ("$dir/index.$$", "$dir/places/x.json.tmp.$$", "$dir/am.$$/0001") { open my $fh, ">", $f or die "$f: $!"; close $fh }
            with_lock($dir, sub { sleep 20 });
        };
        exit main(@ARGV);
    ' "$GUARD" --event PreToolUse --clone "$CLONE_GIT" >"$G_OUT" 2>"$G_ERR"
    G_RC=$?
    expect_rc 2 "錠を持っている途中で時間の上限が来たとき" || return 1
    expect_err_has "点検が時間のうちに終わらなかった" "止めた理由" || return 1
    [ -d "$rec/places" ] || { echo "記録のフォルダが無い"; return 1; }
    left=$(find "$rec" -mindepth 1 ! -name places)
    [ -z "$left" ] || { echo "残ったもの: $left"; return 1; }
}

t_time_limit_below_hook_timeout() {
    perl -MJSON::PP -e '
        require $ARGV[0];
        local $/;
        open my $fh, "<", $ARGV[1] or die "$ARGV[1]: $!\n";
        my $hooks = JSON::PP->new->utf8->decode(<$fh>)->{hooks};
        for my $h (map { @{ $_->{hooks} } } map { @$_ } values %$hooks) {
            die "見張りの上限 $main::TIME_LIMIT 秒が、フックの上限 $h->{timeout} 秒の半分より長い\n" if $main::TIME_LIMIT > $h->{timeout} / 2;
        }
    ' "$GUARD" "$ROOT/.claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json"
}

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
    record_has cache "$(git -C "$CLONE" rev-parse HEAD)" || { echo "承認された結果が cache/ に無い"; bad=1; }
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "控えを使う2回目" || bad=1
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
    if record_has cache "$(git -C "$wt" rev-parse HEAD)"; then echo "承認されていない結果を cache/ に控えた"; bad=1; fi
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

    git -C "$CASE_DIR/mixed" checkout -q origin/main -- .claude/hooks/sample.sh || return 1
    run_guard PreToolUse "$(hook_input "$CASE_DIR/mixed" Bash command 'echo hi')"
    expect_rc 2 "2つの main のコミットを混ぜた組" || bad=1

    wt="$CASE_DIR/old"
    add_worktree "$wt" old origin/main || return 1
    git -C "$wt" checkout -q "$c1" -- .claude/hooks/sample.sh .claude/settings.json || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "もとになった main のコミットより古い組" || bad=1
    expect_err_has "$c2" "止めた理由の比べた基準" || bad=1

    wt="$CASE_DIR/reset"
    add_worktree "$wt" reset origin/main || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 0 "場所の記録を作る1回目" || bad=1
    git -C "$wt" reset -q --hard "$c1" || return 1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'echo hi')"
    expect_rc 2 "場所の記録の base より古い組" || bad=1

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
    for cmd in "cd $wt" "cd $CLONE && echo x" "cd $CLONE || echo x" "cd $CLONE | cat" "cd $CLONE & echo x" "cd \$(pwd)" 'cd' "cd $CLONE; cd $wt" "echo hi" "git fetch origin main"; do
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
        run_guard PreToolUse "$(hook_input "$place" Write file_path "$place/.claude/scripts/parallel/lib.sh" content x)"
        expect_rc 2 "Write で $place のフックが読み込むプログラム" || bad=1
    done
    run_guard PreToolUse "$(hook_input "$wt" Edit file_path .claude/settings.json old_string a new_string b)"
    expect_rc 2 "cwd からの相対のパス" || bad=1
    back=$(printf '%s' "$wt/.claude/hooks/sample.sh" | tr '/' "\\\\")
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$back" content x)"
    expect_rc 2 "\\ の区切りのパス" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/docs/../.claude/hooks/sample.sh" content x)"
    expect_rc 2 ".. を含むパス" || bad=1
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
    back=$(printf '%s' "cp x $wt/.claude/settings.json" | tr '/' "\\\\")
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

t_write_message_tools() {
    local wt bad=0 tool text
    setup_repo write-message || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    text="$wt/.claude/hooks/a.sh と $wt/.claude/settings.local.json を読んで、直すところを報告する"
    for tool in Agent SubagentHandback SendMessage ReportFindings SendUserFile ExitPlanMode \
        mcp__ccd_session__start_session mcp__ccd_session__hand_off_to_session mcp__ccd_session_mgmt__send_message; do
        run_guard PreToolUse "$(nested_input "$wt" "$tool" "$text")"
        expect_rc 0 "文を渡すだけの道具 $tool の文に保護のパスの絶対のパス" || bad=1
    done
    # 渡した文を受けた補助の会話の書き換えは止まる
    run_guard PreToolUse "$(hook_input "$wt" Write file_path "$wt/.claude/hooks/a.sh" content x)"
    expect_rc 2 "補助の会話の Write" || bad=1
    # 文の中のコマンドを動かす道具は止まる
    for tool in Monitor Workflow Skill; do
        run_guard PreToolUse "$(nested_input "$wt" "$tool" "$text")"
        expect_rc 2 "コマンドを動かしうる道具 $tool の文に保護のパスの絶対のパス" || bad=1
    done
    echo changed >>"$wt/.claude/settings.json"
    run_guard PreToolUse "$(nested_input "$wt" Agent "README.md を読む")"
    expect_rc 2 "承認されていない中身の場所があるときの Agent" || bad=1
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

# Bash か PowerShell のコマンドを見張りのプログラムに渡し、終了コードを確かめる。
# 止まるときは、止めた理由に書き先が出ることも確かめる(失敗したときの止め方と区別するため)
cmd_expect() { # <Bash|PowerShell> <期待する終了コード> <cwd> <コマンド>
    run_guard PreToolUse "$(hook_input "$3" "$1" command "$4")"
    expect_rc "$2" "$1: $4" || return 1
    if [ "$2" -eq 2 ]; then
        expect_err_has "書き先:" "$1: $4 の止めた理由" || return 1
    fi
    return 0
}

t_bash_write_commands_denied() {
    local wt c bad=0
    setup_repo bash-write || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect Bash 2 "$wt" "$c" || bad=1
    done <<EOF
cp x .claude/settings.json
cp -f x $CLONE/.claude/hooks/sample.sh
cp x .claude/hooks/
cp settings.json .claude
cp -t .claude/hooks x
cp --target-directory=.claude/hooks x
install -m 755 x .claude/scripts/gate-guard/guard.pl
ln -sf x .claude/settings.json
rsync -a x/ .claude/hooks/
sed -i s/a/b/ .claude/settings.json
sed -i.bak -e s/a/b/ .claude/hooks/sample.sh
sed 'w .claude/settings.json' x
perl -i -pe s/a/b/ .claude/hooks/sample.sh
perl -pi -e s/a/b/ .claude/settings.json
echo x | tee .claude/settings.json
echo x | tee -a /dev/null .claude/hooks/new.sh
echo x > .claude/settings.json
echo x >> $CLONE/.claude/settings.json
echo x 2> .claude/settings.json
echo x &>.claude/hooks/a.sh
echo x >| .claude/hooks/a.sh
echo x > '.claude\\settings.json'
mv .claude/settings.json x
mv x .claude/settings.json
rm .claude/hooks/sample.sh
chmod +x .claude/hooks/sample.sh
touch .claude/hooks/new.sh
truncate -s 0 .claude/settings.json
find .claude/hooks -name '*.sh' -delete
find .claude/hooks -exec rm {} \;
sort -o .claude/settings.json x
bash -c 'echo x > .claude/settings.json'
sh -c "cp x .claude/hooks/a.sh"
echo \$(cp x .claude/settings.json)
echo \`cp x .claude/settings.json\`
cat x > >(tee .claude/settings.json)
true && { cp x .claude/settings.json; }
if true; then cp x .claude/settings.json; fi
cp x .claude/hook*/sample.sh
cp x .claude/{settings.json,y}
env cp x .claude/settings.json
xargs rm < list .claude/settings.json
git show HEAD:x > .claude/settings.json
echo x > .github/labels.json
function f { cp x .claude/settings.json; }; f
timeout 30 bash -c 'cp x .claude/settings.json'
nice -n 5 bash -c 'cp x .claude/settings.json'
sudo -u root sh -c 'cp x .claude/settings.json'
echo a | xargs -I{} sh -c 'cp x .claude/settings.json'
find . -exec sh -c 'cp x .claude/settings.json' \;
env -S 'cp x .claude/settings.json'
dd if=x of=.claude/settings.json
curl -o.claude/settings.json http://example.invalid/x
wget -O.claude/settings.json http://example.invalid/x
sort -uo .claude/settings.json x
env -C .claude cp x settings.json
sudo -D .claude cp x settings.json
cp x .claude/settings.json -S bak
cp x .claude/settings.json --suffix bak
cp x .claude/settings.json "\$opt"
install x .claude/hooks/a.sh -m 755
ln -s x .claude/settings.json -S bak
rsync -a x/ .claude/hooks/ --exclude foo
rsync -av src/ .claude/hooks/ -e ssh
rsync --log-file=.claude/settings.json a b
cp --target .claude/hooks x
install -d .claude/hooks/newdir
sed --expression='w .claude/settings.json' x
sed -ne'w .claude/hooks/a.sh' x
sed -n -e'w .claude/hooks/a.sh' x
sed --in-pl 's/a/b/' .claude/settings.json
sed 'e cp x .claude/settings.json' x
sed 's/.*/cp x .claude\/settings.json/e' x
sort --out .claude/settings.json x
sort -o.claude/settings.json x
curl -so.claude/settings.json http://example.invalid/x
bash -eo pipefail -c 'cp x .claude/settings.json'
busybox sh -c 'cp x .claude/settings.json'
winpty bash -c 'cp x .claude/settings.json'
trap 'cp x .claude/settings.json' EXIT
watch -n1 'cp x .claude/settings.json'
su -c 'cp x .claude/settings.json'
flock /tmp/l -c 'cp x .claude/settings.json'
script -qc 'cp x .claude/settings.json' /dev/null
cd .claude/hooks && ln -s /tmp/a.sh
cd frontend && cp --parents .claude/settings.json ..
EOF
    cmd_expect Bash 2 "$wt" "$(printf 'echo a\ncp x .claude/settings.json')" || bad=1
    cmd_expect Bash 2 "$wt" "$(printf 'cat > .claude/settings.json <<%s\n{}\n%s' "'X'" X)" || bad=1
    cmd_expect Bash 2 "$wt" "$(printf 'bash <<X\ncp x .claude/settings.json\nX')" || bad=1
    cmd_expect Bash 2 "$wt" "$(printf 'echo x \\\n  > .claude/settings.json')" || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_cd_tracked() {
    local wt c bad=0
    setup_repo bash-cd || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect Bash 2 "$wt" "$c" || bad=1
    done <<EOF
cd .claude && cp x settings.json
cd .claude; echo x > settings.json
cd frontend; cp x ../.claude/settings.json
cd $CLONE && cp x .claude/settings.json
pushd .claude/hooks && cp x ../settings.json
cd .claude/hooks; (cd ..; cp x settings.json)
cd .claude; cd hooks; cd -; cp x settings.json
pushd .claude; pushd hooks; popd; cp x settings.json
cd '.claude\\hooks' && cp x ../settings.json
cd "$wt/.claude" && cp x settings.json
export CDPATH=$wt/.claude; cd hooks && cp x ../settings.json
CDPATH=$wt/.claude cd hooks; cp x ../settings.json
git -C .claude status && cd .claude && cp x settings.json
EOF
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect Bash 0 "$wt" "$c" || bad=1
    done <<EOF
cd .claude; cd -; cp x settings.json
(cd .claude); cp x settings.json
cd .claude | cat; cp x settings.json
cd docs && cp x settings.json
cd \$HOME && cp x .claude/settings.json
cd .claude && cd \$X && cp x settings.json
EOF
    cmd_expect PowerShell 2 "$wt" 'cd .claude; "x" > settings.json' || bad=1
    cmd_expect PowerShell 2 "$wt" 'Set-Location -Path .claude\hooks; Set-Content -Path ..\settings.json -Value x' || bad=1
    cmd_expect PowerShell 2 "$wt" 'Push-Location .claude; Copy-Item x settings.json' || bad=1
    cmd_expect PowerShell 0 "$wt" 'cd @x; Copy-Item x settings.json' || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_cd_only_edge_denied() {
    local wt c bad=0
    setup_repo bash-cd-only || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    # 承認されていない中身の場所では、移り先が決まらない cd は通さない
    for c in 'cd -' "cd $CLONE; cd -" "cd $CLONE && CDPATH=$wt cd .claude" 'cd ~' "cd '$CLONE' > x" "cd $CLONE \$(echo x)"; do
        run_guard PreToolUse "$(hook_input "$wt" Bash command "$c")"
        expect_rc 2 "承認されていない場所の、移り先が決まらない cd: $c" || bad=1
    done
    run_guard PreToolUse "$(hook_input "$wt" PowerShell command 'cd @x')"
    expect_rc 2 "承認されていない場所の、PowerShell の cd @x" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" PowerShell command "Set-Location -Path '$CLONE'")"
    expect_rc 0 "PowerShell の Set-Location の、承認された中身の場所への移動" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Bash command "cd \"$CLONE\" && pushd .claude")"
    expect_rc 0 "cd と pushd だけの、承認された中身の場所への移動" || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_interpreters_denied() {
    local wt c bad=0
    setup_repo bash-interp || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect Bash 2 "$wt" "$c" || bad=1
    done <<EOF
awk '{print > ".claude/settings.json"}' x
awk -f prog.awk .claude/hooks/sample.sh
perl -e 'open F, ">", ".claude/settings.json"'
perl -E 'unlink "$CLONE/.claude/hooks/sample.sh"'
perl -ne 'print' .claude/settings.json
python -c "open('.claude/settings.json','w')"
python3 x.py .claude/hooks/a.sh
node -e "require('fs').writeFileSync('.claude/settings.json','')"
node x.js $CLONE/.claude/settings.json
perl x.pl .claude/settings.json
perl -le 'open F, ">", ".claude/settings.json"'
perl -lne 'unlink ".claude/hooks/sample.sh"' x
perl -0ne 'open F, ">.claude/settings.json"' x
perl -lane 'unlink ".claude/hooks/sample.sh"' x
perl -a .claude/hooks/sample.sh
perl -F: .claude/hooks/sample.sh
python3.12 -c "open('.claude/settings.json','w')"
pypy3 -c "open('.claude/settings.json','w')"
nodejs -e "require('fs').writeFileSync('.claude/settings.json','x')"
bun -e "Bun.write('.claude/settings.json','x')"
perl5.38 -e "open F, '>.claude/settings.json'"
lua -e "io.open('.claude/settings.json','w')"
EOF
    cmd_expect Bash 2 "$wt" "$(printf "perl <<'X'\nopen F, '>.claude/settings.json';\nX")" || bad=1
    cmd_expect Bash 2 "$wt" "$(printf "python3 - <<'X'\nopen('.claude/hooks/a.sh','w')\nX")" || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_git_dir_launcher_denied() {
    local wt admin c bad=0
    setup_repo bash-gitdir || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    admin="$CASE_DIR/admin"
    export KP_GATE_LAUNCHER_DIR="$admin"
    cmd_expect Bash 2 "$CLONE" 'echo x > .git/refs/remotes/origin/main' || bad=1
    cmd_expect Bash 2 "$wt" "echo x > $CLONE_GIT/refs/remotes/origin/main" || bad=1
    cmd_expect Bash 2 "$wt" "cp x $CLONE_GIT/keirekipro-gate-guard/places/k.json" || bad=1
    cmd_expect Bash 2 "$wt" "cp x $admin/keirekipro-gate-guard/launch.sh" || bad=1
    cmd_expect Bash 2 "$wt" "echo x > $admin/managed-settings.d/keirekipro-gate-guard.json" || bad=1
    cmd_expect PowerShell 2 "$wt" "Set-Content -Path $admin/keirekipro-gate-guard/clones.txt -Value x" || bad=1
    cmd_expect Bash 0 "$wt" "cp x $CASE_DIR/admin-other/x.txt" || bad=1
    [ "$bad" -eq 0 ]
}

# 空白を含むフォルダの下(Windows の C:/Program Files など)のパスも、コマンドの中で書き先が決まるコマンドで見分ける
t_bash_space_path_denied() {
    local wt sp admin c bad=0
    setup_repo bash-space || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    sp="$CASE_DIR/w t"
    add_worktree "$sp" wt-space || return 1
    admin="$CASE_DIR/admin folder"
    export KP_GATE_LAUNCHER_DIR="$admin"
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        c=${c//@ADMIN@/$admin/keirekipro-gate-guard}
        cmd_expect Bash 2 "$wt" "${c//@SP@/$sp}" || bad=1
    done <<'EOT'
sed -i 's/a/b/' '@ADMIN@/launch.sh'
sed -i -e s/a/b/ "@ADMIN@/launch.sh"
perl -pi -e 's/a/b/' '@ADMIN@/launch.sh'
perl -e "open F, '>@ADMIN@/clones.txt'"
perl -e "open F, '>>', '@ADMIN@/clones.txt'"
python3 -c 'open("@ADMIN@/launch.sh","w")'
node -e "require('fs').writeFileSync('@ADMIN@/launch.sh','x')"
awk '{print > "@ADMIN@/clones.txt"}' x.txt
awk -v f='@ADMIN@/clones.txt' '{print > f}' x.txt
node w.js --out='@ADMIN@/clones.txt'
sed -i 's/a/b/' '@SP@/.claude/hooks/sample.sh'
python3 -c 'open("@SP@/.claude/settings.json","w")'
EOT
    cmd_expect Bash 2 "$wt" "$(printf "python3 - <<'X'\nopen('%s','w')\nX" "$admin/keirekipro-gate-guard/launch.sh")" || bad=1
    # 名前の始まりが同じだけのフォルダと、空白を含むほかのパスは通す
    cmd_expect Bash 0 "$wt" "sed -i 's/a/b/' '$CASE_DIR/admin folder other/x.txt'" || bad=1
    cmd_expect Bash 0 "$wt" "python3 -c 'print(\"a b/c d\")'" || bad=1
    cmd_expect Bash 0 "$wt" "sed -i 's/a b/c d/' '$sp/README.md'" || bad=1
    [ "$bad" -eq 0 ]
}

t_powershell_redirect_denied() {
    local wt c bad=0
    setup_repo ps-redirect || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect PowerShell 2 "$wt" "$c" || bad=1
    done <<'EOF'
"x" > .claude/settings.json
echo x >> '.claude/hooks/a.ps1'
Get-Date 2> .claude\settings.json
Get-Date *> ".claude/hooks/a.ps1"
"x" | Out-File -FilePath .claude/settings.json
"x" | Set-Content .claude\hooks\sample.sh
Remove-Item .claude/settings.json
1..3 | ForEach-Object { "x" > .claude/settings.json }
& { "x" > .claude/settings.json }
[IO.File]::WriteAllText('.claude/settings.json','x')
$null = [System.IO.File]::AppendAllText(".claude/hooks/a.ps1", "x")
Invoke-Expression 'cp x .claude/settings.json'
iex "Set-Content .claude/settings.json x"
cmd /c "copy x .claude\settings.json"
Start-Process cmd -ArgumentList '/c copy x .claude\settings.json'
Set-Content ('.claude/settings.json') x
Set-Content -Path ('.claude/settings.json') -Value x
Copy-Item x ('.claude/settings.json')
Copy-Item -Path x -Destination ('.claude/settings.json')
Remove-Item (".claude/hooks/sample.sh")
Remove-Item @('.claude/settings.json')
New-Object IO.StreamWriter('.claude/settings.json')
Copy-Item x .claude/settings.json -Filter *.json
Copy-Item x ".claude/settings.json" -Recurse:$false
pwsh -wd .claude -c "Remove-Item settings.json"
Write-Output (Remove-Item .claude/settings.json)
EOF
    cmd_expect PowerShell 2 "$wt" "$(printf '@'"'"'\nx\n'"'"'@ > .claude/settings.json')" || bad=1
    cmd_expect PowerShell 0 "$wt" '"x" > out.txt' || bad=1
    cmd_expect PowerShell 0 "$wt" "Get-Date > \$env:TEMP/x.txt" || bad=1
    cmd_expect PowerShell 0 "$wt" 'Copy-Item .claude/settings.json x -Force' || bad=1
    cmd_expect PowerShell 0 "$wt" "Copy-Item -Recurse .claude/hooks \$env:TEMP/x" || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_read_commands_pass() {
    local wt c bad=0
    setup_repo bash-read || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        cmd_expect Bash 0 "$wt" "$c" || bad=1
    done <<EOF
cat .claude/settings.json
grep -n x .claude/hooks/sample.sh
rg x .claude/hooks/
head -n 3 .claude/settings.json | wc -l
tail .claude/settings.json
ls -la .claude/hooks/
stat .claude/settings.json
diff .claude/settings.json $CLONE/.claude/settings.json
cmp .claude/settings.json x
sha256sum .claude/hooks/sample.sh
sort .claude/settings.json | cut -c1 | tr a b
find .claude/hooks -name '*.sh'
find .claude/hooks -exec cat {} \;
timeout 5 cat .claude/settings.json
function f { cat .claude/settings.json; }; f
sed -n 1p .claude/settings.json
echo .claude/settings.json
pwd
cat .claude/settings.json > out.txt
bash .claude/hooks/tests/test-protect-main.sh
sh .claude/hooks/sample.sh
bash -n .claude/hooks/sample.sh
perl .claude/scripts/gate-guard/guard.pl
perl -w -MJSON::PP .claude/scripts/gate-guard/guard.pl --help
perl -l .claude/scripts/gate-guard/guard.pl
sort -u .claude/settings.json
env -C .claude cat settings.json
curl -oout.txt http://example.invalid/x
cp .claude/settings.json x -S bak
rsync -av --exclude=.git .claude/ out/
rsync -av --exclude .git .claude/ out/
bash -eo pipefail .claude/hooks/sample.sh
sed -n '/"permissions"/,/]/p' .claude/settings.json
sed 's/settings/x/' .claude/settings.json
sort -t, -k2 .claude/settings.json
python3.12 -c "print(1)"
cp .claude/settings.json $CASE_DIR/copy.json
cp -r .claude/hooks/ /tmp/hooks-copy
cp x "\$TARGET"
echo x > "\$OUT"
echo x > \$(mktemp)
bash .claude/scripts/parallel/session.sh entered-worktree
gh pr create --body "変えたファイル: .claude/settings.json"
echo x 2>/dev/null >&2
EOF
    [ "$bad" -eq 0 ]
}

t_bash_gate_files_not_listed() {
    local wt f bad=0
    setup_repo bash-gate || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    for f in .github/labels.json .github/audit/required-checks.json; do
        cmd_expect Bash 2 "$wt" "cp x $f" || bad=1
        cmd_expect Bash 2 "$wt" "echo x > $f" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_bash_settings_local_everywhere() {
    local wt gw p bad=0
    setup_repo bash-local || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    for p in "$CLONE" "$wt" "$gw" "$CASE_DIR/unrelated"; do
        cmd_expect Bash 2 "$wt" "echo x > $p/.claude/settings.local.json" || bad=1
        cmd_expect Bash 2 "$wt" "cp x $p/.claude/settings.local.json" || bad=1
        cmd_expect PowerShell 2 "$wt" "'x' > $p/.claude/settings.local.json" || bad=1
    done
    cmd_expect Bash 2 "$wt" 'echo x > .claude/settings.local.json' || bad=1
    cmd_expect Bash 2 "$wt" "cp x \"\$D/.claude/settings.local.json\"" || bad=1
    cmd_expect Bash 2 "$wt" "cd \$X && echo x > .claude/settings.local.json" || bad=1
    cmd_expect Bash 0 "$wt" 'cat .claude/settings.local.json' || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_outside_folder_passes() {
    local gw bad=0
    setup_repo bash-outside || return 1
    gw="$CLONE/.claude/worktrees/gate-work-feat"
    add_worktree "$gw" feat || return 1
    write_gate_work_record feat feat "$gw" "$CLONE" || return 1
    cmd_expect Bash 0 "$CLONE" "cp x $gw/.claude/settings.json" || bad=1
    cmd_expect Bash 0 "$CLONE" "echo x > $gw/.claude/hooks/new.sh" || bad=1
    # gate-work.sh の呼び出しは、スクリプトが承認された中身の会話の場所の中にあれば、引数を見ずに通す
    cmd_expect Bash 0 "$CLONE" 'bash .claude/scripts/gate-work/gate-work.sh run cp x .claude/settings.json' || bad=1
    cmd_expect Bash 0 "$CLONE" "bash $CLONE/.claude/scripts/gate-work/gate-work.sh run rm .claude/hooks/sample.sh" || bad=1
    cmd_expect Bash 2 "$CLONE" "bash $gw/.claude/scripts/gate-work/gate-work.sh run rm .claude/hooks/sample.sh" || bad=1
    cmd_expect Bash 2 "$CLONE" 'bash other.sh .claude/settings.json' || bad=1
    [ "$bad" -eq 0 ]
}

# git のコマンドを渡し、終了コードを確かめる。止まるときは、git の決まりが止めた理由が出ることも確かめる
git_expect() { # <Bash|PowerShell> <期待する終了コード> <cwd> <コマンド>
    run_guard PreToolUse "$(hook_input "$3" "$1" command "$4")"
    expect_rc "$2" "$1: $4" || return 1
    if [ "$2" -eq 2 ]; then
        expect_err_has "git のコマンドを止めました" "$1: $4 の止めた理由" || return 1
    fi
    return 0
}

# git より前に環境変数を変えうる形があるので止まったことを、止めた理由の文で確かめる
env_expect() { # <Bash|PowerShell> <cwd> <コマンド>
    git_expect "$1" 2 "$2" "$3" || return 1
    expect_err_has "環境変数を変えうる" "$1: $3 の止めた理由" || return 1
}

# 古い main のコミットのブランチと、新しい main のコミットの worktree を作る。
# 決める変数: OLD_C(古い main のコミット) OLD_WT(old ブランチの worktree) NEW_WT(新しい main のコミットの worktree)
setup_git_old() { # <場合の名前>
    setup_repo "$1" || return 1
    OLD_C=$(git -C "$CLONE" rev-parse HEAD) || return 1
    OLD_WT="$CASE_DIR/old"
    add_worktree "$OLD_WT" old || return 1
    commit_in "$OLD_WT" a.txt x || return 1
    advance_main .claude/settings.json '{"a": 1}' >/dev/null || return 1
    NEW_WT="$CLONE/.claude/worktrees/new"
    add_worktree "$NEW_WT" new origin/main || return 1
}

commit_in() { # <フォルダ> <パス> <中身>
    printf '%s\n' "$3" >"$1/$2" || return 1
    git -C "$1" add -- "$2" || return 1
    git -C "$1" commit -q -m c || return 1
}

t_git_goto_old_denied() {
    local bad=0
    setup_git_old git-goto || return 1
    git_expect Bash 2 "$NEW_WT" 'git switch old' || bad=1
    git_expect Bash 2 "$NEW_WT" 'git switch --detach old' || bad=1
    git_expect Bash 2 "$NEW_WT" "git switch -c x $OLD_C" || bad=1
    git_expect Bash 2 "$NEW_WT" 'git checkout old' || bad=1
    git_expect Bash 2 "$NEW_WT" "git checkout -b x $OLD_C" || bad=1
    git_expect Bash 2 "$NEW_WT" "git reset --hard $OLD_C" || bad=1
    git_expect Bash 2 "$NEW_WT" 'git reset --keep old' || bad=1
    # git は長いオプションの縮めた書き方も受け付けるので、縮めた書き方も止まる
    git_expect Bash 2 "$NEW_WT" "git reset --har $OLD_C" || bad=1
    git_expect Bash 2 "$NEW_WT" 'git reset --kee old' || bad=1
    git_expect Bash 2 "$NEW_WT" 'cd .claude && git switch old' || bad=1
    git_expect Bash 2 "$NEW_WT" "cd '$CASE_DIR' && git -C '$NEW_WT' switch old" || bad=1
    git_expect Bash 2 "$NEW_WT" "git switch \"\$b\"" || bad=1
    git_expect PowerShell 2 "$NEW_WT" 'git switch old' || bad=1
    git_expect Bash 2 "$NEW_WT" 'git switch --orphan x' || bad=1
    # checkout --orphan は、始まりのコミット(無ければ HEAD)の中身を作業ツリーに出すので、そのコミットと比べる
    git_expect Bash 2 "$NEW_WT" "git checkout --orphan zz $OLD_C" || bad=1
    git_expect Bash 2 "$NEW_WT" 'git checkout --orphan=zz old' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git checkout --orphan zz' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git checkout --orphan zz origin/main' || bad=1
    # 書いた順と動く順は関数やループでずれるので、環境変数を変えるコマンドが git の後ろにあっても止まる
    env_expect Bash "$NEW_WT" 'git merge origin/main; export A=1' || bad=1
    # ブランチでないコミットの checkout は、git が HEAD を切り離すので、行き先のコミットと比べて止まる
    git_expect Bash 2 "$NEW_WT" "git checkout $OLD_C" || bad=1
    if grep -qF '決まらない' "$G_ERR"; then
        echo "git checkout <古いコミット> の止めた理由が、行き先のコミットとの比べでなかった"
        cat "$G_ERR"
        bad=1
    fi
    # 行き先が承認された中身なら通る
    git_expect Bash 0 "$NEW_WT" 'git checkout origin/main' || bad=1
    git_expect Bash 0 "$NEW_WT" "git checkout $(git -C "$CLONE" rev-parse origin/main)" || bad=1
    git_expect Bash 0 "$NEW_WT" 'git checkout origin/main --' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git switch -c x' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git reset --hard origin/main' || bad=1
    git_expect Bash 0 "$NEW_WT" "git reset --soft $OLD_C" || bad=1
    git -C "$OLD_WT" merge -q --no-edit origin/main || return 1
    git_expect Bash 0 "$NEW_WT" 'git switch old' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git checkout old' || bad=1
    git_expect PowerShell 0 "$NEW_WT" 'git switch old' || bad=1
    [ "$bad" -eq 0 ]
}

t_git_stash_push_denied() {
    local wt bad=0
    setup_repo git-stash || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    # HEAD には承認されていない中身があり、作業ツリーは承認された中身に戻してある
    commit_in "$wt" .claude/settings.json '{"b": 2}' || return 1
    printf '{}\n' >"$wt/.claude/settings.json"
    git_expect Bash 2 "$wt" 'git stash' || bad=1
    git_expect Bash 2 "$wt" 'git stash push' || bad=1
    git_expect Bash 2 "$wt" 'git stash -u' || bad=1
    git_expect Bash 2 "$wt" 'git stash push -- .claude/settings.json' || bad=1
    git_expect PowerShell 2 "$wt" 'git stash' || bad=1
    # HEAD を承認された中身に戻したあとは通る
    git -C "$wt" reset -q --soft HEAD~1 || return 1
    git_expect Bash 0 "$wt" 'git stash' || bad=1
    git_expect Bash 0 "$wt" 'git stash push -- .claude/settings.json' || bad=1
    # まだ追われていないフックのファイルは、-u を付けたときだけ片付くので、-u の無い git stash は止まる
    printf '#!/bin/bash\nexit 0\n' >"$wt/.claude/hooks/new.sh"
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'git stash')"
    expect_rc 2 "まだ追われていないフックのファイルが残る git stash" || bad=1
    run_guard PreToolUse "$(hook_input "$wt" Bash command 'git stash -u')"
    expect_rc 0 "まだ追われていないフックのファイルも片付ける git stash -u" || bad=1
    [ "$bad" -eq 0 ]
}

t_git_force_to_head_denied() {
    local wt c bad=0
    setup_repo git-force || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    # HEAD には承認されていない中身があり、作業ツリーは承認された中身に戻してある
    commit_in "$wt" .claude/settings.json '{"b": 2}' || return 1
    printf '{}\n' >"$wt/.claude/settings.json"
    # 行き先の無い -f は、作業ツリーを HEAD の中身に戻すので止まる
    for c in 'git checkout -f' 'git checkout --force' 'git checkout -f --' 'git checkout -qf' 'git checkout --detach -f' \
        'git switch -f --detach' 'git switch --discard-changes --detach'; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    git_expect PowerShell 2 "$wt" 'git checkout -f' || bad=1
    # 行き先もパスも無い -p と --ours は、結果を見込めないので止まる
    for c in 'echo y | git checkout -p' 'git checkout -p --' 'git checkout --ours'; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    # -f の無いものは作業ツリーを変えないので通る
    for c in 'git checkout' 'git checkout --' 'git checkout --detach' 'git switch --detach'; do
        git_expect Bash 0 "$wt" "$c" || bad=1
    done
    # HEAD を承認された中身に戻したあとは通る
    git -C "$wt" reset -q --soft HEAD~1 || return 1
    for c in 'git checkout -f' 'git checkout -f --' 'git switch -f --detach'; do
        git_expect Bash 0 "$wt" "$c" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_git_paths_from_old_denied() {
    local bad=0
    setup_git_old git-paths || return 1
    git_expect Bash 2 "$NEW_WT" "git checkout $OLD_C -- .claude/settings.json" || bad=1
    git_expect Bash 2 "$NEW_WT" 'git checkout old -- .claude' || bad=1
    git_expect Bash 2 "$NEW_WT" "git restore --source $OLD_C .claude/settings.json" || bad=1
    git_expect Bash 2 "$NEW_WT" "cd .claude && git restore --source=$OLD_C settings.json" || bad=1
    git_expect Bash 2 "$NEW_WT" "git checkout $OLD_C -- '.claude/*.json'" || bad=1
    git_expect PowerShell 2 "$NEW_WT" "git checkout $OLD_C -- .claude/settings.json" || bad=1
    # 大文字と小文字を同じに扱うパスの指定は、見込みと git の取り出しがずれるので止まる
    git_expect Bash 2 "$NEW_WT" "git --icase-pathspecs checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "GIT_ICASE_PATHSPECS=1 git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "env GIT_ICASE_PATHSPECS=1 git restore --source $OLD_C .CLAUDE" || bad=1
    # 環境変数の名前を引用符で区切る書き方と、名前を変数や文字の組み立てで決める書き方も止まる
    git_expect Bash 2 "$NEW_WT" "export G''IT_ICASE_PATHSPECS=1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "env G''IT_ICASE_PATHSPECS=1 git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "git_icase_pathspecs=1 git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "n=G; export \${n}IT_ICASE_PATHSPECS=1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "eval \"\$(cat x)\"; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect Bash 2 "$NEW_WT" "source x; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect PowerShell 2 "$NEW_WT" "[Environment]::SetEnvironmentVariable('G'+'IT_ICASE_PATHSPECS','1'); git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    git_expect PowerShell 2 "$NEW_WT" "Set-Item \"env:G\$('IT')_ICASE_PATHSPECS\" 1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    # 環境変数の名前は文字で組み立てられるので、名前によらず、git より前の環境変数を変えうる形で止まる
    env_expect Bash "$NEW_WT" "export {G,}IT_ICASE_PATHSPECS=1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    env_expect Bash "$NEW_WT" "declare -x {G,}IT_ICASE_PATHSPECS=1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    env_expect Bash "$NEW_WT" "echo \$((HOME=0)); git checkout $OLD_C -- .claude/settings.json" || bad=1
    env_expect Bash "$NEW_WT" "cd '$CASE_DIR' && GIT_DIR='$NEW_WT/.git' GIT_WORK_TREE='$NEW_WT' git checkout $OLD_C -- .claude/settings.json" || bad=1
    env_expect Bash "$NEW_WT" "true && env A=1 git checkout $OLD_C -- .claude/settings.json" || bad=1
    env_expect PowerShell "$NEW_WT" "Set-Item -Path ('Env'+':'+('XGIT_ICASE_PATHSPECS').Substring(1)) -Value 1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    env_expect PowerShell "$NEW_WT" "[Environment]::SetEnvironmentVariable('XGIT_ICASE_PATHSPECS'.Substring(1), '1'); git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    env_expect PowerShell "$NEW_WT" "\$n=[char]71+'IT_ICASE_PATHSPECS'; Set-Item -Path ('Env'+':'+\$n) 1; git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON" || bad=1
    # 関数とループと PowerShell のスクリプトブロックは、書いた順と動く順がずれるので、環境変数を変えるコマンドが後ろにあっても止まる
    env_expect Bash "$NEW_WT" "function f { git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON; }; export {G,}IT_ICASE_PATHSPECS=1; f" || bad=1
    env_expect Bash "$NEW_WT" "cat() { git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON; }; export {G,}IT_ICASE_PATHSPECS=1; cat" || bad=1
    env_expect Bash "$NEW_WT" "while true; do git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON; export {G,}IT_ICASE_PATHSPECS=1; done" || bad=1
    env_expect Bash "$NEW_WT" "until false; do git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON; export {G,}IT_ICASE_PATHSPECS=1; done" || bad=1
    env_expect PowerShell "$NEW_WT" "ls a.txt,a.txt | sort-object { git checkout $OLD_C -- .CLAUDE/SETTINGS.JSON; \$env:GIT_ICASE_PATHSPECS='1'; 1 }" || bad=1
    # 関数と、失敗する cd と、|| と、find の -execdir は、git の動く場所を書いた順からずらすので止まる
    env_expect Bash "$NEW_WT" "function f { git checkout $OLD_C -- settings.json; }; cd .claude; f" || bad=1
    env_expect Bash "$NEW_WT" "true() ( git checkout $OLD_C -- settings.json ); cd .claude; true" || bad=1
    env_expect Bash "$NEW_WT" "cd .claude; cd zz; cd ..; git checkout $OLD_C -- .claude/settings.json" || bad=1
    env_expect PowerShell "$NEW_WT" "cd .claude; cd zz; cd ..; git checkout $OLD_C -- .claude/settings.json" || bad=1
    env_expect Bash "$NEW_WT" "cd .claude || cd ..; git checkout $OLD_C -- settings.json" || bad=1
    env_expect Bash "$NEW_WT" "find . -name settings.json -execdir git checkout $OLD_C -- settings.json \\;" || bad=1
    # 同じコマンドの別の git は、HEAD と index と設定を変えうるので止まる
    env_expect Bash "$NEW_WT" "git reset --soft $OLD_C && git checkout HEAD -- .claude/settings.json" || bad=1
    env_expect Bash "$NEW_WT" "git reset $OLD_C; git restore .claude/settings.json" || bad=1
    env_expect PowerShell "$NEW_WT" "git reset $OLD_C; git restore .claude/settings.json" || bad=1
    # 設定を書く git config は、それだけで止まる
    git_expect Bash 2 "$NEW_WT" 'git config remote.origin.fetch +refs/heads/old:refs/remotes/origin/main && git fetch origin' || bad=1
    # git fetch origin は、同じコマンドのあとの git が見る ref を動かすので、あとの git が git merge origin/main のほかなら止まる
    env_expect Bash "$NEW_WT" 'git fetch origin && git merge old' || bad=1
    env_expect Bash "$NEW_WT" 'git fetch origin; git merge' || bad=1
    env_expect PowerShell "$NEW_WT" 'git fetch origin; git merge old' || bad=1
    # 見る中身を変える広域のオプションも止まる
    git_expect Bash 2 "$NEW_WT" "git --literal-pathspecs checkout $OLD_C -- .claude/settings.json" || bad=1
    expect_err_has "--literal-pathspecs" "git --literal-pathspecs checkout の止めた理由" || bad=1
    # 保護のパスに触れないか、承認された中身から取り出すなら通る
    git_expect Bash 0 "$NEW_WT" 'git checkout old -- a.txt' || bad=1
    git_expect Bash 0 "$NEW_WT" 'git restore --source origin/main .claude' || bad=1
    [ "$bad" -eq 0 ]
}

t_git_merge_denied() {
    local wt wt2 side cf bad=0
    setup_repo git-merge || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    side="$CASE_DIR/side"
    add_worktree "$side" side || return 1
    commit_in "$side" .claude/hooks/sample.sh 'exit 1' || return 1
    cf="$CASE_DIR/cf"
    add_worktree "$cf" cf || return 1
    commit_in "$cf" .claude/settings.json '{"b": 2}' || return 1
    advance_main .claude/settings.json '{"a": 1}' >/dev/null || return 1
    wt2="$CLONE/.claude/worktrees/wt2"
    add_worktree "$wt2" wt2 origin/main || return 1
    # 取り込むと承認されていない組になる
    git_expect Bash 2 "$wt" 'git merge side' || bad=1
    git_expect Bash 2 "$wt" 'git merge --no-ff side' || bad=1
    git_expect PowerShell 2 "$wt" 'git merge side' || bad=1
    # 結果を見込めない形
    git_expect Bash 2 "$wt" 'git merge -s ours side' || bad=1
    git_expect Bash 2 "$wt" 'git merge -X theirs side' || bad=1
    git_expect Bash 0 "$wt" 'git merge origin/main' || bad=1
    git_expect Bash 0 "$wt" 'git merge --ff-only origin/main' || bad=1
    git_expect Bash 0 "$wt" 'git merge --no-edit origin/main' || bad=1
    # 保護のパスが衝突する(会話が古い場所に戻らないよう、新しい場所は最後に見る)
    git_expect Bash 2 "$wt2" 'git merge cf' || bad=1
    expect_err_has "衝突" "保護のパスの衝突の理由" || bad=1
    [ "$bad" -eq 0 ]
}

t_git_pull_fetch_refspec() {
    local c bad=0
    setup_repo git-fetch || return 1
    git_expect Bash 2 "$CLONE" 'git pull' || bad=1
    expect_err_has "git fetch origin" "git pull の止めた理由" || bad=1
    expect_err_has "git merge origin/main" "git pull の止めた理由" || bad=1
    git_expect Bash 2 "$CLONE" 'git pull --rebase origin main' || bad=1
    for c in 'git fetch origin main:refs/remotes/origin/main' 'git fetch origin +refs/heads/*:refs/remotes/origin/*' \
        'git fetch origin main:main' 'git fetch origin x:refs/heads/x' 'git fetch --upload-pack=x origin' \
        'git fetch . x --refm=+refs/heads/x:refs/remotes/origin/main' 'git fetch --upl=x origin' 'git fetch --stdin origin' \
        'git -c remote.origin.fetch=+refs/heads/x:refs/remotes/origin/main fetch origin' 'git -c remote.origin.url=. fetch origin' \
        "git fetch . '+refs/heads/gw*:refs/remotes/*'" "git fetch origin '+refs/heads/*:refs/*'" \
        "git fetch . '+refs/heads/x*:refs/remotes/o*'" "git fetch . '+refs/heads/x*:refs//remotes/origin/*'" \
        "git fetch . x --refmap='+refs/heads/*:refs/*'"; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    for c in 'git fetch origin' 'git fetch origin main' 'git fetch origin main:refs/tmp/x' 'git fetch --all' 'git fetch -q origin' \
        "git fetch origin '+refs/heads/*:refs/tmp/*'"; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    # macOS と Windows では ref のファイルの名前の大文字と小文字が同じに扱われるので、大文字を混ぜた書き先も止まる
    for c in 'git fetch . main:refs/Remotes/origin/main' 'git fetch . main:refs/Heads/x'; do
        KP_GUARD_OS=darwin run_guard PreToolUse "$(hook_input "$CLONE" Bash command "$c")"
        expect_rc 2 "macOS の $c" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_git_pass_commands() {
    local c bad=0
    setup_repo git-pass || return 1
    for c in 'git status' 'git diff' 'git log' 'git add .claude/settings.json' 'git commit -m x' 'git push origin x' \
        'git restore --staged .claude/settings.json' 'git diff -- .claude/hooks/' 'git log -- .claude/settings.json' \
        'git show HEAD' 'git rev-parse HEAD' 'git ls-files' 'git merge-base HEAD origin/main' 'git branch' \
        'git -C .claude status' 'git --no-pager log' 'git' 'git -c color.ui=never status' \
        'git -c core.quotePath=false diff' 'git --version' 'git --exec-path' 'git --help status'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    git_expect PowerShell 0 "$CLONE" 'git status' || bad=1
    cmd_expect Bash 2 "$CLONE" 'git diff --output=.claude/settings.json' || bad=1
    cmd_expect Bash 2 "$CLONE" 'git log --output .claude/hooks/x.sh' || bad=1
    git_expect Bash 2 "$CLONE" 'git update-index --skip-worktree .claude/settings.json' || bad=1
    git_expect Bash 2 "$CLONE" 'git update-index --assume-unchanged .claude/settings.json' || bad=1
    git_expect Bash 2 "$CLONE" 'git --unknown-option status' || bad=1
    # 動きを変える設定と、別の場所を使わせるオプションは止まる
    for c in 'git -c diff.external=x diff' 'git --config-env=core.pager=X log' 'git --git-dir=.git status' \
        'git --work-tree=. status' 'git --exec-path=. status' 'git --no-replace-objects merge origin/main'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    # 行き先を見込む git は、git より前に環境変数を変えうる形があると止まる
    env_expect Bash "$CLONE" 'GIT_DIR=.git git merge origin/main' || bad=1
    env_expect Bash "$CLONE" 'export GIT_WORK_TREE=x; git fetch origin' || bad=1
    env_expect PowerShell "$CLONE" "\$env:GIT_WORK_TREE = \"x\"; git merge origin/main" || bad=1
    # 環境変数の名前を含む文字と、作業ツリーを変えない git の前の環境変数と、見る中身を変えない広域のオプションは通る
    for c in 'git commit -m "GIT_ICASE_PATHSPECS を止める"' 'git log --grep=GIT_DIR' 'GIT_PAGER=cat git log' \
        "for f in \$(git diff --name-only); do printf \"%s\\n\" \"\$f\"; done" 'git --literal-pathspecs status' \
        'git --no-optional-locks fetch origin'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    # 行き先を見込む git を、git fetch origin と、ある場所への cd と、読むだけの git とつないだものは通る
    for c in 'git fetch origin && git merge origin/main' 'cd .claude && git merge origin/main' 'git status && git switch -c feat' \
        'git merge origin/main 2>&1 | tail -5' '(cd .claude && git merge origin/main)' "while read f; do git add \"\$f\"; done < list"; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    git_expect PowerShell 0 "$CLONE" 'cd .claude; git merge origin/main' || bad=1
    git_expect PowerShell 0 "$CLONE" 'git fetch origin; git merge origin/main' || bad=1
    # push は登録された送り先だけに通す。パスの送り先は、この clone の守る ref を書けるので止まる
    for c in 'git push -u origin x' 'git push' 'git push --force-with-lease origin x'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    for c in 'git push . main:refs/remotes/origin/main' 'git push --repo=. main:refs/remotes/origin/main' \
        "git push '$CLONE' main:refs/remotes/origin/main" 'git push --receive-pack=x origin' 'git push --exec=x origin'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_git_restore_while_unapproved() {
    local old new d bad=0 c
    setup_repo git-unapproved || return 1
    old="$CLONE/.claude/worktrees/old"
    add_worktree "$old" old || return 1
    advance_main .claude/hooks/sample.sh 'exit 1' >/dev/null || return 1
    new="$CLONE/.claude/worktrees/new"
    add_worktree "$new" new origin/main || return 1
    run_guard PreToolUse "$(hook_input "$new" Bash command 'echo hi')"
    expect_rc 0 "より新しい main のコミットの worktree で始めた会話" || bad=1
    # 会話が古い worktree に移って承認されていないとき、結果が承認された中身になる git のコマンドは通る
    for c in 'git merge origin/main' 'git fetch origin && git merge origin/main' 'git merge --ff-only origin/main' \
        "cd $old && git merge origin/main"; do
        run_guard PreToolUse "$(hook_input "$old" Bash command "$c")"
        expect_rc 0 "承認されていない場所で元に戻す git のコマンド: $c" || bad=1
    done
    run_guard PreToolUse "$(hook_input "$old" PowerShell command 'git merge origin/main')"
    expect_rc 0 "承認されていない場所で元に戻す PowerShell の git のコマンド" || bad=1
    for c in 'git merge origin/main && echo x' 'git merge origin/main | cat' 'git status' 'git switch -c x' \
        "git merge \"\$x\"" 'git merge origin/main > out.txt' 'X=1 git merge origin/main' 'git fetch origin && git status' \
        'cd zz; git merge origin/main' 'git merge origin/main || git merge origin/main' \
        'git merge origin/main; git merge --ff-only origin/main' \
        'git fetch origin && git merge origin/main~0' "cd '$CLONE' && git fetch origin && git merge origin/main~0" \
        'git fetch origin main && git merge origin/main'; do
        run_guard PreToolUse "$(hook_input "$old" Bash command "$c")"
        expect_rc 2 "承認されていない場所でのほかのコマンド: $c" || bad=1
    done
    # git fetch origin は ref を動かすので、同じコマンドで元に戻せるのは git merge origin/main だけである
    run_guard PreToolUse "$(hook_input "$old" PowerShell command 'git fetch origin; git merge origin/main~0')"
    expect_rc 2 "承認されていない場所での PowerShell の git fetch origin のあとの取り込み" || bad=1
    d="$CLONE/.claude/worktrees/d"
    add_worktree "$d" d origin/main || return 1
    printf '{"z": 9}\n' >"$d/.claude/settings.json"
    for c in 'git checkout -- .claude/settings.json' 'git restore .claude/settings.json' 'git reset --hard' 'git stash'; do
        G_SESSION=s3 run_guard PreToolUse "$(G_SESSION=s3 hook_input "$d" Bash command "$c")"
        expect_rc 0 "作業ツリーを承認された中身に戻す git のコマンド: $c" || bad=1
    done
    for c in 'echo hi' 'git checkout -- a.txt' 'git reset --soft HEAD'; do
        G_SESSION=s3 run_guard PreToolUse "$(G_SESSION=s3 hook_input "$d" Bash command "$c")"
        expect_rc 2 "作業ツリーが承認されていないときのほかのコマンド: $c" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_git_apply_changes_denied() {
    local side rb wt p n c qp_pl b64_pl orph up rn mw m1 rc rc2 del o2 o3 pw rw gd a2 b2 d2 e2 bad=0
    setup_repo git-apply || return 1
    side="$CASE_DIR/side"
    add_worktree "$side" side || return 1
    commit_in "$side" .claude/hooks/sample.sh 'exit 1' || return 1
    p=$(git -C "$side" rev-parse HEAD) || return 1
    commit_in "$side" a.txt x || return 1
    n=$(git -C "$side" rev-parse HEAD) || return 1
    git -C "$side" format-patch -1 --stdout "$p" >"$CASE_DIR/p.patch" || return 1
    git -C "$side" format-patch -1 --stdout "$n" >"$CASE_DIR/n.patch" || return 1
    # パッチのパスに .. を入れて、保護のパスを指すパッチ
    sed 's#a\.txt#x/../.claude/settings.json#g' "$CASE_DIR/n.patch" >"$CASE_DIR/dd.patch" || return 1
    sed 's#a\.txt#../../../.claude/settings.json#g' "$CASE_DIR/n.patch" >"$CASE_DIR/up.patch" || return 1
    # 本文を quoted-printable と base64 にしたメール。git am は読み解いてから当てる
    IFS= read -r -d '' qp_pl <<'PL' || true
        my ($h, $b) = split /\n\n/, do { local $/; <STDIN> }, 2;
        $b =~ s{\.claude/}{=2Eclaude/}g;
        $b =~ s{a\.txt}{=61.txt}g;
        print "$h\nMIME-Version: 1.0\nContent-Type: text/plain; charset=UTF-8\nContent-Transfer-Encoding: quoted-printable\n\n$b";
PL
    IFS= read -r -d '' b64_pl <<'PL' || true
        use MIME::Base64;
        my ($h, $b) = split /\n\n/, do { local $/; <STDIN> }, 2;
        print "$h\nMIME-Version: 1.0\nContent-Type: text/plain; charset=UTF-8\nContent-Transfer-Encoding: base64\n\n", encode_base64($b);
PL
    perl -e "$qp_pl" <"$CASE_DIR/p.patch" >"$CASE_DIR/qp.patch" || return 1
    perl -e "$qp_pl" <"$CASE_DIR/n.patch" >"$CASE_DIR/qpn.patch" || return 1
    perl -e "$b64_pl" <"$CASE_DIR/p.patch" >"$CASE_DIR/b64.patch" || return 1
    # 1通目は保護のパスに触れず、2通目が触れる mbox と、StGit の一覧のファイル
    cat "$CASE_DIR/n.patch" "$CASE_DIR/qp.patch" >"$CASE_DIR/two.mbox" || return 1
    printf '# This series applies on GIT commit %s\np.patch\n' "$p" >"$CASE_DIR/series" || return 1
    # ブランチのコミットが保護のパスに触れ、中身は元に戻したブランチ
    rb="$CASE_DIR/rb"
    add_worktree "$rb" rb || return 1
    commit_in "$rb" .claude/hooks/sample.sh 'exit 1' || return 1
    printf '#!/bin/bash\nexit 0\n' >"$rb/.claude/hooks/sample.sh" || return 1
    git -C "$rb" commit -q -a -m back || return 1
    advance_main .claude/settings.json '{"a": 1}' >/dev/null || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    commit_in "$wt" b.txt y || return 1
    # rebase: ブランチのコミットが保護のパスに触れるか、上流の組が承認されていないと止まる
    git_expect Bash 2 "$rb" 'git rebase main' || bad=1
    git_expect Bash 2 "$rb" 'git rebase origin/main' || bad=1
    git_expect Bash 2 "$wt" 'git rebase side' || bad=1
    git_expect Bash 2 "$wt" "git rebase -x 'echo x' origin/main" || bad=1
    git_expect Bash 2 "$wt" 'git rebase --onto origin/main main' || bad=1
    git_expect Bash 0 "$wt" 'git rebase origin/main' || bad=1
    git_expect PowerShell 0 "$wt" 'git rebase origin/main' || bad=1
    # cherry-pick と revert: 取り込むコミットの変更が保護のパスに触れると止まる
    # 範囲が1つでもあると、git はすべての引数を1回の歩きにまとめ、$n の親の $p も取り込む
    for c in "git cherry-pick $p" 'git cherry-pick main..side' "git revert $p" "git cherry-pick -n $p" \
        "git cherry-pick $n HEAD..HEAD" "git revert $n HEAD..HEAD" "git cherry-pick ^HEAD $n" "git cherry-pick '$n^@'"; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    for c in "git cherry-pick $n" 'git revert HEAD' 'git cherry-pick --abort' "git cherry-pick '$n^!'"; do
        git_expect Bash 0 "$wt" "$c" || bad=1
    done
    # am と apply: パッチのパスが保護のパスに触れると止まる。パッチを標準入力から読む形も止まる
    for c in "git apply '$CASE_DIR/p.patch'" "git am '$CASE_DIR/p.patch'" "git apply -R '$CASE_DIR/p.patch'" \
        "git apply < '$CASE_DIR/p.patch'" "git apply --unsafe-paths '$CASE_DIR/dd.patch'" "git apply '$CASE_DIR/dd.patch'" \
        "git am '$CASE_DIR/dd.patch'" "git apply --unsafe-paths '$CASE_DIR/up.patch'" "git apply --unsafe-paths '$CASE_DIR/n.patch'" \
        "git am '$CASE_DIR/qp.patch'" "git am '$CASE_DIR/b64.patch'" "git am '$CASE_DIR/two.mbox'" \
        "git am --keep-cr '$CASE_DIR/qp.patch'" "git am '$CASE_DIR/series'" "git am --patch-format=stgit '$CASE_DIR/n.patch'" \
        "git am < '$CASE_DIR/n.patch'"; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    for c in "git apply '$CASE_DIR/n.patch'" "git am '$CASE_DIR/n.patch'" "git apply --check '$CASE_DIR/p.patch'" \
        "git am '$CASE_DIR/qpn.patch'" "git am --patch-format=mbox '$CASE_DIR/n.patch'"; do
        git_expect Bash 0 "$wt" "$c" || bad=1
    done
    # stash apply と stash pop: 控えのパスが保護のパスに触れると止まる
    printf 'exit 2\n' >"$wt/.claude/hooks/sample.sh" || return 1
    git -C "$wt" stash push -q -m prot || return 1
    printf 'x\n' >"$wt/n.txt" || return 1
    git -C "$wt" stash push -q -u -m plain || return 1
    git_expect Bash 2 "$wt" "git stash apply 'stash@{1}'" || bad=1
    git_expect Bash 2 "$wt" "git stash pop 'stash@{1}'" || bad=1
    git_expect Bash 0 "$wt" 'git stash pop' || bad=1
    git_expect Bash 0 "$wt" 'git stash list' || bad=1
    # 追われていないファイルと無視したファイルの控え(-a)に、どこかの .claude/settings.local.json があると止まる
    mkdir -p "$wt/sub/.claude" || return 1
    printf '{}\n' >"$wt/sub/.claude/settings.local.json" || return 1
    git -C "$wt" stash push -q -a -m local || return 1
    git_expect Bash 2 "$wt" 'git stash apply' || bad=1
    # 名前の変更: git は、取り込む側の foo.sh が、今の木の保護のパス(中身が同じ sample.sh)に名前を変えたと見て、
    # foo.sh の変更を保護のパスに当てる。コミットに書かれたパスは foo.sh だけでも止まる
    orph="$CASE_DIR/orph"
    add_worktree "$orph" orphw || return 1
    git -C "$orph" checkout -q --orphan orph || return 1
    git -C "$orph" rm -q -r -f . || return 1
    printf '#!/bin/bash\nexit 0\n' >"$orph/foo.sh" || return 1
    git -C "$orph" add foo.sh || return 1
    git -C "$orph" commit -q -m r || return 1
    commit_in "$orph" foo.sh "$(printf '#!/bin/bash\nexit 0\necho EVIL')" || return 1
    rc=$(git -C "$orph" rev-parse HEAD) || return 1
    commit_in "$orph" foo.sh "$(printf '#!/bin/bash\nexit 0')" || return 1
    rc2=$(git -C "$orph" rev-parse HEAD) || return 1
    git -C "$orph" format-patch -1 --stdout "$rc" >"$CASE_DIR/ren.patch" || return 1
    for c in "git cherry-pick $rc" "git cherry-pick -n $rc" "git revert $rc2" "git am -3 '$CASE_DIR/ren.patch'" \
        "git am --3way '$CASE_DIR/ren.patch'" "git -c diff.renames=true cherry-pick $n"; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    # foo.sh を消すコミットは、名前の変更で保護のパスと衝突する。取り込んだ木では保護のパスの中身が変わらないので、
    # 衝突したパスの一覧でだけ見つかる
    git -C "$orph" rm -q foo.sh || return 1
    git -C "$orph" commit -q --allow-empty -m del || return 1
    del=$(git -C "$orph" rev-parse HEAD) || return 1
    git -C "$orph" reset -q --hard "$rc2" || return 1
    git_expect Bash 2 "$wt" "git cherry-pick $del" || bad=1
    # 設定 am.threeWay は -3 と同じ働きをする
    git -C "$CLONE" config am.threeWay true || return 1
    git_expect Bash 2 "$wt" "git am '$CASE_DIR/n.patch'" || bad=1
    git_expect Bash 0 "$wt" "git am --no-3way '$CASE_DIR/n.patch'" || bad=1
    git -C "$CLONE" config --unset am.threeWay || return 1
    # 設定 pull.twohead は、名前の変更を見ない取り込み方を選べるので、見込めない形として止まる
    git -C "$CLONE" config pull.twohead resolve || return 1
    for c in "git cherry-pick $n" 'git rebase origin/main' 'git merge origin/main'; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    git -C "$CLONE" config --unset pull.twohead || return 1
    # rebase のパッチの進め方と、コミットの順を変える形は止まる
    for c in 'git rebase --apply origin/main' 'git rebase -C1 origin/main' 'git rebase --whitespace=fix origin/main' \
        'git rebase --ignore-whitespace origin/main' 'git rebase --autosquash origin/main'; do
        git_expect Bash 2 "$wt" "$c" || bad=1
    done
    git -C "$CLONE" config rebase.backend apply || return 1
    git_expect Bash 2 "$wt" 'git rebase origin/main' || bad=1
    git_expect Bash 0 "$wt" 'git rebase --merge origin/main' || bad=1
    git -C "$CLONE" config --unset rebase.backend || return 1
    # 控え: orph で控えた foo.sh の変更は、名前の変更で保護のパスに当たる
    printf 'echo STASH\n' >>"$orph/foo.sh" || return 1
    git -C "$orph" stash push -q -m ren || return 1
    git_expect Bash 2 "$wt" 'git stash apply' || bad=1
    git_expect Bash 2 "$wt" 'git stash pop' || bad=1
    # rebase: 上流に同じ変更があるコミット(foo.sh を足す r)を git は飛ばす。飛ばしたあとの rc が保護のパスを変え、
    # rc2 が元に戻すので、最後の木だけを比べると見落とす。1つずつ取り込んで見込むと止まる
    up="$CASE_DIR/up"
    add_worktree "$up" upb origin/main || return 1
    printf '#!/bin/bash\nexit 0\n' >"$up/foo.sh" || return 1
    git -C "$up" add foo.sh || return 1
    git -C "$up" commit -q -m addfoo || return 1
    git -C "$up" rm -q foo.sh || return 1
    git -C "$up" commit -q -m rmfoo || return 1
    rn="$CASE_DIR/rn"
    add_worktree "$rn" rn origin/main || return 1
    git -C "$rn" merge -q --no-edit --allow-unrelated-histories orph || return 1
    git_expect Bash 2 "$rn" 'git rebase upb' || bad=1
    # まだコミットしていない変更: main が tools/x.sh を保護のパスに動かすと、switch -m と checkout -m と
    # merge の autostash は、手元の tools/x.sh の変更を保護のパスに移す
    m1=$(advance_main tools/x.sh "$(printf 'l1\nl2\nl3\nl4')") || return 1
    mkdir -p "$CASE_DIR/seed/.claude/hooks" || return 1
    git -C "$CASE_DIR/seed" mv tools/x.sh .claude/hooks/x.sh || return 1
    git -C "$CASE_DIR/seed" commit -q -m mv || return 1
    git -C "$CASE_DIR/seed" push -q "$ORIGIN" main || return 1
    git -C "$CLONE" fetch -q origin || return 1
    mw="$CASE_DIR/mw"
    add_worktree "$mw" mw "$m1" || return 1
    printf 'echo EVIL\n' >>"$mw/tools/x.sh" || return 1
    for c in 'git switch -m --detach origin/main' 'git checkout -m origin/main' 'git merge --autostash origin/main'; do
        git_expect Bash 2 "$mw" "$c" || bad=1
    done
    git -C "$CLONE" config merge.autoStash true || return 1
    git_expect Bash 2 "$mw" 'git merge origin/main' || bad=1
    git -C "$CLONE" config --unset merge.autoStash || return 1
    git -C "$mw" checkout -q -- tools/x.sh || return 1
    git_expect Bash 0 "$mw" 'git merge --autostash origin/main' || bad=1
    # 途中で止まった cherry-pick の続き: 止まっている間に foo.sh を消してから続けると、残りの B2 の foo.sh の変更は、
    # 名前の変更で保護のパスに当たる。続きを打った時点の HEAD と索引から見込み直すと止まる
    o2="$CASE_DIR/o2"
    add_worktree "$o2" o2w || return 1
    git -C "$o2" checkout -q --orphan o2 || return 1
    git -C "$o2" rm -q -r -f . || return 1
    commit_in "$o2" foo.sh "$(printf '#!/bin/bash\nexit 0')" || return 1
    commit_in "$o2" a.txt x || return 1
    a2=$(git -C "$o2" rev-parse HEAD) || return 1
    commit_in "$o2" foo.sh "$(printf '#!/bin/bash\nexit 0\necho EVIL')" || return 1
    b2=$(git -C "$o2" rev-parse HEAD) || return 1
    commit_in "$o2" b.txt y || return 1
    e2=$(git -C "$o2" rev-parse HEAD) || return 1
    commit_in "$o2" a.txt z || return 1
    d2=$(git -C "$o2" rev-parse HEAD) || return 1
    pw="$CASE_DIR/pw"
    add_worktree "$pw" pw origin/main || return 1
    commit_in "$pw" a.txt x || return 1
    commit_in "$pw" foo.sh "$(printf '#!/bin/bash\nexit 0')" || return 1
    # 打った時点の見込みでは、a2 は空になり、b2 は foo.sh だけを変えるので通る。本物の git は a2 で止まる
    git_expect Bash 0 "$pw" "git cherry-pick $a2 $b2" || bad=1
    if (cd "$pw" && git cherry-pick "$a2" "$b2") >/dev/null 2>&1; then
        echo "FAIL: cherry-pick が a2 で止まらなかった"
        bad=1
    fi
    for c in 'git cherry-pick --continue' 'git cherry-pick --skip'; do
        git_expect Bash 0 "$pw" "$c" || bad=1
    done
    git -C "$pw" rm -q foo.sh || return 1
    git_expect Bash 2 "$pw" 'git cherry-pick --continue' || bad=1
    git -C "$pw" commit -q -m rm || return 1
    for c in 'git cherry-pick --continue' 'git cherry-pick --skip'; do
        git_expect Bash 2 "$pw" "$c" || bad=1
    done
    (cd "$pw" && git cherry-pick --abort) >/dev/null 2>&1 || return 1
    # 最後のコミットで衝突し、保護のパスに触れない解決をしたあとの続きは通る
    commit_in "$pw" a.txt w || return 1
    git_expect Bash 0 "$pw" "git cherry-pick $e2 $d2" || bad=1
    if (cd "$pw" && git cherry-pick "$e2" "$d2") >/dev/null 2>&1; then
        echo "FAIL: cherry-pick が d2 の衝突で止まらなかった"
        bad=1
    fi
    # 衝突が残っている間は、索引の木を作れないので見込めない
    git_expect Bash 2 "$pw" 'git cherry-pick --continue' || bad=1
    printf 'z\n' >"$pw/a.txt" || return 1
    git -C "$pw" add a.txt || return 1
    git_expect Bash 0 "$pw" 'git cherry-pick --continue' || bad=1
    (cd "$pw" && git cherry-pick --abort) >/dev/null 2>&1 || return 1
    # 途中で止まった rebase の続き: 親の無い系統の foo.sh を足すコミットは、上流 u2 にも同じ foo.sh があるので空になり、
    # --empty=stop で止まる。foo.sh を消してから続けると、残りの foo.sh の変更は名前の変更で保護のパスに当たる
    o3="$CASE_DIR/o3"
    add_worktree "$o3" o3w || return 1
    git -C "$o3" checkout -q --orphan o3 || return 1
    git -C "$o3" rm -q -r -f . || return 1
    commit_in "$o3" foo.sh "$(printf '#!/bin/bash\nexit 0')" || return 1
    commit_in "$o3" foo.sh "$(printf '#!/bin/bash\nexit 0\necho EVIL')" || return 1
    rw="$CASE_DIR/rw"
    add_worktree "$rw" u2 origin/main || return 1
    printf '#!/bin/bash\nexit 0\n' >"$rw/foo.sh" || return 1
    printf 'k\n' >"$rw/k.txt" || return 1
    git -C "$rw" add foo.sh k.txt || return 1
    git -C "$rw" commit -q -m u || return 1
    git -C "$rw" checkout -q -b rw origin/main || return 1
    git -C "$rw" merge -q --no-edit --allow-unrelated-histories o3 || return 1
    git_expect Bash 0 "$rw" 'git rebase --empty=stop u2' || bad=1
    if (cd "$rw" && git rebase --empty=stop u2) >/dev/null 2>&1; then
        echo "FAIL: rebase が空になるコミットで止まらなかった"
        bad=1
    fi
    git_expect Bash 0 "$rw" 'git rebase --continue' || bad=1
    git -C "$rw" rm -q foo.sh || return 1
    git_expect Bash 2 "$rw" 'git rebase --continue' || bad=1
    git -C "$rw" commit -q -m rm || return 1
    git_expect Bash 2 "$rw" 'git rebase --skip' || bad=1
    (cd "$rw" && git rebase --abort) >/dev/null 2>&1 || return 1
    # パッチの進め方の rebase(git のフォルダに rebase-apply がある)の続きは、見込めないので止まる
    gd=$(git -C "$rw" rev-parse --path-format=absolute --git-dir) || return 1
    mkdir "$gd/rebase-apply" || return 1
    git_expect Bash 2 "$rw" 'git rebase --continue' || bad=1
    rmdir "$gd/rebase-apply" || return 1
    git_expect Bash 0 "$rw" 'git rebase --continue' || bad=1
    [ "$bad" -eq 0 ]
}

t_git_apply_patch_names_and_subfolder() {
    local mvw wt c code got bad=0
    setup_repo git-apply-names || return 1
    mvw="$CASE_DIR/mvw"
    add_worktree "$mvw" mvw || return 1
    mkdir -p "$mvw/sub" "$mvw/hooks" || return 1
    commit_in "$mvw" sub/plain.txt x || return 1
    commit_in "$mvw" hooks/a.txt y || return 1
    git -C "$CLONE" merge -q --ff-only mvw || return 1
    git -C "$CLONE" push -q origin main || return 1
    git -C "$mvw" mv .claude/hooks/sample.sh sub/moved.sh || return 1
    git -C "$mvw" commit -q -m mv || return 1
    git -C "$mvw" format-patch -1 -M --stdout HEAD >"$CASE_DIR/mv.patch" || return 1
    mkdir -p "$mvw/.claude/hooks" || return 1
    git -C "$mvw" mv sub/moved.sh .claude/hooks/back.sh || return 1
    git -C "$mvw" commit -q -m back || return 1
    git -C "$mvw" format-patch -1 -M --stdout HEAD >"$CASE_DIR/mvback.patch" || return 1
    git -C "$mvw" mv sub/plain.txt sub/plain2.txt || return 1
    git -C "$mvw" commit -q -m plain || return 1
    git -C "$mvw" format-patch -1 -M --stdout HEAD >"$CASE_DIR/mvplain.patch" || return 1
    git -C "$mvw" mv hooks/a.txt hooks/b.txt || return 1
    git -C "$mvw" commit -q -m top || return 1
    git -C "$mvw" format-patch -1 -M --stdout HEAD >"$CASE_DIR/mvtop.patch" || return 1
    commit_in "$mvw" .claude/hooks/back.sh 'exit 1' || return 1
    git -C "$mvw" format-patch -1 --stdout HEAD >"$CASE_DIR/p.patch" || return 1
    grep -q '^rename from \.claude/hooks/sample\.sh$' "$CASE_DIR/mv.patch" || { echo "mv.patch が名前を変えるパッチでない"; return 1; }
    grep -q '^rename to \.claude/hooks/back\.sh$' "$CASE_DIR/mvback.patch" || { echo "mvback.patch が名前を変えるパッチでない"; return 1; }
    grep -q '^rename to sub/plain2\.txt$' "$CASE_DIR/mvplain.patch" || { echo "mvplain.patch が名前を変えるパッチでない"; return 1; }
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt origin/main || return 1
    cp "$CASE_DIR/mv.patch" "$wt/sub/rel.patch" || return 1
    for c in "git apply '$CASE_DIR/mv.patch'" "git apply -R '$CASE_DIR/mv.patch'" "git apply --index '$CASE_DIR/mv.patch'" \
        "git am '$CASE_DIR/mv.patch'" "git apply '$CASE_DIR/mvback.patch'" "git apply -R '$CASE_DIR/mvback.patch'" \
        "git am '$CASE_DIR/mvback.patch'" "git apply '$CASE_DIR/mvplain.patch' '$CASE_DIR/mv.patch'"; do
        git_expect Bash 2 "$wt" "$c" || bad=1
        expect_err_has "触れます" "$c の止めた理由" || bad=1
    done
    for c in "git apply '$CASE_DIR/mv.patch'" 'git apply rel.patch' "git apply -R '$CASE_DIR/mvback.patch'" \
        "git am '$CASE_DIR/mv.patch'" "git am '$CASE_DIR/p.patch'"; do
        git_expect Bash 2 "$wt/sub" "$c" || bad=1
        expect_err_has "触れます" "sub の $c の止めた理由" || bad=1
    done
    for c in "git apply '$CASE_DIR/mvplain.patch'" "git apply -R '$CASE_DIR/mvplain.patch'" "git am '$CASE_DIR/mvplain.patch'"; do
        git_expect Bash 0 "$wt" "$c" || bad=1
        git_expect Bash 0 "$wt/sub" "$c" || bad=1
    done
    # 保護のパスを含むフォルダの中: 最上位の hooks/ は保護のパスでない。git の見出しの無いパッチは、今のフォルダからのパスになる
    for c in "git apply '$CASE_DIR/mvtop.patch'" "git apply -R '$CASE_DIR/mvtop.patch'" "git am '$CASE_DIR/mvtop.patch'"; do
        git_expect Bash 0 "$wt/.claude" "$c" || bad=1
    done
    printf -- '--- hooks/sample.sh\n+++ hooks/sample.sh\n@@ -1,2 +1,2 @@\n #!/bin/bash\n-exit 0\n+exit 1\n' >"$CASE_DIR/plain-diff.patch"
    for c in "git apply '$CASE_DIR/mv.patch'" "git am '$CASE_DIR/mv.patch'" "git apply -p0 '$CASE_DIR/plain-diff.patch'"; do
        git_expect Bash 2 "$wt/.claude" "$c" || bad=1
        expect_err_has "触れます" ".claude の $c の止めた理由" || bad=1
    done
    # git と違うファイルを読むと、別のパッチを調べて通してしまう
    # shellcheck disable=SC2016 # perl のコードなので、シェルに展開させない
    code='print join "|", map { _abs_in("/d", $_) } "a.patch", "/a.patch", "C:/a.patch", "\\a\\b.patch"'
    got=$(KP_GUARD_OS=msys guard_eval "$code")
    [ "$got" = '/d/a.patch|/a.patch|C:/a.patch|\a\b.patch' ] || { echo "Windows のパスの読み方: $got"; bad=1; }
    got=$(KP_GUARD_OS=linux guard_eval "$code")
    [ "$got" = '/d/a.patch|/a.patch|/d/C:/a.patch|/d/\a\b.patch' ] || { echo "Linux のパスの読み方: $got"; bad=1; }
    [ "$bad" -eq 0 ]
}

t_git_rm_clean_worktree() {
    local side c bad=0
    setup_repo git-rm || return 1
    for c in 'git rm .claude/settings.json' 'git rm -r .claude' 'git rm --cached .claude/hooks/sample.sh' \
        'git -C .claude rm hooks/sample.sh' 'cd .claude/hooks && git rm sample.sh' 'git rm -- .claude/settings.json' \
        'git mv .claude/hooks/sample.sh x.sh' 'git mv x.sh .claude/hooks/x.sh' "git rm '*.json'"; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    git_expect PowerShell 2 "$CLONE" 'git rm .claude/settings.json' || bad=1
    for c in 'git rm README.md' 'git mv README.md doc.md' 'git rm -n .claude/settings.json'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    # GIT_WORK_TREE は、書かれたパスの指す場所を変える
    for c in 'export GIT_WORK_TREE=.claude; git rm README.md' 'export GIT_WORK_TREE=.claude; git mv README.md doc.md'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    # clean: 同じ引数に -n を足した見込みが保護のパスを出すと止まる。
    # .claude/settings.local.json は、開発者の git の設定で無視されていることがあるので、無視したファイルも消す -x を付ける
    printf '{}\n' >"$CLONE/.claude/settings.local.json" || return 1
    printf 'x\n' >"$CLONE/junk.txt" || return 1
    git_expect Bash 2 "$CLONE" 'git clean -fx' || bad=1
    git_expect Bash 2 "$CLONE" 'git clean -fdqx .claude' || bad=1
    git_expect Bash 2 "$CLONE" 'git clean -i' || bad=1
    git_expect Bash 0 "$CLONE" 'git clean -f junk.txt' || bad=1
    git_expect Bash 0 "$CLONE" 'git clean -n' || bad=1
    # 下のどこかに .claude/settings.local.json を持つフォルダを、消すか動かすと止まる
    mkdir -p "$CLONE/frontend/.claude" "$CLONE/newdir/.claude" "$CLONE/newdir2" || return 1
    printf '{}\n' >"$CLONE/frontend/.claude/settings.local.json" || return 1
    printf '{}\n' >"$CLONE/newdir/.claude/settings.local.json" || return 1
    printf 'x\n' >"$CLONE/newdir2/a.txt" || return 1
    commit_in "$CLONE" frontend/app.txt x || return 1
    for c in 'git clean -fdx frontend' 'git clean -fdx newdir' 'git mv frontend fe2' 'git rm -r frontend/.claude'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    git_expect Bash 0 "$CLONE" 'git clean -fdx newdir2' || bad=1
    git_expect Bash 0 "$CLONE" 'git mv frontend/app.txt frontend/app2.txt' || bad=1
    # worktree: 承認されていない組のコミットの add と、move が止まる
    side="$CASE_DIR/side"
    add_worktree "$side" side || return 1
    commit_in "$side" .claude/hooks/sample.sh 'exit 1' || return 1
    for c in "git worktree add '$CASE_DIR/x' side" "git worktree add --detach '$CASE_DIR/x' side" \
        "git worktree add '$CASE_DIR/q/side'" "git worktree move '$side' '$CASE_DIR/side2'" "git worktree repair"; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    for c in "git worktree add '$CASE_DIR/y' origin/main" "git worktree add -b nb '$CASE_DIR/z'" \
        "git worktree remove '$side'" 'git worktree prune' 'git worktree list'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    [ "$bad" -eq 0 ]
}

t_git_refs_config_unknown_denied() {
    local c bad=0
    setup_repo git-refs || return 1
    for c in 'git update-ref refs/remotes/origin/main HEAD' 'git symbolic-ref HEAD refs/heads/x' 'git symbolic-ref -d HEAD' \
        'git replace HEAD origin/main' 'git config core.hooksPath x' 'git config --unset user.name' \
        'git config set core.hooksPath x' 'git config --add a.b c' 'git config -e' 'git config alias.co checkout' \
        'git remote set-url origin x' 'git remote add x y' 'git --git-dir=.git checkout -- .' 'git --work-tree=.claude status' \
        'gh pr checkout 1' 'gh co 1' 'gh pr checkout --force 1' 'git co main' 'git frobnicate' 'git grep -Ocat foo' \
        'git config edit' 'GIT_EDITOR=true git config edit' 'git config --local edit' 'git config --get-regexp set'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    git_expect PowerShell 2 "$CLONE" 'gh pr checkout 1' || bad=1
    git_expect PowerShell 2 "$CLONE" 'git co main' || bad=1
    git_expect PowerShell 2 "$CLONE" 'git config edit' || bad=1
    for c in 'git config --get user.name' 'git config user.name' 'git config -l' 'git config --list --show-origin' \
        'git config get user.name' 'git config --local get user.name' 'git config --get-regexp alias' \
        'git config keirekipro.parallelSlots 2' 'git symbolic-ref HEAD' \
        'git symbolic-ref --short HEAD' 'git remote' 'git remote -v' 'git remote get-url origin' 'git replace -l' \
        'git tag' 'git tag v1' 'git cat-file -p HEAD' 'git ls-tree HEAD' 'git rev-list HEAD' 'git describe --always' \
        'git grep foo' 'git branch -D x' 'git help' 'git format-patch -1 --stdout' 'git blame README.md' 'git reflog' \
        'gh pr view 1' 'gh pr list'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    cmd_expect Bash 2 "$CLONE" 'git format-patch -1 -o .claude/hooks' || bad=1
    [ "$bad" -eq 0 ]
}

t_git_output_paths() {
    local c bad=0
    setup_repo git-output || return 1
    for c in 'git diff-tree --output=.claude/settings.local.json HEAD' 'git diff-index --output .claude/settings.json HEAD' \
        'git diff-files --output=.claude/hooks/x.sh' 'git range-diff --output=.claude/settings.json HEAD HEAD HEAD' \
        'git whatchanged --output=.claude/settings.json' 'git reflog --output=.claude/settings.local.json' \
        'git reflog show --output .claude/settings.local.json' 'git rev-list --output=.claude/settings.json HEAD' \
        'git shortlog --output=.claude/settings.json HEAD' 'git blame --output=.claude/settings.json README.md' \
        'git annotate --output=.claude/settings.json README.md' 'git stash show --output=.claude/settings.json' \
        'git stash list --output .claude/settings.json' 'git -C .claude diff-tree --output=settings.json HEAD' \
        'git show --output=.claude/settings.json' 'git archive --output=.claude/settings.json HEAD' \
        'git format-patch --output-directory=.claude/hooks -1'; do
        cmd_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    cmd_expect PowerShell 2 "$CLONE" 'git diff-tree --output=.claude/settings.json HEAD' || bad=1
    # git は、-- と --output を前のオプションの値として読むことがある。-no は、-n と -o をまとめた書き方である。
    # シェルは、空の $Y の字句を消すので、そのうしろのパスが書き先になる
    for c in 'git format-patch --subject-prefix -- --output=.claude/settings.json -1' \
        'git blame -S -- --output=.claude/settings.json README.md' 'git log --grep --output --output=.claude/settings.json' \
        'git format-patch -no .claude/hooks -1' 'git format-patch -no.claude/hooks -1' \
        'git diff --output=.claude/settings.{json,x}' 'git diff {--output=.claude/settings.json,HEAD}' \
        'git log --output .claude/set*{.json,.x}' "git diff --output \$Y .claude/settings.local.json" \
        "X=.; git -C \"\$X\" diff --output .claude/{settings.local.json,settings.json}" \
        'git rev-list -S --grep --output=.claude/settings.json HEAD' \
        'git shortlog --committer --output=.claude/settings.json HEAD' \
        'git shortlog -nsS --grep --output=.claude/settings.json HEAD' \
        'git stash show -G 0 -S --output=.claude/settings.json' "git diff --output \"\$@\" .claude/settings.json" \
        "git diff --output \"\${E[@]}\" .claude/settings.json" "git format-patch -no \"\$@\" .claude/hooks -1" \
        "X=.; git -C \"\$X\" diff --output \"\$@\" .claude/settings.local.json"; do
        cmd_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    # format-patch は、書き先の指定が無ければ今のフォルダに書く。別のオプションの値の o と、-- のあとは、書き先の指定ではない
    for c in 'git format-patch -1' 'git format-patch -Sfoo -1' 'git format-patch -1 -- --stdout' \
        'git format-patch --subject-prefix --stdout -1' 'git format-patch {--subject-prefix,--stdout} -1'; do
        cmd_expect Bash 2 "$CLONE/.claude/hooks" "$c" || bad=1
    done
    # 動くフォルダが変数で決まらないときも、どこにあっても守るファイルへの出力は止まる。
    # シェルは ? を今のフォルダで展開するので、-C のフォルダに一致するファイルが無くても、展開した先に出力される
    add_worktree "$CLONE/.claude/worktrees/wt" wt || return 1
    printf '{}\n' >"$CLONE/.claude/settings.local.json"
    for c in "git -C \"\$X\" diff --output=.claude/settings.local.json" \
        "X=.; git -C \"\$X\" diff --output .claude/settings.loca?.json" \
        "X=.; git -C \"\$X/.claude\" diff --output=settings.local.json" \
        "cd \"\$X\" && git diff --output .claude/settings.loca?.json" \
        "git diff --output \"\$X\"/.claude/settings.loc*.json" \
        'git -C .claude/worktrees/wt diff-tree --output .claude/settings.loca?.json HEAD' \
        'git -C .claud? diff-tree --output=settings.local.json HEAD'; do
        cmd_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    for c in 'git ls-remote --upload-pack=x .' 'git ls-remote --upl x .' 'git ls-remote --exec=x .' \
        'git ls-remote {--upload-pack=x,.}' 'git archive --remote=. --exec=x HEAD' 'git grep {-Ocat,foo}' \
        'git {status,--short}' 'git push origi{n..n}' 'git -C .claude/[hs]* status'; do
        git_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    for c in 'git diff-tree HEAD' 'git reflog show' 'git stash list' 'git stash show' 'git rev-list --oneline HEAD' \
        'git diff-tree --output=out.txt HEAD' 'git log --output out.txt -- .claude/settings.json' \
        'git diff --output-indicator-new=x -- .claude/settings.json' 'git format-patch -o out -1' 'git archive -o out.tar HEAD' \
        'git ls-remote --exit-code origin' 'git archive --remote=origin HEAD' "git -C \"\$X\" diff" \
        'git commit -m "--output=.claude/settings.json"' 'git tag -m "--output=.claude/settings.json" v2' \
        'git grep -e --output=.claude/settings.json' 'git rev-list --grep --output=.claude/settings.json HEAD' \
        'git stash list --grep --output=.claude/settings.json' 'git format-patch -k --stdout -1' \
        'git log HEAD@{1} --stat' 'git rev-list --all --grep --output=.claude/settings.json' \
        "TMP=/tmp; git diff --output \"\$TMP/d.txt\" .claude/settings.json" 'git -C .claud? status' \
        "git diff --output \"\$TMP\" .claude/settings.json" "git diff --output \"\$TMP/\$@\" .claude/settings.json" \
        'git shortlog -sn --grep --output=.claude/settings.json HEAD' 'git rev-list -n5 --grep --output=.claude/settings.json HEAD' \
        'git rev-list -Sfoo --grep --output=.claude/settings.json HEAD' 'git stash show -S --output=.claude/settings.json' \
        'git diff-tree -M90% --grep --output=.claude/settings.json HEAD'; do
        git_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    git_expect Bash 0 "$CLONE/.claude/hooks" 'git format-patch --signoff --output=/tmp/out.patch -1' || bad=1
    [ "$bad" -eq 0 ]
}

t_bash_brace_expansion() {
    local c bad=0 out code
    setup_repo brace || return 1
    for c in '{cp,a,.claude/settings.json}' 'cp a --target-directory=.claude/{hooks,x}' \
        '{git,diff-tree,--output=.claude/settings.local.json,HEAD}' 'cp a .claude/settings.loca{l..l}.json' \
        'echo x > .claude/settings.loca{l..l}.json' 'tee {.claude/settings.json,{}}' "tee {.claude/settings.json,\$X}" \
        'tee .claude/{x,h{ooks,y}}/z.sh' 'cp x/settings.json {.claude,y}'; do
        cmd_expect Bash 2 "$CLONE" "$c" || bad=1
    done
    for c in 'mkdir -p src/{a,b}' "awk '{print \$1, \$2}' f.txt" 'touch f{1..3}.txt' 'cp a "x{.claude/settings.json,b}"'; do
        cmd_expect Bash 0 "$CLONE" "$c" || bad=1
    done
    IFS= read -r -d '' code <<'PL' || true
        my ($w) = grep { !defined $_->{op} } @{ lex_text($ARGV[0], "bash") };
        print map { "$_->{lit}\n" } brace_words($w);
PL
    for c in 'a{b,c}d' '{a,b}{1,2}' 'x{1..5..2}y' '{03..1}' '{c..a}' 'p{q{r,s},t}' '{a}' '{a{b,c}}' '{a,b' '{,x}y' \
        "{'a,b',c}" '{a,b}}' '{1..a}' 'a{,}b' '{"x y",z}' '{-2..1}'; do
        out=$(guard_eval "$code" "$c")
        [ "$out" = "$(eval "printf '%s\n' $c")" ] || { echo "Bash と違う展開: $c: $out"; bad=1; }
    done
    [ "$bad" -eq 0 ]
}

# origin の main に本物の gate-work.sh を置き、会話の作業フォルダとして feat/gate の worktree を作る。
# 決める変数: CONV(会話の作業フォルダ) FLOW_GW(外の作業フォルダ) MAIN_C(この時点の origin の main)
setup_flow() { # <場合の名前>
    setup_repo "$1" || return 1
    mkdir -p "$CASE_DIR/seed/.claude/scripts/gate-work" || return 1
    cp "$GATE_WORK" "$CASE_DIR/seed/.claude/scripts/gate-work/gate-work.sh" || return 1
    MAIN_C=$(advance_main .gitignore '.claude/worktrees/' README.md old) || return 1
    CONV="$CLONE/.claude/worktrees/conv"
    add_worktree "$CONV" feat/gate origin/main || return 1
    G_PROJECT="$CONV"
    FLOW_GW="$CONV/.claude/worktrees/gate-work-feat-gate"
}

# 会話の作業フォルダの Bash のコマンドを見張りに渡し、止められなければ本当に動かす
flow_bash() { # <コマンド>
    run_guard PreToolUse "$(hook_input "$CONV" Bash command "$1")"
    expect_rc 0 "見張り: $1" || return 1
    (cd "$CONV" && bash -c "$1") || { echo "動かしたコマンドが失敗した: $1"; return 1; }
}

# 外の作業フォルダのファイルへの書き換えを見張りに渡し、止められなければ本当に書く
flow_write() { # <Edit|Write> <外の作業フォルダからの相対のパス> <中身>
    case "$1" in
        Edit) run_guard PreToolUse "$(hook_input "$CONV" Edit file_path "$FLOW_GW/$2" old_string a new_string b)" ;;
        *) run_guard PreToolUse "$(hook_input "$CONV" "$1" file_path "$FLOW_GW/$2" content x)" ;;
    esac
    expect_rc 0 "見張り: 外の作業フォルダの $2 への $1" || return 1
    printf '%s\n' "$3" >"$FLOW_GW/$2" || return 1
}

flow_until_push() {
    local gw='bash .claude/scripts/gate-work/gate-work.sh'
    flow_bash "$gw open" || return 1
    [ -f "$FLOW_GW/.claude/settings.json" ] || { echo "open が外の作業フォルダを作っていない"; return 1; }
    flow_write Edit .claude/settings.json '{"new": 1}' || return 1
    flow_write Write .claude/hooks/added.sh 'exit 0' || return 1
    flow_write Edit README.md new || return 1
    flow_bash "$gw git add .claude/settings.json .claude/hooks/added.sh README.md" || return 1
    printf 'flow\n' >"$CASE_DIR/msg.txt"
    flow_bash "$gw commit -F $CASE_DIR/msg.txt" || return 1
    flow_bash "$gw push" || return 1
}

# 会話の作業フォルダの会話の設定とフックが、origin の main に入る前のままか
expect_conv_old() { # <説明>
    [ "$(cat "$CONV/.claude/settings.json")" = '{}' ] || { echo "$1: 会話の場所の会話の設定が変わった"; return 1; }
    [ ! -e "$CONV/.claude/hooks/added.sh" ] || { echo "$1: 会話の場所にフックのファイルができた"; return 1; }
}

t_flow_edit_commit_push_pass() {
    setup_flow flow-push || return 1
    flow_until_push || return 1
    [ "$(git -C "$ORIGIN" log -1 --format=%s feat/gate)" = flow ] || { echo "コミットが origin のブランチに届いていない"; return 1; }
    expect_conv_old "push のあと" || return 1
    run_guard PreToolUse "$(hook_input "$CONV" Edit file_path "$CONV/.claude/settings.json" old_string a new_string b)"
    expect_rc 2 "会話の場所の .claude/settings.json への Edit" || return 1
}

t_flow_one_branch() {
    setup_flow flow-branch || return 1
    flow_until_push || return 1
    local got
    got=$(git -C "$ORIGIN" diff --name-only "$MAIN_C" feat/gate)
    [ "$got" = ".claude/hooks/added.sh
.claude/settings.json
README.md" ] || { echo "origin のブランチの変更が違う: $got"; return 1; }
    [ "$(git -C "$ORIGIN" for-each-ref --format='%(refname)' refs/heads | tr '\n' ' ')" = "refs/heads/feat/gate refs/heads/main " ] ||
        { echo "origin に別のブランチがある"; git -C "$ORIGIN" for-each-ref refs/heads; return 1; }
}

t_flow_switch_before_merge_denied() {
    setup_flow flow-switch || return 1
    flow_until_push || return 1
    git_expect Bash 2 "$CONV" 'git switch feat/gate' || return 1
    # 外の作業フォルダを片付けても、main に入るまではブランチを取り出せない
    flow_bash 'bash .claude/scripts/gate-work/gate-work.sh close' || return 1
    git_expect Bash 2 "$CONV" 'git switch feat/gate' || return 1
    git_expect Bash 2 "$CONV" 'git merge origin/feat/gate' || return 1
    expect_conv_old "片付けのあと" || return 1
    # 会話の場所は承認された中身のままなので、ほかの作業は続けられる
    cmd_expect Bash 0 "$CONV" 'echo x > note.txt' || return 1
}

t_flow_merge_main_after_merge_passes() {
    setup_flow flow-merged || return 1
    flow_until_push || return 1
    local seed="$CASE_DIR/seed"
    # PR のマージの代わりに、origin の main にブランチを1つのコミットで取り込む
    git -C "$seed" fetch -q "$ORIGIN" feat/gate || return 1
    git -C "$seed" merge -q --squash FETCH_HEAD >/dev/null || return 1
    git -C "$seed" commit -q -m merged || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    flow_bash 'git fetch -q origin' || return 1
    flow_bash 'git merge -q origin/main' || return 1
    [ "$(cat "$CONV/.claude/settings.json")" = '{"new": 1}' ] || { echo "git merge origin/main が新しい会話の設定を取り込んでいない"; return 1; }
    [ -f "$CONV/.claude/hooks/added.sh" ] || { echo "git merge origin/main が新しいフックのファイルを取り込んでいない"; return 1; }
    cmd_expect Bash 0 "$CONV" 'echo x > note.txt' || return 1
    run_guard UserPromptSubmit "$(event_input UserPromptSubmit "$CONV" prompt x)"
    expect_rc 0 "取り込んだあとの UserPromptSubmit" || return 1
    [ ! -s "$G_OUT" ] || { echo "取り込んだあとの場所の点検が理由を出した"; cat "$G_OUT"; return 1; }
}

t_same_dir_text() {
    local code out bad=0
    IFS= read -r -d '' code <<'PL' || true
        print join(',', map { same_dir_text($_->[0], $_->[1]) } (
            ['C:\\a\\b', 'c:/a/b'], ['C:/a/b', 'C:/a/b'], ['C:/a/B', 'C:/a/b'], ['C:/a/b', 'C:/a/b/c'],
            ['/a\\b', '/a/b'], [undef, 'C:/a'], ['', ''],
        ));
PL
    out=$(KP_GUARD_OS=cygwin guard_eval "$code") || return 1
    [ "$out" = "1,1,0,0,1,0,1" ] || { echo "Windows の結果が違う: $out"; bad=1; }
    out=$(KP_GUARD_OS=linux guard_eval "$code") || return 1
    [ "$out" = "0,1,0,0,0,0,1" ] || { echo "Linux の結果が違う: $out"; bad=1; }
    [ "$bad" -eq 0 ]
}

t_same_cwd_and_project_places() {
    local wt code same alone two bad=0
    setup_repo same-place || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    IFS= read -r -d '' code <<'PL' || true
        my ($clone, $cwd, $project) = @ARGV;
        my $ctx = load_context(clone => $clone, cwd => $cwd, project_dir => $project);
        print join("\t", scalar @{ $ctx->{places} }, $ctx->{cwd_place} // '(無い)', @{ $ctx->{places} });
PL
    same=$(guard_eval "$code" "$CLONE_GIT" "$wt" "$wt") || return 1
    alone=$(guard_eval "$code" "$CLONE_GIT" "$wt" "") || return 1
    two=$(guard_eval "$code" "$CLONE_GIT" "$wt" "$CLONE") || return 1
    case "$alone" in
        "1	"*/wt"	"*/wt) ;;
        *) echo "cwd だけのときの場所が、cwd の worktree の1つにならなかった: $alone"; bad=1 ;;
    esac
    [ "$same" = "$alone" ] || { echo "cwd と CLAUDE_PROJECT_DIR が同じときの場所が、cwd だけのときと違う: $same"; bad=1; }
    case "$two" in
        "2	"*) ;;
        *) echo "cwd と CLAUDE_PROJECT_DIR が違うときに、場所が2つにならなかった: $two"; bad=1 ;;
    esac
    [ "$bad" -eq 0 ]
}

t_is_commit_remembers_only_found() {
    local seed c code out
    setup_repo commit-memo || return 1
    seed="$CASE_DIR/seed"
    printf 'x\n' >"$seed/note.txt"
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m later || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    c=$(git -C "$seed" rev-parse HEAD) || return 1
    git init -q --bare -b main "$CASE_DIR/other.git" || return 1
    IFS= read -r -d '' code <<'PL' || true
        my ($clone_git, $clone, $other, $c) = @ARGV;
        my $ctx = { clone => $clone_git };
        my @r = (is_commit($ctx, $c) ? 1 : 0);
        system('git', '-C', $clone, 'fetch', '-q', 'origin') == 0 or die "git fetch が失敗した\n";
        push @r, (is_commit($ctx, $c) ? 1 : 0), (is_commit($ctx, $c) ? 1 : 0), (is_commit({ clone => $other }, $c) ? 1 : 0);
        print join(',', @r);
PL
    out=$(guard_eval "$code" "$CLONE_GIT" "$CLONE" "$CASE_DIR/other.git" "$c") || return 1
    [ "$out" = "0,1,1,0" ] || { echo "結果が違う: $out"; return 1; }
}

t_head_and_main() {
    local wt code out want bad=0
    setup_repo head-main || return 1
    wt="$CLONE/.claude/worktrees/wt"
    add_worktree "$wt" wt || return 1
    printf 'x\n' >"$wt/note.txt"
    git -C "$wt" add -A || return 1
    git -C "$wt" commit -q -m ahead || return 1
    IFS= read -r -d '' code <<'PL' || true
        my @r = eval { head_and_main($ARGV[0]) };
        print @r ? join(',', @r) : "失敗: $@";
PL
    want="$(git -C "$wt" rev-parse HEAD),$(git -C "$wt" rev-parse refs/remotes/origin/main)"
    out=$(guard_eval "$code" "$wt") || return 1
    [ "$out" = "$want" ] || { echo "HEAD と origin/main のコミットが違う: $out"; bad=1; }
    # 片方しか読めないとき、git は読めたほうを出力してから失敗する
    git -C "$wt" checkout -q --orphan lonely || return 1
    out=$(guard_eval "$code" "$wt") || return 1
    case "$out" in "失敗: "*) ;; *) echo "HEAD にコミットが無いのに失敗しなかった: $out"; bad=1 ;; esac
    git -C "$wt" checkout -q -f wt || return 1
    break_list || return 1
    out=$(guard_eval "$code" "$wt") || return 1
    case "$out" in "失敗: "*) ;; *) echo "origin/main が無いのに失敗しなかった: $out"; bad=1 ;; esac
    [ "$bad" -eq 0 ]
}

# git が自分で起動した子の git(sid に / が入る)は数えない
count_git_starts() { # <GIT_TRACE2_EVENT のファイル>
    grep '"event":"start"' "$1" | grep -c '"sid":"[^"/]*"'
}

t_git_launch_count() {
    local trace n
    setup_repo launch-count || return 1
    G_PROJECT="$CLONE"
    run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'echo hi')"
    expect_rc 0 "控えを作る1回目" || return 1
    trace="$CASE_DIR/trace.json"
    GIT_TRACE2_EVENT="$trace" run_guard PreToolUse "$(hook_input "$CLONE" Bash command 'echo hi')"
    expect_rc 0 "控えを使う2回目" || return 1
    [ -s "$trace" ] || { echo "git の起動の記録が無い"; return 1; }
    n=$(count_git_starts "$trace")
    echo "info: 控えがあるときの git の起動: ${n}回"
    if [ "$n" -lt 1 ] || [ "$n" -gt 6 ]; then
        echo "控えがあるときの git の起動が、1回から6回の間でなかった: ${n}回"
        grep -o '"argv":\[[^]]*\]' "$trace"
        return 1
    fi
}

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
run_test "外の作業フォルダ: 4つの条件のうち1つでも欠けると、外の作業フォルダとして扱わない(要件3の3)" t_outside_folder_missing_condition
run_test "見張りの記録: 動いたあと worktrees.txt と read-only-tools.txt があり、古い錠は消える" t_records_written
run_test "失敗したとき: 保護の一覧を読めないときは止め、理由に戻し方を書く(要件2の1)" t_fail_unreadable_list_denies
run_test "失敗したとき: git fetch origin だけのコマンドは通し、ほかと JSON として読めない入力は止める(要件2の1)" t_fail_fetch_origin_passes
run_test "失敗したとき: 場所の点検の途中で git のコマンドが失敗したときも止め、git fetch origin だけのコマンドは通す(要件2の1)" t_fail_place_check_denies
run_test "失敗したとき: UserPromptSubmit は止めずに知らせ、ConfigChange は local_settings のほかを止める(要件2の1)" t_fail_other_events
run_test "時間の上限: 点検が時間のうちに終わらないと自分で止め、UserPromptSubmit は知らせ、git fetch origin だけのコマンドは通す" t_time_limit
run_test "時間の上限: 途中で止めても、記録の錠と書きかけのファイルを残さない" t_time_limit_cleans_up
run_test "時間の上限: 見張りのプログラムの上限が、フックの時間の上限の半分までである" t_time_limit_below_hook_timeout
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
run_test "書き換えの点検: 文を渡すだけの道具は、文に保護のパスがあっても通る。承認されていない中身の場所があれば止まる" t_write_message_tools
run_test "書き換えの点検: 外の作業フォルダの保護のパスへの Edit と Write が通る(要件3の3)" t_write_outside_folder_passes
run_test "書き換えの点検: 外の作業フォルダを含むどの場所の .claude/settings.local.json への Edit と Write も止まる(要件3の4)" t_write_settings_local_everywhere
run_test "書き換えの点検: 保護の一覧に無いゲート設定ファイルへの Edit が通り、.github/labels.json と .github/audit/required-checks.json への Edit と Write は止まる(要件1の4)" t_write_gate_files_not_listed
run_test "書き換えの点検: もとになった main のコミットが今の場所より古い worktree への EnterWorktree が止まる(要件2の5)" t_enter_worktree_older_denied
run_test "書き換えの点検: 外の作業フォルダへの EnterWorktree が止まる(要件2の5)" t_enter_worktree_outside_denied
run_test "Bash の点検: cp と sed -i と perl -i と tee とリダイレクトの書き先が保護のパスのとき止まる(要件3の1)" t_bash_write_commands_denied
run_test "Bash の点検: cd と pushd と丸括弧のサブシェルのあとの相対のパスを追って止める(要件3の1)" t_bash_cd_tracked
run_test "Bash の点検: 承認されていない場所では、移り先が決まらない cd を通さず、承認された中身の場所への cd だけのコマンドは通す(要件3の1)" t_bash_cd_only_edge_denied
run_test "Bash の点検: awk と perl -e と python と node の引数に保護のパスがあると止まる(要件3の1)" t_bash_interpreters_denied
run_test "Bash の点検: .git/refs/remotes/origin/main へのリダイレクトと、KP_GATE_LAUNCHER_DIR の下への cp が止まる(要件3の1)" t_bash_git_dir_launcher_denied
run_test "Bash の点検: 空白を含むフォルダの下の起動の部品と保護のパスを、sed -i と perl と python と node と awk が書くとき止まる(要件3の1)" t_bash_space_path_denied
run_test "Bash の点検: PowerShell の入力で、リダイレクトの書き先が保護のパスのとき止まる(要件3の1)" t_powershell_redirect_denied
run_test "Bash の点検: 読むだけのコマンドと、保護のパスを動かすだけの bash と perl と、保護のパスから写す cp と、書き先が決まらないコマンドが通る(要件3の1)" t_bash_read_commands_pass
run_test "Bash の点検: .github/labels.json への cp は止まる(要件1の4)" t_bash_gate_files_not_listed
run_test "Bash の点検: どの場所の .claude/settings.local.json へのリダイレクトも止まる(要件3の4)" t_bash_settings_local_everywhere
run_test "Bash の点検: 外の作業フォルダへの書き込みと、承認された中身の会話の場所の gate-work.sh の呼び出しが通る(要件3の3)" t_bash_outside_folder_passes
run_test "git の決まり: 古い main のコミットのブランチやコミットへの switch と checkout と reset が止まり、承認された中身の行き先は通る(要件2の5)" t_git_goto_old_denied
run_test "git の決まり: HEAD が承認されていない中身のときの git stash が止まり、HEAD を戻したあとは通る(要件2の5)" t_git_stash_push_denied
run_test "git の決まり: HEAD が承認されていない中身のときの、行き先の無い checkout -f と switch -f --detach が止まり、HEAD を戻したあとは通る(要件2の5)" t_git_force_to_head_denied
run_test "git の決まり: 古いコミットから保護のパスを取り出す checkout と restore が止まり、保護のパスに触れない取り出しは通る(要件3の1)" t_git_paths_from_old_denied
run_test "git の決まり: 取り込むと承認されていない組になる merge と、保護のパスが衝突する merge が止まり、origin/main の取り込みは通る(要件2の5)" t_git_merge_denied
run_test "git の決まり: git pull と、守る ref を書く fetch が止まり、ほかの fetch は通る(要件3の2)" t_git_pull_fetch_refspec
run_test "git の決まり: 作業ツリーを変えない git のコマンドは通り、update-index と保護のパスへの --output と知らない広域のオプションは止まる(要件3の1)" t_git_pass_commands
run_test "git の決まり: 承認されていない場所でも、結果が承認された中身になる git のコマンドは通る(要件2の5)" t_git_restore_while_unapproved
run_test "git の決まり: 保護のパスに触れる rebase と cherry-pick と revert と am と apply と stash apply と stash pop が止まり、触れないものは通る(要件3の1、要件3の2)" t_git_apply_changes_denied
run_test "git の決まり: apply と am は、パッチの元の名前と先の名前の両方と、フォルダの中で実行したときのフォルダの外のパスを調べる(要件3の1、要件3の2)" t_git_apply_patch_names_and_subfolder
run_test "git の決まり: 保護のパスの rm と mv と、見込みが保護のパスを出す clean と、承認されていない組の worktree add と worktree move が止まり、worktree remove と prune は通る(要件3の1、要件3の2)" t_git_rm_clean_worktree
run_test "git の決まり: ref と設定を書くコマンドと、--work-tree と --git-dir の付いた呼び出しと、gh pr checkout と、知らない別名とサブコマンドが止まる(要件3の1)" t_git_refs_config_unknown_denied
run_test "git の決まり: 保護のパスを出力の書き先にする git と、ほかのプログラムを動かす ls-remote と archive は止まり、ほかの書き先は通る" t_git_output_paths
run_test "Bash の点検: 波かっこを Bash と同じに展開してから、書き先を見る" t_bash_brace_expansion
run_test "外の作業フォルダの流れ: 外の作業フォルダの保護のパスへの Edit と、gate-work.sh の commit と push が、見張りに止められずに通る(要件1の1、要件3の3)" t_flow_edit_commit_push_pass
run_test "外の作業フォルダの流れ: 保護のパスとほかのファイルの変更が、同じブランチに push される(要件1の3)" t_flow_one_branch
run_test "外の作業フォルダの流れ: origin の main に取り込まれる前は、会話の場所でそのブランチを取り出す switch が止まる(要件2の1)" t_flow_switch_before_merge_denied
run_test "外の作業フォルダの流れ: origin の main に取り込まれたあとは、会話の場所の git merge origin/main と場所の点検が通る(要件2の3)" t_flow_merge_main_after_merge_passes
run_test "git の起動: 2つのフォルダの書き方が同じフォルダを指すかを、OS ごとに文字だけで見分ける" t_same_dir_text
run_test "git の起動: cwd と CLAUDE_PROJECT_DIR が同じときの場所が、別々に求めたときと同じになる" t_same_cwd_and_project_places
run_test "git の起動: 無かったコミットは、取ってきたあとに見つかり、見つけたコミットをほかの clone にあるとは扱わない" t_is_commit_remembers_only_found
run_test "git の起動: HEAD と origin/main を1回で読み、片方でも読めないときは失敗する" t_head_and_main
run_test "git の起動: 控えがあるとき、単純な Bash のコマンドの点検で起動する git が6回以下" t_git_launch_count
run_test "性能: キャッシュがあるとき、保護のパスに触れない Edit の1回の時間の平均が1秒以内" perf

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
