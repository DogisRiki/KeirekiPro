#!/bin/bash
# =====================================================================
# check-gate-launcher.sh(起動の部品がこの PC に置かれているかを確かめるフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-gate-launcher.sh
# 場合を選んで流す: KP_TEST_CASE='t_not_installed_blocks' bash .claude/hooks/tests/test-check-gate-launcher.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# 場合ごとに、一時的なフォルダに clone を作り、refs/remotes/origin/main に
# このリポジトリの作業ツリーの起動のプログラムと管理者の設定の雛形を置く。起動の部品は、本物の install-launcher.sh で置く。
# 管理者の設定のフォルダの代わりに、KP_GATE_LAUNCHER_DIR の一時的なフォルダを使う。
# 本物の管理者の設定のフォルダと、このリポジトリの git の設定には触れない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)と git
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HOOK="$ROOT/.claude/hooks/check-gate-launcher.sh"
INSTALL="$ROOT/.claude/scripts/gate-guard/install-launcher.sh"
LAUNCHER=".claude/scripts/gate-guard/launcher"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git が返すパス(Windows では C:/...)と同じ形で比べられるようにする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

pass=0
fail=0

die() {
    printf '%s\n' "$*"
    exit 1
}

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

# clone の今のコミットを、手元の refs/remotes/origin/main にする
publish() {
    git -C "$CLONE" add -A || die "git add が失敗した"
    git -C "$CLONE" commit -q -m change || die "コミットできなかった"
    git -C "$CLONE" update-ref refs/remotes/origin/main HEAD || die "origin/main を進められなかった"
}

# clone の origin を、今の refs/remotes/origin/main を main に持つ bare のリポジトリにする
add_origin() {
    git init -q --bare -b main "$CLONE-origin.git" || die "origin を作れなかった"
    git -C "$CLONE-origin.git" fetch -q "$CLONE" refs/remotes/origin/main:refs/heads/main || die "origin に main を作れなかった"
    git -C "$CLONE" remote add origin "$CLONE-origin.git"
}

# 直前のフックの理由に書かれたコマンドを打つ。一時的なフォルダに置くので、管理者の権限は要らない
run_told_command() {
    local cmd
    cmd=$(printf '%s\n' "$ERR" | grep '^(cd ')
    bash -c "${cmd/sudo /}" >/dev/null || die "理由に書いたコマンドが失敗した: $cmd"
}

# 起動の部品の雛形を origin の main に持つ clone を作る。決める変数: CLONE MANAGED LAUNCH CLONES
setup() { # <場合のフォルダの名前>
    local base="$WORK/$1"
    mkdir -p "$base/clone/$LAUNCHER"
    git init -q "$base/clone"
    CLONE=$(git -C "$base/clone" rev-parse --show-toplevel)
    cp "$ROOT/$LAUNCHER/launch.sh" "$ROOT/$LAUNCHER/keirekipro-gate-guard.json" "$CLONE/$LAUNCHER/"
    publish
    # 空白と日本語を含むパスでも、置くスクリプトと同じ中身を作れることを合わせて確かめる
    export KP_GATE_LAUNCHER_DIR="$base/管理者 の設定"
    MANAGED="$KP_GATE_LAUNCHER_DIR/managed-settings.d/keirekipro-gate-guard.json"
    LAUNCH="$KP_GATE_LAUNCHER_DIR/keirekipro-gate-guard/launch.sh"
    CLONES="$KP_GATE_LAUNCHER_DIR/keirekipro-gate-guard/clones.txt"
}

install_launcher() { # <サブコマンド> [<引数>]...
    (cd "$CLONE" && bash "$INSTALL" "$@") >/dev/null || die "install-launcher.sh $* が失敗した"
}

# フックを呼ぶ。終了コードを RC に、標準出力と標準エラーを OUT と ERR に入れる
call_hook() { # <CLAUDE_PROJECT_DIR>
    OUT=$(printf '{"hook_event_name":"UserPromptSubmit","prompt":"x"}' | CLAUDE_PROJECT_DIR="$1" bash "$HOOK" 2>"$WORK/stderr.txt")
    RC=$?
    ERR=$(cat "$WORK/stderr.txt")
}

