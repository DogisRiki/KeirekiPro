#!/bin/bash
# =====================================================================
# 外の作業フォルダのスクリプト
#
# 会話の設定とフックを変える作業を、会話の作業フォルダの外の worktree(外の作業フォルダ)で進める。
# 手順は .claude/skills/gate-work/SKILL.md にある。
#
# 呼び方: 会話の作業フォルダを今の場所にして、単独のコマンドとして呼ぶ。
#   bash .claude/scripts/gate-work/gate-work.sh <サブコマンド> [<引数>]...
#
# 会話の作業フォルダは、今の場所の git の最上位である。外の作業フォルダの場所は
# <会話の作業フォルダ>/.claude/worktrees/gate-work-<ブランチの名前の / を - に変えた文字>/ である。
#
# サブコマンド:
#   open [<ブランチ>]   外の作業フォルダを作り、その絶対のパスを出す。ブランチを省くと、会話の作業フォルダの
#                       今のブランチを使う。そのブランチを会話の作業フォルダで取り出しているときは、コミットしていない
#                       変更が無いことを確かめ、会話の作業フォルダを同じコミットの detached HEAD にしてから作る。
#                       すでに記録があり、外の作業フォルダがあるときは、何もせずにその場所を出す。
#                       外の作業フォルダがあるのに記録が無いか読めないときは、記録を書き直してその場所を出す
#   status [<ブランチ>] 記録の中身と、外の作業フォルダの git status --short を出す。記録と worktree の
#                       食い違いを示す。ブランチを省くと、この会話の作業フォルダから開いたものと、開いた会話の
#                       作業フォルダがもう使えないものと、読めない記録をすべて出す
#   close [<ブランチ>]  外の作業フォルダにコミットしていない変更が無いことを確かめ、git worktree remove で外し、
#                       記録を消す。会話の作業フォルダは detached HEAD のまま残す。別の会話の作業フォルダから開いたものは、
#                       その会話の作業フォルダと外の作業フォルダが両方とも使えるときだけ拒む
#
# 記録: <共通の git のフォルダ>/keirekipro-gate-work/<ブランチの名前の / を - に変えた文字>.json
#   {"branch": ..., "folder": <外の作業フォルダ>, "origin_folder": <会話の作業フォルダ>, "created_at": <ISO 8601>}
#   見張りのプログラム(.claude/scripts/gate-guard/guard.pl)が、この記録で外の作業フォルダを見分ける
#
# 終了コード: 0 は成功。失敗したときは、理由を「[gate-work]」で始まる文で標準エラーに書き、git の終了コードか1を返す
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.38 以上
# =====================================================================
set -u

PROG=".claude/scripts/gate-work/gate-work.sh"
REC_DIR_NAME="keirekipro-gate-work"
TAB=$(printf '\t')

die() { # <理由> [<終了コード>]
    printf '[gate-work] %s\n' "$1" >&2
    exit "${2:-1}"
}

usage() {
    die "使い方: bash $PROG open [<ブランチ>] | status [<ブランチ>] | close [<ブランチ>]"
}

# 記録を書く。引数: <記録のファイル> <ブランチ> <外の作業フォルダ> <会話の作業フォルダ> <作った時刻>。
# 同じフォルダの一時ファイルに書いてから置き換える。パスはバイトのまま書く
IFS= read -r -d '' WRITE_RECORD <<'PERL' || true
use strict;
use warnings;
use JSON::PP;
my ($file, $branch, $folder, $origin, $created) = @ARGV;
my $tmp = "$file.tmp.$$";
open my $fh, '>:raw', $tmp or die "$tmp: $!\n";
print {$fh} JSON::PP->new->canonical->pretty->encode(
    { branch => $branch, folder => $folder, origin_folder => $origin, created_at => $created });
close $fh or die "$tmp: $!\n";
rename $tmp, $file or do { unlink $tmp; die "$file: $!\n" };
PERL

