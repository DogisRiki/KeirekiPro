#!/usr/bin/env perl
# =====================================================================
# PR で足したか変えたコメントを一覧にし、審査役に渡す材料のファイルを作る(list-comments.sh が呼ぶ)
#
# 使い方と終了コードは list-comments.sh の冒頭に書いた。ほかに、次の形で1つのファイルのコメントだけを書き出す。
#   perl list-comments.pl --dump <ファイル>
#   1件を「始めの行-終わりの行<TAB>文字列の中なら data、ほかは code<TAB>コメントの JSON の文字列」の1行にする
#
# コメントかどうかを決めきれない行は、一覧に出す。出しすぎた行は審査役が「残す」と判定するだけで済み、
# 出し漏らしたコメントは誰も見ないためである。文字列やヒアドキュメントの中に書いた別の言語のコメントも、同じ理由で出す。
# =====================================================================
use strict;
use warnings;
use Cwd ();
use Encode ();
use File::Path ();
use JSON::PP ();

binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

use constant BEFORE      => 10;
use constant AFTER       => 25;
use constant LINE_LIMIT  => 300;
# 1つの材料のファイルの文字数の目安。Read の道具が1回で読める量(25,000トークン)に収める
use constant CHUNK_CHARS => 24_000;
use constant CHUNK_ITEMS => 40;
# 道具が生成したファイルの印(sqlc・oapi-codegen と、orval)
use constant GENERATED   => qr/\A(?:[^\n]*\n){0,9}[^\n]*(?:Code generated [^\n]*DO NOT EDIT|Do not edit manually)/;

sub u { return Encode::decode('UTF-8', $_[0]) }
sub b { return Encode::encode('UTF-8', $_[0]) }
sub fail { print STDERR '[list-comments] ', u($_[0]), "\n"; exit 3 }

# コメントの書き方の種類。コメントを書かないファイルは undef を返す
sub kind_of {
    my ($path, $text) = @_;
    my ($name) = $path =~ m{([^/]+)\z};
    $name =~ s/\.(?:fixture|example|sample)\z//;
    return undef if $name =~ /\.(?:md|markdown|sum|pem|baseline)\z/ || $name eq 'pnpm-lock.yaml' || $name eq 'actions.lock';
    return 'js'     if $name =~ /\.[cm]?[jt]sx?\z/;
    return 'go'     if $name =~ /\.(?:go|mod|work|proto)\z/;
    return 'json'   if $name =~ /\.json[c5]?\z/;
    return 'css'    if $name =~ /\.css\z/;
    return 'scss'   if $name =~ /\.(?:scss|less)\z/;
    return 'hcl'    if $name =~ /\.(?:tf|tfvars|hcl)\z/;
    return 'sql'    if $name =~ /\.sql\z/;
    return 'markup' if $name =~ /\.(?:html?|xml|svg|rdf|tmpl|vue)\z/ || $text =~ /\A\x{FEFF}?\s*<(?:\?xml|!DOCTYPE)/i;
    return 'yaml'   if $name =~ /\.ya?ml\z/;
    return 'perl'   if $name =~ /\.(?:pl|pm|t)\z/;
    return 'sh'     if $name =~ /\.(?:sh|bash|zsh)\z/ || $text =~ /\A#![^\n]*\b(?:ba|z|da)?sh\b/;
    return 'hash'
        if $name =~ /\A(?:Dockerfile|Makefile|CODEOWNERS|\.env|\.git|\.docker|\.prettier|\.worktree|\.editorconfig|\.npmrc|requirements)/
        || $name =~ /\.(?:dockerfile|mk|toml|ini|conf|properties|env|py|rb)\z/
        || $text =~ /\A#!/;
    return 'other';
}

# 正規表現の始まりになれる語。ほかの語のあとの / は割り算である
my %BEFORE_REGEX = map { $_ => 1 } qw(return typeof case in of delete void throw new else do await yield instanceof);

# すぐあとに文字列を書ける語。ほかの語のあとの引用符は、JSX の文の中にある
my %BEFORE_STRING = (%BEFORE_REGEX, map { $_ => 1 } qw(from import export default extends as satisfies keyof readonly is));

