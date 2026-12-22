#!/usr/bin/env perl
# =====================================================================
# frontend のテストを飛ばす書き方のうち、変更で足された行にあるものを出す
#
# check-escape-hatches.sh が呼ぶ。見つける書き方は、Vitest と Playwright の次の5つである。
#   1. it.skip や test.describe.only のように、テストの関数につないで書く形。
#      it.skip.each のようにほかの書き方とつないだ形、it["skip"] の形、
#      const later = it.skip のように別の名前に入れる形、ctx.skip() のようにテストの中で呼ぶ形も含む
#   2. it("題名", { skip: true }, ...) のように、テストの設定の値で書く形
#   3. ({ skip }) => のように、テストに渡される値から取り出す形と、const { skip } = it や
#      const { skip } = ctx の形
#   4. Playwright の test.fail と testInfo.fail。テストが失敗しても合格になるので、Vitest の fails と同じに扱う
#   5. xit xdescribe xtest
# 行ごとではなくファイルの全体を読むのは、書式の道具が it( や設定の値を何行にも分けるためである。
#
# 使い方: perl find-skipped-frontend-tests.pl <比べる元のコミット> <調べるコミット> [<ファイル>...]
#   リポジトリの中で動かす。見つけた行を「ファイル名: 行」の形で標準出力に出す。見つけなくても終了コードは0である。
#   git が失敗したら、理由を標準エラーに出して終了コード2で終わる。
# テスト: .github/scripts/tests/test-check-escape-hatches.sh
# =====================================================================
use strict;
use warnings;

my ($base, $head, @files) = @ARGV;
defined $head or fail('引数は、比べる元のコミット、調べるコミット、ファイルの順です');

my $NAME = qr/skip|only|skipIf|runIf|todo|fails|fixme/;
# 設定の値に書ける名前。Playwright の設定には、テストを飛ばす値が無い
my $OPTION = qr/skip|only|todo|fails/;
# テストの関数の名前のあとに続けて書ける名前
my $CHAINED = qr/$NAME|each|for|concurrent|sequential|shuffle|extend|describe|fail/;

