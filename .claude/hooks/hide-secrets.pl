#!/usr/bin/env perl
# =====================================================================
# 開発用の秘密の値(docker/localstack/.env.local の値)を、Claude の会話に出さないフック
#
# PreToolUse(Bash|PowerShell|Monitor): 秘密の値の入ったファイル(.env.local と、値を控えたファイル)を渡した
#   コマンドを、中身を出さないと分かっているもの(ls、cp など)を除いて、動かす前に止める(exit 2)。
#   .env.local の入ったフォルダをたどって検索するコマンドも止める。
#   引用符とヒアドキュメントの中の $( ) とバッククォートも、コマンドとして調べる。
# PreToolUse(Monitor): 途中の出力は PostToolUse を通らずに会話へ届くので、コマンドの出力をこのファイルの
#   --filter に通す形に書き換える。
# PostToolUse(すべての道具): 道具の出力にある秘密の値を、Claude に渡る前に「[伏せた秘密の値]」に置き換える。
# PostToolUseFailure(すべての道具): 失敗した道具の出力は、Claude Code の仕様で置き換えられない。
#   値が出たときは、所有者に作り直しを頼むよう Claude に伝える。
#
# 失敗したコマンドの出力を伏せられないので、値を出しうるコマンドは PreToolUse で先に止める。
# コマンドの文字とファイルの中身だけで判定するため、スクリプトの中の読み取りと、コンテナの中で
# フォルダをたどる読み取りは止められない。その出力は PostToolUse が伏せる。
#
# 使い方: perl hide-secrets.pl(フックの入力を標準入力で受け取る)
#         perl hide-secrets.pl --filter <会話の作業フォルダ>(標準入力の値を伏せて標準出力に出す)
#
# 値は、本体のフォルダとすべての worktree の .env.local から、動くたびに読む。
# 前提: perl(JSON::PP)。値を読めないときと入力を読めないときは、道具を止めない。
# =====================================================================
use strict;
use warnings;
no warnings 'recursion';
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
# $QUIET のコマンドが、中身を出すようになるオプション
my %LOUD = (
    cmp => qr/\A(?:-\w*[bl]|--print-bytes|--verbose)/,
    file => qr/\A(?:-\w*f|--files-from)/,
    wc => qr/\A--files0-from/,
    du => qr/\A--files0-from/,
);
# 渡したファイルの中身を出さない git のサブコマンド
my $GIT_QUIET = qr/(?:add|check-attr|check-ignore|checkout|clean|grep|log|ls-files|ls-tree|mv|reset|restore|rev-parse|rm|show|stash|status|switch)/;
# git に、管理していないファイルも読ませるオプション
my $GIT_ALL = qr/\A--no-(?:index|exclude-standard)\z/;
my $COPIES = qr/(?:cp|mv|ln|copy-item|move-item)/;
my $SCREEN = qr{\A/(?:dev/(?:stdout|stderr|tty|fd/\d+)|proc/[^/]+/fd/\d+)\z};
# 引数の1語の中に、ファイルを読む文を書けるコマンド
my $INLINE = qr/(?:sed|[gm]?awk|cmd|wsl|watch|script|su)/;
# xargs と find -exec が、中身を出すコマンドを動かす
my $FEEDS = qr/(?:\bxargs|\s-(?:exec|execdir|ok|okdir))\s(?:.*[\s\/'"])?(?:$SHOWS(?![\w.-])|cp\s.*\/(?:dev|proc)\/)/s;
my $PS_FEEDS = qr/\|\s*(?:%|foreach-object|gc|cat|type|get-content|sls|select-string)(?![\w-])/i;

# 同じコマンドの中で .env.local を写した先
my %copies;
# ファイルの中身も調べるか。大きなファイルを読む間にフックの時間の上限が来ると、コマンドが通ってしまうので、
# パスだけの判定を先に1回終えてから、中身も調べる
my $reads = 0;
# 秘密の値が入っているかを調べたパス
my %held;
my $rereads = 0;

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

sub before {
    my ($d) = @_;
    my $command = $d->{tool_input}{command} // '';
    return if ref $command || $command eq '';
    utf8::encode($command);
    my $powershell = ($d->{tool_name} // '') eq 'PowerShell';
    my $cwd = norm($d->{cwd} // $dir);
    utf8::encode($cwd) if utf8::is_utf8($cwd);

    for (0, 1) {
        $reads = $_;
        %copies = ();
        scan($command, $powershell, { cwd => $cwd, seen => [$cwd] }, {});
    }

    return unless ($d->{tool_name} // '') eq 'Monitor' && %secrets;
    my ($self, $folder) = map { my $p = $_; $p =~ s/'/'\\''/g; "'$p'" } norm($0), $dir;
    my %input = (%{ $d->{tool_input} },
        command => utf8_text("{ $command\n} 2>&1 | perl $self --filter $folder; exit \${PIPESTATUS[0]}"));
    print $json->encode({ hookSpecificOutput => { hookEventName => 'PreToolUse', updatedInput => \%input } });
}

# $at はコマンドの動くフォルダ(cwd: 今のフォルダ、back: 1つ前、seen: 通ったすべて)、$vars は変数の値
sub scan {
    my ($command, $powershell, $at, $vars) = @_;
    # parse が目印に使う文字
    $command =~ tr/\x00-\x04//d;
    visit({ text => $command, powershell => $powershell }, $at, $vars, parse(\$command, $powershell, ''));
}

sub visit {
    my ($top, $at, $vars, @segments) = @_;
    my @outer;
    for my $seg (@segments) {
        my $move = $seg->{move} // '';
        if ($move eq '(') { push @outer, $at->{cwd} }
        elsif ($move eq ')') {
            my $cwd = pop @outer;
            # PowerShell の ( ) の中の cd は、外にも効く
            $at->{cwd} = $cwd if defined $cwd && !$top->{powershell};
        }
        visit($top, inside($at), { %$vars }, @$_) for @{ $seg->{subs} };
        check($top, $at, $vars, $seg);
    }
}

sub inside { return { %{ $_[0] }, seen => [@{ $_[0]{seen} }] } }

sub go {
    my ($at, $to) = @_;
    ($at->{cwd}, $at->{back}) = (resolve($to, $at->{cwd}), $at->{cwd});
    push @{ $at->{seen} }, $at->{cwd};
}

sub check {
    my ($top, $at, $vars, $seg) = @_;
    my $powershell = $top->{powershell};
    my $words = $seg->{words} // [];
    if ($powershell && join('', @$words[0 .. ($#$words > 2 ? 2 : $#$words)]) =~ /\A\x03(\w+)\x02=(.+)/s) {
        $vars->{$1} = fill($2, $at, $vars);
    }
    my @w = map { fill($_, $at, $vars) } @$words;
    my @read = map { fill($_, $at, $vars) } @{ $seg->{read} };
    my @code = (@{ $seg->{here} // [] }, map { fill($_, $at, $vars) } @{ $seg->{text} });
    my $run = 0;
    while (@w) {
        # xargs は、標準入力のファイルの中身を、動かすコマンドの引数にする
        if ($w[0] =~ m{\A(?:.*/)?xargs\z}) { refuse($_, $at) for @read, map { /\A(?:-a|--arg-file=)(.+)/s ? $1 : () } @w }
        if ($w[0] =~ /\A(\w+)=(.*)\z/s) { $vars->{$1} = $2 }
        elsif ($w[0] =~ m{\A(?:(?:.*/)?$RUNS|export|declare|typeset|local|readonly)\z}) { $run = 1 }
        # 動かすコマンドの名前の前にある、オプションとその値(-n 1、5s、{})を飛ばす
        elsif ($w[0] !~ /\A(?:do|then|else|elif|if|while|until|!|\{)\z/ && !($run && $w[0] =~ /\A(?:-.*|[\d.]+[smhd]?|\{\})\z/s)) { last }
        shift @w;
    }
    unless (@w) {
        refuse($_, $at) for @read;
        return;
    }
    my $name = lc $w[0];
    $name =~ s{\A.*[/\\]}{};
    $name =~ s/\.exe\z//;
    if ($name =~ /\A(?:cd|pushd|popd|set-location|sl)\z/) {
        my ($to) = grep { !/\A-./ } @w[1 .. $#w];
        $to = $at->{back} if $name eq 'popd' || ($to // '') eq '-';
        go($at, $to) if defined $to;
        return;
    }
    if ($name =~ /\A(?:ba|z|da)?sh\z/) {
        my ($i) = grep { $w[$_] =~ /\A-[a-z]*c\z/ } 1 .. $#w;
        my @given = defined $i ? @w[$i + 2 .. $#w] : grep { !/\A-/ } @w[1 .. $#w];
        # スクリプトに渡す引数は、スクリプトが中身を出すかを調べられないので止めない
        splice @given, 1 if !defined $i;
        refuse($_, $at) for @given, @read;
        scan($_, 0, inside($at), { %$vars }) for (defined $i && defined $w[$i + 1] ? $w[$i + 1] : ()), @code;
        return;
    }
    if ($name eq 'eval') {
        refuse($_, $at) for @read;
        return scan(join(' ', @w[1 .. $#w]), 0, $at, $vars);
    }
    if ($name eq 'trap') { return scan($w[1] // '', 0, inside($at), { %$vars }) }
    if ($name eq 'find') {
        return unless feeds($top);
        my @from = @w[1 .. $#w];
        my ($end) = grep { $from[$_] =~ /\A[-!(]/ } 0 .. $#from;
        my @tests = defined $end ? splice(@from, $end) : ();
        return if find_skips(@tests);
        for my $arg (@from ? @from : '.') {
            stop("$arg の下には $REL があり、find が見つけたファイルの中身を出す。") if found($arg, $at, 1);
        }
        return;
    }
    if ($name =~ /\A(?:perl|python[\d.]*|py|node|ruby|pwsh|powershell)\z/) {
        stop("$name のコードが $REL を読む。") if grep { /\.env\.local(?!\.)/ } @w, @code;
        stop("$name のコードが $REL の写しを読む。") if %copies && grep { found($_, $at, 0) } map { pieces($_, 1) } @w, @code;
        my ($i) = $name =~ /\Ap(?:wsh|owershell)\z/ ? grep { $w[$_] =~ /\A-c/i } 1 .. $#w : ();
        scan(join(' ', @w[$i + 1 .. $#w]), 1, inside($at), {}) if defined $i;
    }
    if ($name =~ /\A(?:docker(?:-compose)?|podman)\z/) {
        my ($compose, @sub) = docker_sub(@w);
        # コンテナを起動するだけの compose のサブコマンドは、値を出さない
        return if $compose && @sub && $sub[0] =~ /\A(?:build|create|down|ps|pull|restart|rm|start|stop|up)\z/;
        for my $arg (@w[1 .. $#w], @read, @code) {
            stop("$name に渡した $REL の中身が、コンテナから出る。") if grep { names_env_file($_) } pieces($arg, 1);
        }
        stop("localstack のコンテナの環境変数が出る。") if shows_container_env($compose, @sub);
    }

    my (@args, @options);
    for (@w[1 .. $#w]) { push @{ /\A-./ ? \@options : \@args }, $_ }
    my $grep = $name =~ /\A(?:[ef]?grep|rg)\z/;
    shift @args if $grep && !@read && !grep { /\A(?:-[A-Za-z]*[ef]|--regexp|--file)/ } @options;
    push @args, @read;

    my $loud = $name !~ /\A$QUIET\z/ || $LOUD{$name} && grep { $_ =~ $LOUD{$name} } @options;
    my $git_all = 0;
    if ($name eq 'git') {
        ($at, my $sub, @args) = git_at($at, @w[1 .. $#w]);
        @args = ((grep { !/\A-./ } @args), @read);
        $git_all = grep { $_ =~ $GIT_ALL } @options;
        # 管理していないファイルも、-f で add すれば git diff に出る
        $git_all ||= grep { /\A(?:-\w*f|--force\z)/ } @options if $sub eq 'add';
        # git stash -a は、管理していないファイルも入れる
        if ($sub eq 'stash' && grep { /\A(?:-a|--all)\z/ } @options) { ($git_all, @args) = (1, '.') }
        # リポジトリの外のパスを渡した git diff は、--no-index と同じに動く
        if ($sub eq 'diff') {
            my $top = value('0top', undef, $at, {});
            $git_all ||= grep { index(lc(resolve($_, $at->{cwd}) . '/'), lc "$top/") != 0 }
                grep { m{\A(?:[/~]|\.\.(?:/|\z)|\0/|[A-Za-z]:[/\\])} } @args;
        }
        $loud = $git_all || $sub !~ /\A$GIT_QUIET\z/ || @read || grep { /\A--pathspec-from-file/ } @options;
        # 1つ目は探す文字である
        push @args, '.' if $git_all && $sub eq 'grep' && @args < 2;
    }
    if ($loud) {
        stop("$w[0] の中身を出しうるコマンドである。") if found($w[0], $at, 0);
        my @values = grep { !/\A--(?:i?glob|include|exclude)/ } @options;
        for my $arg (@args, @values) {
            refuse($arg, $at);
            if ($name =~ /\A$INLINE\z/) {
                stop("$arg は $REL を読む。") if grep { found($_, $at, 0) } pieces($arg, 1);
            }
            # 複数の行の語は、ファイルの名前ではなく、コードか文である
            elsif ($arg !~ /\n/) { refuse($_, $at) for pieces($arg, 0) }
        }
    }
    elsif ($name =~ /\A(?:ls|dir|echo|printf|realpath|readlink|gci|get-childitem|get-item|resolve-path|write-output)\z/
        && feeds($top)) {
        refuse($_, $at) for @args;
    }
    copy_to($at, @w[1 .. $#w]) if $name =~ /\A$COPIES\z/;

    my $walks = $powershell && $top->{text} =~ /\s-r(?:ec(?:urse)?)?\b/i
        && $top->{text} =~ /(?<![\w-])(?:gc|get-content|sls|select-string)(?![\w-])/i
        && $top->{text} !~ /-(?:Exclude|Include|Filter)\s/i;
    my $recursive = $name eq 'rg' ? grep { /\A(?:-\w*uu|--no-ignore\z)/ } @options
        : $grep || $name eq 'diff' ? grep { /\A-(?:[A-Za-z]*[rR]|-recursive\z|-dereference-recursive\z)/ } @options
        : $git_all || $walks && $name =~ /\A(?:gci|get-childitem|dir|ls|sls|select-string|gc|get-content)\z/;
    return if !$recursive || grep_skips(@options);
    for my $arg (@args ? @args : '.') {
        stop("$arg の下には $REL があり、たどる検索が中身を出す。") if found($arg, $at, 1);
    }
}

sub feeds {
    my ($top) = @_;
    return $top->{feeds} //= $top->{text} =~ $FEEDS || $top->{powershell} && $top->{text} =~ $PS_FEEDS ? 1 : 0;
}

sub refuse {
    my ($arg, $at) = @_;
    stop("$arg の中身を出しうるコマンドである。") if found($arg, $at, 0);
    stop("$arg に秘密の値が入っている。中身は Read の道具で読む(値は伏せられる)。") if holds_secret($arg, $at->{cwd});
}

# -C で移った先のフォルダと、サブコマンドの名前と、その引数
sub git_at {
    my ($at, @w) = @_;
    $at = inside($at);
    while (@w && $w[0] =~ /\A-/) {
        my $option = shift @w;
        next unless $option =~ /\A-[Cc]\z/ && @w;
        my $value = shift @w;
        go($at, $value) if $option eq '-C';
    }
    return ($at, shift @w // '', @w);
}

# 写す先を %copies に加える。写す先は、-t か -Destination の値か、最後の引数である
sub copy_to {
    my ($at, @w) = @_;
    my ($to, @from);
    while (@w) {
        my $word = shift @w;
        if ($word =~ /\A(?:-\w*t|--target-directory|-dest\w*)\z/i) { $to = shift @w }
        elsif ($word =~ /\A(?:-t|--target-directory=|-dest\w*:)(.+)\z/is) { $to = $1 }
        elsif ($word =~ /\A-(?:literal)?path:(.+)\z/is) { push @from, $1 }
        elsif ($word !~ /\A-./) { push @from, $word }
    }
    $to //= @from > 1 ? pop @from : '.';
    $to = resolve($to, $at->{cwd});
    for my $from (@from) {
        my @rest = map { [$_->[0] . $_->[1], $_->[1]] } found($from, $at, 1);
        push @rest, [resolve($from, $at->{cwd}), ''] if holds_secret($from, $at->{cwd});
        stop("$from を画面に写すコマンドである。") if @rest && $to =~ $SCREEN;
        for (@rest) {
            my ($file, $rest) = @$_;
            my ($base) = substr($file, 0, length($file) - length $rest) =~ m{([^/]*)\z};
            $copies{$_} = 1 for "$to$rest", "$to/$base$rest";
        }
    }
}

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

# -o があると条件の組み合わせを読めないので、外していないとみなす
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

sub is_env_file { return scalar grep { my $re = glob_re($_); '.env.local' =~ /\A$re\z/ } braces($_[0]) }

# コンテナの中のパスは外のパスと違うので、ファイルの名前だけで判定する。
# .* だけの語は、正規表現として書かれることが多いので除く
sub names_env_file {
    my ($name) = $_[0] =~ m{([^/\\]*)\z};
    return $name =~ /\A\0?\./ && (() = $name =~ /\w/g) > 1 && is_env_file($name);
}

# compose かと、全体のオプションを除いたサブコマンドから後ろの語
sub docker_sub {
    my ($name, @sub) = @_;
    my $compose = $name =~ /compose/ ? 1 : 0;
    while (@sub && $sub[0] =~ /\A(?:-.*|compose|container)\z/s) {
        my $word = shift @sub;
        $compose = 1 if $word eq 'compose';
        shift @sub if $word =~ /\A(?:-[fpcHl]|--(?:file|env-file|profile|project-name|project-directory|config|context|host|log-level|parallel|progress|ansi))\z/;
    }
    return ($compose, @sub);
}

# compose.yaml は、.env.local の値を localstack のコンテナの環境変数にする
sub shows_container_env {
    my ($compose, @sub) = @_;
    return 0 unless @sub;
    return !grep { /\A(?:-q|--(?:quiet|services|images|profiles|volumes|networks|no-env-resolution))\z/ } @sub
        if $compose && $sub[0] =~ /\A(?:config|convert)\z/;
    return 0 unless grep { /localstack/i } @sub;
    my $text = join ' ', @sub;
    return 0 if $sub[0] =~ /\A(?:image|network|volume)\z/;
    # 書式が、環境変数か、全体(. と .Config)を出すか
    return $text !~ /\s(?:-f|--format)[\s=]/ || $text =~ /Env|[\s\{(]\.(?:Config)?\s*[\})|]|(?:-f|--format)[\s=]json(?:\s|\z)/ if grep { $_ eq 'inspect' } @sub[0 .. ($#sub > 0 ? 1 : 0)];
    return $sub[0] =~ /\A(?:exec|run)\z/ && $text =~ /(?<![\w.-])(?:env|printenv|environ)(?![\w.=-])|(?<![\w.-])(?:set|export(?:\s+-p)?)\s*(?:[;|&]|\z)/;
}

sub stop {
    my ($why) = @_;
    $why =~ s/\0/…/g;
    print STDERR "開発用の秘密の値が会話に出るので、コマンドを止めた。$why\n",
        "- 検索は git grep か Grep の道具で行う。grep -r を使うときは --exclude='.env*' を付ける。\n",
        "- 項目の名前は $REL.example で読む。値が正しいかは bash .claude/scripts/parallel/check-oidc.sh で確かめる。\n",
        "- 別のコマンドかスクリプトで値を読まない。\n";
    exit 2;
}

# コマンドを、; | & ( ) と改行で区切り、区切りごとに次のものを持つハッシュの並びにする。
#   words: 語、read: < で読むファイル、text: <<< の文、here: ヒアドキュメントの文、
#   subs: $( ) とバッククォートと <( ) の中を同じ形に分けたもの、move: ( か )
# 語の中の目印: \x00 は値の分からない部分。\x01名前\x02 は引用符の中の変数、\x03名前\x02 は外の変数で、
# \x04 のあとは、変数が無いときの値
sub parse {
    my ($c, $powershell, $close) = @_;
    pos($$c) //= 0;
    my @out = ({});
    my ($word, $next, $depth, @here) = (undef, 'words', 0);
    my $add = sub { $word = ($word // '') . $_[0] };
    my $end = sub {
        return unless defined $word;
        push @{ $out[-1]{$next} }, $word;
        ($word, $next) = (undef, 'words');
    };
    my $cut = sub { $end->(); $next = 'words'; push @out, @_, {} };
    my $break = $powershell ? qr/[;|&{}]/ : qr/[;|&]/;
    # 次の文字を打ち消す文字。PowerShell では \ はパスの区切りである
    my $escape = $powershell ? qr/`/ : qr/\\/;
    # PowerShell に < の読み込みは無い
    my $redirect = $powershell ? qr/>&\d|>>|>/ : qr/&>>?|<<<|<<-?|[<>]\(|[<>]&(?:\d+-?|-)|<>|>>|>\||>&|[<>]/;
    while (pos($$c) < length $$c) {
        if ($$c =~ /\G$escape\r?\n/gc) { next }
        elsif ($$c =~ /\G\n/gc) {
            $cut->();
            for (splice @here) {
                my ($seg, $mark, $tabs, $plain) = @$_;
                # 終わりの行が無いときは、シェルと同じく最後までを文とみなし、続きもコマンドとして読む
                my $body = $$c =~ /\G(.*?)^$tabs\Q$mark\E\r?(?:\n|\z)/gcms ? $1 : substr $$c, pos $$c;
                push @{ $seg->{here} }, $body;
                quoted_text(\$body, 0, $seg, '') unless $plain;
            }
        }
        elsif ($powershell && $$c =~ /\G<#.*?#>/gcs) { $end->() }
        elsif ($powershell && $$c =~ /\G@(["'])[^\S\n]*\n(.*?)\n\1@/gcs) {
            my ($quote, $body) = ($1, $2);
            $add->($quote eq '"' ? quoted_text(\$body, 1, $out[-1], '') : $body);
        }
        elsif ($$c =~ /\G[^\S\n]+/gc || !defined $word && $$c =~ /\G#[^\n]*/gc) { $end->() }
        elsif ($$c =~ /\G($redirect)/gc) {
            my $op = $1;
            undef $word if defined $word && $word =~ /\A(?:\d+|\*)\z/;
            $end->();
            if ($op eq '<<<') { $next = 'text' }
            elsif ($op =~ /\A<<(-?)/) {
                my $tabs = $1 ? '\t*' : '';
                push @here, [$out[-1], $2 // $4, $tabs, $1 || $3]
                    if $$c =~ /\G[^\S\n]*(?:(["'])(.*?)\1|(\\?)([^\s;|&()<>]+))/gc;
            }
            elsif ($op =~ /\(\z/) {
                push @{ $out[-1]{subs} }, [parse($c, $powershell, ')')];
                $word = "\0";
            }
            elsif ($op !~ /[\d-]\z/) { $next = $op =~ /\A</ ? 'read' : 'write' }
        }
        elsif ($$c =~ /\G\(/gc) { $depth++; $cut->({ move => '(' }) }
        elsif ($$c =~ /\G\)/gc) {
            $end->();
            # case の選択肢の ) は、置換の終わりではない
            my $cases = 0;
            for (map { join ' ', @{ $_->{words} // [] } } $close ? @out : ()) {
                $cases++ if /\A(?:(?:do|then|else|\{) )?case\b/;
                $cases-- if /\Aesac\b/;
            }
            if ($close && !$depth && $cases < 1) { return @out }
            $depth-- if $depth;
            $cut->({ move => ')' });
        }
        elsif ($$c =~ /\G$break/gc) { $cut->() }
        elsif ($$c =~ /\G'([^']*)'/gc) { $add->($1) }
        elsif (!$powershell && $$c =~ /\G\$'((?:\\.|[^'\\])*)'/gcs) { $add->($1 =~ s/\\(.)/$1/gsr) }
        elsif ($$c =~ /\G\$?"/gc) { $add->(quoted_text($c, $powershell, $out[-1], '"') // '"') }
        elsif ($$c =~ /\G$escape(.)/gcs) { $add->($1) }
        elsif ($$c =~ /\G[\$`]/) { $add->(expansion($c, $powershell, $out[-1], "\x03")) }
        else { $$c =~ /\G([^\s"'\\`\$;|&()<>{}]+|.)/gcs; $add->($1) }
    }
    $end->();
    return @out;
}

# 二重引用符とヒアドキュメントの中のように、$ とバッククォートだけが効く文。
# 終わりの文字 $stop が無ければ undef を返し、読んだ位置を戻す
sub quoted_text {
    my ($c, $powershell, $seg, $stop, $quotes) = @_;
    my $from = pos($$c) //= 0;
    my $escaped = $powershell ? qr/`(.)/s : $quotes ? qr/\\(.)/s : qr/\\([\$`"\\\n])/;
    my $text = '';
    while (pos($$c) < length $$c) {
        if ($stop ne '' && $$c =~ /\G\Q$stop\E/gc) { return $text }
        elsif ($quotes && $$c =~ /\G($quotes)/gc) {
            my $quote = $1;
            if ($quote eq '"') { $text .= quoted_text($c, $powershell, $seg, '"') // '' }
            elsif ($$c =~ /\G([^']*)'/gc) { $text .= $1 }
        }
        elsif ($$c =~ /\G$escaped/gc) { $text .= $1 eq "\n" ? '' : $1 }
        elsif ($$c =~ /\G[\$`]/) { $text .= expansion($c, $powershell, $seg, "\x01") }
        else { $$c =~ /\G([^\$`\\"'}]+|.)/gcs; $text .= $1 }
    }
    # 閉じない引用符が入れ子になると、読み直しの回数が2倍ずつ増える
    return $text if $stop eq '' || ++$rereads > 8;
    pos($$c) = $from;
    return undef;
}

# $ かバッククォートから始まる部分を、parse の目印に置き換える
sub expansion {
    my ($c, $powershell, $seg, $mark) = @_;
    my $code;
    if ($$c =~ /\G\$\(/gc) {
        my $from = pos $$c;
        push @{ $seg->{subs} }, [parse($c, $powershell, ')')];
        $code = substr $$c, $from, pos($$c) - $from;
        $code =~ s/\)\z//;
    }
    elsif ($$c =~ /\G`((?:\\.|[^`\\])*)`/gcs) {
        $code = $1 =~ s/\\([\$`\\"])/$1/gr;
        my $inner = $code;
        push @{ $seg->{subs} }, [parse(\$inner, $powershell, '')];
    }
    if (defined $code) {
        return $code =~ /\A\s*pwd(?:\s+-\w)?\s*\z/ ? "${mark}PWD\x02"
            : $code =~ /\A\s*git\s+rev-parse\s+--show-toplevel\s*(?:2>\s*\/dev\/null\s*)?\z/ ? "${mark}0top\x02" : "\0";
    }
    return "$mark$1\x02" if $$c =~ /\G\$\{(?:env:)?(\w+)\}/gci || $powershell && $$c =~ /\G\$env:(\w+)/gci
        || $$c =~ /\G\$([A-Za-z_]\w*)/gc;
    if ($$c =~ /\G\$\{(?:(\w+):?[-=])?/gc) {
        my $name = $1;
        # 引用符の中の ${x:-it's} の ' は、ふつうの文字である
        my $value = quoted_text($c, $powershell, $seg, '}', defined $name && $mark eq "\x01" ? qr/"/ : qr/["']/) // return "\0";
        return "\0" unless defined $name;
        $value =~ tr/"'//d;
        return "$mark$name\x04$value\x02";
    }
    return "\0" if $$c =~ /\G\$[\d\@*#?!\$-]/gc;
    $$c =~ /\G(.)/gcs;
    return $1;
}

# 変数の目印を値に置き換える。引用符の外の変数だけの語は、シェルと同じく空白で分ける
sub fill {
    my ($word, $at, $vars) = @_;
    my $split = $word =~ /\A\x03\w+\x02\z/;
    1 while $word =~ s/[\x01\x03](\w+)(?:\x04([^\x01-\x04]*))?\x02/value($1, $2, $at, $vars)/e;
    return $split ? split ' ', $word : $word;
}

sub value {
    my ($name, $default, $at, $vars) = @_;
    return $vars->{$name} if defined $vars->{$name};
    return $at->{cwd} if $name eq 'PWD';
    return $dir if $name eq 'CLAUDE_PROJECT_DIR';
    return norm($ENV{HOME}) if $name eq 'HOME' && defined $ENV{HOME};
    if ($name eq '0top') {
        my ($top) = sort { length $b <=> length $a } grep { index("$at->{cwd}/", "$_/") == 0 } map { s{/\Q$REL\E\z}{}r } @files;
        return $top // "\0";
    }
    return $default // "\0";
}

# 語と、--env-file=値、@ファイル、元:先、a,b、-fファイル のように、ほかの字と続けて書いたパス。
# C:/ のコロンでも切れるので、隣り合う2つをつないだものも返す
sub pieces {
    my ($word, $inline) = @_;
    my $mark = $inline ? qr/([\s"'<>();|&=:@,]+)/ : qr/([=:@,])/;
    my @out = $word =~ /\A-\w(.+)\z/s ? $1 : ();
    my @part = split $mark, $word;
    for (my $i = 0; $i < @part && @part > 1; $i += 2) {
        push @out, $part[$i], $i + 2 < @part ? join('', @part[$i .. $i + 2]) : ();
    }
    return grep { $_ ne '' } $word, @out;
}

# 語が指す .env.local(か、その写し)を、[語が指すパス, それより下の部分] の並びで返す。
# $under が真なら、.env.local を含むフォルダを指すときも返す。
# cd が失敗したときと ( ) の外では、前のフォルダのままなので、ファイルは、通ったすべてのフォルダから探す
sub found {
    my ($word, $at, $under) = @_;
    my @out;
    my @words = braces($word);
    for my $path (map { my $cwd = $_; map { resolve($_, $cwd) } @words } $under ? $at->{cwd} : @{ $at->{seen} }) {
        my ($last) = $path =~ m{([^/]*)\z};
        # 名前が合うときだけ、パスの全体を比べる。* の多い語をパスの全体と比べると、時間がかかるためである
        $path = "\0/$last" if ($path =~ tr/\0*//) > 8;
        my ($name, $re) = map { my $glob = glob_re($_); $FOLD ? qr/\A$glob\z/is : qr/\A$glob\z/s } $last, $path;
        # 値の分からない変数だけの語は、どのファイルにも当たってしまう
        my $vague = $path =~ /\n/ || $path =~ /\0/ && $path !~ m{(?:\A|/)\0?[^/*?\[\0][^/]*\z};
        for my $file (@files, keys %copies) {
            my ($head, $rest) = ($file, '');
            while (1) {
                # 写した先のパスにも値の分からない部分があるときは、同じ値とみなす
                if ($head eq $path || (!$vague || $head =~ /\0/ && $last ne "\0") && $head =~ s{.*/}{}sr =~ $name && ($head eq '' ? '/' : $head) =~ $re) {
                    push @out, [$head, $rest];
                    last;
                }
                last unless $under && $head =~ s{(/[^/]+)\z}{};
                $rest = $1 . $rest;
            }
        }
    }
    return @out;
}

sub holds_secret {
    my ($word, $cwd) = @_;
    return 0 if !$reads || $word eq '' || !%secrets;
    my $path = resolve($word, $cwd);
    return 0 if $path =~ /[\0\n]/;
    return $held{$path} //= do {
        my @paths = -f $path ? $path : $word =~ /[*?\[{]/ ? File::Glob::bsd_glob($path) : ();
        my $hit = 0;
        for my $p (grep { -f $_ && -s _ < 50_000_000 } @paths) {
            my $text = slurp($p);
            last if $hit = grep { index($text, $_) >= 0 } keys %secrets;
        }
        $hit;
    };
}

# {a,b} と {1..3} を、シェルと同じく別々の語に広げる。多すぎるときは、残りを値の分からない部分にする
sub braces {
    my @todo = @_;
    my @out;
    while (defined(my $word = shift @todo)) {
        my ($head, $body, $tail) = $word =~ /\n/ ? () : $word =~ /\A(.*?)\{([^{}]*(?:,|\.\.)[^{}]*)\}(.*)\z/;
        if (!defined $body) { push @out, $word }
        elsif (@todo + @out > 100) { push @todo, "$head\0$tail" }
        elsif ($body !~ /,/) { push @todo, "$head*$tail" }
        else { push @todo, map { "$head$_$tail" } split /,/, $body, -1 }
    }
    return @out;
}

# ファイル名の指定(* ? [ ])を正規表現にする
sub glob_re {
    my ($glob) = @_;
    my $re = '';
    pos($glob) = 0;
    while (pos($glob) < length $glob) {
        if ($glob =~ /\G\0/gc) { $re .= '.*' }
        # {} は、xargs と find が見つけたファイルの名前に置き換える
        elsif ($glob =~ /\G(?:\*|\{\})/gc) { $re .= '[^/]*' }
        elsif ($glob =~ /\G\?/gc) { $re .= '[^/]' }
        elsif ($glob =~ /\G\[([!^]?)(\]?(?:\[:\w+:\]|[^\]\/])*)\]/gc) {
            my ($not, $set, $text) = ($1 ? '^' : '', $2, "[$1$2]");
            $set =~ s/(\[:\w+:\])|([\\\[\]^])/$1 \/\/ "\\$2"/ge;
            $re .= eval { qr/[$not$set]/ } ? "(?!/)[$not$set]" : quotemeta $text;
        }
        else { $glob =~ /\G(.)/gcs; $re .= quotemeta $1 }
    }
    return $re;
}

sub resolve {
    my ($word, $cwd) = @_;
    $word = norm($word);
    $word =~ s{\A~(?=/|\z)}{norm($ENV{HOME} // '~')}e;
    return $word =~ m{\A(?:/|\0|[A-Za-z]:(?:/|\z))} ? $word : norm("$cwd/$word");
}

# 区切りを / に、/c/ を C:/ にそろえ、. と .. を畳む
sub norm {
    my ($p) = @_;
    $p =~ s{\\}{/}g;
    $p =~ s{\A/([A-Za-z])(?=/|\z)}{\U$1:} if $^O =~ /\A(?:MSWin32|msys|cygwin)\z/;
    my $abs = $p =~ m{\A/};
    my @out;
    for (split m{/+}, $p) {
        next if $_ eq '' || $_ eq '.' || $_ eq '..' && @out && $out[-1] =~ /\0/;
        if ($_ eq '..' && @out && $out[-1] ne '..') { pop @out } else { push @out, $_ }
    }
    my $r = ($abs ? '/' : '') . join('/', @out);
    return $r eq '' ? '.' : $r;
}
