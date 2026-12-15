#!/usr/bin/env perl
# =====================================================================
# アプリのコードのファイルだけを集めた木を git に書き、木の ID を出す
#
# 脆弱性の審査の記録は、審査したアプリのコードを、この木の ID で表す。ID が同じなら、アプリのコードは同じである。
# 木とは、フォルダとファイルの中身の全体を1つの ID で表した、git の木のことである。
# 部品の版だけの変更では ID が変わらないように、版を書いた箇所を消した中身を木に入れる。
# どのファイルをアプリのコードとするかと、版を書いた箇所の消し方の決まりは、このスクリプトだけが持つ。審査が要るかどうかは判定しない。
#
# 使い方: perl vuln-review-app-tree.pl <コミット>
#   リポジトリの中で動かす。木の ID を標準出力に1行で出す。
#   作業フォルダとインデックスには触らない。git には、木と、版の箇所を消したファイルの中身だけを書く。
#   失敗したら、理由を標準エラーに出して終了コード2で終わる。
#
# この決まりを変えると、開いている PR の審査の記録が合わなくなり、審査のやり直しが要る。
# テスト: .github/scripts/tests/test-vuln-review-app-tree.sh
# =====================================================================
use strict;
use warnings;
use File::Temp qw(tempdir);
use IPC::Open2 qw(open2);
use JSON::PP ();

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