my $STRING = qr/"(?:[^"\\\n]|\\.)*+"|'(?:[^'\\\n]|\\.)*+'|`(?:[^`\\]|\\.)*+`/s;
# 直前が \ の // は、正規表現の中の \/ の続きなので、コメントに数えない
my $COMMENT = qr{(?<!\\)//[^\n]*+|/\*(?:[^*]|\*(?!/))*+\*/};
my $GAP     = qr/(?:\s|$COMMENT)*+/;
# 中に同じ種類の括弧があっても、対になる閉じ括弧までを読む。
# コメントをまとめて読むのは、コメントの中の don't の ' を、文字列の始まりと取り違えないためである
my $BRACES   = qr{(?<braces>\{(?:[^{}"'`/]++|$COMMENT|/|$STRING|(?&braces))*+\})};
my $BRACKETS = qr{(?<brackets>\[(?:[^\[\]"'`/]++|$COMMENT|/|$STRING|(?&brackets))*+\])};
my $PARENS   = qr{(?<parens>\((?:[^()"'`/]++|$COMMENT|/|$STRING|(?&parens))*+\))};
my $TYPE_ARGS = qr/<(?:[^<>()]|<[^<>()]*>)*>/;

# it、test.describe、test.info() のような、テストの関数か、テストの関数から続く形
my $TEST = qr/(?<![\w\$])(?:it|test|describe|suite|bench|testInfo)(?:\s*\??\.\s*\w+(?:\(\))?)*/;

# .skip か ["skip"] の形。名前の始まりを、呼ぶ側が @- で読めるように、名前だけを組にする
sub access {
    my ($name) = @_;
    return qr/\s*\??\.\s*($name)(?![\w\$])|\s*(?:\?\.)?\[\s*["'`]($name)["'`]\s*\]/;
}

my @CHAINS = (
    # 相手の名前によらず、呼ぶ形とつなぐ形を見つける。相手には、ctx や、test.extend で作った名前が来る。
    # theme.breakpoints.only は、画面の幅を選ぶ MUI の関数なので除く
    qr/(?<=[^\s.])(?<!\bbreakpoints)(?:${\access($NAME)})!?$GAP(?:(?:\?\.\s*)?(?:$TYPE_ARGS\s*)?\(|\.\s*$CHAINED(?![\w\$]))/,
    # テストの関数からつないだときは、呼ばずに別の名前に入れる形も見つける
    qr/$TEST(?:${\access($NAME)})\s*(?:[;,)\]}:?|&=(.<\[]|\n|\z|as\b|satisfies\b)/,
    qr/$TEST(?:${\access('fail')})\s*(?:[;,)\]}:?|&=(.<\[]|\n|\z|as\b|satisfies\b)/,
    qr/\b(xit|xdescribe|xtest)\s*\(/,
);

# テストの題名。文字列のほかに、title("x") や ok ? "a" : "b" のような式も書ける
my $TITLE = qr{(?:[^()\[\]{},;"'`/]++|$COMMENT|/|$STRING|$PARENS|$BRACKETS|$BRACES)++};
my $CALL = qr/(?<callee>[\w\$.]+|[)`])\s*(?:$TYPE_ARGS\s*)?\($TITLE,$GAP/;
my $OPTION_CALL = qr/$CALL(?<options>$BRACES)(?=$GAP(?:(?:as|satisfies)\s+[\w.]+(?:$TYPE_ARGS)?$GAP)?,)/;
# テストに渡される値を、(ctx) => のように1つの名前で受ける形
my $CONTEXT_CALL = qr/$CALL(?:$BRACES$GAP,$GAP)?(?:async\s*)?(?:function\s*\w*\s*)?\(?\s*(?<context>[A-Za-z_\$][\w\$]*)\s*(?::[^()=]*)?(?:\)|=>)/;

# テストに渡される値を受け取る関数の引数と、テストの関数から取り出す代入
my $CALLBACK = qr/(?:,|\b(?:before|after|around)(?:Each|All)\s*\()\s*(?:async\s*)?(?:function\s*\w*\s*)?\(\s*(?<params>$BRACES)(?=[^()]*\)\s*(?:=>|\{))/;
my $UNPACK = qr/(?<params>$BRACES)(?=\s*=\s*$TEST(?![\w\$]))/;

# 設定の値を変数に入れてからテストに渡す形も見つけるために、テストだけを書くファイルでは、
# { skip: true } と { skip: !x } をどこに書いても見つける
my $TEST_FILE = qr{\.(?:test|spec)\.[^/]+\z|(?:\A|/)__tests__/|\Afrontend/(?:src/test|e2e)/|\Afrontend/vitest-setup\.};
my $LITERAL_OPTION = qr/[{,]\s*["']?($OPTION)["']?\s*:\s*(?:true\b|!)/;

for my $file (@files) {
    my %added = added_lines($file) or next;
    my $source = git('show', "$head:$file");
    $source =~ s/\r$//mg;
    my @lines = split /\n/, $source, -1;
    my %found;
    # $offset は、ファイルの始めからの、名前の位置
    my $mark = sub {
        my ($offset) = @_;
        my $line = 1 + (substr($source, 0, $offset) =~ tr/\n//);
        $found{$line} = 1 if $added{$line};
    };

    my $code = blank_comments($source);
    for my $chain (@CHAINS) {
        while ($code =~ /$chain/g) {
            $mark->(defined $-[1] ? $-[1] : $-[2]);
            # 1つの続きの中に名前が2つあるとき(it.skip.only など)に、2つ目からも調べる
            pos($code) = $+[1] // $+[2];
        }
    }
    while ($code =~ /$OPTION_CALL/g) {
        my ($callee, $options) = ($+{callee}, $+{options});
        my $start = $+[0] - length $options;
        pos($code) = $start;
        next unless is_test($callee);
        $mark->($start + $_) for option_offsets($options);
    }
    for my $pattern ($CALLBACK, $UNPACK) {
        while ($code =~ /$pattern/g) {
            my $params = $+{params};
            my $start = $+[0] - length $params;
            pos($code) = $start + 1;
            while ($params =~ /[{,]\s*($NAME)\s*(?=[:,=}])/g) {
                $mark->($start + $-[1]);
            }
        }
    }
    my %contexts;
    while ($code =~ /$CONTEXT_CALL/g) {
        my ($callee, $context) = ($+{callee}, $+{context});
        pos($code) = $-[0] + length $callee;
        $contexts{$context} = 1 if is_test($callee);
    }
    for my $context (keys %contexts) {
        while ($code =~ /(?<params>$BRACES)(?=\s*=\s*\Q$context\E\s*(?:[;,)\n]|\z))/g) {
            my $params = $+{params};
            my $start = $+[0] - length $params;
            pos($code) = $start + 1;
            while ($params =~ /[{,]\s*($NAME)\s*(?=[:,=}])/g) {
                $mark->($start + $-[1]);
            }
        }
    }
    if ($file =~ $TEST_FILE) {
        while ($code =~ /$LITERAL_OPTION/g) {
            $mark->($-[1]);
            pos($code) = $+[1];
        }
    }
    print "$file: $lines[$_ - 1]\n" for sort { $a <=> $b } keys %found;
}

# 呼んでいる関数が、テストの関数か、it.each(...) のようにテストの関数を返す呼び出しか
sub is_test {
    my ($callee) = @_;
    return $callee =~ /[)`]\z/ || $callee =~ /(?:\A|\.)(?:it|test|describe|suite|bench)\b|(?:It|Test)\z/;
}

# 足された行の番号を、調べるコミットの側の番号で返す
sub added_lines {
    my ($file) = @_;
    my $diff = git('diff', '--text', '--no-ext-diff', '--no-textconv', '--no-renames', '--no-color',
        '--unified=0', $base, $head, '--', ":(literal)$file");
    my %added;
    while ($diff =~ /^@@ -\S+ \+(\d+)(?:,(\d+))? @@/mg) {
        my ($start, $count) = ($1, defined $2 ? $2 : 1);
        $added{$_} = 1 for $start .. $start + $count - 1;
    }
    return %added;
}

# コメントの中の it.skip などを見つけないように、コメントを同じ長さの空白に変える。
# コードを隠さないために、次の3つだけを変える。文字列の中の // や /* から後ろを、
# コメントと取り違えて消すと、そこに書いた飛ばす書き方を見落とすためである。
#   - // で始まる行
#   - /* か * で始まり、閉じたあとにコードの無い行
#   - 行の途中の「 //」から後ろで、引用符を含まないもの
sub blank_comments {
    my ($text) = @_;
    my $blank = sub { my ($s) = @_; $s =~ tr/\n/ /c; return $s };
    $text =~ s{^([ \t]*//(?!.*\*/).*)$}{$blank->($1)}gme;
    $text =~ s{^([ \t]*/?\*(?!/)(?:(?!\*/).)*(?:\*/[ \t]*)?)$}{$blank->($1)}gme;
    $text =~ s{(?<=[ \t])(//(?!.*\*/)[^"'`\n]*)$}{$blank->($1)}gme;
    return $text;
}

# 設定の値のうち、テストを飛ばす名前の位置を返す。{ skip: false } のように飛ばさない値は返さない。
# { meta: { skip: 1 } } のように、設定の値の中の値にある同じ名前は、テストを飛ばさないので見ない
sub option_offsets {
    my ($options) = @_;
    my $inner = substr($options, 1, -1);
    my $blank = sub { my ($s) = @_; $s =~ tr/\n/ /c; return $s };
    $inner =~ s/($STRING)|($COMMENT)/defined $1 ? $1 : $blank->($2)/ge;
    # ["skip"]: のように、角括弧で書いた名前は残す
    $inner =~ s/($BRACES|$BRACKETS|$PARENS)/my $s = $1; $s =~ m{\A\[\s*["'`]$OPTION["'`]\s*\]\z} ? $s : $blank->($s)/ge;
    my @offsets;
    while ($inner =~ /(?:\A|,)\s*(?:\[\s*)?["'`]?($OPTION)["'`]?(?:\s*\])?\s*(?=[:,]|\z)(?!:\s*(?:false|undefined)\s*(?:,|\z))/g) {
        push @offsets, 1 + $-[1];
        pos($inner) = $+[1];
    }
    return @offsets;
}

sub git {
    my @args = @_;
    open my $pipe, '-|', 'git', @args or fail("git $args[0] を動かせません: $!");
    binmode $pipe;
    my $output = do { local $/; <$pipe> };
    close $pipe or fail("git $args[0] が失敗しました");
    return defined $output ? $output : '';
}

sub fail {
    my ($reason) = @_;
    print STDERR "find-skipped-frontend-tests: $reason\n";
    exit 2;
}
