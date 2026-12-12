#!/bin/bash
# =====================================================================
# 起動の部品を、この PC の管理者の設定のフォルダに置くスクリプト
#
# 開発者は、各 PC で1回、clone のフォルダで管理者の権限で動かす。
#   Windows: Git Bash を管理者として実行して、bash .claude/scripts/gate-guard/install-launcher.sh install
#   macOS と Linux: sudo bash .claude/scripts/gate-guard/install-launcher.sh install
#
# サブコマンド:
#   install                   管理者の設定のフォルダに managed-settings.d/keirekipro-gate-guard.json と
#                             keirekipro-gate-guard/launch.sh を置き、今の場所の clone を clones.txt に足す。
#                             2つのファイルは、その clone の refs/remotes/origin/main から読み、作業ツリーからは読まない
#   add-clone <本体のフォルダ>    clones.txt に clone の行を足す
#   remove-clone <本体のフォルダ> clones.txt から clone の行を消す
#   uninstall                 managed-settings.d/keirekipro-gate-guard.json と keirekipro-gate-guard/ を消す
#
# どのサブコマンドも、何度動かしても同じ結果になる。clones.txt の同じ clone の行は1つに保つ。
# ほかの管理者の設定のファイルは書き換えない。
#
# 管理者の設定のフォルダ: Windows は C:/Program Files/ClaudeCode、macOS は /Library/Application Support/ClaudeCode、
# Linux は /etc/claude-code。テストのために、環境変数 KP_GATE_LAUNCHER_DIR で置き換えられる。
#
# 終了コード: 0 は成功、1 は失敗(書き込めない、origin の main に雛形が無い、引数の誤り)
# 前提: bash 3.2 以上と perl(JSON::PP)と git
# =====================================================================
set -u
umask 022

LAUNCH_PATH=".claude/scripts/gate-guard/launcher/launch.sh"
TEMPLATE_PATH=".claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json"
TEMPLATE_NAME="keirekipro-gate-guard.json"
PART_NAME="keirekipro-gate-guard"
MARKER="@@LAUNCHER_DIR@@"
TAB=$(printf '\t')

die() { # <理由>
    printf '%s\n' "$1" >&2
    exit 1
}

usage() {
    die "使い方: bash .claude/scripts/gate-guard/install-launcher.sh install | add-clone <本体のフォルダ> | remove-clone <本体のフォルダ> | uninstall"
}

# 書き込めないときの理由。管理者の権限で動かすよう書いて終わる
die_permission() { # <書けなかったもの>
    die "$1 に書き込めませんでした。管理者の権限で動かしてください。Windows では Git Bash を管理者として実行し、macOS と Linux では sudo を付けて動かします。"
}

# OS ごとの管理者の設定のフォルダを出す
default_admin_dir() {
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) printf '%s\n' "C:/Program Files/ClaudeCode" ;;
        Darwin) printf '%s\n' "/Library/Application Support/ClaudeCode" ;;
        *) printf '%s\n' "/etc/claude-code" ;;
    esac
}

ADMIN_DIR="${KP_GATE_LAUNCHER_DIR:-$(default_admin_dir)}"
ADMIN_DIR="${ADMIN_DIR//\\//}"
ADMIN_DIR="${ADMIN_DIR%/}"
[ -n "$ADMIN_DIR" ] || die "管理者の設定のフォルダが決まりません。"
PART_DIR="$ADMIN_DIR/$PART_NAME"
MANAGED_DIR="$ADMIN_DIR/managed-settings.d"
CLONES="$PART_DIR/clones.txt"

