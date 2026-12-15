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
#   takeover <ブランチ> 外の作業フォルダを、今の会話の作業フォルダのものにして、その絶対のパスを出す。
#                       別の会話の作業フォルダから開いたものは、コミットしていない変更ごと
#                       git worktree move で今の会話の作業フォルダの下に移し、記録を書き直す。
#                       今の会話の作業フォルダは、open と同じく detached HEAD にする。ほかのブランチを取り出したままだと、
#                       引き継いだ作業の集計が、そのブランチの作業として数えられるためである。
#                       そのため、今の会話の作業フォルダにコミットしていない変更があるときは拒む。
#                       今の会話の作業フォルダに、別のブランチの外の作業フォルダがあるときも拒む。2つになると、
#                       下の git などのサブコマンドがどれで動くかを決められず、どちらの作業も止まるためである。
#                       開いた会話が作業をやめたことは確かめないので、呼ぶ側(/start)が所有者に尋ねてから呼ぶ
#   status [<ブランチ>] 記録の中身と、外の作業フォルダの git status --short を出す。記録と worktree の
#                       食い違いを示す。ブランチを省くと、この会話の作業フォルダから開いたものと、開いた会話の
#                       作業フォルダがもう使えないものと、読めない記録をすべて出す
#   close [<ブランチ>]  外の作業フォルダにコミットしていない変更が無いことを確かめ、git worktree remove で外し、
#                       記録を消す。会話の作業フォルダは detached HEAD のまま残す。別の会話の作業フォルダから開いたものは、
#                       その会話の作業フォルダと外の作業フォルダが両方とも使えるときだけ拒む
#
# 次のサブコマンドは、この会話の作業フォルダから開いた外の作業フォルダの中で動く。外の作業フォルダが無いか、
# 2つ以上あるか、使えないときは拒む。
#   git <サブコマンド> [<引数>]...
#                       status diff log show add rev-parse ls-files merge-base fetch merge だけを動かす。
#                       merge は origin/main と origin/<外の作業フォルダのブランチ> だけを、fetch は origin だけを受け付ける。
#                       出力をファイルに書く指定と、fetch の ref の書き先の指定は拒む
#   commit -F <ファイル> コミットする。main と、ブランチを取り出していないときは拒む
#   push                origin の同じ名前のブランチに push する。強制の push はしない。拒むときは commit と同じ。
#                       push の前に .claude/scripts/vuln-review/vuln-review.sh check-push <ブランチ> を呼び、
#                       終了コードが0でなければ push せずに、その終了コードを返す
#   run <スクリプト> [<引数>]...
#                       今の場所を外の作業フォルダにして、外の作業フォルダの中の .sh のスクリプトを動かす
#   引数の無い shellcheck verify-all と同じ shellcheck のコマンドを動かす
#   container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>
#                       外の作業フォルダを読むだけの形で /w につないだコンテナで、コマンドを動かす
#
# 記録: <共通の git のフォルダ>/keirekipro-gate-work/<ブランチの名前の / を - に変えた文字>.json
#   {"branch": ..., "folder": <外の作業フォルダ>, "origin_folder": <会話の作業フォルダ>, "created_at": <ISO 8601>}
#   見張りのプログラム(.claude/scripts/gate-guard/guard.pl)が、この記録で外の作業フォルダを見分ける
# 履歴: 同じフォルダの history.jsonl。記録を書くたびに {"branch", "origin_folder", "created_at"} を1行足す。
#   close は記録を消し、takeover は記録を書き換えるので、あとから会話の作業フォルダの作業をブランチに結び付けるために残す。
#   作業の集計(.claude/scripts/usage/extract.pl)が読む
#
# 終了コード: 0 は成功。失敗したときは、理由を「[gate-work]」で始まる文で標準エラーに書き、動かした git と
# スクリプトと docker の終了コードか、1を返す
# 前提: bash 3.2 以上と perl(JSON::PP)と git 2.38 以上
# =====================================================================
set -u