# scan_ で始まる関数が返すコメントの1件は、[始めの位置, 終わりの位置, 文字列の中か] である
sub scan_c {
    my ($s, $kind) = @_;
    my @out;
    my @template;    # テンプレートの文字列の ${ } の中の、閉じていない { の数
    my $prev = '';
    my $js   = $kind eq 'js';
    my $in_text = 0;    # JSX の文の中の引用符を、文字列の始まりと読んだかもしれない
    my $after_text = sub { return $prev =~ /\A[>})\].]\z/ || ($prev =~ /\A[\w\$]+\z/ && !$BEFORE_STRING{$prev}) };

    my $template_body = sub {
        $s =~ /\G(?:\\.|[^`\\\$]|\$(?!\{))*/gcs;
        if ($s =~ /\G\$\{/gc) { push @template, 0; $prev = '{' }
        else                  { $s =~ /\G`/gc; $prev = 'x' }
    };

    pos($s) = 0;
    while (pos($s) < length $s) {
        next if $s =~ /\G\s+/gc;
        my $at = pos $s;
        if ($s =~ m{\G//}gc) {
            # 引用符の外に書いた URL の // をコメントにしない
            next if ($js || $kind eq 'scss') && substr($s, $at < 8 ? 0 : $at - 8, $at < 8 ? $at : 8) =~ /(?:\b(?:https?|wss?|ftp|file):|\burl\()\z/;
            if ($kind eq 'css') { next }
            $s =~ /\G[^\n]*/gc;
            push @out, [ $at, pos($s), 0 ];
            next;
        }
        if ($s =~ m{\G/\*.*?\*/}gcs) { push @out, [ $at, pos($s), 0 ]; next }
        if ($kind eq 'hcl' && $s =~ /\G#[^\n]*/gc) { push @out, [ $at, pos($s), 0 ]; next }
        # 閉じていない " と ' は行の終わりで切る。JSX の文に書いた ' から先を、すべて文字列と読まないためである
        $in_text = 1 if $js && $s =~ /\G(?:["']|(?<=\s)`)/ && $after_text->();
        $in_text = 1 if $js && $s =~ /\G(?:"(?:\\.|[^"\\\n])*|'(?:\\.|[^'\\\n])*)(?:\n|\z)/s;
        if ($s =~ /\G"(?:\\.|[^"\\\n])*"?/gcs) { $prev = 'x'; next }
        if ($kind ne 'hcl' && $s =~ /\G'(?:\\.|[^'\\\n])*'?/gcs) { $prev = 'x'; next }
        if ($kind eq 'go' && $s =~ /\G`[^`]*`?/gc) { $prev = 'x'; next }
        if ($js) {
            if ($s =~ /\G`/gc) { $template_body->(); next }
            if (@template && $s =~ /\G\{/gc) { $template[-1]++; $prev = '{'; next }
            if (@template && $s =~ /\G\}/gc) {
                if ($template[-1] == 0) { pop @template; $template_body->() }
                else                    { $template[-1]--; $prev = '}' }
                next;
            }
            if (   $s =~ m{\G/}
                && ($prev eq '' || $prev =~ /\A[(\[{,;=:!&|?+\-*%^~]\z/ || $prev eq '=>' || $BEFORE_REGEX{$prev})
                && $s =~ m{\G/(?:\\[^\n]|\[(?:\\[^\n]|[^\]\\\n])*\]|[^/\\\[\n])+/[a-z]*}gc)
            {
                $prev = 'x';
                next;
            }
        }
        if ($s =~ /\G([\w\$]+)/gc) { $prev = $1;   next }
        if ($s =~ /\G=>/gc)        { $prev = '=>'; next }
        $s =~ /\G(.)/gcs;
        $prev = $1;
    }
    push @out, mid_line_comments($s) if $in_text;
    return @out;
}

