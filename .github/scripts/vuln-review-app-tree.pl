#!/usr/bin/env perl
# =====================================================================
# アプリのコードのファイルだけを集めた木を git に書き、木の ID を出す
#
# 脆弱性の審査の記録は、審査したアプリのコードを、この木の ID で表す。ID が同じなら、アプリのコードは同じである。
# 木とは、フォルダとファイルの中身の全体を1つの ID で表した、git の木のことである。
# どのファイルをアプリのコードとするかの決まりは、このスクリプトだけが持つ。審査が要るかどうかは判定しない。
#
# 使い方: perl vuln-review-app-tree.pl <コミット>
#   リポジトリの中で動かす。木の ID を標準出力に1行で出す。
#   作業フォルダとインデックスには触らない。木のほかに git に書くものは無い。
#   失敗したら、理由を標準エラーに出して終了コード2で終わる。
#
# この決まりを変えると、開いている PR の審査の記録が合わなくなり、審査のやり直しが要る。
# テスト: .github/scripts/tests/test-vuln-review-app-tree.sh
# =====================================================================
use strict;
use warnings;
use File::Temp qw(tempdir);

# git が先に終わったときに、書き込みの途中で黙って終わらないようにする
$SIG{PIPE} = 'IGNORE';

sub fail {
    my ($reason) = @_;
    print STDERR "vuln-review-app-tree: $reason\n";
    exit 2;
}

# --- 分け方 ----------------------------------------------------------------------
# 例外の一覧に当たらないファイルは、知らない種類のファイルも含めて、アプリのコードとする

# どの階層にあっても文書とするファイル
my $DOCUMENT = qr{(?:\A|/)(?:CLAUDE|README)\.md\z};

# 場所ごとの例外。files は、その場所のすぐ下にあるファイルの名前である
my %EXCEPTIONS = (
    'backend' => {
        files   => [qw(.golangci.yml .gremlins.yaml .testcoverage.yml .gitignore go.sum)],
        pattern => qr{_test\.go\z|(?:\A|/)testdata/},
    },
    'frontend' => {
        files => [
            qw(
                vitest-setup.ts playwright.config.ts stryker.config.json
                .oxfmtrc.json .oxlintrc.json .prettierignore knip.json .gitignore
                pnpm-lock.yaml
                )
        ],
        pattern => qr{\.test\.tsx?\z|(?:\A|/)__tests__/|\A(?:src/test|e2e|lint-samples)/},
    },
    'terraform' => {
        files   => [qw(.terraform.lock.hcl .tflint.hcl .checkov.yaml .checkov.baseline .gitignore)],
        pattern => qr{\.(?:tf|tf\.json|tfvars|tfvars\.json|tftest\.hcl)\z},
    },
);

# 上の3つの場所の外にある、アプリのコードのファイル
my %OTHER_APP_FILES = map { $_ => 1 } qw(
    docker/backend/Dockerfile.prod
    docker/backend/Dockerfile.prod.dockerignore
);

sub is_app_code {
    my ($path) = @_;
    return 1 if $OTHER_APP_FILES{$path};
    my ($place, $rest) = $path =~ m{\A([^/]+)/(.+)\z}s or return 0;
    my $exception = $EXCEPTIONS{$place} or return 0;
    return 0 if $rest =~ $DOCUMENT;
    return 0 if $rest =~ $exception->{pattern};
    return 0 if grep { $rest eq $_ } @{ $exception->{files} };
    return 1;
}

# --- git -------------------------------------------------------------------------

# git を動かし、標準出力の全体を返す
sub git_read {
    my @args = @_;
    open my $fh, '-|', 'git', @args or fail("git を動かせません: $!");
    binmode $fh;
    my $out = do { local $/; <$fh> };
    close $fh or fail("git $args[0] が失敗しました");
    return defined $out ? $out : '';
}

# コミットのファイルの一覧を [モード, ID, パス] の並びで返す
sub list_files {
    my ($commit) = @_;
    my @files;
    for my $entry (split /\0/, git_read('ls-tree', '-r', '-z', '--full-tree', $commit)) {
        my ($mode, $id, $path) = $entry =~ m{\A([0-7]+) [a-z]+ ([0-9a-f]+)\t(.+)\z}s
            or fail('git ls-tree の出力を読めません');
        push @files, [$mode, $id, $path];
    }
    return @files;
}

# [モード, ID, パス] の並びから木を書き、ID を返す。一時のインデックスを使うので、リポジトリのインデックスは変わらない
sub write_tree {
    my @files = @_;
    my $dir = tempdir('vuln-review-app-tree-XXXXXX', TMPDIR => 1, CLEANUP => 1);
    local $ENV{GIT_INDEX_FILE} = "$dir/index";
    open my $fh, '|-', 'git', 'update-index', '-z', '--index-info' or fail("git を動かせません: $!");
    binmode $fh;
    print {$fh} "$_->[0] $_->[1]\t$_->[2]\0" for @files;
    close $fh or fail('git update-index が失敗しました');
    my $tree = git_read('write-tree');
    chomp $tree;
    return $tree;
}

# --- 本体 ------------------------------------------------------------------------

@ARGV == 1 or fail('使い方: perl vuln-review-app-tree.pl <コミット>');
my $commit = git_read('rev-parse', '--verify', '--end-of-options', "$ARGV[0]^{commit}");
chomp $commit;

my $tree = write_tree(grep { is_app_code($_->[2]) } list_files($commit));
binmode STDOUT;
print "$tree\n" or fail("標準出力に書けません: $!");
exit 0;