PROG=".claude/scripts/gate-work/gate-work.sh"
REC_DIR_NAME="keirekipro-gate-work"
# push の前に呼ぶ、脆弱性の審査の記録を調べるスクリプト。このスクリプトと同じ作業フォルダのものを使う。
# 呼ぶ側は相対のパスでこのスクリプトを呼ぶので、今の場所が変わる前に絶対のパスにする。
# フォルダが無ければ、呼んだときに失敗し、push しない
VR_SCRIPT="$(cd "$(dirname "$0")/../vuln-review" 2>/dev/null && pwd)/vuln-review.sh"
TAB=$(printf '\t')

die() { # <理由> [<終了コード>]
    printf '[gate-work] %s\n' "$1" >&2
    exit "${2:-1}"
}

usage() {
    die "使い方: bash $PROG <サブコマンド>
  open [<ブランチ>] | takeover <ブランチ> | status [<ブランチ>] | close [<ブランチ>]
  git <status|diff|log|show|add|rev-parse|ls-files|merge-base|fetch|merge> [<引数>]...
  commit -F <メッセージのファイル> | push
  run <外の作業フォルダからの .sh の相対のパス> [<引数>]... | shellcheck
  container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>"
}

# 記録を書き、履歴に1行足す。引数: <記録のファイル> <ブランチ> <外の作業フォルダ> <会話の作業フォルダ> <作った時刻>。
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
# 集計だけが使うので、書けなくても外の作業フォルダの作業は止めない
(my $hist = $file) =~ s{[^/]+\z}{history.jsonl};
if (open my $hh, '>>:raw', $hist) {
    print {$hh} JSON::PP->new->canonical->encode({ branch => $branch, origin_folder => $origin, created_at => $created }), "\n";
    close $hh;
}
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
        -* | "" | HEAD) die "ブランチの名前として使えません: $1" ;;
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

# この会話の作業フォルダに、別のブランチの外の作業フォルダがあれば拒む
reject_other_outside() { # <ブランチ>
    local others
    others=$(list_branches own | grep -vxF -- "$1")
    [ -z "$others" ] ||
        die "この会話の作業フォルダには、別のブランチの外の作業フォルダがあります。2つになるとどちらの作業も進められなくなるので、何もしていません。そのブランチの PR が main に入っていれば bash $PROG close <そのブランチ> で片付けてから、入っていなければ別の会話の作業フォルダから呼んでください。
$others"
}

# 会話の作業フォルダを、同じコミットの detached HEAD にする。ブランチを取り出していないときは何もしない。
# 決める変数: RESTORE(もとのブランチ。何もしなかったときは空)
detach_work_folder() { # <サブコマンド>
    local cur changes err rc
    RESTORE=""
    cur=$(git -C "$WORK_FOLDER" symbolic-ref -q --short HEAD) || return 0
    changes=$(git -C "$WORK_FOLDER" status --porcelain 2>&1) ||
        die "会話の作業フォルダの変更を調べられませんでした: $changes"
    [ -z "$changes" ] ||
        die "会話の作業フォルダにコミットしていない変更があります。コミットしてから $1 を呼んでください。
$changes"
    err=$(git -C "$WORK_FOLDER" switch -q --detach HEAD 2>&1) || {
        rc=$?
        die "会話の作業フォルダを detached HEAD にできませんでした: $err" "$rc"
    }
    RESTORE="$cur"
}

# detach_work_folder のあとで失敗したときに、会話の作業フォルダをもとのブランチに戻す
restore_branch() {
    [ -n "$RESTORE" ] || return 0
    git -C "$WORK_FOLDER" switch -q "$RESTORE" >/dev/null 2>&1 ||
        printf '[gate-work] 会話の作業フォルダをブランチ %s に戻せませんでした。git switch %s で戻してください。\n' "$RESTORE" "$RESTORE" >&2
}