# 中身を git に書き、ID を返す
sub write_blob {
    my ($content) = @_;
    my ($out, $in);
    my $pid = eval { open2($out, $in, 'git', 'hash-object', '-w', '--stdin') } or fail("git を動かせません: $@");
    binmode $in;
    print {$in} $content;
    close $in;
    my $id = <$out>;
    close $out;
    waitpid $pid, 0;
    fail('git hash-object が失敗しました') unless $? == 0 && defined $id;
    chomp $id;
    return $id;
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

# --- 部品の版を書いた箇所の消し方 --------------------------------------------------
# 決まりの形に当たらない行と値は、消さずに残す。別の部品への差し替えは、残った文字の違いとして木の ID に出る。
# 消した場所には $ERASED を置く。空の値と区別するためである

my $ERASED = '<version>';

# go.mod: go と toolchain の行と、// indirect の付いた部品の行を落とし、require の版を消す
sub erase_go_mod {
    my ($text) = @_;
    my $go_version = qr{\d+(?:\.\d+)*(?:(?:rc|beta)\d+)?};
    my $version    = qr{v\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?};
    my $block      = '';
    my $out        = '';
    for my $line (split /^/, $text) {
        if ($block eq '') {
            next if $line =~ /^go\s+$go_version\s*$/ || $line =~ /^toolchain\s+go$go_version\s*$/;
            $block = $1 if $line =~ /^\s*(\w+)\s*\(/;
        } elsif ($line =~ /^\s*\)/) {
            $block = '';
        }
        my $entry = $block eq 'require' ? qr{\s*[^\s()]+} : qr{\s*require\s+[^\s()]+};
        if ($block eq 'require' || $block eq '') {
            next if $line =~ m{^$entry\s+$version\s*//\s*indirect(?:;.*)?\s*$};
            $line =~ s{^($entry\s+)$version(\s*(?://.*)?)$}{$1$ERASED$2}s;
        }
        $out .= $line;
    }
    return $out;
}

my $NPM_VERSION = qr{[~^]?\d+\.\d+\.\d+};

# package.json: 依存の欄の版と packageManager の版を消す。ほかの文字は、空白も並び順も変えない
sub erase_package_json {
    my ($text) = @_;
    my $json = eval { JSON::PP->new->utf8->decode($text) };
    return $text unless ref $json eq 'HASH';
    my %dependency_key =
        map { ('"' . $_ . '"' => 1) } qw(dependencies devDependencies optionalDependencies peerDependencies);
    my ($depth, $top_key, $out) = (0, '', '');
    while ($text =~ /\G(?:([\{\[])|([\}\]])|("(?:[^"\\]|\\.)*")(\s*:)?|([^\{\}\[\]"]+))/gcs) {
        my ($open, $close, $string, $colon, $other) = ($1, $2, $3, $4, $5);
        if (defined $open) {
            $depth++;
            $out .= $open;
        } elsif (defined $close) {
            $depth--;
            $out .= $close;
        } elsif (defined $other) {
            $out .= $other;
        } elsif (defined $colon) {
            $top_key = $string if $depth == 1;
            $out .= $string . $colon;
        } else {
            if ($depth == 2 && $dependency_key{$top_key}) {
                $string =~ s/\A"$NPM_VERSION"\z/"$ERASED"/;
            } elsif ($depth == 1 && $top_key eq '"packageManager"') {
                $string =~ s/\A("[a-z]+\@)\d+\.\d+\.\d+(?:\+[0-9a-z]+\.[0-9a-f]+)?"\z/$1$ERASED"/;
            }
            $out .= $string;
        }
    }
    return $out;
}

# pnpm-workspace.yaml: overrides の値の版を消し、minimumReleaseAgeExclude の、版を指す要素を落とす。
# 要素がすべて落ちたときは、空になったキーの行も落とす。キーの行を残すと、最初の要素を足しただけで木の ID が変わる
sub erase_pnpm_workspace {
    my ($text) = @_;
    my $exact    = qr{\d+\.\d+\.\d+};
    my $excluded = qr{\@?[^\s\@'"*!]+\@$exact(?:\s*\|\|\s*$exact)*};
    my ($key, $held, $out) = ('', '', '');
    for my $line (split /^/, $text) {
        if ($line =~ /^([^\s#-][^:]*):/) {
            $key  = $1;
            $held = '';
            if ($line =~ /^minimumReleaseAgeExclude:\s*$/) {
                $held = $line;
                next;
            }
        } elsif ($key eq 'overrides') {
            $line =~ s/^(\s+[^\s#].*?:\s+)(["']?)$NPM_VERSION\2(\s*(?:\s#.*)?)$/$1$2$ERASED$2$3/s;
        } elsif ($key eq 'minimumReleaseAgeExclude' && $line !~ /^\s*(?:#.*)?$/) {
            next if $line =~ /^\s*-\s+(["']?)$excluded\1\s*$/;
            $out .= $held;
            $held = '';
        }
        $out .= $line;
    }
    return $out;
}

# Dockerfile.prod: FROM の行のイメージの版と digest を消す
sub erase_dockerfile {
    my ($text) = @_;
    my $image = qr{[^\s:\@]+(?::\d+/[^\s:\@]+)?};
    $text =~ s{^(FROM[ \t]+(?:--\S+[ \t]+)*$image)(?::\w[\w.-]*)?(?:\@sha256:[0-9a-f]+)?(?=\s|\z)}{$1}gmi;
    return $text;
}

my %ERASE = (
    'backend/go.mod'                 => \&erase_go_mod,
    'frontend/package.json'          => \&erase_package_json,
    'frontend/pnpm-workspace.yaml'   => \&erase_pnpm_workspace,
    'docker/backend/Dockerfile.prod' => \&erase_dockerfile,
);

# 版を書くファイルのときは、版の箇所を消した中身を git に書き、その ID に替える。通常のファイルでないものは替えない
sub erase_versions {
    my ($mode, $id, $path) = @_;
    my $erase = $ERASE{$path};
    return [$mode, $id, $path] unless $erase && $mode =~ /\A100/;
    my $content = git_read('cat-file', 'blob', $id);
    my $erased  = $erase->($content);
    return [$mode, $erased eq $content ? $id : write_blob($erased), $path];
}

# --- 本体 ------------------------------------------------------------------------

@ARGV == 1 or fail('使い方: perl vuln-review-app-tree.pl <コミット>');
my $commit = git_read('rev-parse', '--verify', '--end-of-options', "$ARGV[0]^{commit}");
chomp $commit;

my $tree = write_tree(map { erase_versions(@{$_}) } grep { is_app_code($_->[2]) } list_files($commit));
binmode STDOUT;
print "$tree\n" or fail("標準出力に書けません: $!");
close STDOUT or fail("標準出力に書けません: $!");
exit 0;
