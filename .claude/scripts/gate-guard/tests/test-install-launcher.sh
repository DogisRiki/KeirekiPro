#!/bin/bash
# =====================================================================
# 起動の部品を置くスクリプト(.claude/scripts/gate-guard/install-launcher.sh)のテスト
#
# 実行: bash .claude/scripts/gate-guard/tests/test-install-launcher.sh
# 場合を選んで流す: KP_TEST_CASE='t_install_twice' bash .claude/scripts/gate-guard/tests/test-install-launcher.sh
#   KP_TEST_CASE に空白で区切って書いた関数の名前の場合だけを流す。知らない名前があれば何も流さずに失敗する
#
# 場合ごとに、一時的なフォルダに bare の origin と clone を作り、origin の main に
# このリポジトリの作業ツリーの起動のプログラムと管理者の設定の雛形を置く。
# 管理者の設定のフォルダの代わりに、KP_GATE_LAUNCHER_DIR の一時的なフォルダを使う。
# 本物の管理者の設定のフォルダと、このリポジトリの git の設定には触れない。
#
# 前提: bash 3.2 以上と perl(JSON::PP)と git
# =====================================================================
set -u

ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
INSTALL="$ROOT/.claude/scripts/gate-guard/install-launcher.sh"
LAUNCH_SRC="$ROOT/.claude/scripts/gate-guard/launcher/launch.sh"
TEMPLATE_SRC="$ROOT/.claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json"
LAUNCH_PATH=".claude/scripts/gate-guard/launcher/launch.sh"
TEMPLATE_PATH=".claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
# git(Windows では Git for Windows)に渡すので、Windows ではドライブ文字の形にする
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })

# 開発者の PC の git の設定を、テストに持ち込まない
: >"$WORK/gitconfig"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/gitconfig"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
unset GIT_DIR GIT_WORK_TREE

KNOWN_CASES="t_install_twice t_two_clones_remove_one t_shell_path_form t_marker_replaced t_template_from_origin_main t_unwritable t_windows_admin_only t_no_template_on_origin t_uninstall_keeps_others t_uninstall_twice"
if [ -n "${KP_TEST_CASE:-}" ]; then
    for c in $KP_TEST_CASE; do
        case " $KNOWN_CASES " in
            *" $c "*) ;;
            *)
                echo "知らない場合の名前: $c" >&2
                exit 2
                ;;
        esac
    done
fi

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

# 場合ごとのフォルダに、bare の origin と、そこから作った clone を作る。
# 2つ目の引数に notemplate を渡すと、origin の main に雛形を置かない。
# 決める変数: CASE_DIR ORIGIN CLONE CLONE_GIT KP_GATE_LAUNCHER_DIR LDIR MDIR
setup_case() { # <場合の名前> [notemplate]
    CASE_DIR="$WORK/$1"
    ORIGIN="$CASE_DIR/origin.git"
    CLONE="$CASE_DIR/clone"
    local seed="$CASE_DIR/seed"
    mkdir -p "$CASE_DIR" || return 1
    git init -q --bare -b main "$ORIGIN" || return 1
    git init -q -b main "$seed" || return 1
    printf 'readme\n' >"$seed/README.md"
    mkdir -p "$seed/.claude/scripts/gate-guard/launcher" || return 1
    cp "$LAUNCH_SRC" "$seed/$LAUNCH_PATH" || return 1
    if [ "${2:-}" != notemplate ]; then
        cp "$TEMPLATE_SRC" "$seed/$TEMPLATE_PATH" || return 1
    fi
    git -C "$seed" add -A || return 1
    git -C "$seed" commit -q -m seed || return 1
    git -C "$seed" push -q "$ORIGIN" main || return 1
    git clone -q "$ORIGIN" "$CLONE" || return 1
    CLONE_GIT=$(git -C "$CLONE" rev-parse --path-format=absolute --git-common-dir) || return 1
    export KP_GATE_LAUNCHER_DIR="$CASE_DIR/admin"
    LDIR="$KP_GATE_LAUNCHER_DIR/keirekipro-gate-guard"
    MDIR="$KP_GATE_LAUNCHER_DIR/managed-settings.d"
}

# 置くスクリプトを、<フォルダ> を今の場所にして動かす。終了コードを I_RC に、標準出力と標準エラーを I_OUT と I_ERR のファイルに置く
run_install() { # <フォルダ> <サブコマンド> [<引数>]...
    local dir="$1"
    shift
    I_OUT="$CASE_DIR/out.txt"
    I_ERR="$CASE_DIR/err.txt"
    # 開発者のシェルと同じく、Git Bash の引数の書き換えを止める設定が無い環境で動かす
    (cd "$dir" && env -u MSYS2_ARG_CONV_EXCL -u MSYS_NO_PATHCONV bash "$INSTALL" "$@") >"$I_OUT" 2>"$I_ERR"
    I_RC=$?
}