# シェルの引用符とヒアドキュメントを行をまたいでたどり、コメントと、文字列の中にある行の番号を返す
sub scan_sh {
    my ($s) = @_;
    my (@out, %data, @heredoc);
    my @state = ({ quote => 0, depth => 0 });
    my $line_at = sub { return 1 + (substr($s, 0, $_[0]) =~ tr/\n//) };
    my $mark    = sub {
        my ($from, $to) = @_;
        return if index(substr($s, $from, $to - $from), "\n") < 0;
        $data{$_} = 1 for $line_at->($from) + 1 .. $line_at->($to);
    };
    pos($s) = 0;
    while (pos($s) < length $s) {
        my $at = pos $s;
        if ($state[-1]{quote}) {
            next if $s =~ /\G(?:\\.|[^"\\\$])+/gcs;
            if ($s =~ /\G"/gc) { $mark->((pop @state)->{from}, pos $s); next }
            if ($s =~ /\G\$\(/gc) { push @state, { quote => 0, depth => 0 }; next }
            $s =~ /\G./gcs;
            next;
        }
        if ($s =~ /\G\n/gc) {
            while (my $end = shift @heredoc) {
                my $from = pos $s;
                last unless $s =~ /\G(?:.*?\n)??[ \t]*\Q$end\E(?=\n|\z)/gcs;
                $data{$_} = 1 for $line_at->($from) .. $line_at->(pos $s);
            }
            next;
        }
        next if $s =~ /\G\\./gcs;
        if ($s =~ /\G\$'(?:\\.|[^'\\])*'?/gcs || $s =~ /\G'[^']*'?/gc) { $mark->($at, pos $s); next }
        if ($s =~ /\G"/gc) { push @state, { quote => 1, from => $at }; next }
        # 終わりの語が見つからない << は、算術式のシフトとして読む
        if ($s =~ /\G<<(?!<)-?[ \t]*\\?(['"]?)([A-Za-z_]\w*)\1/gc) {
            my $end = $2;
            push @heredoc, $end if substr($s, pos $s) =~ /\n[ \t]*\Q$end\E(?:\n|\z)/;
            next;
        }
        if (($at == 0 || substr($s, $at - 1, 1) =~ /[\s;()&|]/) && $s =~ /\G#[^\n]*/gc) { push @out, [ $at, pos($s), 0 ]; next }
        if ($s =~ /\G\(/gc) { $state[-1]{depth}++; next }
        if ($s =~ /\G\)/gc) {
            if ($state[-1]{depth} > 0) { $state[-1]{depth}-- }
            elsif (@state > 1)         { pop @state }
            next;
        }
        $s =~ /\G(?:[^\s\\\$'"<#()]+|.)/gcs;
    }
    return (\@out, \%data);
}

# 1行の中の、引用符の外にある # の位置。
# 閉じていない引用符と、文字か / のすぐあとの引用符(don't や s/'//)は、引用符でない文字として読む
sub hash_in_line {
    my ($line, $kind) = @_;
    # 空白のすぐあとでない # は、シェルでは区切りの記号のあとだけ、Perl や TOML ではほとんどの記号のあとでコメントになる
    my $mark =
          $kind eq 'yaml' ? qr/(?<=[ \t])#/
        : $kind eq 'sh'   ? qr/(?<=[ \t;()&|])#/
        : $kind eq 'hash' ? qr/(?<=[ \t;)\]\}"',>`])#|(?<=\/)#(?!\/)|(?<=\w)#/
        :                   qr/(?<=[ \t;)\]\}"',>`])#|(?<=\/)#(?!\/)|(?<=\w)#(?=\s)/;
    pos($line) = 0;
    while (pos($line) < length $line) {
        my $at = pos $line;
        next if $line =~ /\G(?:\\.|(?<![\w\/])(?:'[^']*'|"(?:\\.|[^"\\])*")|[^#\\'"]+)/gc;
        return $at if $at == 0 && $line =~ /\G#/;
        return $at if $line =~ /\G$mark/;
        $line =~ /\G./gc if pos($line) == $at;
    }
    return undef;
}

sub scan_hash {
    my ($s, $kind) = @_;
    my ($shell, $data) = $kind eq 'sh' ? scan_sh($s) : ([], {});
    my %at_line;
    my ($line_no, $offset) = (0, 0);
    my @start;
    for my $line (split /\n/, $s, -1) {
        $line_no++;
        push @start, $offset;
        my $at = hash_in_line($line, $kind);
        # 文字列の中の「#123」は、Issue か PR の番号である
        if (defined $at && substr($line, $at) !~ /\A#!\// && !($data->{$line_no} && substr($line, $at) =~ /\A#\d/)) {
            $at_line{$line_no} = [ $offset + $at, $offset + length $line, $data->{$line_no} ? 1 : 0 ];
        }
        $offset += 1 + length $line;
    }
    my $i = 0;
    for my $c (@$shell) {
        $i++ while $i < $#start && $start[ $i + 1 ] <= $c->[0];
        next if substr($s, $c->[0], 3) eq '#!/';
        my $known = $at_line{ $i + 1 };
        $at_line{ $i + 1 } = $c if !$known || $c->[0] < $known->[0];
    }
    my @out = map { $at_line{$_} } sort { $a <=> $b } keys %at_line;
    if ($kind eq 'perl') {
        while ($s =~ /^=[a-z]\w*.*?(?:^=cut\b[^\n]*|\z)/gms) { push @out, [ $-[0], $+[0], 0 ] }
    }
    # ワークフローの中に書いた JavaScript のコメント。jq の「// 既定の値」は除く
    if ($kind eq 'yaml') {
        while ($s =~ m{(?<=[ \t;])(//[ \t]++(?!empty\b|null\b|true\b|false\b)[^\s"'\\\d.\$([\{][^\n]*)}g) { push @out, [ $-[1], $+[1], 1 ] }
    }
    return @out;
}

sub scan_sql {
    my ($s) = @_;
    my @out;
    while ($s =~ m{\G(?:(--[^\n]*|/\*.*?\*/)|'(?:''|[^'])*'|"[^"]*"|[^-/'"]+|.)}gcs) {
        push @out, [ $-[1], $+[1], 0 ] if defined $1;
    }
    return @out;
}

sub scan_markup {
    my ($s) = @_;
    my @out;
    while ($s =~ m[(<!--.*?-->|\{\{-?\s*/\*.*?\*/\s*-?\}\}|(?<![^\s\{;>])/\*.*?\*/)]gs) { push @out, [ $-[1], $+[1], 0 ] }
    return @out, mid_line_comments($s);
}

# 行の始めにあるコメントの記号。文字列の中に書いた別の言語のコメントと、読み違えた箇所のコメントを拾う
sub scan_line_starts {
    my ($s, $kind) = @_;
    my $re =
          $kind eq 'json'  ? undef
        : $kind =~ /css\z/ ? undef
        : $kind eq 'other' ? qr{(?:#(?!!/)|//|--[ \t]|;|<!--)[^\n]*|/\*.*?(?:\*/|\z)}s
        :                    qr{(?://|--[ \t]+[^\s"\$]|<!--)[^\n]*|/\*(?=[\s*]).*?(?:\*/|\n)}s;
    return unless $re;
    my @out;
    while ($s =~ /^[ \t]*($re)/gm) { push @out, [ $-[1], $+[1], 1 ] }
    return @out;
}

# 引用符を見ずに、行の途中のコメントの記号を拾う
sub mid_line_comments {
    my ($s) = @_;
    my @out;
    while ($s =~ m{((?<![:/"'=(])//[^\n]*|(?<=:)//(?=[ \t])[^\n]*|/\*(?!["'`]).*?\*/)}gs) { push @out, [ $-[1], $+[1], 1 ] }
    return @out;
}

# 続いた行コメントは1件にまとめる。
# 1件は {l1, l2, text, data}。text は、字下げを除いたコメントの文で、前の版のコメントと同じかを比べるときにも使う
sub comments_of {
    my ($path, $s) = @_;
    my $kind = kind_of($path, $s) // return;
    my @raw =
          $kind =~ /\A(?:js|go|json|s?css|hcl)\z/        ? scan_c($s, $kind)
        : $kind =~ /\A(?:sh|perl|yaml|hash)\z/         ? scan_hash($s, $kind)
        : $kind eq 'sql'                               ? scan_sql($s)
        : $kind eq 'markup'                            ? scan_markup($s)
        :                                                ();
    push @raw, scan_line_starts($s, $kind);
    @raw = sort { $a->[0] <=> $b->[0] || $a->[2] <=> $b->[2] } @raw;

    my @start = (0);
    push @start, pos $s while $s =~ /\n/g;
    my ($i, $end) = (0, -1);
    my @out;
    for my $r (@raw) {
        my ($from, $to, $data) = @$r;
        next if $from < $end;
        $end = $to;
        $i++ while $i < $#start && $start[ $i + 1 ] <= $from;
        my $text = substr $s, $from, $to - $from;
        $text =~ s/\s+\z//;
        my $before = substr $s, $start[$i], $from - $start[$i];
        my $l1     = $i + 1;
        my $l2     = $l1 + ($text =~ tr/\n//);
        $text =~ s/[ \t]+$//gm;
        $text =~ s/^[ \t]+//gm;
        my ($mark) = $text =~ m{\A(//|#|--|;)};
        my $alone = $before =~ /\A[ \t]*\z/ && defined $mark;
        my $last = $out[-1];
        if ($alone && $last && $last->{alone} && $last->{mark} eq $mark && $last->{col} == length $before && $last->{l2} == $l1 - 1) {
            $last->{l2} = $l2;
            $last->{text} .= "\n$text";
            next;
        }
        push @out, { l1 => $l1, l2 => $l2, text => $text, data => $data, alone => $alone, mark => $mark, col => length $before };
    }
    return @out;
}

# 引数と出力はバイト列
sub git_out {
    my (@args) = @_;
    open my $fh, '-|', 'git', @args or fail("git を動かせない: $!");
    binmode $fh;
    local $/;
    my $out = <$fh>;
    close $fh or return undef;
    return $out // '';
}

sub as_text {
    my ($bytes) = @_;
    return undef if index($bytes, "\0") >= 0;
    my $s = Encode::decode('UTF-8', $bytes);
    $s =~ s/\r\n/\n/g;
    return $s;
}

sub slurp {
    my ($path) = @_;
    open my $fh, '<:raw', $path or fail("読めない: $path: $!");
    local $/;
    my $s = <$fh>;
    close $fh;
    return $s // '';
}

sub spew {
    my ($path, $text) = @_;
    open my $fh, '>:raw', $path or fail("書けない: $path: $!");
    print {$fh} b($text);
    close $fh or fail("書けない: $path: $!");
}

# コメントの決まりを、審査のたびに CLAUDE.md から写す。写しを別のファイルに持つと、決まりを直したときに食い違うためである
sub rules_of {
    my ($top) = @_;
    my $s = as_text(slurp("$top/CLAUDE.md"));
    my $head = u('コードのコメント');
    my $tail = u('次の決まりで書く');
    $s =~ /^(-[ ]\Q$head\E[^\n]*\Q$tail\E[^\n]*\n(?:[ \t]+[^\n]*(?:\n|\z))+)/m
        or fail('CLAUDE.md から、「コードのコメント」で始まり「次の決まりで書く」と書かれた箇条を読めない');
    return $1;
}

# 基準から変わったファイルの [今のパス, 前のパス(新しいファイルは undef)]
sub changed_files {
    my ($base) = @_;
    my @out;
    my $diff = git_out('diff', '--name-status', '-M', '-z', '--no-ext-diff', $base, '--') // fail('変わったファイルの一覧を読めない');
    my @f = split /\0/, $diff;
    while (@f) {
        my $status = shift @f;
        my $old    = shift @f;
        my $new    = $status =~ /\A[RC]/ ? shift @f : $old;
        next if $status =~ /\AD/;
        push @out, [ $new, $status =~ /\AA/ ? undef : $old ];
    }
    my $others = git_out('ls-files', '-z', '--others', '--exclude-standard') // fail('git に無いファイルの一覧を読めない');
    push @out, [ $_, undef ] for split /\0/, $others;
    return sort { $a->[0] cmp $b->[0] } @out;
}

sub added_lines {
    my ($base, $new, $old) = @_;
    my %added;
    my $diff = git_out('diff', '-U0', '-M', '--no-ext-diff', '--no-textconv', '--no-color', $base, '--', $new, defined $old && $old ne $new ? $old : ())
        // fail("差分を読めない: $new");
    while ($diff =~ /^@@ -\S+ \+(\d+)(?:,(\d+))? @@/gm) {
        $added{$_} = 1 for $1 .. $1 + ($2 // 1) - 1;
    }
    return \%added;
}

# 前の版に同じ文のコメントがあれば、場所か字下げが変わっただけなので除く
sub changed_comments {
    my ($base, $new, $old) = @_;
    return if -l $new || !-f $new;
    my $text = as_text(slurp($new)) // return;
    my @now = comments_of(u($new), $text) or return;
    my $added;
    if (defined $old) {
        $added = added_lines($base, $new, $old);
        my $before = git_out('show', '--no-textconv', "$base:$old") // fail("前の版を読めない: $old");
        my $before_text = as_text($before);
        my %left;
        $left{ $_->{text} }++ for defined $before_text ? comments_of(u($old), $before_text) : ();
        for my $c (@now) { $c->{touched} = grep({ $added->{$_} } $c->{l1} .. $c->{l2}) ? 1 : 0 }
        # 同じ文のコメントを足したときに、前からあるほうでなく、足したほうを残す
        for my $c (sort { $a->{touched} <=> $b->{touched} || $a->{l1} <=> $b->{l1} } @now) {
            $c->{same} = 1 if ($left{ $c->{text} } // 0) > 0 && $left{ $c->{text} }--;
        }
    }
    my @lines = split /\n/, $text, -1;
    pop @lines if @lines && $lines[-1] eq '';
    my $generated = $text =~ GENERATED ? 1 : 0;
    return map { { %$_, path => u($new), generated => $generated, lines => \@lines, added => $added } } grep { !$_->{same} } @now;
}

# 審査役に見せる1件
sub render {
    my ($c) = @_;
    my $n     = $c->{number};
    my $lines = $c->{lines};
    my ($before, $after) = $c->{generated} ? (0, 0) : (BEFORE, AFTER);
    my $from  = $c->{l1} - $before < 1       ? 1               : $c->{l1} - $before;
    my $to    = $c->{l2} + $after > @$lines ? scalar @$lines : $c->{l2} + $after;
    my $range = $c->{l1} == $c->{l2} ? $c->{l1} : "$c->{l1}-$c->{l2}";
    my $out   = "### $n. `$c->{path}:$range`\n\n";
    $out .= u("この行は、文字列かヒアドキュメントの中にある。\n\n") if $c->{data};
    $out .= u("このファイルは、道具が生成した。\n\n") if $c->{generated};
    $out .= "~~~text\n";
    for my $l ($from .. $to) {
        my $in   = $l >= $c->{l1} && $l <= $c->{l2};
        my $body = $lines->[ $l - 1 ];
        $body = substr($body, 0, LINE_LIMIT) . u('…(以下は略)') if !$in && length $body > LINE_LIMIT;
        $out .= sprintf "%s%s%5d| %s\n", $in ? '>' : ' ', !$c->{added} || $c->{added}{$l} ? '+' : ' ', $l, $body;
    }
    return "$out~~~\n\n";
}

sub usage { fail("使い方: list-comments.sh --out <フォルダ> [--base <コミット>] [--after <前のフォルダ> [--fixed <番号>,...]]") }

sub main {
    my %opt;
    while (@ARGV) {
        my $k = shift @ARGV;
        usage() unless $k =~ /\A--(out|base|after|fixed|dump)\z/ && @ARGV && length $ARGV[0];
        $opt{$1} = shift @ARGV;
    }
    if (defined $opt{dump}) {
        my $json = JSON::PP->new->allow_nonref;
        printf "%d-%d\t%s\t%s\n", $_->{l1}, $_->{l2}, $_->{data} ? 'data' : 'code', $json->encode($_->{text})
            for comments_of(u($opt{dump}), as_text(slurp($opt{dump})) // '');
        return 0;
    }
    usage() if !defined $opt{out} || (defined $opt{fixed} && !defined $opt{after});
    usage() if defined $opt{fixed} && $opt{fixed} !~ /\A\d+(?:,\d+)*\z/;

    my $json = JSON::PP->new->utf8->canonical;
    my ($prev, %judged) = ({ comments => [] });
    if (defined $opt{after}) {
        $prev = eval { $json->decode(slurp("$opt{after}/list.json")) } || fail("前の一覧を読めない: $opt{after}/list.json");
    }
    File::Path::make_path($opt{out});
    -d $opt{out} or fail("フォルダを作れない: $opt{out}");
    my $out_dir = $opt{out} =~ m{\A(?:/|[A-Za-z]:)} ? $opt{out} : Cwd::getcwd() . "/$opt{out}";
    # Read の道具は、Git Bash の /c/... の形のパスを読めない
    $out_dir =~ s{\A/([a-z])/}{\U$1\E:/} if $^O =~ /\A(?:cygwin|msys)\z/;
    my $top = git_out('rev-parse', '--show-toplevel') // fail('git の作業フォルダの中で動かす');
    chomp $top;
    chdir $top or fail("作業フォルダの最上位に移れない: $top");

    my $base = defined $opt{base}
        ? git_out('rev-parse', '--verify', '--quiet', "$opt{base}^{commit}") // fail("基準のコミット $opt{base} が無い")
        : git_out('merge-base', 'origin/main', 'HEAD') // fail('origin/main との分かれ目を求められない');
    chomp $base;
    my $rules = rules_of($top);
    my @found = map { changed_comments($base, @$_) } changed_files($base);

    my %fixed = map { $_ => 1 } split /,/, $opt{fixed} // '';
    my %known = map { $_->{number} => 1 } @{ $prev->{comments} };
    for my $n (sort { $a <=> $b } keys %fixed) { fail("前の一覧に $n 番のコメントが無い") unless $known{$n} }
    my %must_go;
    for my $c (@{ $prev->{comments} }) {
        my $key = "$c->{path}\0$c->{text}";
        if ($fixed{ $c->{number} } || $c->{must_go}) { $c->{must_go} = JSON::PP::true(); push @{ $must_go{$key} }, $c->{number} }
        else                                         { $judged{$key}++ }
    }
    my (@new, @left);
    for my $c (@found) {
        my $key = "$c->{path}\0$c->{text}";
        if (($judged{$key} // 0) > 0) { $judged{$key}--; next }
        if ($must_go{$key} && @{ $must_go{$key} }) { push @left, [ shift @{ $must_go{$key} }, $c ]; next }
        push @new, $c;
    }
    if (@left) {
        print u("「消す」と判定されたコメントが残っている。直してから、もう1度動かす:\n");
        print "  $_->[0]. $_->[1]{path}:$_->[1]{l1}\n" for @left;
        return 1;
    }

    my $number = 0;
    for (@{ $prev->{comments} }) { $number = $_->{number} if $_->{number} > $number }
    $_->{number} = ++$number for @new;

    opendir my $dh, $out_dir or fail("フォルダを読めない: $out_dir");
    unlink map { "$out_dir/$_" } grep { /\Acomments-\d+\.md\z/ } readdir $dh;
    closedir $dh;

    my (@chunks, $size);
    for my $c (@new) {
        my $body = render($c);
        if (!@chunks || @{ $chunks[-1] } >= CHUNK_ITEMS || $size + length $body > CHUNK_CHARS) { push @chunks, []; $size = length $rules }
        push @{ $chunks[-1] }, [ $c->{number}, $body ];
        $size += length $body;
    }
    printf u("審査するコメント: %d件\n"), scalar @new;
    my $file_no = 0;
    for my $chunk (@chunks) {
        my $name = sprintf 'comments-%d.md', ++$file_no;
        my ($first, $last) = ($chunk->[0][0], $chunk->[-1][0]);
        spew("$out_dir/$name",
            u("# 審査するコメント\n\nコメントの数: ") . @$chunk . u("件(${first}番から${last}番)\n\n## コメントの決まり\n\n") . $rules
                . u("\n## コメント\n\n") . join '', map { $_->[1] } @$chunk);
        printf u("材料: %s(%d番から%d番の%d件)\n"), u($out_dir) . "/$name", $first, $last, scalar @$chunk;
    }
    print "  $_->{number}. $_->{path}:$_->{l1}\n" for @new;

    my @all = (@{ $prev->{comments} }, map { { number => $_->{number}, path => $_->{path}, text => $_->{text} } } @new);
    spew("$out_dir/list.json", Encode::decode('UTF-8', $json->encode({ comments => \@all })));
    return 0;
}

exit main() unless caller;
1;