# 記録のフォルダの記録を、1行に1つ出す。引数: <記録のフォルダ> <ok か bad>
#   ok: 読める記録を、<記録のファイル> <branch> <folder> <origin_folder> <created_at> をタブで区切って出す
#   bad: 読めない記録のファイルの場所を出す
# 4つの欄のどれかが無いか空の記録と、branch から作った名前がファイルの名前と違う記録は、読めない記録とする
IFS= read -r -d '' LIST_RECORDS <<'PERL' || true
use strict;
use warnings;
use JSON::PP;
my ($dir, $want) = @ARGV;
opendir my $dh, $dir or exit 0;
binmode STDOUT;
for my $name (sort readdir $dh) {
    next unless $name =~ /\.json\z/;
    my @v;
    if (open my $fh, '<:raw', "$dir/$name") {
        my $r = eval { JSON::PP->new->decode(do { local $/; <$fh> }) };
        @v = map { $r->{$_} } qw(branch folder origin_folder created_at) if ref $r eq 'HASH';
    }
    my $ok = @v && !grep { !defined $_ || ref $_ || $_ eq '' || /[\t\n]/ } @v;
    if ($ok) {
        (my $key = $v[0]) =~ s{/}{-}g;
        $ok = 0 unless $name eq "$key.json";
    }
    if ($want eq 'ok') {
        print join("\t", "$dir/$name", @v), "\n" if $ok;
    } else {
        print "$dir/$name\n" unless $ok;
    }
}
PERL

# 会話の作業フォルダ(今の場所の git の最上位)と、記録のフォルダを決め、git に登録された worktree の一覧を読む
init_context() {
    WORK_FOLDER=$(git rev-parse --show-toplevel 2>/dev/null) ||
        die "今の場所は git の作業フォルダではありません。会話の作業フォルダを今の場所にして呼んでください。"
    case "$WORK_FOLDER" in
        */.claude/worktrees/gate-work-*)
            die "今の場所は外の作業フォルダです。会話の作業フォルダを今の場所にして呼んでください。"
            ;;
    esac
    local common
    common=$(git -C "$WORK_FOLDER" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) ||
        die "共通の git のフォルダを決められません。"
    REC_DIR="$common/$REC_DIR_NAME"
    WORKTREES=$(git -C "$WORK_FOLDER" worktree list --porcelain 2>&1) ||
        die "git に登録された worktree の一覧を読めませんでした: $WORKTREES"
}

# ブランチの名前から、記録の名前と外の作業フォルダの名前に使う文字を作る
branch_key() { # <ブランチ>
    printf '%s\n' "${1//\//-}"
}

check_branch_name() { # <ブランチ>
    case "$1" in
        -* | "") die "ブランチの名前として使えません: $1" ;;
    esac
    git check-ref-format "refs/heads/$1" 2>/dev/null || die "ブランチの名前として使えません: $1"
}

# ---------------------------------------------------------------------
# 記録と、git の登録と、実際のフォルダを照らす
#
# 外の作業フォルダの今の状態は、次の4つで決まる。どれが欠けても、open か close で抜けられるようにする。
#   記録 / git の登録 / 外の作業フォルダのフォルダ / 記録を作った会話の作業フォルダが今も使えるか

# <フォルダ> が、この clone の git に登録された worktree か
is_registered() { # <フォルダ>
    printf '%s\n' "$WORKTREES" | grep -qxF "worktree $1"
}

# worktree の今の様子を出す。外の作業フォルダにも、記録を作った会話の作業フォルダにも使う。
#   present: git に登録され、フォルダが worktree として使える
#   missing: git に登録されたまま、フォルダが git を通さずに消えた
#   broken: git に登録されたまま、フォルダは残っているが、中の .git が消えたか壊れて worktree として使えない。
#           .git が無いフォルダで git を動かすと、git は上のフォルダをたどって会話の作業フォルダを操作する
#   unregistered: git に登録されていない
folder_state() { # <フォルダ>
    if ! is_registered "$1"; then
        echo unregistered
    elif [ ! -e "$1" ]; then
        echo missing
    elif [ "$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" = "$1" ]; then
        echo present
    else
        echo broken
    fi
}

list_records() { # <ok か bad>
    perl -e "$LIST_RECORDS" "$REC_DIR" "$1"
}

