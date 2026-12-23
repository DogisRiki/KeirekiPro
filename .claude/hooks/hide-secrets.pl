#!/usr/bin/env perl
# =====================================================================
# 開発用の秘密の値(docker/localstack/.env.local の値)を、Claude の会話に出さないフック
#
# PreToolUse(Bash|PowerShell|Monitor): .env.local の中身を出すコマンドと、.env.local の入ったフォルダを
#   たどって検索するコマンドを、動かす前に止める(exit 2)。
# PostToolUse(すべての道具): 道具の出力にある秘密の値を、Claude に渡る前に「[伏せた秘密の値]」に置き換える。
# PostToolUseFailure(すべての道具): 失敗した道具の出力は、Claude Code の仕様で置き換えられない。
#   値が出たときは、所有者に作り直しを頼むよう Claude に伝える。
#
# 失敗したコマンドの出力を伏せられないので、出しやすいコマンドは PreToolUse で先に止める。
# コマンドの文字だけで判定するため、変数に入れたパスやスクリプトの中の読み取りは止められない。
# その出力は PostToolUse が伏せる。
#
# 値は、本体のフォルダとすべての worktree の .env.local から、動くたびに読む。
# 前提: perl(JSON::PP)。値を読めないときと入力を読めないときは、道具を止めない。
# =====================================================================
use strict;
use warnings;
use JSON::PP ();

my $REL = 'docker/localstack/.env.local';
my $MASK = '[伏せた秘密の値]';
my $FOLD = $^O =~ /\A(?:MSWin32|msys|cygwin|darwin)\z/;

binmode STDIN;
binmode STDOUT;
binmode STDERR;

my $in = do { local $/; <STDIN> } // '';
my $json = JSON::PP->new->utf8->allow_nonref;