expect_pass() { # <説明>
    [ "$RC" = 0 ] || die "$1: 通すはずが終了コード $RC だった($ERR)"
    [ -z "$OUT$ERR" ] || die "$1: 通すときに何かを出した: $OUT$ERR"
}

expect_block() { # <理由に出るはずの文> <説明> [<コマンドの cd の先。渡さなければ clone のフォルダ>]
    local at="${3:-$CLONE}"
    [ "$RC" = 2 ] || die "$2: 止めるはずが終了コード $RC だった($ERR)"
    case "$ERR" in
        *"$1"*) ;;
        *) die "$2: 理由に「$1」が無い: $ERR" ;;
    esac
    case "$ERR" in
        *"(cd \"$at\" && "*"bash .claude/scripts/gate-guard/install-launcher.sh install)"*) ;;
        *) die "$2: 理由に、$at で打つ install-launcher.sh のコマンドが無い: $ERR" ;;
    esac
}

# ---------------------------------------------------------------------

t_installed_passes() {
    setup installed
    install_launcher install
    call_hook "$CLONE"
    expect_pass "起動の部品が置かれ、登録されている"
    # worktree の会話も、同じ clone として通す
    git -C "$CLONE" worktree add -q "$WORK/installed/wt" -b feat/x
    call_hook "$WORK/installed/wt"
    expect_pass "worktree の会話"
    # clones.txt のパスの書き方の違いは、起動のプログラムと同じく同じ clone とみなす
    tr '/a-z' '\\A-Z' <"$CLONES" >"$CLONES.new" && mv "$CLONES.new" "$CLONES"
    call_hook "$CLONE"
    expect_pass "大文字と \\ 区切りで登録されている"
}

t_not_installed_blocks() {
    setup missing
    call_hook "$CLONE"
    expect_block "起動の部品が置かれていません" "何も置かれていない"
    [ ! -e "$KP_GATE_LAUNCHER_DIR" ] || die "フックが、起動の部品を自分で置いた"
    install_launcher install
    mv "$LAUNCH" "$LAUNCH.bak"
    call_hook "$CLONE"
    expect_block "起動の部品が置かれていません" "起動のプログラムだけが無い"
    mv "$LAUNCH.bak" "$LAUNCH"
    rm -f "$MANAGED"
    call_hook "$CLONE"
    expect_block "起動の部品が置かれていません" "管理者の設定だけが無い"
}

t_stale_blocks() {
    setup stale
    install_launcher install
    printf '# 新しい版\n' >>"$CLONE/$LAUNCHER/launch.sh"
    publish
    call_hook "$CLONE"
    expect_block "今の main の中身と違います" "起動のプログラムが古い"
    install_launcher install
    call_hook "$CLONE"
    expect_pass "置き直した"
    perl -pi -e 's/"timeout"(\s*):(\s*)[0-9]+/"timeout"$1:${2}77/' "$CLONE/$LAUNCHER/keirekipro-gate-guard.json"
    publish
    call_hook "$CLONE"
    expect_block "今の main の中身と違います" "管理者の設定が古い"
}

t_unregistered_blocks() {
    setup unregistered
    install_launcher install
    install_launcher remove-clone "$CLONE"
    call_hook "$CLONE"
    expect_block "この clone が登録されていません" "登録を消した"
    # ほかの clone の登録は、この clone の登録にならない
    git init -q "$CLONE-2"
    install_launcher add-clone "$CLONE-2"
    call_hook "$CLONE"
    expect_block "この clone が登録されていません" "似た名前のほかの clone だけが登録されている"
    rm -f "$CLONES"
    call_hook "$CLONE"
    expect_block "この clone が登録されていません" "clones.txt が無い"
}