# <フォルダ> の clone の共通の git のフォルダと本体のフォルダを、タブで区切って出す。
# worktree のパスを渡しても、本体のフォルダ(git worktree list の最初の作業ツリー)を出す
clone_entry() { # <フォルダ>
    local dir="$1" common main
    common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
    main=$(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p') || return 1
    [ -n "$common" ] && [ -n "$main" ] || return 1
    printf '%s\t%s\n' "${common//\\//}" "${main//\\//}"
}

# clones.txt から、<共通の git のフォルダ> か <本体のフォルダ> の行を除いた行を出す。
# 区切りの \ と /、大文字と小文字の違いは同じに扱う
IFS= read -r -d '' FILTER <<'PERL' || true
use strict;
use warnings;
my ($file, @drop) = @ARGV;
my %drop = map { (norm($_) => 1) } grep { length } @drop;
# まだ無いときは空として扱う。あるのに読めないときは止める。空として扱うと、登録した行を消して書き直してしまう
exit 0 unless -e $file;
open my $fh, '<', $file or die "$file: $!\n";
while (my $line = <$fh>) {
    chomp $line;
    $line =~ s/\r\z//;
    next unless length $line;
    my ($common, $main) = split /\t/, $line, 2;
    next if $drop{ norm($common) };
    next if defined $main && $drop{ norm($main) };
    print "$line\n";
}
sub norm { my $p = shift; $p =~ tr{\\}{/}; $p =~ s{/+\z}{}; return lc $p }
PERL

# 標準入力の雛形の JSON の文字の値の目印 <目印> を <フォルダ> に置き換えて出す
IFS= read -r -d '' REPLACE <<'PERL' || true
use strict;
use warnings;
my ($marker, $dir) = @ARGV;
# 雛形は文字の値で読むので、引数も文字の値に直してから置き換える。直さないと、日本語を含むパスが2回 UTF-8 にされて化ける
utf8::decode($_) for $marker, $dir;
my $text = do { local $/; <STDIN> };
my $j = JSON::PP->new->utf8->decode($text);
my $walk;
$walk = sub {
    my $v = shift;
    if (ref $v eq 'HASH') { $v->{$_} = $walk->($v->{$_}) for keys %$v; return $v }
    if (ref $v eq 'ARRAY') { $_ = $walk->($_) for @$v; return $v }
    $v =~ s/\Q$marker\E/$dir/g if defined $v && !ref $v;
    return $v;
};
print JSON::PP->new->utf8->canonical->pretty->encode($walk->($j));
PERL

# <ファイル> を、同じフォルダの一時ファイルに書いてから置き換える。中身は標準入力から読む
write_file() { # <ファイル> <権限>
    local file="$1" mode="$2" tmp
    tmp="$file.tmp.$$"
    if ! cat >"$tmp" 2>/dev/null; then
        rm -f "$tmp" 2>/dev/null
        die_permission "$file"
    fi
    chmod "$mode" "$tmp" 2>/dev/null || { rm -f "$tmp"; die_permission "$file"; }
    mv -f "$tmp" "$file" 2>/dev/null || { rm -f "$tmp"; die_permission "$file"; }
}

# clones.txt を、<除く行> を除き <足す行> を足した中身にする
update_clones() { # <足す行 または 空> <除く共通の git のフォルダ> <除く本体のフォルダ>
    local add="$1" kept
    mkdir -p "$PART_DIR" 2>/dev/null || die_permission "$PART_DIR"
    kept=$(perl -e "$FILTER" "$CLONES" "$2" "$3") || die "clones.txt を読めませんでした: $CLONES"
    {
        [ -n "$kept" ] && printf '%s\n' "$kept"
        [ -n "$add" ] && printf '%s\n' "$add"
    } | write_file "$CLONES" 644 || exit 1
}

add_clone() { # <フォルダ>
    local entry common main
    entry=$(clone_entry "$1") || die "git の clone として読めませんでした: $1"
    common=${entry%%"$TAB"*}
    main=${entry#*"$TAB"}
    update_clones "$entry" "$common" "$main"
    printf 'clones.txt に登録しました: %s\n' "$main"
}

# Windows の Program Files の下のフォルダは、作った開発者に、管理者の権限なしでも書き込める権限が付く。
# この権限を外し、管理者と OS だけが書き込め、ほかの利用者は読むだけにする。
# S-1-5-32-544 は管理者のグループ、S-1-5-18 は OS、S-1-5-32-545 は利用者のグループである。
# macOS と Linux では、sudo で作ったフォルダに root だけが書き込めるので、何もしない。
# KP_GATE_LAUNCHER_DIR で別のフォルダに置くテストでは、KP_GATE_LAUNCHER_LOCK=1 のときだけ外す
lock_admin_dir() {
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) ;;
        *) return 0 ;;
    esac
    [ -z "${KP_GATE_LAUNCHER_DIR:-}" ] || [ "${KP_GATE_LAUNCHER_LOCK:-}" = 1 ] || return 0
    MSYS2_ARG_CONV_EXCL="*" icacls "$ADMIN_DIR" /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" \
        "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-545:(OI)(CI)RX" >/dev/null 2>&1 ||
        die "起動の部品は置きましたが、$ADMIN_DIR の権限を変えられなかったので、管理者の権限なしでも書き換えられる状態です。管理者の権限で、もう一度動かしてください。"
}

