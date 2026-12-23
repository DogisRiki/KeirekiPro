#!/usr/bin/env perl
# =====================================================================
# 開発用の秘密の値(docker/localstack/.env.local の値)を、Claude の会話に出さないフック
#
# PreToolUse(Bash|PowerShell|Monitor): 秘密の値の入ったファイル(.env.local と、値を控えたファイル)を渡した
#   コマンドを、中身を出さないと分かっているもの(ls、cp など)を除いて、動かす前に止める(exit 2)。
#   .env.local の入ったフォルダをたどって検索するコマンドも止める。
# PreToolUse(Monitor): 途中の出力は PostToolUse を通らずに会話へ届くので、コマンドの出力をこのファイルの
#   --filter に通す形に書き換える。
# PostToolUse(すべての道具): 道具の出力にある秘密の値を、Claude に渡る前に「[伏せた秘密の値]」に置き換える。
# PostToolUseFailure(すべての道具): 失敗した道具の出力は、Claude Code の仕様で置き換えられない。
#   値が出たときは、所有者に作り直しを頼むよう Claude に伝える。
#
# 失敗したコマンドの出力を伏せられないので、値を出しうるコマンドは PreToolUse で先に止める。
# コマンドの文字とファイルの中身だけで判定するため、スクリプトの中の読み取りは止められない。
# その出力は PostToolUse が伏せる。
#
# 使い方: perl hide-secrets.pl(フックの入力を標準入力で受け取る)
#         perl hide-secrets.pl --filter <会話の作業フォルダ>(標準入力の値を伏せて標準出力に出す)
#
# 値は、本体のフォルダとすべての worktree の .env.local から、動くたびに読む。
# 前提: perl(JSON::PP)。値を読めないときと入力を読めないときは、道具を止めない。
# =====================================================================
use strict;
use warnings;
use File::Glob ();
use JSON::PP ();