# ---------------------------------------------------------------------
# open

cmd_open() {
    [ $# -le 1 ] || usage
    local branch="${1:-}" cur folder err rc changes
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

    # git worktree add は、タグやコミットの名前も受け付けて、ブランチを取り出さない worktree を作る
    git -C "$WORK_FOLDER" show-ref --verify --quiet "refs/heads/$branch" ||
        git -C "$WORK_FOLDER" show-ref --verify --quiet "refs/remotes/origin/$branch" ||
        die "ブランチ $branch が、手元にも origin にもありません。origin に新しくできたブランチなら、git fetch origin のあとで open を呼んでください。"

    RESTORE=""
    [ "$branch" != "$cur" ] || detach_work_folder open

    mkdir -p "$WORK_FOLDER/.claude/worktrees" 2>/dev/null &&
        err=$(git -C "$WORK_FOLDER" worktree add -q "$folder" "$branch" 2>&1)
    rc=$?
    if [ "$rc" != 0 ]; then
        restore_branch
        die "外の作業フォルダ $folder を作れませんでした: ${err:-フォルダ $WORK_FOLDER/.claude/worktrees を作れない}" "$rc"
    fi

    err=$(write_record "$F_FILE" "$branch" "$folder") || {
        if changes=$(git -C "$WORK_FOLDER" worktree remove --force "$folder" 2>&1); then
            restore_branch
            die "外の作業フォルダの記録 $F_FILE を書けませんでした: $err"
        fi
        # 外の作業フォルダがブランチを取り出したままなので、会話の作業フォルダをもとのブランチに戻せない
        die "外の作業フォルダの記録 $F_FILE を書けず($err)、作った外の作業フォルダ $folder も外せませんでした($changes)。原因を直して、もう一度 bash $PROG open $branch を呼んでください。"
    }
    printf '%s\n' "$folder"
}

# ---------------------------------------------------------------------
# takeover

cmd_takeover() {
    [ $# = 1 ] || usage
    local branch="$1" folder err rc back
    find_record "$branch"
    folder="$WORK_FOLDER/.claude/worktrees/gate-work-$(branch_key "$branch")"
    case "$F_KIND" in
        record | norecord) ;;
        *) die "ブランチ $branch の外の作業フォルダがありません。" ;;
    esac
    [ "$(folder_state "$F_FOLDER")" = present ] ||
        die "外の作業フォルダ $F_FOLDER は、消えたか壊れていて使えません。bash $PROG status $branch で確かめて、bash $PROG close $branch で片付けてください。"
    # 見張りのプログラムは、<会話の作業フォルダ>/.claude/worktrees/gate-work-<ブランチ> だけを外の作業フォルダと認める
    [ "$F_FOLDER" = "$F_ORIGIN/.claude/worktrees/gate-work-$(branch_key "$branch")" ] ||
        die "記録 $F_FILE の外の作業フォルダ $F_FOLDER が、会話の作業フォルダ $F_ORIGIN の .claude/worktrees/ の下にありません。"

    if [ "$F_FOLDER" = "$folder" ]; then
        detach_work_folder takeover
        if [ "$F_KIND" = norecord ]; then
            err=$(write_record "$F_FILE" "$branch" "$folder") || {
                restore_branch
                die "外の作業フォルダの記録 $F_FILE を書けませんでした: $err"
            }
        fi
        printf '%s\n' "$folder"
        return 0
    fi

    reject_other_outside "$branch"
    # 移す先にフォルダがあると、git worktree move はその中に移す
    [ ! -e "$folder" ] ||
        die "移す先のフォルダ $folder がすでにあります。中を確かめて、要るものを別の場所に写し、フォルダを消してから takeover を呼んでください。"
    mkdir -p "$WORK_FOLDER/.claude/worktrees" 2>/dev/null ||
        die "フォルダ $WORK_FOLDER/.claude/worktrees を作れませんでした。"
    detach_work_folder takeover
    err=$(git -C "$WORK_FOLDER" worktree move "$F_FOLDER" "$folder" 2>&1) || {
        rc=$?
        restore_branch
        die "外の作業フォルダ $F_FOLDER を $folder に移せませんでした: $err" "$rc"
    }
    err=$(write_record "$F_FILE" "$branch" "$folder") || {
        restore_branch
        back=$(git -C "$WORK_FOLDER" worktree move "$folder" "$F_FOLDER" 2>&1) ||
            die "外の作業フォルダの記録 $F_FILE を書けず($err)、外の作業フォルダを $folder から $F_FOLDER に戻すこともできませんでした($back)。原因を直して、もう一度 bash $PROG takeover $branch を呼んでください。"
        die "外の作業フォルダの記録 $F_FILE を書けなかったので、外の作業フォルダを $F_FOLDER に戻しました: $err"
    }
    printf '%s\n' "$folder"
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
# 外の作業フォルダで git とテストとコンテナを動かす
#
# 見張りのプログラムは、このスクリプトの呼び出しを引数を見ずに通す。そのため、次の処理は、会話の作業フォルダの
# ファイルと origin/main の ref を書き換えられる引数を、自分で拒む。知っている形だけを通し、ほかは拒む

# この会話の作業フォルダから開いた外の作業フォルダを1つ決め、使えることを確かめる。決める変数: OUTSIDE
select_outside() {
    local b n
    b=$(list_branches own)
    n=$(printf '%s' "$b" | grep -c '')
    [ "$n" != 0 ] ||
        die "この会話の作業フォルダから開いた外の作業フォルダがありません。先に bash $PROG open を呼んでください。"
    [ "$n" = 1 ] ||
        die "この会話の作業フォルダから開いた外の作業フォルダが複数あり、どれで動かすかを決められません。使わないものを bash $PROG close <ブランチ> で片付けてください。
$b"
    find_record "$b"
    case "$(folder_state "$F_FOLDER")" in
        present) ;;
        *) die "ブランチ $b の外の作業フォルダ $F_FOLDER は使えません。bash $PROG close $b で片付けてから open を呼んでください。" ;;
    esac
    # 記録が無いと、見張りのプログラムが外の作業フォルダと認めず、外の作業フォルダの編集を止める
    [ "$F_KIND" = record ] ||
        die "外の作業フォルダ $F_FOLDER の記録が、無いか読めません。bash $PROG open $b を呼んで、記録を書き直してください。"
    OUTSIDE="$F_FOLDER"
}

