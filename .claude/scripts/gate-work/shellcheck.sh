#!/bin/bash
# =====================================================================
# worktree のすべての .sh のファイルを、組に分けて同時に shellcheck で検査する
#
# 使い方: bash .claude/scripts/gate-work/shellcheck.sh
#   今の場所の git の最上位の、git が管理している .sh と、まだ git に入れていない .sh を検査する。
#   git が無視するファイルと、削除したファイルは検査しない。
#
# 合否は、CI のジョブ shellcheck(.github/workflows/guardrails.yaml)と同じになる。
# 読み込む先のファイルも引数にあるときだけ、shellcheck はその内容を検査に使う。
# そのため、どの組にも、組のファイルが読み込むファイルを加える。加えたファイルの指摘は
# 2つ以上の組が出すので、1行に1件の形(-f gcc)で出力し、同じ行を1つにする。
#
# このファイルを gate-work.sh と同じフォルダに置くのは、gate-guard のプログラムが内容を確認せずに通す
# gate-work.sh が呼ぶためである。ほかのフォルダに置くと、gate-guard のプログラムが書き換えを止めない。
#
# 終了コード: 0 は指摘なし、1 は指摘あり、2 は検査できなかった(Docker に接続できないときなど)
# 前提: bash 3.2 以上と perl と git と docker
# テスト: .claude/scripts/gate-work/tests/test-shellcheck.sh
# =====================================================================
set -uo pipefail

# guardrails.yaml のジョブ shellcheck と同じバージョンにする。違うと、ローカルと CI の指摘が変わる
IMAGE="koalaman/shellcheck:v0.11.0"
GROUPS_MAX=6

die() {
    printf '[shellcheck] %s\n' "$1" >&2
    exit 2
}

# 標準入力の NUL 区切りのファイルを組に分け、<出力のフォルダ>/<組の番号>.list に NUL 区切りで書く。
# 引数: <出力のフォルダ> <組の数の上限>
IFS= read -r -d '' SPLIT <<'PERL' || true
use strict;
use warnings;
my ($out, $max) = @ARGV;
local $/ = "\0";
my @files = <STDIN>;
chomp @files;
@files = grep { -f } @files or die "検査する .sh のファイルがありません。\n";

my (%size, %text, %by_name);
for my $f (@files) {
    open my $fh, '<:raw', $f or die "$f: $!\n";
    local $/;
    $text{$f} = <$fh>;
    $size{$f} = length $text{$f};
    push @{ $by_name{ $f =~ m{([^/]+)\z} ? $1 : $f } }, $f;
}

# 読み込む行に名前があるファイルは、パスが違っても同じ名前ならすべて加える。
# 余分に加えても、一度にすべてを渡したときと指摘は変わらない。足りないと指摘が変わる
my %needs;
for my $f (@files) {
    (my $t = $text{$f}) =~ s/\\\r?\n//g;
    # . か source が1つの語としてある行。shellcheck source= の指定の行も当たる
    my $lines = join "\n", map { plain($_) } grep { m{(?<![\w./-])(?:\.|source)(?![\w./-])} } split /\n/, $t;
    $needs{$f} = [ map { @{ $by_name{$_} } } grep { index($lines, plain($_)) >= 0 } keys %by_name ];
}

# 引用符と \ と空白を除く。"b c.sh" と b\ c.sh のように、書き方が違っても同じ文字になる
sub plain {
    my ($s) = @_;
    $s =~ s/["'\\\s]//g;
    return $s;
}

sub with_needs {
    my ($f) = @_;
    my %all = ($f => 1);
    my @queue = ($f);
    while (defined(my $g = shift @queue)) {
        push @queue, grep { !$all{$_}++ } @{ $needs{$g} };
    }
    return keys %all;
}

# 大きいファイルから順に、読み込むファイルを加えたあとの合計が最も小さくなる組に入れる
my @groups = map { { total => 0, files => {} } } 1 .. ($max < @files ? $max : scalar @files);
my %placed;
for my $f (sort { $size{$b} <=> $size{$a} || $a cmp $b } @files) {
    next if $placed{$f};
    my @want = with_needs($f);
    my ($best, $best_total);
    for my $g (@groups) {
        my $total = $g->{total};
        $total += $size{$_} for grep { !$g->{files}{$_} } @want;
        ($best, $best_total) = ($g, $total) if !defined $best_total || $total < $best_total;
    }
    $best->{total} = $best_total;
    $best->{files}{$_} = $placed{$_} = 1 for @want;
}

my $n = 0;
for my $g (grep { %{ $_->{files} } } @groups) {
    $n++;
    open my $fh, '>:raw', "$out/$n.list" or die "$out/$n.list: $!\n";
    print {$fh} map { "$_\0" } sort keys %{ $g->{files} };
    close $fh or die "$out/$n.list: $!\n";
}
PERL

[ $# = 0 ] || die "引数は渡せません。"
top=$(git rev-parse --show-toplevel) || die "今の場所は git の作業フォルダではありません。"
cd "$top" || die "$top に移れません。"
# docker.exe に渡すコンテナの中のパスを、Git Bash に書き換えさせない
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
folder=$(pwd -W 2>/dev/null || pwd)

tmp=$(mktemp -d "${TMPDIR:-/tmp}/kp-shellcheck-XXXXXXXX") || die "一時フォルダを作れません。"
trap 'rm -rf "$tmp"' EXIT

git ls-files -z --cached --others --exclude-standard -- '*.sh' |
    perl -e "$SPLIT" "$tmp" "$GROUPS_MAX" || die "検査するファイルを組に分けられませんでした。"

pids=()
outs=()
for list in "$tmp"/*.list; do
    files=()
    while IFS= read -r -d '' f; do
        files+=("$f")
    done <"$list"
    docker run --rm -v "$folder:/mnt" "$IMAGE" -f gcc -- "${files[@]}" >"${list%.list}.out" 2>"${list%.list}.err" </dev/null &
    pids+=("$!")
    outs+=("${list%.list}.out")
done

result=0
for i in "${!pids[@]}"; do
    wait "${pids[$i]}"
    rc=$?
    [ "$rc" = 0 ] && continue
    # 1 は、shellcheck の指摘のほかに、docker のコマンドの失敗でも返る。指摘の出力があるときだけ、指摘ありとする
    if [ "$rc" = 1 ] && [ -s "${outs[$i]}" ]; then
        [ "$result" = 2 ] || result=1
    else
        result=2
    fi
done

LC_ALL=C sort -u -t : -k1,1 -k2,2n -k3,3n -k4 "$tmp"/*.out
LC_ALL=C sort -u "$tmp"/*.err >&2
[ "$result" != 2 ] || die "shellcheck を実行できなかった組があります。"
exit "$result"