# 記録を書く。書けなければ理由を標準出力に出して失敗する
write_record() { # <記録のファイル> <ブランチ> <外の作業フォルダ>
    mkdir -p "$REC_DIR" 2>/dev/null || {
        echo "フォルダ $REC_DIR を作れない"
        return 1
    }
    perl -e "$WRITE_RECORD" "$1" "$2" "$3" "$WORK_FOLDER" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" 2>&1
}

# git に登録された外の作業フォルダを、1行に1つ、<ブランチ> <外の作業フォルダ> <会話の作業フォルダ> をタブで区切って出す。
# 外の作業フォルダは、場所の名前が、取り出しているブランチの名前から作った名前と合うものだけである
list_gate_worktrees() {
    local line p="" b
    while IFS= read -r line; do
        case "$line" in
            "worktree "*) p="${line#worktree }" ;;
            "branch refs/heads/"*)
                b="${line#branch refs/heads/}"
                case "$p" in
                    */.claude/worktrees/"gate-work-${b//\//-}")
                        printf '%s\t%s\t%s\n' "$b" "$p" "${p%/.claude/worktrees/gate-work-*}"
                        ;;
                esac
                ;;
        esac
    done <<EOF
$WORKTREES
EOF
}

# ブランチの外の作業フォルダを、記録と git の登録から探す。die が効くように、$( ) の外で呼ぶ。
# 決める変数:
#   F_KIND: record(読める記録がある) / norecord(読める記録が無く、git の登録だけがある) /
#           unreadable(読めない記録のファイルだけがある) / none(何も無い)
#   F_FILE(記録のファイル) F_FOLDER(外の作業フォルダ) F_ORIGIN(会話の作業フォルダ) F_CREATED(作った時刻)
find_record() { # <ブランチ>
    local file b f o c
    check_branch_name "$1"
    F_KIND=none
    F_FILE="$REC_DIR/$(branch_key "$1").json"
    F_FOLDER=""
    F_ORIGIN=""
    F_CREATED=""
    while IFS="$TAB" read -r file b f o c; do
        [ "$file" = "$F_FILE" ] || continue
        [ "$b" = "$1" ] ||
            die "ブランチ $b の記録が、同じ記録の名前 ${F_FILE##*/} を使っています。先に bash $PROG close $b で片付けてください。"
        F_KIND=record
        F_FOLDER="$f"
        F_ORIGIN="$o"
        F_CREATED="$c"
    done <<EOF
$(list_records ok)
EOF
    if [ "$F_KIND" = record ] && is_registered "$F_FOLDER"; then
        return 0
    fi
    while IFS="$TAB" read -r b f o; do
        [ "$b" = "$1" ] || continue
        F_KIND=norecord
        F_FOLDER="$f"
        F_ORIGIN="$o"
        F_CREATED=""
        return 0
    done <<EOF
$(list_gate_worktrees)
EOF
    if [ "$F_KIND" = none ] && [ -e "$F_FILE" ]; then
        F_KIND=unreadable
    fi
    return 0
}

# 外の作業フォルダのあるブランチを、1行に1つ出す。
#   own: この会話の作業フォルダから開いたもの
#   status: own に、開いた会話の作業フォルダがもう使えないものを加えたもの
list_branches() { # <own か status>
    local file b o seen=" "
    while IFS="$TAB" read -r file b _ o _; do
        [ -n "$file" ] || continue
        seen="$seen$b "
        if is_listed_origin "$o" "$1"; then printf '%s\n' "$b"; fi
    done <<EOF
$(list_records ok)
EOF
    while IFS="$TAB" read -r b _ o; do
        [ -n "$b" ] || continue
        case "$seen" in *" $b "*) continue ;; esac
        if is_listed_origin "$o" "$1"; then printf '%s\n' "$b"; fi
    done <<EOF
$(list_gate_worktrees)
EOF
}

is_listed_origin() { # <会話の作業フォルダ> <own か status>
    [ "$1" = "$WORK_FOLDER" ] && return 0
    [ "$2" = status ] && [ "$(folder_state "$1")" != present ]
}

# ---------------------------------------------------------------------
# open