# 外の作業フォルダのブランチを決める。main と、ブランチを取り出していないときは拒む。決める変数: OUTSIDE_BRANCH
require_feature_branch() { # <サブコマンド>
    OUTSIDE_BRANCH=$(git -C "$OUTSIDE" symbolic-ref -q --short HEAD) ||
        die "外の作業フォルダ $OUTSIDE がブランチを取り出していないので、$1 を動かせません。"
    [ "$OUTSIDE_BRANCH" != main ] || die "外の作業フォルダのブランチが main なので、$1 を動かせません。"
}

# 動かしたコマンドの終了コードをそのまま返す。0でなければ理由を書く
finish() { # <終了コード> <動かしたもの>
    [ "$1" = 0 ] || die "$2 が終了コード $1 で終わりました。" "$1"
}

cmd_git() {
    [ $# -ge 1 ] || usage
    local sub="$1" a
    shift
    select_outside
    case "$sub" in
        status | diff | log | show | add | rev-parse | ls-files | merge-base)
            # diff と log と show の --output は、外の作業フォルダの外のファイルも書ける。git は縮めた書き方も受け付ける。
            # git は -- をほかの指定の値として読むことがあるので、-- のあとも調べる
            for a in "$@"; do
                case "$a" in
                    --ou*) die "git $sub の出力をファイルに書く指定は使えません: $a" ;;
                esac
            done
            ;;
        fetch) check_fetch_args "$@" ;;
        merge) check_merge_args "$@" ;;
        *) die "git $sub は使えません。使えるのは status diff log show add rev-parse ls-files merge-base fetch merge です。" ;;
    esac
    GIT_MERGE_AUTOEDIT=no git -C "$OUTSIDE" "$sub" "$@"
    finish $? "git $sub"
}

