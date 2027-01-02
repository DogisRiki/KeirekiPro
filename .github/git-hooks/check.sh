#!/bin/bash
# =====================================================================
# Git のフックの本体。同じフォルダの、フックの名前のファイルが、次の引数で呼ぶ
#
#   commit  main ブランチでのコミットと、文字化けしたファイルのコミットを止める
#   main    main ブランチでのコミットだけを止める。pre-commit が呼ばれない操作のためにある。git は、マージでは pre-merge-commit を、
#           revert と cherry-pick では prepare-commit-msg を、am では pre-applypatch を呼ぶ
#   push    main への push と、履歴を書き換える push(強制 push)を止める。push する ref を標準入力で受け取る
#
# 有効にする設定: git config core.hooksPath .github/git-hooks
#   setup.sh の github が書き込む。設定は PC のリポジトリに1つで、すべての worktree に効く。
#   相対のパスにするのは、worktree ごとに、取り出したブランチのフックを使わせるためである。
#
# Claude Code のフック(.claude/hooks/protect-main.sh と check-encoding.sh)は、Claude Code からしか動かない。
# Git のフックは、ほかの AI と、人がターミナルで実行した git でも動く。
#
# 終了コード: 0(通す)、1(止める。理由を標準エラーに出力する)、2(調べられなかったので止める)
# macOS の bash 3.2 でも動く書き方にする。前提: bash と perl
# =====================================================================
set -u

stop() {
    printf '[git-hooks] %s\n' "$@" >&2
    echo "[git-hooks] --no-verify を付けて、この確認を飛ばさないでください。" >&2
    exit 1
}

stop_on_main() {
    [ "$(git branch --show-current)" != main ] ||
        stop "main ブランチではコミットできません。" \
            "git switch -c <種類>/<短い説明> で作業のブランチを作ってから、コミットしてください。"
}

# コミットするファイルを調べ、文字化けを新しく加えたファイルを「理由<タブ>パス」で出す。
# 変更の前からある分を数えないのは、文字化けした入力を扱うテストが、置換文字をファイルに書いているためである
IFS= read -r -d '' FIND_BROKEN <<'PERL'
use strict;
use warnings;
use IPC::Open2;

sub raw_diff {
    open my $in, '-|', 'git', 'diff', '--cached', '--raw', '-z', '--no-renames', '--no-abbrev', '--no-ext-diff', @_ or exit 2;
    binmode $in;
    my @f = split /\0/, do { local $/; <$in> } // '';
    close $in or exit 2;
    my @out;
    while (my ($info, $path) = splice @f, 0, 2) {
        my (undef, $mode, $old, $new) = split ' ', $info;
        push @out, { mode => $mode, old => $old, new => $new, path => $path };
    }
    return @out;
}

my @files = raw_diff();
# 衝突を解消したマージのコミットでは、相手のブランチと同じ内容のファイルを調べない
if (@ARGV) {
    my %ours = map { $_->{path} => 1 } raw_diff($ARGV[0]);
    @files = grep { $ours{ $_->{path} } } @files;
}
# 100 で始まるモードは、通常のファイルを表す。シンボリックリンクと submodule と削除は調べない
@files = grep { $_->{mode} =~ /\A100/ } @files;
exit 0 unless @files;

my $pid = open2(my $from, my $to, 'git', 'cat-file', '--batch');
binmode $_ for $from, $to;

sub content {
    my ($id) = @_;
    return '' if $id =~ /\A0+\z/;
    print {$to} "$id\n";
    my $head = <$from> // exit 2;
    my ($size) = $head =~ / blob (\d+)\n\z/ or exit 2;
    my $got = read $from, my $data, $size + 1;
    exit 2 unless defined $got && $got == $size + 1;
    chop $data;
    return $data;
}

# 正しい UTF-8 でなければ 1。utf8::decode は、UTF-8 に無いサロゲートも通す
sub broken_bytes {
    my ($data) = @_;
    return 1 unless utf8::decode($data);
    return $data =~ /[\x{D800}-\x{DFFF}]|[^\x{0}-\x{10FFFF}]/ ? 1 : 0;
}

sub replaced { my $n = () = $_[0] =~ /\xEF\xBF\xBD/g; return $n }

for my $f (@files) {
    my $new = content($f->{new});
    # Git と同じく、初めの8000バイトに NUL があるファイルを、文字のファイルとして扱わない
    next if index(substr($new, 0, 8000), "\0") >= 0;
    my $bytes = broken_bytes($new);
    my $chars = replaced($new);
    next unless $bytes || $chars;
    my $old = content($f->{old});
    print "UTF-8 ではない文字がある\t$f->{path}\n" if $bytes && !broken_bytes($old);
    print "置換文字(U+FFFD)が増えている\t$f->{path}\n" if $chars > replaced($old);
}
close $to;
waitpid $pid, 0;
PERL

check_commit() {
    local theirs found
    stop_on_main
    theirs=$(git rev-parse --verify --quiet MERGE_HEAD)
    found=$(perl -e "$FIND_BROKEN" -- ${theirs:+"$theirs"}) || {
        echo "[git-hooks] コミットするファイルの文字化けを調べられませんでした。" >&2
        exit 2
    }
    [ -z "$found" ] ||
        stop "文字化けしたファイルがあるので、コミットできません。" "$found" \
            "正しい日本語に修正し、UTF-8 で保存してください。判読できないときは、推測で書かずに、所有者に報告してください。"
}

check_push() {
    local local_ref local_id remote_ref remote_id
    while read -r local_ref local_id remote_ref remote_id; do
        [ "$remote_ref" != refs/heads/main ] ||
            stop "main に直接 push できません。作業のブランチを push し、PR でマージしてください。"
        case "$remote_ref" in refs/heads/*) ;; *) continue ;; esac
        # 0 だけの番号は、ブランチが無いことを表す。新しいブランチと、ブランチの削除では、履歴の書き換えを調べない
        [ -n "${local_id//0/}" ] && [ -n "${remote_id//0/}" ] || continue
        git cat-file -e "$remote_id^{commit}" 2>/dev/null ||
            stop "${remote_ref#refs/heads/} に、まだ取得していないコミットがあります。" \
                "git fetch origin と git merge origin/${remote_ref#refs/heads/} を実行してから、push してください。"
        git merge-base --is-ancestor "$remote_id" "$local_id" ||
            stop "${remote_ref#refs/heads/} の履歴を書き換える push(強制 push)はできません。${local_ref#refs/heads/} に、push 済みのコミットが含まれていません。" \
                "履歴の書き換えが必要なときは、所有者に相談してください。"
    done
}

case "${1:-}" in
    commit) check_commit ;;
    main) stop_on_main ;;
    push) check_push ;;
    *)
        echo "使い方: check.sh commit | main | push" >&2
        exit 2
        ;;
esac