expect_rc() { # <終了コード> <説明>
    [ "$I_RC" = "$1" ] && return 0
    echo "$2: 終了コードが $I_RC で、$1 ではない"
    echo "標準出力:"
    cat "$I_OUT"
    echo "標準エラー:"
    cat "$I_ERR"
    return 1
}

# clones.txt のうち、<共通の git のフォルダ> の行の数を出す
count_clone_lines() { # <共通の git のフォルダ>
    if [ ! -f "$LDIR/clones.txt" ]; then
        echo 0
        return 0
    fi
    awk -F '\t' -v c="$1" '$1 == c { n++ } END { print n + 0 }' "$LDIR/clones.txt"
}

expect_clone_lines() { # <共通の git のフォルダ> <行の数> <説明>
    local n
    n=$(count_clone_lines "$1")
    [ "$n" = "$2" ] && return 0
    echo "$3: clones.txt の $1 の行が $n 行で、$2 行ではない"
    echo "clones.txt:"
    cat "$LDIR/clones.txt" 2>/dev/null
    return 1
}

# ---------------------------------------------------------------------
# 場合

t_install_twice() {
    setup_case install_twice || return 1
    run_install "$CLONE" install
    expect_rc 0 "1回目の install" || return 1
    run_install "$CLONE" install
    expect_rc 0 "2回目の install" || return 1
    [ -f "$LDIR/launch.sh" ] || { echo "launch.sh が置かれていない"; return 1; }
    [ -f "$MDIR/keirekipro-gate-guard.json" ] || { echo "管理者の設定のファイルが置かれていない"; return 1; }
    expect_clone_lines "$CLONE_GIT" 1 "install を2回動かしたあと" || return 1
    local line
    line=$(cat "$LDIR/clones.txt")
    [ "$line" = "$CLONE_GIT	$CLONE" ] && return 0
    echo "clones.txt の行が「共通の git のフォルダ」タブ「本体のフォルダ」でない: $line"
    return 1
}

t_two_clones_remove_one() {
    setup_case two_clones || return 1
    # 2つ目の clone は、日本語と空白を含むフォルダに置く
    local clone_b="$CASE_DIR/山田 b" clone_b_git wt
    git clone -q "$ORIGIN" "$clone_b" || return 1
    clone_b_git=$(git -C "$clone_b" rev-parse --path-format=absolute --git-common-dir) || return 1
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    run_install "$CASE_DIR" add-clone "$clone_b"
    expect_rc 0 "add-clone" || return 1
    run_install "$CASE_DIR" add-clone "$clone_b"
    expect_rc 0 "2回目の add-clone" || return 1
    # worktree のパスを渡しても、本体のフォルダの clone として1行にする
    wt="$CASE_DIR/clone-b-wt"
    git -C "$clone_b" worktree add -q --detach "$wt" || return 1
    run_install "$CASE_DIR" add-clone "$wt"
    expect_rc 0 "worktree のパスの add-clone" || return 1
    expect_clone_lines "$CLONE_GIT" 1 "add-clone のあとの1つ目の clone" || return 1
    expect_clone_lines "$clone_b_git" 1 "add-clone のあとの2つ目の clone" || return 1
    grep -qF "$clone_b_git	$clone_b" "$LDIR/clones.txt" || {
        echo "2つ目の clone の行の本体のフォルダが違う"
        cat "$LDIR/clones.txt"
        return 1
    }
    run_install "$CASE_DIR" remove-clone "$CLONE"
    expect_rc 0 "remove-clone" || return 1
    expect_clone_lines "$CLONE_GIT" 0 "remove-clone で消した clone" || return 1
    expect_clone_lines "$clone_b_git" 1 "remove-clone で消していない clone" || return 1
    # 消えた clone のフォルダも、本体のフォルダの名前で消せる
    rm -rf "$clone_b"
    run_install "$CASE_DIR" remove-clone "$clone_b"
    expect_rc 0 "フォルダが無い clone の remove-clone" || return 1
    expect_clone_lines "$clone_b_git" 0 "フォルダが無い clone の remove-clone" || return 1
}