# 取ってくる先を origin に限り、ref の書き先の指定を拒む。書き先を選べると、見張りのプログラムが
# 承認された中身として読む origin/main を、手元のコミットに替えられる
check_fetch_args() {
    local a remote=""
    for a in "$@"; do
        case "$a" in
            -q | --quiet | -v | --verbose | -p | --prune | --no-tags) ;;
            -*) die "git fetch に使えない指定です: $a" ;;
            *)
                if [ -z "$remote" ]; then
                    [ "$a" = origin ] || die "git fetch は origin からだけ取れます: $a"
                    remote="$a"
                else
                    case "$a" in
                        "" | +* | *:*) die "git fetch には、origin のブランチの名前だけを渡してください: $a" ;;
                    esac
                fi
                ;;
        esac
    done
}

check_merge_args() {
    local a from="" abort=0 branch
    branch=$(git -C "$OUTSIDE" symbolic-ref -q --short HEAD) || branch=main
    for a in "$@"; do
        case "$a" in
            --abort) abort=1 ;;
            -q | --quiet | --no-edit | --ff-only | --no-ff) ;;
            origin/main | "origin/$branch")
                [ -z "$from" ] || die "git merge に渡せるのは1つだけです: $a"
                from="$a"
                ;;
            *) die "git merge に渡せるのは origin/main と origin/$branch だけです: $a" ;;
        esac
    done
    if [ "$abort" = 1 ]; then
        [ $# = 1 ] || die "git merge --abort には、ほかの引数を渡せません。"
    else
        [ -n "$from" ] || die "git merge には origin/main か origin/$branch を渡してください。"
    fi
}

cmd_commit() {
    [ $# = 2 ] && [ "$1" = -F ] || usage
    local file="$2" dir
    [ -f "$file" ] || die "コミットのメッセージのファイルがありません: $file"
    # git -C は、相対のパスを外の作業フォルダから読む。呼んだときの今の場所から読むために、絶対のパスにする
    case "$file" in
        [A-Za-z]:*) ;;
        *)
            dir=$(cd "$(dirname "$file")" && abs_pwd) || die "コミットのメッセージのファイルの場所を決められません: $file"
            file="$dir/${file##*/}"
            ;;
    esac
    select_outside
    require_feature_branch commit
    git -C "$OUTSIDE" commit -F "$file"
    finish $? "git commit"
}