cmd_install() {
    local entry common dir template launch settings
    entry=$(clone_entry .) || die "今の場所が git の clone ではありません。clone のフォルダで動かしてください。"
    common=${entry%%"$TAB"*}
    # 2つのファイルは、作業ツリーではなく、手元の refs/remotes/origin/main から読む
    # Windows の Git Bash は「refs/remotes/origin/main:<パス>」の引数を、パスの並びとして書き換えてしまう。開発者のシェルには
    # Claude Code の会話と違ってこれを止める設定が無いので、ここで止める。スクリプト全体では止めない。
    # 全体で止めると、add-clone と remove-clone に渡された /c/... の形のパスを git が読めなくなる
    template=$(MSYS2_ARG_CONV_EXCL="*" git --git-dir="$common" show "refs/remotes/origin/main:$TEMPLATE_PATH" 2>/dev/null)
    launch=$(MSYS2_ARG_CONV_EXCL="*" git --git-dir="$common" show "refs/remotes/origin/main:$LAUNCH_PATH" 2>/dev/null)
    if [ -z "$template" ] || [ -z "$launch" ]; then
        die "手元の refs/remotes/origin/main に、$TEMPLATE_PATH か $LAUNCH_PATH がありません。git fetch origin を打って、手元の origin/main を新しくしてから、もう一度動かしてください。"
    fi

    mkdir -p "$PART_DIR" 2>/dev/null || die_permission "$PART_DIR"
    mkdir -p "$MANAGED_DIR" 2>/dev/null || die_permission "$MANAGED_DIR"
    # フックのコマンドに書くパス。Windows では Git Bash と Claude Code の両方が読めるドライブ文字の形にする
    dir=$(cd "$ADMIN_DIR" && { pwd -W 2>/dev/null || pwd; }) || die "管理者の設定のフォルダに移れませんでした: $ADMIN_DIR"
    case "$dir" in
        *'"'* | *'$'* | *'`'* | *\\*) die "管理者の設定のフォルダのパスに、フックのコマンドに書けない文字があります: $dir" ;;
    esac

    settings=$(printf '%s\n' "$template" | perl -MJSON::PP -e "$REPLACE" "$MARKER" "$dir" 2>/dev/null) ||
        die "origin の main の雛形を JSON として読めませんでした。git fetch origin を打って、手元の origin/main を新しくしてから、もう一度動かしてください。"
    printf '%s\n' "$launch" | write_file "$PART_DIR/launch.sh" 755 || exit 1
    printf '%s\n' "$settings" | write_file "$MANAGED_DIR/$TEMPLATE_NAME" 644 || exit 1

    add_clone .
    lock_admin_dir
    printf '起動の部品を置きました: %s と %s\n' "$MANAGED_DIR/$TEMPLATE_NAME" "$PART_DIR/launch.sh"
}

cmd_remove_clone() { # <フォルダ>
    local target="$1" entry common="" main
    # Git Bash の /c/... の形のパスは、clones.txt と同じ C:/... の形に直す。cygpath の無い OS ではそのまま使う
    target=$(cygpath -m -- "$target" 2>/dev/null) || target="$1"
    main="${target//\\//}"
    # フォルダが今も clone なら、共通の git のフォルダと本体のフォルダの両方で消す。無ければ渡された名前で消す
    if entry=$(clone_entry "$target"); then
        common=${entry%%"$TAB"*}
        main=${entry#*"$TAB"}
    fi
    [ -f "$CLONES" ] || { printf 'clones.txt がありません。消すものはありません。\n'; return 0; }
    update_clones "" "$common" "$main"
    printf 'clones.txt から消しました: %s\n' "$main"
}

cmd_uninstall() {
    if [ -e "$MANAGED_DIR/$TEMPLATE_NAME" ]; then
        rm -f "$MANAGED_DIR/$TEMPLATE_NAME" 2>/dev/null || die_permission "$MANAGED_DIR/$TEMPLATE_NAME"
        [ ! -e "$MANAGED_DIR/$TEMPLATE_NAME" ] || die_permission "$MANAGED_DIR/$TEMPLATE_NAME"
    fi
    if [ -e "$PART_DIR" ]; then
        rm -rf "$PART_DIR" 2>/dev/null
        [ ! -e "$PART_DIR" ] || die_permission "$PART_DIR"
    fi
    printf '起動の部品を消しました: %s と %s\n' "$MANAGED_DIR/$TEMPLATE_NAME" "$PART_DIR"
}

case "${1:-}" in
    install)
        [ $# -eq 1 ] || usage
        cmd_install
        ;;
    add-clone)
        if [ $# -ne 2 ] || [ -z "$2" ]; then usage; fi
        [ -f "$PART_DIR/launch.sh" ] || die "起動の部品が置かれていません。先に install を動かしてください。"
        add_clone "$2"
        ;;
    remove-clone)
        if [ $# -ne 2 ] || [ -z "$2" ]; then usage; fi
        cmd_remove_clone "$2"
        ;;
    uninstall)
        [ $# -eq 1 ] || usage
        cmd_uninstall
        ;;
    *) usage ;;
esac