# Git Bash の pwd が出す /c/... の形のパスでも、C:/... の形と同じ clone として登録し、消せる
t_shell_path_form() {
    setup_case shell_path || return 1
    local shell_path
    shell_path=$(cd "$CLONE" && pwd) || return 1
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    run_install "$CASE_DIR" remove-clone "$shell_path"
    expect_rc 0 "シェルの形のパスの remove-clone" || return 1
    expect_clone_lines "$CLONE_GIT" 0 "シェルの形のパスの remove-clone" || return 1
    run_install "$CASE_DIR" add-clone "$shell_path"
    expect_rc 0 "シェルの形のパスの add-clone" || return 1
    expect_clone_lines "$CLONE_GIT" 1 "シェルの形のパスの add-clone" || return 1
    # フォルダが消えたあとも、シェルの形のパスで消せる
    rm -rf "$CLONE"
    run_install "$CASE_DIR" remove-clone "$shell_path"
    expect_rc 0 "フォルダが無い clone のシェルの形のパスの remove-clone" || return 1
    expect_clone_lines "$CLONE_GIT" 0 "フォルダが無い clone のシェルの形のパスの remove-clone" || return 1
}

t_marker_replaced() {
    setup_case marker || return 1
    # 管理者の設定のフォルダのパスに日本語と空白があっても、フックのコマンドのパスが化けない
    export KP_GATE_LAUNCHER_DIR="$CASE_DIR/管理 admin"
    MDIR="$KP_GATE_LAUNCHER_DIR/managed-settings.d"
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    local real
    real=$(cd "$KP_GATE_LAUNCHER_DIR" && { pwd -W 2>/dev/null || pwd; })
    perl -MJSON::PP -e '
        my ($file, $dir) = @ARGV;
        # ファイルを調べるときはバイトの値のパスを使い、コマンドの文字と比べるときは文字の値のパスを使う
        my $dir_chars = $dir;
        utf8::decode($dir_chars);
        open my $fh, "<:raw", $file or die "$file: $!\n";
        my $text = do { local $/; <$fh> };
        die "目印 \@\@LAUNCHER_DIR\@\@ が残っている\n" if index($text, "\@\@LAUNCHER_DIR\@\@") >= 0;
        my $j = JSON::PP->new->utf8->decode($text);
        for my $event (qw(PreToolUse UserPromptSubmit ConfigChange)) {
            my $h = $j->{hooks}{$event}[0]{hooks}[0] or die "$event のフックが無い\n";
            my $want = qq{bash "$dir_chars/keirekipro-gate-guard/launch.sh" $event};
            die "$event のコマンドが違う: $h->{command}\n  期待: $want\n" unless $h->{command} eq $want;
            die "$event のコマンドの launch.sh が無い\n" unless -f "$dir/keirekipro-gate-guard/launch.sh";
        }
    ' "$MDIR/keirekipro-gate-guard.json" "$real"
}

t_template_from_origin_main() {
    setup_case from_origin || return 1
    # 手元のコミットと作業ツリーの雛形と起動のプログラムを、origin の main と違う中身にする
    printf '{"hooks":{"local":"commit"}}\n' >"$CLONE/$TEMPLATE_PATH"
    printf 'echo local-commit\n' >"$CLONE/$LAUNCH_PATH"
    git -C "$CLONE" commit -q -am local || return 1
    printf '{"hooks":{"local":"worktree"}}\n' >"$CLONE/$TEMPLATE_PATH"
    printf 'echo local-worktree\n' >"$CLONE/$LAUNCH_PATH"
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    cmp -s "$LAUNCH_SRC" "$LDIR/launch.sh" || {
        echo "置いた launch.sh が origin の main の中身でない"
        head -3 "$LDIR/launch.sh"
        return 1
    }
    grep -q 'keirekipro-gate-guard/launch.sh\\" ConfigChange' "$MDIR/keirekipro-gate-guard.json" || {
        echo "置いた管理者の設定が origin の main の雛形から作られていない"
        cat "$MDIR/keirekipro-gate-guard.json"
        return 1
    }
}

t_unwritable() {
    setup_case unwritable || return 1
    # 管理者の設定のフォルダの親をふつうのファイルにして、フォルダを作れなくする
    printf 'file\n' >"$CASE_DIR/not-a-dir"
    export KP_GATE_LAUNCHER_DIR="$CASE_DIR/not-a-dir/admin"
    run_install "$CLONE" install
    expect_rc 1 "書き込めないときの install" || return 1
    grep -q '管理者の権限' "$I_ERR" || {
        echo "標準エラーに、管理者の権限で動かすよう書いていない"
        cat "$I_ERR"
        return 1
    }
}

t_no_template_on_origin() {
    setup_case no_template notemplate || return 1
    run_install "$CLONE" install
    expect_rc 1 "origin の main に雛形が無いときの install" || return 1
    grep -q 'git fetch origin' "$I_ERR" || {
        echo "標準エラーに git fetch origin の案内が無い"
        cat "$I_ERR"
        return 1
    }
    [ ! -e "$MDIR/keirekipro-gate-guard.json" ] && [ ! -e "$LDIR" ] && return 0
    echo "雛形が無いのに、起動の部品のどれかが置かれた"
    return 1
}