cmd_push() {
    [ $# = 0 ] || usage
    select_outside
    require_feature_branch push
    # push を止めるフック(.claude/hooks/check-vuln-review-before-push.sh)には、このスクリプトの中の push が見えないので、
    # 同じ判定をここで呼ぶ。判定は会話の作業フォルダの中で動かす。終了コードが0でなければ push しない
    local rc=0
    bash "$VR_SCRIPT" check-push "$OUTSIDE_BRANCH" || rc=$?
    [ "$rc" = 0 ] ||
        die "脆弱性の審査の記録を調べる check-push が終了コード $rc で終わったので、push しませんでした。理由は上のとおりです。" "$rc"
    # refs/heads/ を付けて渡す。名前が + で始まるブランチを、git が強制の push の指定と読まないようにするためである
    git -C "$OUTSIDE" push -u origin "refs/heads/$OUTSIDE_BRANCH"
    finish $? "git push"
}

cmd_run() {
    [ $# -ge 1 ] || usage
    local script="$1" top dir
    shift
    select_outside
    case "$script" in
        /* | [A-Za-z]:* | -* | *\\*) die "run には、外の作業フォルダからの相対のパスを / で区切って渡してください: $script" ;;
        *.sh) ;;
        *) die "run で動かせるのは .sh のファイルだけです: $script" ;;
    esac
    [ -f "$OUTSIDE/$script" ] || die "外の作業フォルダにスクリプトがありません: $script"
    # .. とシンボリックリンクをたどった先が、外の作業フォルダの中かを見る
    [ ! -L "$OUTSIDE/$script" ] || die "run はシンボリックリンクのスクリプトを動かせません: $script"
    top=$(cd -P "$OUTSIDE" && pwd -P) || die "外の作業フォルダ $OUTSIDE のパスを決められません。"
    dir=$(cd -P "$OUTSIDE/$(dirname "$script")" && pwd -P) || die "スクリプトの場所を決められません: $script"
    case "$dir/" in
        "$top"/*) ;;
        *) die "スクリプトが外の作業フォルダの外にあります: $script" ;;
    esac
    (cd "$OUTSIDE" && exec bash "$script" "$@")
    finish $? "$script"
}

# verify-all のスキル(.claude/skills/verify-all/SKILL.md)の「シェルスクリプトの検査」と同じコマンドを動かす
cmd_shellcheck() {
    [ $# = 0 ] || usage
    select_outside
    (
        set -o pipefail
        cd "$OUTSIDE" || exit 1
        # docker.exe に渡すコンテナの中のパスを、Git Bash に書き換えさせない
        export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
        git ls-files -z --cached --others --exclude-standard -- '*.sh' |
            perl -0 -ne 'chomp; print "$_\0" if -f' |
            xargs -0 docker run --rm -v "$(abs_pwd):/mnt" koalaman/shellcheck:v0.11.0
    )
    finish $? "shellcheck"
}

# -v を受け付けないので、Docker のソケットも、外の作業フォルダのほかのフォルダも、コンテナに渡らない
cmd_container() {
    local opts=() folder
    while [ $# -gt 0 ]; do
        case "$1" in
            -e)
                printf '%s\n' "${2:-}" | head -n 1 | grep -qE '^[A-Za-z_][A-Za-z0-9_]*=' ||
                    die "container の -e には <名前>=<値> を渡してください: ${2:-}"
                opts+=(-e "$2")
                shift 2
                ;;
            --platform)
                case "${2:-}" in
                    "" | -*) die "container の --platform には linux/amd64 のような値を渡してください: ${2:-}" ;;
                esac
                opts+=(--platform "$2")
                shift 2
                ;;
            -*) die "container に使えない指定です。使えるのは -e <名前>=<値> と --platform <値> だけです: $1" ;;
            *) break ;;
        esac
    done
    [ $# = 2 ] && [ -n "$1" ] || usage
    select_outside
    folder=$(cd "$OUTSIDE" && abs_pwd) || die "外の作業フォルダ $OUTSIDE のパスを決められません。"
    MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' \
        docker run --rm -v "$folder:/w:ro" ${opts[@]+"${opts[@]}"} "$1" sh -c "$2"
    finish $? "container"
}

# 今の場所の絶対のパスを出す。Windows では、git と docker に渡せるドライブ文字の形にする
abs_pwd() {
    pwd -W 2>/dev/null || pwd
}

# ---------------------------------------------------------------------

[ $# -ge 1 ] || usage
init_context
sub="$1"
shift
case "$sub" in
    open) cmd_open "$@" ;;
    takeover) cmd_takeover "$@" ;;
    status) cmd_status "$@" ;;
    close) cmd_close "$@" ;;
    git) cmd_git "$@" ;;
    commit) cmd_commit "$@" ;;
    push) cmd_push "$@" ;;
    run) cmd_run "$@" ;;
    shellcheck) cmd_shellcheck "$@" ;;
    container) cmd_container "$@" ;;
    *) usage ;;
esac