my $dir = norm($ENV{CLAUDE_PROJECT_DIR} // '');
my @files = $dir eq '' ? () : grep { -f $_ } map { "$_/$REL" } work_folders($dir);
exit 0 unless @files;

if ($in =~ /"hook_event_name"\s*:\s*"PreToolUse"/) {
    my $d = eval { $json->decode($in) } or exit 0;
    # 道具の入力や出力の中に、同じ綴りが入っていることがある
    if ($d->{hook_event_name} eq 'PreToolUse') { before($d); exit 0 }
}

my %secrets = secrets(@files);
my @found = grep { index($in, quoted($_)) >= 0 } sort { length $b <=> length $a || $a cmp $b } keys %secrets;
exit 0 unless @found;
my $d = eval { $json->decode($in) } or exit 0;
if ($d->{hook_event_name} eq 'PostToolUse') { hide($d) }
elsif ($d->{hook_event_name} eq 'PostToolUseFailure') { warn_leak($d) }
exit 0;

sub hide {
    my ($d) = @_;
    my $text = $json->encode($d->{tool_response});
    my $hidden = 0;
    for my $s (@found) {
        my $q = quoted($s);
        $hidden += ($text =~ s/\Q$q\E/$MASK/g) || 0;
    }
    return unless $hidden;
    my $note = $json->encode(utf8_text('出力にあった開発用の秘密の値を「' . $MASK . '」に置き換えた。'
        . '元の値を別の方法で読まない。置き換えた文字をファイルに書き戻さない。'));
    print qq({"hookSpecificOutput":{"hookEventName":"PostToolUse","updatedToolOutput":$text,"additionalContext":$note}});
}

sub warn_leak {
    my ($d) = @_;
    my $error = $json->encode($d->{error} // '');
    my %names = map { $secrets{$_} => 1 } grep { index($error, quoted($_)) >= 0 } @found;
    return unless %names;
    my $note = $json->encode(utf8_text('失敗したコマンドの出力に、開発用の秘密の値(' . join('、', sort keys %names)
        . ')が出た。値を書き写さず、項目の名前と、値の作り直しが要ることを、所有者に必ず伝える。'));
    print qq({"hookSpecificOutput":{"hookEventName":"PostToolUseFailure","additionalContext":$note}});
}

sub utf8_text { my ($s) = @_; utf8::decode($s); return $s }

# JSON の文字列の中での書き方(前後の引用符は除く)
sub quoted { return substr($json->encode($_[0]), 1, -1) }

sub slurp {
    my ($f) = @_;
    open my $fh, '<:raw', $f or return '';
    local $/;
    return <$fh> // '';
}

# 本体のフォルダと、すべての worktree の最上位
sub work_folders {
    my ($dir) = @_;
    my $main = $dir;
    if (-f "$dir/.git" && slurp("$dir/.git") =~ m{\Agitdir:\s*(.+?)/\.git/worktrees/[^/]+\s*\z}) { $main = norm($1) }
    my %seen = map { $_ => 1 } $dir, $main;
    if (opendir my $dh, "$main/.git/worktrees") {
        for my $name (readdir $dh) {
            next if $name =~ /\A\./;
            $seen{ norm($1) } = 1 if slurp("$main/.git/worktrees/$name/gitdir") =~ m{\A(.+)/\.git\s*\z};
        }
    }
    return sort keys %seen;
}

# 秘密の値 => 項目の名前。公開してよい項目(ID や URL)と、短い値と、見本のファイルにある値は除く。
# 短い値まで伏せると、値と同じ綴りのふつうの語まで置き換わるためである
sub secrets {
    my (%all, %sample);
    for my $f (@_) {
        $sample{ $_->[1] } = 1 for entries("$f.example");
        for my $e (entries($f)) {
            my ($key, $value) = @$e;
            next if $key =~ /_(?:ID|URL|HOST|PORT|REGION)\z/ || length $value < 12;
            $all{$value} = $key;
        }
    }
    delete @all{ keys %sample };
    return %all;
}

sub entries {
    my ($f) = @_;
    my @out;
    for (split /\r?\n/, slurp($f)) {
        my ($key, $value) = /\A\s*(?:export\s+)?([A-Za-z_]\w*)\s*=\s*(.*?)\s*\z/ or next;
        $value =~ s/\A(["'])(.*?)\1.*\z/$2/ or $value =~ s/\s+#.*\z//;
        push @out, [$key, $value];
    }
    return @out;
}

# --- 動かす前に止める ---

sub before {
    my ($d) = @_;
    my $command = $d->{tool_input}{command} // '';
    return if ref $command || $command eq '';
    utf8::encode($command);
    my $powershell = ($d->{tool_name} // '') eq 'PowerShell';
    my $cwd = norm($d->{cwd} // $dir);
    utf8::encode($cwd) if utf8::is_utf8($cwd);

    # ヒアドキュメントの中身は、コマンドではなく書き込む文である
    $command =~ s/<<-?\s*(["']?)(\w+)\1([^\n]*)\n.*?\n\s*\2(?=\n|\z)/$3/gs;

    my $walks = $powershell && $command =~ /\s-r(?:ec(?:urse)?)?\b/i
        && $command =~ /(?<![\w-])(?:gc|get-content|sls|select-string)(?![\w-])/i;
    my $limits = $command =~ /-(?:Exclude|Include|Filter)\s/i;
    for my $words (segments($command, $powershell)) {
        my @w = @$words;
        shift @w while @w && $w[0] =~ /\A(?:\w+=.*|sudo|command|time|xargs|do|then|else|if|!)\z/s;
        next unless @w;
        my $name = lc $w[0];
        $name =~ s{\A.*[/\\]}{};
        $name =~ s/\.exe\z//;
        if ($name =~ /\A(?:cd|pushd|set-location|sl)\z/) {
            $cwd = resolve($w[1], $cwd) if defined $w[1];
            next;
        }
        my (@options, @args);
        for (@w[1 .. $#w]) { if (/\A-./) { push @options, $_ } elsif (!/\A\d?[<>]/) { push @args, $_ } }
        my $grep = $name =~ /\A(?:[ef]?grep|rg)\z/;

        if ($name =~ /\A(?:cat|tac|head|tail|less|more|nl|sed|g?awk|[ef]?grep|rg|sort|uniq|cut|od|xxd|hexdump|strings|diff|base64|tee|type|gc|get-content|sls|select-string)\z/) {
            for my $arg (@args) {
                stop("$arg の中身を出すコマンドである。") if reaches($arg, $cwd, 0);
            }
        }
        my $recursive = $name eq 'rg' ? grep { /\A(?:-\w*uu|--no-ignore\z)/ } @options
            : $grep ? grep { /\A-(?:[A-Za-z]*[rR]|-recursive\z|-dereference-recursive\z)/ } @options
            : $walks && !$limits && $name =~ /\A(?:gci|get-childitem|dir|ls|sls|select-string|gc|get-content)\z/;
        next unless $recursive;
        next if grep { /\A--(?:exclude|include|glob)=/ && (/\A--exclude=.*env/ || /\A--(?:include|glob)=(?!.*env)/) } @options;
        shift @args if $grep && !grep { /\A(?:-[A-Za-z]*[ef]|--regexp|--file)/ } @options;
        for my $arg (@args ? @args : '.') {
            stop("$arg の下には $REL があり、たどる検索が中身を出す。") if reaches($arg, $cwd, 1);
        }
    }
}

sub stop {
    my ($why) = @_;
    print STDERR "開発用の秘密の値が会話に出るので、コマンドを止めた。$why\n",
        "- 検索は git grep か Grep の道具で行う。grep -r を使うときは --exclude='.env*' を付ける。\n",
        "- 項目の名前は $REL.example で読む。値が正しいかは bash .claude/scripts/parallel/check-oidc.sh で確かめる。\n",
        "- 別のコマンドかスクリプトで値を読まない。\n";
    exit 2;
}

# コマンドを、; | & ( ) と改行で区切った語の並びに分ける。引用符の中では区切らない
sub segments {
    my ($c, $powershell) = @_;
    # PowerShell では \ はパスの区切りで、次の文字を打ち消さない
    my $bare = $powershell ? qr/[^\s"';|&()]/ : qr/\\.|[^\s"'\\;|&()]/s;
    my @out = ([]);
    while ($c =~ /\G(?:([^\S\n]+)|([\n;|&()]+)|((?:"(?:\\.|[^"\\])*"|'[^']*'|$bare)+)|(.))/gs) {
        my ($op, $word) = ($2, $3);
        if (defined $op) { push @out, [] }
        elsif (defined $word) {
            $word =~ s/"((?:\\.|[^"\\])*)"|'([^']*)'/$1 \/\/ $2/ge;
            push @{ $out[-1] }, $word;
        }
    }
    return grep { @$_ } @out;
}

# 語が .env.local を指すか。$under が真なら、.env.local を含むフォルダを指すときも真。* と ? は展開して見る
sub reaches {
    my ($word, $cwd, $under) = @_;
    my $re = join '', map {
        $_ eq '*' ? '[^/]*' : $_ eq '?' ? '[^/]' : quotemeta
    } split /([*?])/, resolve($word, $cwd);
    $re = $FOLD ? qr/\A$re\z/i : qr/\A$re\z/;
    for my $file (@files) {
        my $path = $file;
        while (1) {
            return 1 if $path =~ $re;
            last unless $under && $path =~ s{/[^/]+\z}{};
        }
    }
    return 0;
}

sub resolve {
    my ($word, $cwd) = @_;
    $word = norm($word);
    $word =~ s{\A~(?=/|\z)}{norm($ENV{HOME} // '~')}e;
    return $word =~ m{\A(?:/|[A-Za-z]:(?:/|\z))} ? $word : norm("$cwd/$word");
}

# 区切りを / に、/c/ を C:/ にそろえ、. と .. を畳む
sub norm {
    my ($p) = @_;
    $p =~ s{\\}{/}g;
    $p =~ s{\A/([A-Za-z])(?=/|\z)}{\U$1:} if $^O =~ /\A(?:MSWin32|msys|cygwin)\z/;
    my $abs = $p =~ m{\A/};
    my @out;
    for (split m{/+}, $p) {
        next if $_ eq '' || $_ eq '.';
        if ($_ eq '..' && @out && $out[-1] ne '..') { pop @out } else { push @out, $_ }
    }
    my $r = ($abs ? '/' : '') . join('/', @out);
    return $r eq '' ? '.' : $r;
}
