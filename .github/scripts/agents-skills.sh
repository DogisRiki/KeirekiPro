#!/usr/bin/env bash
# =====================================================================
# .agents/skills/ の案内のファイルを作るか、食い違いを検査する
# (検査は guardrails CI の claude-md-size から実行)
#
# Codex と Antigravity は、スキルを .agents/skills/ から読み、.claude/skills/ を読まない。
# 手順を2か所に書かないように、.agents/skills/<名前>/SKILL.md には、.claude/skills/ の手順を読む案内だけを書く。
# シンボリックリンクを使わないのは、Windows の Git の設定によっては、リンク先の名前だけが書かれたファイルになるためである。
#
# 使い方: リポジトリの最上位で実行する
#   agents-skills.sh           食い違いを検査する
#   agents-skills.sh --write   案内のファイルを作り直す
# 終了コード: 0 = 食い違いが無い、または作り直した / 1 = 食い違いがある / 2 = 読めないか書けない、呼び方の誤り
# 前提: bash と perl
# テスト: .github/scripts/tests/test-agents-skills.sh
# =====================================================================
set -uo pipefail

case "${1:-}" in
"" | --write) ;;
*)
    echo "使い方: agents-skills.sh [--write]" >&2
    exit 2
    ;;
esac
[ "$#" -le 1 ] || exit 2

perl - "${1:-}" <<'PERL'
use strict;
use warnings;
use File::Path qw(make_path remove_tree);

my $write = $ARGV[0] eq '--write';
my ($from, $to) = ('.claude/skills', '.agents/skills');

sub fail { print "::error::[スキルの案内] $_[0]\n"; exit 2 }

sub slurp {
    my ($path) = @_;
    open my $fh, '<:raw', $path or fail("$path を読めません: $!");
    local $/;
    my $s = <$fh> // '';
    $s =~ s/\r\n/\n/g;
    return $s;
}

# 前書きの1行の値を、引用符を外して返す
sub field {
    my ($head, $key) = @_;
    my ($v) = $head =~ /^\Q$key\E:[ \t]*(.*?)[ \t]*$/m or return undef;
    if ($v =~ /\A"(.*)"\z/s) { $v = $1; $v =~ s/\\(["\\])/$1/g }
    elsif ($v =~ /\A'(.*)'\z/s) { $v = $1; $v =~ s/''/'/g }
    return $v;
}

sub guide {
    my ($name) = @_;
    my $source = "$from/$name/SKILL.md";
    my ($head) = slurp($source) =~ /\A---\n(.*?)\n---\n/s or fail("$source の前書きを読めません");
    my $description = field($head, 'description');
    fail("$source に description がありません") unless defined $description && length $description;
    fail("$source の description は、1行で書いてください") if $description =~ /\A[|>][-+0-9]*\z/;
    (my $quoted = $description) =~ s/(["\\])/\\$1/g;
    my $manual = (field($head, 'disable-model-invocation') // '') eq 'true';
    return join '',
        "---\nname: $name\ndescription: \"$quoted\"\n", ($manual ? "disable-model-invocation: true\n" : ''), "---\n\n# $name\n\n",
        ($manual ? "所有者か開発者が、このスキルの名前を書いて依頼したときだけ実行する。\n\n" : ''),
        "`$source` を全文読み、その手順に従う。手順に書いたツールが無いときは、`.kiro/settings/rules/ai-tools.md` に書いた方法で代える。\n\n",
        "このファイルは `.github/scripts/agents-skills.sh --write` が作る。手動で書き換えない。\n";
}

sub names {
    my ($dir) = @_;
    opendir my $dh, $dir or return;
    return sort grep { !/\A\.\.?\z/ } readdir $dh;
}

my %want = map { $_ => guide($_) } grep { -f "$from/$_/SKILL.md" } names($from);
fail("$from にスキルがありません") unless %want;

my @bad;
for my $name (sort keys %want) {
    my $path = "$to/$name/SKILL.md";
    next if -f $path && slurp($path) eq $want{$name};
    push @bad, $path;
    next unless $write;
    make_path("$to/$name");
    open my $fh, '>:raw', $path or fail("$path を書けません: $!");
    print {$fh} $want{$name};
    close $fh or fail("$path を書けません: $!");
}
# 案内のほかのファイルは、スキルの手順として読まれても、だれも内容を確認しないので残さない
my @extra = ((map { "$to/$_" } grep { !$want{$_} } names($to)),
    (map { my $n = $_; map { "$to/$n/$_" } grep { $_ ne 'SKILL.md' } names("$to/$n") } keys %want));
for my $path (sort @extra) {
    push @bad, $path;
    remove_tree($path) if $write;
}

if ($write) {
    print "作り直したか削除した案内: " . scalar(@bad) . "件\n";
    exit 0;
}
if (@bad) {
    print "::error::[スキルの案内] $_ が、$from の内容と食い違っています\n" for @bad;
    print "bash .github/scripts/agents-skills.sh --write を実行し、変わったファイルを同じ PR に含めてください\n";
    exit 1;
}
print "スキルの案内は、" . scalar(keys %want) . "件すべてが $from の内容と一致しています\n";
PERL