t_command_works_from_worktree() {
    local wt
    setup worktree
    # 本体のフォルダは、fetch だけをして古いままにしておく。置くスクリプトは、今の main から作った worktree にだけある
    cp "$INSTALL" "$CLONE/.claude/scripts/gate-guard/"
    publish
    add_origin
    git -C "$CLONE" checkout -q --detach HEAD~1 || die "本体のフォルダを古くできなかった"
    git -C "$CLONE" worktree add -q "$WORK/worktree/wt" -b feat/x refs/remotes/origin/main || die "worktree を作れなかった"
    wt=$(git -C "$WORK/worktree/wt" rev-parse --show-toplevel)
    call_hook "$wt"
    expect_block "起動の部品が置かれていません" "本体のフォルダが古い worktree の会話" "$wt"
    # 理由に書いたコマンドを打つと、依頼が通るようになる
    run_told_command
    call_hook "$wt"
    expect_pass "理由に書いたコマンドを打ったあと"
}

t_old_origin_main_keeps_new_launcher() {
    setup oldmain
    cp "$INSTALL" "$CLONE/.claude/scripts/gate-guard/"
    publish
    printf '# 新しい版\n' >>"$CLONE/$LAUNCHER/launch.sh"
    publish
    add_origin
    install_launcher install
    # ほかの clone が新しい main の部品を置いたあと、この clone はまだ fetch していない
    git -C "$CLONE" update-ref refs/remotes/origin/main HEAD~1
    call_hook "$CLONE"
    expect_block "今の main の中身と違います" "手元の origin の main が古い"
    run_told_command
    call_hook "$CLONE"
    expect_pass "理由に書いたコマンドを打ったあと"
    [ "$(tail -n 1 "$LAUNCH")" = "# 新しい版" ] || die "理由に書いたコマンドが、起動の部品を古い中身に戻した"
}

t_no_template_passes() {
    setup notemplate
    git -C "$CLONE" rm -q -r "$LAUNCHER"
    publish
    call_hook "$CLONE"
    expect_pass "origin の main に雛形が無い"
    git -C "$CLONE" update-ref -d refs/remotes/origin/main
    call_hook "$CLONE"
    expect_pass "手元に origin の main が無い"
}

# 会話の設定につながっていないと、フックがあっても動かない。リポジトリの設定を読むだけで、書き換えない
t_settings_calls_hook() {
    perl -MJSON::PP -e '
        local $/;
        open my $fh, "<:raw", $ARGV[0] or die "読めない: $ARGV[0]\n";
        my $d = JSON::PP->new->utf8->decode(<$fh>);
        my @h = grep { ($_->{command} // "") eq q{bash "${CLAUDE_PROJECT_DIR}/.claude/hooks/check-gate-launcher.sh"} }
            map { @{ $_->{hooks} } } grep { !exists $_->{matcher} } @{ $d->{hooks}{UserPromptSubmit} };
        die "UserPromptSubmit の check-gate-launcher.sh が " . scalar(@h) . " 件で、1件ではない\n" unless @h == 1;
        die "時間の上限が10秒でない\n" unless ($h[0]{timeout} // 0) == 10;
        die "依頼を止められない動かし方(async)になっている\n" if $h[0]{async} || $h[0]{asyncRewake};
    ' -- "$ROOT/.claude/settings.json" || die "settings.json の項目が決まりと違う"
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

run_test "起動の部品が置かれ、この clone が登録されていると通す" t_installed_passes
run_test "起動の部品が置かれていないと依頼を止め、install-launcher.sh のコマンドを理由に書く" t_not_installed_blocks
run_test "置かれた中身が古いと止める" t_stale_blocks
run_test "この clone が登録されていないと止める" t_unregistered_blocks
run_test "本体のフォルダが古い worktree の会話でも、理由に書いたコマンドを打つと通る" t_command_works_from_worktree
run_test "手元の origin の main が古いとき、理由に書いたコマンドは起動の部品を古い中身に戻さない" t_old_origin_main_keeps_new_launcher
run_test "origin の main に雛形が無いと通す" t_no_template_passes
run_test "UserPromptSubmit に check-gate-launcher.sh がある" t_settings_calls_hook

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