# Windows では、管理者の権限の Git Bash で作ったフォルダに、作った開発者が管理者の権限なしでも書き込める。
# install がこの権限を外すことを確かめる
t_windows_admin_only() {
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) ;;
        *) echo "Windows ではないので確かめない"; return 0 ;;
    esac
    setup_case admin_only || return 1
    local bad=0 other="$KP_GATE_LAUNCHER_DIR/managed-settings.d/other.json"
    mkdir -p "$KP_GATE_LAUNCHER_DIR/managed-settings.d"
    printf '{}\n' >"$other"
    export KP_GATE_LAUNCHER_LOCK=1
    run_install "$CLONE" install
    expect_rc 0 "install" || bad=1
    if (: >>"$LDIR/launch.sh") 2>/dev/null; then echo "launch.sh を管理者の権限なしで書ける"; bad=1; fi
    if (: >>"$LDIR/clones.txt") 2>/dev/null; then echo "clones.txt を管理者の権限なしで書ける"; bad=1; fi
    if (: >"$LDIR/new.txt") 2>/dev/null; then echo "起動の部品のフォルダに管理者の権限なしでファイルを作れる"; bad=1; fi
    if (: >>"$MDIR/keirekipro-gate-guard.json") 2>/dev/null; then echo "管理者の設定を管理者の権限なしで書ける"; bad=1; fi
    [ -s "$LDIR/launch.sh" ] && [ -s "$LDIR/clones.txt" ] || { echo "置いた部品を読めない"; bad=1; }
    [ "$(cat "$other")" = "{}" ] || { echo "ほかの管理者の設定のファイルが変わった"; bad=1; }
    run_install "$CLONE" uninstall
    expect_rc 1 "管理者の権限なしの uninstall" || bad=1
    grep -qF "管理者の権限で動かしてください" "$I_ERR" || { echo "管理者の権限で動かす案内が無い"; cat "$I_ERR"; bad=1; }
    [ -s "$LDIR/launch.sh" ] && [ -s "$MDIR/keirekipro-gate-guard.json" ] || { echo "管理者の権限なしの uninstall で部品が消えた"; bad=1; }
    # 後片付けで消せるように、作った開発者の権限を戻す
    MSYS2_ARG_CONV_EXCL="*" icacls "$KP_GATE_LAUNCHER_DIR" /reset /T >/dev/null 2>&1 || bad=1
    [ "$bad" -eq 0 ]
}

t_uninstall_keeps_others() {
    setup_case uninstall_keeps || return 1
    mkdir -p "$MDIR" || return 1
    printf '{"other":true}\n' >"$MDIR/other.json"
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    run_install "$CLONE" uninstall
    expect_rc 0 "uninstall" || return 1
    [ ! -e "$MDIR/keirekipro-gate-guard.json" ] || { echo "管理者の設定のファイルが残った"; return 1; }
    [ ! -e "$LDIR" ] || { echo "keirekipro-gate-guard/ が残った"; return 1; }
    [ -f "$MDIR/other.json" ] || { echo "ほかの管理者の設定のファイルが消えた"; return 1; }
}

t_uninstall_twice() {
    setup_case uninstall_twice || return 1
    run_install "$CLONE" install
    expect_rc 0 "install" || return 1
    run_install "$CLONE" uninstall
    expect_rc 0 "1回目の uninstall" || return 1
    run_install "$CLONE" uninstall
    expect_rc 0 "2回目の uninstall" || return 1
    [ ! -e "$MDIR/keirekipro-gate-guard.json" ] && [ ! -e "$LDIR" ] && return 0
    echo "uninstall のあとに起動の部品が残った"
    return 1
}

run_test "install を2回動かしても clones.txt の同じ clone の行が1つである(要件2の4)" t_install_twice
run_test "2つの clone を登録でき、remove-clone で1つだけを消せる(要件2の4)" t_two_clones_remove_one
run_test "シェルの pwd が出す形のパスでも、clone を登録して消せる(要件2の4)" t_shell_path_form
run_test "置いた管理者の設定の目印が、置いたフォルダのパスに置き換わっている(要件2の4)" t_marker_replaced
run_test "雛形を作業ツリーではなく origin の main から読む(要件2の4)" t_template_from_origin_main
run_test "書き込めないときは、管理者の権限で動かすよう書いて終了コード1で終わる(要件2の4)" t_unwritable
run_test "Windows で install したあとは、管理者の権限なしで部品を書き換えられず、消せない(要件2の4)" t_windows_admin_only
run_test "origin の main に雛形が無いと、git fetch origin を案内して終了コード1で終わる(要件2の4)" t_no_template_on_origin
run_test "uninstall が、置いた2つだけを消し、managed-settings.d/ のほかの JSON を残す(要件2の4)" t_uninstall_keeps_others
run_test "uninstall を2回動かしても失敗しない(要件2の4)" t_uninstall_twice

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