my $REL = 'docker/localstack/.env.local';
my $MASK = '[伏せた秘密の値]';
my $FOLD = $^O =~ /\A(?:MSWin32|msys|cygwin|darwin)\z/;
# 引数のファイルの中身を出すコマンド
my $SHOWS = qr/(?:cat|tac|head|tail|less|more|nl|sed|g?awk|[ef]?grep|rg|sort|uniq|cut|od|xxd|hexdump|strings|diff|base64|tee|type|gc|get-content|sls|select-string)/;
# ほかのコマンドを引数に取って動かすコマンド
my $RUNS = qr/(?:sudo|command|exec|time|timeout|env|nice|nohup|stdbuf|xargs)/;
# 渡したファイルの中身を出さないコマンド
my $QUIET = qr/(?:ls|dir|stat|test|\[\[?|cp|mv|rm|touch|chmod|chown|mkdir|ln|du|file|wc|(?:sha\d+|md5|ck)sum|cmp|realpath|readlink|dirname|basename|echo|printf|git|docker|code|gci|get-childitem|test-path|get-item|copy-item|move-item|remove-item|new-item|get-filehash|resolve-path|split-path|write-output|write-host)/;

binmode STDIN;
binmode STDOUT;
binmode STDERR;

my $filter = @ARGV && $ARGV[0] eq '--filter';
my $in = $filter ? '' : do { local $/; <STDIN> } // '';
my $json = JSON::PP->new->utf8->allow_nonref;

my $dir = norm(($filter ? $ARGV[1] : $ENV{CLAUDE_PROJECT_DIR}) // '');
my @files = $dir eq '' ? () : grep { -f $_ } map { "$_/$REL" } work_folders($dir);
my %secrets = secrets(@files);
if ($filter) { filter(); exit 0 }
exit 0 unless @files;

if ($in =~ /"hook_event_name"\s*:\s*"PreToolUse"/) {
    my $d = eval { $json->decode($in) } or exit 0;
    # 道具の入力や出力の中に、同じ綴りが入っていることがある
    if ($d->{hook_event_name} eq 'PreToolUse') { before($d); exit 0 }
}

my @found = grep { index($in, quoted($_)) >= 0 } sort { length $b <=> length $a || $a cmp $b } keys %secrets;
exit 0 unless @found;
my $d = eval { $json->decode($in) } or exit 0;
if ($d->{hook_event_name} eq 'PostToolUse') { hide($d) }
elsif ($d->{hook_event_name} eq 'PostToolUseFailure') { warn_leak($d) }
exit 0;

sub filter {
    $| = 1;
    my @values = sort { length $b <=> length $a || $a cmp $b } keys %secrets;
    while (my $line = <STDIN>) {
        $line =~ s/\Q$_\E/$MASK/g for @values;
        print $line;
    }
}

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

    scan($command, $powershell, $cwd, {});

    return unless ($d->{tool_name} // '') eq 'Monitor' && %secrets;
    my ($self, $folder) = map { my $p = $_; $p =~ s/'/'\\''/g; "'$p'" } norm($0), $dir;
    my %input = (%{ $d->{tool_input} },
        command => utf8_text("{ $command\n} 2>&1 | perl $self --filter $folder; exit \${PIPESTATUS[0]}"));
    print $json->encode({ hookSpecificOutput => { hookEventName => 'PreToolUse', updatedInput => \%input } });
}

sub scan {
    my ($command, $powershell, $cwd, $vars) = @_;

    # ヒアドキュメントの中身は、コマンドではなく書き込む文である
    $command =~ s/<<-?\s*(["']?)(\w+)\1([^\n]*)\n.*?\n\s*\2(?=\n|\z)/$3/gs;

    my $walks = $powershell && $command =~ /\s-r(?:ec(?:urse)?)?\b/i
        && $command =~ /(?<![\w-])(?:gc|get-content|sls|select-string)(?![\w-])/i;
    my $limits = $command =~ /-(?:Exclude|Include|Filter)\s/i;
    for my $words (segments($command, $powershell)) {
        my @w = @$words;
        s/\$\{?(\w+)\}?/$vars->{$1} \/\/ $&/ge for @w;
        my ($run, @read) = (0);
        while (@w) {
            if ($w[0] =~ /\A0?<(.*)\z/s) {
                shift @w if $1 eq '';
                push @read, $1 eq '' ? $w[0] // '' : $1;
            }
            elsif ($w[0] =~ /\A(\w+)=(.*)\z/s) { $vars->{$1} = $2 }
            elsif ($w[0] =~ m{\A(?:.*/)?$RUNS\z}) { $run = 1 }
            # 動かすコマンドの名前の前にある、オプションとその値(-n 1、5s、{})を飛ばす
            elsif ($w[0] !~ /\A(?:do|then|else|elif|if|while|until|!|\{)\z/ && !($run && $w[0] =~ /\A(?:-.*|[\d.]+[smhd]?|\{\})\z/s)) { last }
            shift @w;
        }
        next unless @w;
        my $name = lc $w[0];
        $name =~ s{\A.*[/\\]}{};
        $name =~ s/\.exe\z//;
        if ($name =~ /\A(?:cd|pushd|set-location|sl)\z/) {
            $cwd = resolve($w[1], $cwd) if defined $w[1];
            next;
        }
        if ($name =~ /\A(?:ba|z|da)?sh\z/) {
            my ($i) = grep { $w[$_] =~ /\A-[a-z]*c\z/ } 1 .. $#w;
            scan($w[$i + 1], 0, $cwd, $vars) if defined $i && defined $w[$i + 1];
            next;
        }
        if ($name eq 'find') {
            next unless $command =~ /(?:\bxargs|\s-(?:exec|execdir|ok|okdir))\s(?:.*[\s\/])?$SHOWS\s/s;
            my @from = @w[1 .. $#w];
            my ($end) = grep { $from[$_] =~ /\A[-!(]/ } 0 .. $#from;
            my @tests = defined $end ? splice(@from, $end) : ();
            next if find_skips(@tests);
            for my $arg (@from ? @from : '.') {
                stop("$arg の下には $REL があり、find が見つけたファイルの中身を出す。") if reaches($arg, $cwd, 1);
            }
            next;
        }
        if ($name =~ /\A(?:perl|python[\d.]*|py|node|ruby|pwsh|powershell)\z/) {
            stop("$name の1行のコードが $REL を読む。") if grep { /\.env\.local(?!\.)/ } @w;
        }
        my @args = @read;
        my @options;
        my $skip = 0;
        for (@w[1 .. $#w]) {
            # 書き込み先(> file、2>file)は中身を出さない。読み込み元(< file)は出すので引数として見る
            if ($skip) { $skip = 0 }
            elsif (/\A[\d*]?>+(.*)\z/s) { $skip = $1 eq '' }
            elsif (/\A0?<(.*)\z/s) { push @args, $1 if $1 ne '' }
            elsif (/\A-./) { push @options, $_ }
            else { push @args, $_ }
        }
        my $grep = $name =~ /\A(?:[ef]?grep|rg)\z/;

        shift @args if $grep && !@read && !grep { /\A(?:-[A-Za-z]*[ef]|--regexp|--file)/ } @options;

        if ($name !~ /\A$QUIET\z/ || grep { $_ eq '--no-index' } @options) {
            for my $arg (@args) {
                stop("$arg の中身を出しうるコマンドである。") if reaches($arg, $cwd, 0);
                stop("$arg に秘密の値が入っている。中身は Read の道具で読む(値は伏せられる)。") if holds_secret($arg, $cwd);
            }
        }
        my $recursive = $name eq 'rg' ? grep { /\A(?:-\w*uu|--no-ignore\z)/ } @options
            : $grep ? grep { /\A-(?:[A-Za-z]*[rR]|-recursive\z|-dereference-recursive\z)/ } @options
            : $walks && !$limits && $name =~ /\A(?:gci|get-childitem|dir|ls|sls|select-string|gc|get-content)\z/;
        next unless $recursive;
        next if grep_skips(@options);
        for my $arg (@args ? @args : '.') {
            stop("$arg の下には $REL があり、たどる検索が中身を出す。") if reaches($arg, $cwd, 1);
        }
    }
}

# grep と rg のオプションが、.env.local を検索から外しているか
sub grep_skips {
    my (@only);
    for (@_) {
        my ($kind, $glob) = /\A--(exclude|include|glob)=(.*)\z/s or next;
        $kind = 'exclude' if $glob =~ s/\A!//;
        if ($kind eq 'exclude') { return 1 if is_env_file($glob) }
        else { push @only, $glob }
    }
    return @only && !grep { is_env_file($_) } @only;
}

# find の条件が、.env.local を外しているか。-o があると条件の組み合わせを読めないので、外していないとみなす
sub find_skips {
    my (@t) = @_;
    return 0 if grep { /\A-o(?:r)?\z/ } @t;
    for my $i (0 .. $#t - 1) {
        next unless $t[$i] =~ /\A-i?name\z/;
        my $not = $i > 0 && $t[$i - 1] =~ /\A(?:!|\\!|-not)\z/;
        return 1 if $not ? is_env_file($t[$i + 1]) : !is_env_file($t[$i + 1]);
    }
    return 0;
}

sub is_env_file { my $re = glob_re($_[0]); return '.env.local' =~ /\A$re\z/ }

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
    my $re = glob_re(resolve($word, $cwd));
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

# 語が指すファイル(* と ? は展開する)に、秘密の値が入っているか
sub holds_secret {
    my ($word, $cwd) = @_;
    return 0 if $word eq '' || !%secrets;
    my $path = resolve($word, $cwd);
    my @paths = -f $path ? $path : $word =~ /[*?]/ ? File::Glob::bsd_glob($path) : ();
    for my $p (grep { -f $_ && -s _ < 50_000_000 } @paths) {
        my $text = slurp($p);
        return 1 if grep { index($text, $_) >= 0 } keys %secrets;
    }
    return 0;
}

sub glob_re {
    return join '', map { $_ eq '*' ? '[^/]*' : $_ eq '?' ? '[^/]' : quotemeta } split /([*?])/, $_[0];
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