cmd_open() {
    [ $# -le 1 ] || usage
    local branch="${1:-}" cur folder err rc changes restore=""
    cur=$(git -C "$WORK_FOLDER" symbolic-ref -q --short HEAD) || cur=""
    if [ -z "$branch" ] && [ -z "$cur" ]; then
        # 2回目の open: 会話の作業フォルダは1回目の open で detached HEAD になっているので、
        # この会話の作業フォルダから開いた外の作業フォルダが1つだけなら、そのブランチを使う
        branch=$(list_branches own)
        [ "$(printf '%s' "$branch" | grep -c '')" = 1 ] ||
            die "会話の作業フォルダがブランチを取り出していません。open に取り出すブランチを渡してください。"
    fi
    [ -n "$branch" ] || branch="$cur"
    find_record "$branch"
    folder="$WORK_FOLDER/.claude/worktrees/gate-work-$(branch_key "$branch")"

    if [ "$F_KIND" = record ] || [ "$F_KIND" = norecord ]; then
        case "$(folder_state "$F_FOLDER")" in
            present)
                if [ "$F_FOLDER" != "$folder" ]; then
                    if [ "$(folder_state "$F_ORIGIN")" = present ]; then
                        die "ブランチ $branch は、別の会話の作業フォルダ $F_ORIGIN から開いた外の作業フォルダ $F_FOLDER で取り出されています。"
                    fi
                    die "ブランチ $branch は外の作業フォルダ $F_FOLDER で取り出されていますが、それを開いた会話の作業フォルダ $F_ORIGIN はもう使えません。bash $PROG close $branch で片付けてから open を呼んでください。"
                fi
                if [ "$F_KIND" = norecord ]; then
                    err=$(write_record "$F_FILE" "$branch" "$folder") ||
                        die "外の作業フォルダ $folder はありますが、記録 $F_FILE を書けませんでした: $err"
                fi
                printf '%s\n' "$folder"
                exit 0
                ;;
            missing)
                die "外の作業フォルダ $F_FOLDER のフォルダが消え、git の登録だけが残っています。bash $PROG close $branch で片付けてから open を呼んでください。"
                ;;
            broken)
                die "外の作業フォルダ $F_FOLDER は、中の .git が消えたか壊れていて、worktree として使えません。bash $PROG close $branch で片付けてから open を呼んでください。"
                ;;
        esac
    fi
    # ここに来るのは、外の作業フォルダが git に登録されていないときだけである。残っている記録は、下で書き直す

    if [ "$branch" = "$cur" ]; then
        changes=$(git -C "$WORK_FOLDER" status --porcelain 2>&1) ||
            die "会話の作業フォルダの変更を調べられませんでした: $changes"
        [ -z "$changes" ] ||
            die "会話の作業フォルダにコミットしていない変更があります。コミットしてから open を呼んでください。
$changes"
        err=$(git -C "$WORK_FOLDER" switch -q --detach HEAD 2>&1) || {
            rc=$?
            die "会話の作業フォルダを detached HEAD にできませんでした: $err" "$rc"
        }
        restore="$branch"
    fi

    mkdir -p "$WORK_FOLDER/.claude/worktrees" 2>/dev/null &&
        err=$(git -C "$WORK_FOLDER" worktree add -q "$folder" "$branch" 2>&1)
    rc=$?
    if [ "$rc" != 0 ]; then
        restore_branch "$restore"
        die "外の作業フォルダ $folder を作れませんでした: ${err:-フォルダ $WORK_FOLDER/.claude/worktrees を作れない}" "$rc"
    fi

    err=$(write_record "$F_FILE" "$branch" "$folder") || {
        if changes=$(git -C "$WORK_FOLDER" worktree remove --force "$folder" 2>&1); then
            restore_branch "$restore"
            die "外の作業フォルダの記録 $F_FILE を書けませんでした: $err"
        fi
        # 外の作業フォルダがブランチを取り出したままなので、会話の作業フォルダをもとのブランチに戻せない
        die "外の作業フォルダの記録 $F_FILE を書けず($err)、作った外の作業フォルダ $folder も外せませんでした($changes)。原因を直して、もう一度 bash $PROG open $branch を呼んでください。"
    }
    printf '%s\n' "$folder"
}

# open が途中で失敗したときに、会話の作業フォルダをもとのブランチに戻す
restore_branch() { # <ブランチ。空なら何もしない>
    [ -n "$1" ] || return 0
    git -C "$WORK_FOLDER" switch -q "$1" >/dev/null 2>&1 ||
        printf '[gate-work] 会話の作業フォルダをブランチ %s に戻せませんでした。git switch %s で戻してください。\n' "$1" "$1" >&2
}

# ---------------------------------------------------------------------
# status

cmd_status() {
    [ $# -le 1 ] || usage
    local branches b file key shown=0 status_rc=0
    if [ -n "${1:-}" ]; then
        show_status "$1"
        return
    fi
    branches=$(list_branches status)
    while IFS= read -r b; do
        [ -n "$b" ] || continue
        show_status "$b" || status_rc=1
        shown=1
    done <<EOF
$branches
EOF
    # 上で出さなかった、読めない記録のファイル
    while IFS= read -r file; do
        [ -n "$file" ] || continue
        key="${file##*/}"
        key="${key%.json}"
        printf '%s\n' "$branches" | tr / - | grep -qxF -- "$key" && continue
        echo "食い違い: 記録 $file を読めません。bash $PROG status <ブランチ> で確かめて、bash $PROG close <ブランチ> で片付けてください。ブランチは、名前の / を - に変えると $key になるものです。"
        echo
        shown=1
    done <<EOF
$(list_records bad)
EOF
    [ "$shown" = 1 ] || echo "この会話の作業フォルダから開いた外の作業フォルダの記録はありません。"
    return "$status_rc"
}

# ブランチ1つの、記録の中身と、外の作業フォルダの変更と、食い違いを出す
show_status() { # <ブランチ>
    local b="$1" changes rc=0
    find_record "$b"
    case "$F_KIND" in
        none) die "ブランチ $b の外の作業フォルダの記録がありません。" ;;
        unreadable)
            echo "ブランチ: $b"
            echo "食い違い: 記録 $F_FILE を読めません。外の作業フォルダは git に登録されていません。bash $PROG close $b で記録を片付けてください。"
            echo
            return 0
            ;;
    esac
    echo "ブランチ: $b"
    echo "外の作業フォルダ: $F_FOLDER"
    echo "会話の作業フォルダ: $F_ORIGIN"
    if [ "$F_KIND" = record ]; then
        echo "作った時刻: $F_CREATED"
        echo "記録: $F_FILE"
    fi
    case "$(folder_state "$F_FOLDER")" in
        present)
            if changes=$(git -C "$F_FOLDER" status --short 2>&1); then
                echo "外の作業フォルダの変更(git status --short):"
                [ -z "$changes" ] || printf '%s\n' "$changes"
            else
                printf '[gate-work] 外の作業フォルダ %s の変更を調べられませんでした: %s\n' "$F_FOLDER" "$changes" >&2
                rc=1
            fi
            if [ "$F_ORIGIN" != "$WORK_FOLDER" ] && [ "$(folder_state "$F_ORIGIN")" != present ]; then
                echo "食い違い: 外の作業フォルダを開いた会話の作業フォルダが、もう使えません。bash $PROG close $b で片付けてください。"
            elif [ "$F_KIND" = norecord ]; then
                echo "食い違い: 外の作業フォルダの記録 $F_FILE が、無いか読めません。会話の作業フォルダ $F_ORIGIN から bash $PROG open $b を呼んで、記録を書き直してください。"
            fi
            ;;
        missing)
            echo "食い違い: 外の作業フォルダのフォルダが消え、git の登録だけが残っています。bash $PROG close $b で片付けてください。"
            ;;
        broken)
            echo "食い違い: 外の作業フォルダは、中の .git が消えたか壊れていて、worktree として使えません。bash $PROG close $b で片付けてください。"
            ;;
        *)
            echo "食い違い: 記録の外の作業フォルダが、git に登録された worktree にありません。bash $PROG close $b で記録を片付けてください。"
            ;;
    esac
    echo
    return "$rc"
}

# ---------------------------------------------------------------------
# close

cmd_close() {
    [ $# -le 1 ] || usage
    local b="${1:-}" n changes err rc state
    if [ -z "$b" ]; then
        b=$(list_branches own)
        n=$(printf '%s' "$b" | grep -c '')
        [ "$n" != 0 ] ||
            die "この会話の作業フォルダから開いた外の作業フォルダの記録がありません。bash $PROG status で、ほかに片付けるものがあるかを確かめてください。"
        [ "$n" = 1 ] ||
            die "この会話の作業フォルダから開いた外の作業フォルダが複数あります。close に片付けるブランチを渡してください。
$b"
    fi
    find_record "$b"
    case "$F_KIND" in
        none) die "ブランチ $b の外の作業フォルダの記録がありません。" ;;
        unreadable)
            remove_record
            echo "読めない記録 $F_FILE だけを消しました。外の作業フォルダは git に登録されていません。"
            return 0
            ;;
    esac

    state=$(folder_state "$F_FOLDER")
    # 別の会話が今も使っている外の作業フォルダは外さない。使えない外の作業フォルダと、開いた会話の作業フォルダが
    # もう使えない外の作業フォルダは、どの会話の作業フォルダからでも片付ける
    if [ "$state" = present ] && [ "$F_ORIGIN" != "$WORK_FOLDER" ] && [ "$(folder_state "$F_ORIGIN")" = present ]; then
        die "ブランチ $b の外の作業フォルダは、別の会話の作業フォルダ $F_ORIGIN から開いたものです。その会話の作業フォルダから close を呼んでください。"
    fi
    if [ "$state" = broken ]; then
        # コミットしていない変更があったかを git で調べられないので、ファイルが残っていれば消さずに止まる
        [ -z "$(ls -A "$F_FOLDER" 2>/dev/null)" ] ||
            die "外の作業フォルダ $F_FOLDER は、中の .git が消えたか壊れていて、コミットしていない変更を調べられません。残っているファイルを確かめて、要るものを別の場所に写し、フォルダ $F_FOLDER を消してから close を呼んでください。"
        err=$(rmdir "$F_FOLDER" 2>&1) || die "空の外の作業フォルダ $F_FOLDER を消せませんでした: $err"
        state=missing
    fi
    case "$state" in
        present)
            changes=$(git -C "$F_FOLDER" status --porcelain 2>&1) || die "外の作業フォルダの変更を調べられませんでした: $changes"
            [ -z "$changes" ] ||
                die "外の作業フォルダ $F_FOLDER にコミットしていない変更があります。コミットするか取り消してから close を呼んでください。
$changes"
            err=$(git -C "$WORK_FOLDER" worktree remove "$F_FOLDER" 2>&1) || {
                rc=$?
                die "外の作業フォルダ $F_FOLDER を外せませんでした: $err" "$rc"
            }
            ;;
        missing)
            # フォルダは消えているので、作業ツリーの変更は調べられない。git の登録だけを外す
            err=$(git -C "$WORK_FOLDER" worktree remove "$F_FOLDER" 2>&1) || {
                rc=$?
                die "フォルダの消えた外の作業フォルダ $F_FOLDER の git の登録を外せませんでした: $err" "$rc"
            }
            ;;
    esac
    remove_record
    if [ "$state" = unregistered ]; then
        echo "外の作業フォルダ $F_FOLDER は git に登録されていないので、記録だけを消しました。"
        [ ! -e "$F_FOLDER" ] || echo "フォルダ $F_FOLDER は残っています。中を確かめてから消してください。"
        return 0
    fi
    echo "外の作業フォルダ $F_FOLDER を外し、記録を消しました。"
    if [ "$F_ORIGIN" = "$WORK_FOLDER" ] && ! git -C "$WORK_FOLDER" symbolic-ref -q HEAD >/dev/null; then
        echo "会話の作業フォルダは detached HEAD のままです。"
    fi
}

# find_record が見つけた記録のファイルを消す。無ければ何もしない
remove_record() {
    rm -f "$F_FILE" 2>/dev/null || die "外の作業フォルダの記録 $F_FILE を消せませんでした。"
}

# ---------------------------------------------------------------------

[ $# -ge 1 ] || usage
init_context
sub="$1"
shift
case "$sub" in
    open) cmd_open "$@" ;;
    status) cmd_status "$@" ;;
    close) cmd_close "$@" ;;
    *) usage ;;
esac
