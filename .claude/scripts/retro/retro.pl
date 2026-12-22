#!/usr/bin/env perl
# =====================================================================
# 週1回の振り返り(スキル weekly-retro)が使う、つまずきの数を数えるプログラム
#
# 使い方: perl .claude/scripts/retro/retro.pl <サブコマンド> [引数]
#   collect --out <フォルダ> [--since <時刻>] [--until <時刻>]
#     この PC の会話の記録から、所有者の文と直前の Claude の返事の終わりを場面として抜き出し、<フォルダ> に書く。
#     scenes.jsonl は場面の全部、read-<番号>.md は種類を付ける補助役に読ませる文(日付を書かない)、meta.json は期間である。
#     --since を省くと、前に数え終えた時刻から読む。初めてなら28日前から読む
#   label --scenes <フォルダ>
#     補助役が <フォルダ>/labels-*.json に書いた種類 {"<場面の番号>":["<種類の ID>",...]} を確かめ、時刻と種類だけを手元の記録に足す
#   count --from <時刻> --to <時刻>
#     期間の中の、種類ごとの数を出す
#   status
#     効いたかを確かめる変更、まだ戻していない変更、開いたままの変更の PR、この仕組みを消す提案が要るかを出す
#   publish --scenes <フォルダ> [--issues <番号>,<番号>]
#     種類ごとの数と、マージから28日を過ぎた変更の前後の数を、GitHub の記録の Issue に1つのコメントで書く
#   change-body --scenes <フォルダ> --plan <ファイル> --out <ファイル>
#     進め方を変える PR の本文に入れる節を作る。出してはいけない変更なら、作らずに 2 で終わる
#   revert-body --pr <番号> --out <ファイル>
#     変更を戻す PR の本文に入れる節を、GitHub の記録から作る
#   check-text --scenes <フォルダ> --file <ファイル>
#     GitHub に出す文に、会話の文と、手元の場所と、メールアドレスが入っていないかを確かめる
# 時刻は 2026-12-28T00:00:00Z の形で渡す。結果は標準出力に JSON の1行で出す。
#
# 手元の記録の置き場所は <git の共通ディレクトリ>/keirekipro-retro/ で、会話の文を書かない。
# 終了コード: 0 は成功、1 は失敗、2 は決まりに合わないので出さない、64 は引数の誤り。1 と 2 では標準エラーに理由を出す
# 前提: perl(JSON::PP)・git・gh
# =====================================================================
use strict;
use warnings;
use utf8;
use Encode qw(decode encode);
use File::Basename qw(dirname);
use File::Path qw(make_path);
use File::Temp ();
use Getopt::Long qw(GetOptionsFromArray);
use JSON::PP ();
use POSIX qw(strftime);
use Time::Local qw(timegm);

use constant DAY => 86400;
# 変える前と後を比べる日数、この仕組みを消す提案をするまでの日数
use constant WINDOW => 28;
use constant REMOVE_AFTER => 56;
# 効いたとみなす、後の数の上限(前の数に対する倍率)
use constant EFFECTIVE => 0.7;
use constant MAX_ISSUES => 3;
# 会話の文とみなす、同じ並びの文字の数。所有者の文は短いので、Claude の返事より短い並びで見つける
use constant OWNER_GRAM => 12;
use constant REPLY_GRAM => 24;
use constant SCENES_PER_FILE => 120;
use constant JOBS => 4;
use constant RECORD_TITLE => '週次の振り返りの記録';
use constant RECORD_MARK => '<!-- keirekipro-retro-record:v1 ';
use constant CHANGE_MARK => '<!-- keirekipro-retro-change:v1 ';
use constant REVERT_MARK => '<!-- keirekipro-retro-revert:v1 ';

binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

my $JSON = JSON::PP->new->utf8->canonical;
my $TEXT_JSON = JSON::PP->new->canonical;
my %TRUSTED = map { $_ => 1 } qw(OWNER MEMBER COLLABORATOR);
my $HERE = dirname(__FILE__);

my %COMMANDS = (
    collect => \&cmd_collect, label => \&cmd_label, count => \&cmd_count, status => \&cmd_status,
    publish => \&cmd_publish, 'change-body' => \&cmd_change_body, 'revert-body' => \&cmd_revert_body,
    'check-text' => \&cmd_check_text,
);

exit main(map { decode('UTF-8', $_) } @ARGV);

sub main {
    my ($cmd, @args) = @_;
    my $run = defined $cmd ? $COMMANDS{$cmd} : undef;
    my %o;
    if (!$run || !GetOptionsFromArray(\@args, \%o, map { "$_=s" } qw(out since until scenes from to issues plan pr file)) || @args) {
        print STDERR "retro.pl: サブコマンドか引数が違う。使い方はこのファイルの冒頭にある。\n";
        return 64;
    }
    my $rc = eval { $run->(\%o) };
    return $rc if defined $rc;
    (my $why = $@ || '理由が分からない') =~ s/\s+\z//;
    my $refused = $why =~ s/\AREFUSED: //;
    print STDERR "retro.pl: $why\n";
    return $refused ? 2 : 1;
}

sub refuse { die "REFUSED: $_[0]\n" }

sub need {
    my ($o, @names) = @_;
    for my $n (@names) {
        die "--$n が無い\n" unless defined $o->{$n} && length $o->{$n};
    }
}

sub out_json { print $TEXT_JSON->encode($_[0]), "\n"; return 0 }

# ---------------------------------------------------------------- 時刻とファイル

sub now { return defined $ENV{KP_RETRO_TEST_NOW} ? epoch($ENV{KP_RETRO_TEST_NOW}) : time }

sub epoch {
    my ($s) = @_;
    die '時刻を読めない: ' . ($s // '(空)') . "\n"
        unless defined $s && $s =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?Z\z/;
    return timegm($6, $5, $4, $3, $2 - 1, $1);
}

sub iso { return strftime('%Y-%m-%dT%H:%M:%SZ', gmtime $_[0]) }

sub read_file {
    my ($f) = @_;
    open(my $h, '<:raw', $f) or die "$f を読めない($!)\n";
    local $/;
    return scalar(<$h>) // '';
}

sub write_file {
    my ($f, $bytes, $append) = @_;
    open(my $h, $append ? '>>:raw' : '>:raw', $f) or die "$f に書けない($!)\n";
    (print {$h} $bytes) && close($h) or die "$f に書けない($!)\n";
    return 1;
}

sub read_json {
    my ($f) = @_;
    my $d = eval { $JSON->decode(read_file($f)) };
    die "$f を JSON として読めない\n" unless ref $d eq 'HASH';
    return $d;
}

sub read_rows {
    my ($f) = @_;
    return [] unless -e $f;
    return [ map { $JSON->decode($_) } grep { /\S/ } split /\n/, read_file($f) ];
}

# コマンドを動かして標準出力を返す。失敗したら、標準エラーの最後の行を添えて die する
sub command {
    my (@cmd) = @_;
    my $errf = File::Temp->new;
    open(my $saved, '>&', \*STDERR) or die "標準エラーを控えられない($!)\n";
    open(STDERR, '>', $errf->filename) or die "標準エラーの置き場所を開けない($!)\n";
    my $ok = open(my $p, '-|', map { encode('UTF-8', $_) } @cmd);
    my $out = '';
    if ($ok) {
        binmode $p;
        local $/;
        $out = <$p> // '';
        close $p;
    }
    my $rc = $ok ? $? : 1;
    open(STDERR, '>&', $saved) or die "標準エラーを戻せない($!)\n";
    binmode STDERR, ':encoding(UTF-8)';
    return $out unless $rc;
    my @lines = grep { /\S/ } split /\n/, decode('UTF-8', read_file($errf->filename));
    die join(' ', @cmd[0 .. ($#cmd < 2 ? $#cmd : 2)]) . ' に失敗した(' . ($lines[-1] // '理由の出力なし') . ")\n";
}

sub git_line { my $s = decode('UTF-8', command('git', @_)); $s =~ s/\r?\n\z//; return $s }

sub common_dir { return git_line('rev-parse', '--path-format=absolute', '--git-common-dir') }

sub state_dir {
    my $d = common_dir() . '/keirekipro-retro';
    make_path($d) unless -d $d;
    return $d;
}

# この PC を表す乱数の名前。PC の名前や利用者の名前を公開の記録に書かないためである
sub pc_id {
    my $f = state_dir() . '/pc-id';
    write_file($f, join('', map { sprintf '%02x', int rand 256 } 1 .. 6) . "\n") unless -s $f;
    my ($id) = read_file($f) =~ /\A([0-9a-f]{12})\s*\z/ or die "$f の中身が違う\n";
    return $id;
}

sub kinds {
    my $k = read_json("$HERE/kinds.json")->{kinds};
    return @$k;
}

sub kind_by_id {
    my ($id) = @_;
    my ($k) = grep { $_->{id} eq ($id // '') } kinds();
    return $k;
}

# ---------------------------------------------------------------- 会話の記録を読む

# このリポジトリの会話の記録のうち、期間の始めよりあとに書かれたファイル
sub transcript_files {
    my ($since) = @_;
    my $main = common_dir();
    $main =~ s{/\.git\z}{};
    my @paths = ($main, decode('UTF-8', command('git', 'worktree', 'list', '--porcelain')) =~ /^worktree (.+?)\r?$/mg);
    s/[^A-Za-z0-9]/-/g for @paths;
    my %own = map { $_ => 1 } @paths;
    # 消した worktree の会話も読む。Claude Code は worktree を本体の .claude/worktrees/ に作る
    my $made = "$paths[0]--claude-worktrees-";
    my ($root) = grep { -d } map { "$_/projects" }
        $ENV{CLAUDE_CONFIG_DIR} ? $ENV{CLAUDE_CONFIG_DIR} : map { "$_/.claude" } grep { defined && length } @ENV{qw(HOME USERPROFILE)};
    die "会話の記録のフォルダが見つからない\n" unless defined $root;
    opendir(my $pd, $root) or die "$root を読めない($!)\n";
    my @files;
    for my $dir (sort grep { $own{$_} || index($_, $made) == 0 } readdir $pd) {
        opendir(my $dd, "$root/$dir") or next;
        push @files, grep { ((stat $_)[9] // 0) >= $since } map { "$root/$dir/$_" } sort grep { /\.jsonl\z/ } readdir $dd;
    }
    return @files;
}

sub message_text {
    my ($d) = @_;
    my $c = ref $d->{message} eq 'HASH' ? $d->{message}{content} : undef;
    return '' unless defined $c;
    return $c unless ref $c;
    return '' unless ref $c eq 'ARRAY';
    return join "\n", map { $_->{text} } grep { ref $_ eq 'HASH' && ($_->{type} // '') eq 'text' && defined $_->{text} } @$c;
}

# 所有者の文から、アプリと Claude Code が足した部分を外す
sub owner_text {
    my ($t) = @_;
    $t =~ s{<system-reminder>.*?</system-reminder>}{}gs;
    if ($t =~ m{<command-name>/?([^<\s]+)</command-name>}) {
        my $name = $1;
        my $args = $t =~ m{<command-args>(.*?)</command-args>}s ? $1 : '';
        $t = "/$name $args";
    }
    $t =~ s/\A\s+|\s+\z//g;
    return $t;
}

# 1つのファイルから、場面と、プログラムが見分ける出来事を抜き出す
sub scan_file {
    my ($path, $since, $until, $emit) = @_;
    open(my $h, '<:raw', $path) or die "$path を読めない($!)\n";
    my $reply;
    while (my $line = <$h>) {
        if (index($line, '"type":"assistant"') >= 0) {
            $reply = $line if index($line, '"type":"text"') >= 0;
            next;
        }
        next unless index($line, '"turnOrigin":"human"') >= 0
            || index($line, 'Stop hook feedback:') >= 0
            || index($line, '[Request interrupted by user') >= 0;
        my $d = eval { $JSON->decode($line) };
        next unless ref $d eq 'HASH' && ($d->{type} // '') eq 'user' && defined $d->{uuid} && !$d->{isSidechain} && !$d->{isCompactSummary};
        my $at = eval { epoch($d->{timestamp}) };
        next unless defined $at && $at >= $since && $at < $until;
        my $text = message_text($d);
        my %row = (id => $d->{uuid}, at => iso($at));
        if ($text =~ /\A\s*Stop hook feedback:/) {
            $emit->({ %row, event => 'hook-sent-back' });
        } elsif ($text =~ /\A\s*\[Request interrupted by user/) {
            $emit->({ %row, event => 'interrupted' });
        } elsif (($d->{turnOrigin} // '') eq 'human') {
            my $owner = owner_text($text);
            # スキルの名前と番号だけのコマンドは、所有者の言葉が無いので数えない
            next if !length $owner || $owner =~ m{\A/\S+(?:\s+#?\d+)*\z};
            my $r = $reply ? message_text(eval { $JSON->decode($reply) } // {}) : '';
            $emit->({ %row, owner => $owner, reply => length $r > 600 ? substr($r, -600) : $r });
        }
    }
    close $h;
}

# 期間の中の行を、ファイルを分けて同時に読み、時刻の順に並べて返す。会話の分岐で写された同じ行は1つにする
sub scan {
    my ($since, $until) = @_;
    my @files = transcript_files($since);
    my @pipes;
    for my $j (0 .. JOBS - 1) {
        my @mine = @files[grep { $_ % JOBS == $j } 0 .. $#files];
        next unless @mine;
        my $pid = open(my $p, '-|') // die "子の処理を始められない($!)\n";
        if (!$pid) {
            binmode STDOUT, ':raw';
            my $ok = eval { scan_file($_, $since, $until, sub { print $JSON->encode($_[0]), "\n" }) for @mine; 1 };
            print STDERR "retro.pl: $@" unless $ok;
            close STDOUT;
            POSIX::_exit($ok ? 0 : 1);
        }
        push @pipes, $p;
    }
    my (%seen, @rows, $failed);
    for my $p (@pipes) {
        binmode $p;
        while (my $l = <$p>) {
            my $r = $JSON->decode($l);
            push @rows, $r unless $seen{ $r->{id} }++;
        }
        close $p or $failed = 1;
    }
    die "会話の記録の一部を読めなかった\n" if $failed;
    return sort { $a->{at} cmp $b->{at} || $a->{id} cmp $b->{id} } @rows;
}

sub cmd_collect {
    my ($o) = @_;
    need($o, 'out');
    my $until = defined $o->{until} ? epoch($o->{until}) : now();
    my $since = defined $o->{since} ? epoch($o->{since}) : (covered_until() // $until - WINDOW * DAY);
    die "期間の始めが終わりより後になっている\n" unless $since < $until;
    my @rows = scan($since, $until);
    my $dir = $o->{out};
    make_path($dir) unless -d $dir;
    my ($n, %auto, @scenes, @read) = (0);
    for my $r (@rows) {
        $auto{ $r->{event} }++ if $r->{event};
        $r->{n} = ++$n unless $r->{event};
        push @scenes, $r unless $r->{event};
    }
    write_file("$dir/scenes.jsonl", join '', map { $JSON->encode($_) . "\n" } @rows);
    write_file("$dir/meta.json", $JSON->encode({ since => iso($since), until => iso($until) }) . "\n");
    while (my @part = splice @scenes, 0, SCENES_PER_FILE) {
        my $f = sprintf '%s/read-%02d.md', $dir, @read + 1;
        write_file($f, encode('UTF-8', join '', map {
            "## 場面 $_->{n}\n\n### 直前の Claude の返事の終わり\n\n" . (substr($_->{reply}, -300) || '(無し)')
                . "\n\n### 所有者の文\n\n" . (length $_->{owner} > 800 ? substr($_->{owner}, 0, 800) . '(以下略)' : $_->{owner}) . "\n\n"
        } @part));
        push @read, $f;
    }
    return out_json({ since => iso($since), until => iso($until), scenes => $n, events => \%auto, read => \@read });
}

# ---------------------------------------------------------------- 手元の記録

sub covered { return @{ read_rows(state_dir() . '/runs.jsonl') } }

sub covered_until {
    my ($last) = sort { $b <=> $a } map { epoch($_->{until}) } covered();
    return $last;
}

# 期間のすべてを数え終えているか
sub is_covered {
    my ($from, $to) = @_;
    for my $r (sort { $a->{since} cmp $b->{since} } covered()) {
        $from = epoch($r->{until}) if epoch($r->{since}) <= $from && epoch($r->{until}) > $from;
    }
    return $from >= $to;
}

sub cmd_label {
    my ($o) = @_;
    need($o, 'scenes');
    my $meta = read_json("$o->{scenes}/meta.json");
    my $rows = read_rows("$o->{scenes}/scenes.jsonl");
    opendir(my $d, $o->{scenes}) or die "$o->{scenes} を読めない($!)\n";
    my $labels = { map { %{ read_json("$o->{scenes}/$_") } } sort grep { /\Alabels-.*\.json\z/ } readdir $d };
    my %read = map { $_->{id} => 1 } grep { $_->{by} eq 'read' } kinds();
    my (@bad, %known, @marks);
    for my $r (@$rows) {
        if ($r->{event}) {
            push @marks, { id => $r->{id}, at => $r->{at}, kinds => [ $r->{event} ] };
            next;
        }
        $known{ $r->{n} } = 1;
        my $l = $labels->{ $r->{n} };
        if (ref $l ne 'ARRAY' || grep { !defined || ref || !$read{$_} } @$l) {
            push @bad, $r->{n};
            next;
        }
        my %u;
        push @marks, { id => $r->{id}, at => $r->{at}, scene => 1, kinds => [ grep { !$u{$_}++ } @$l ] };
    }
    push @bad, grep { !$known{$_} } sort keys %$labels;
    die '種類が無いか、違う種類か、無い場面の番号がある: ' . join(', ', @bad) . "\n" if @bad;
    my $f = state_dir() . '/marks.jsonl';
    my %have = map { $_->{id} => 1 } @{ read_rows($f) };
    write_file($f, join('', map { $JSON->encode($_) . "\n" } grep { !$have{ $_->{id} } } @marks), 1);
    # 期間の行は、種類の行を書き終えてから書く。途中で止まった期間を、数え終えたものとして扱わないためである
    write_file(state_dir() . '/runs.jsonl', $JSON->encode($meta) . "\n", 1);
    return out_json(tally(epoch($meta->{since}), epoch($meta->{until})));
}

# 期間の中の、所有者の文の数と、種類ごとの数。repeated は、その前の28日に同じ種類があった数
sub tally {
    my ($from, $to) = @_;
    my ($scenes, %n, %rep, %last) = (0);
    for my $m (sort { $a->{at} cmp $b->{at} } @{ read_rows(state_dir() . '/marks.jsonl') }) {
        my $at = epoch($m->{at});
        next if $at >= $to;
        my $in = $at >= $from;
        $scenes++ if $in && $m->{scene};
        for my $k (@{ $m->{kinds} }) {
            if ($in) {
                $n{$k}++;
                $rep{$k}++ if defined $last{$k} && $at - $last{$k} <= WINDOW * DAY;
            }
            $last{$k} = $at;
        }
    }
    return {
        since => iso($from), until => iso($to), scenes => $scenes,
        counts => { map { $_->{id} => $n{ $_->{id} } // 0 } kinds() },
        repeated => { map { $_->{id} => $rep{ $_->{id} } // 0 } kinds() },
    };
}

sub cmd_count {
    my ($o) = @_;
    need($o, qw(from to));
    my ($from, $to) = (epoch($o->{from}), epoch($o->{to}));
    die "まだ数えていない時間が期間の中にある\n" unless is_covered($from, $to);
    return out_json(tally($from, $to));
}

sub rate { my ($n, $scenes) = @_; return $scenes ? 100 * $n / $scenes : undef }

# ---------------------------------------------------------------- GitHub の記録

sub gh_read { return command($^X, "$HERE/../usage/read-retry.pl", 'gh', @_) }

# 本文まで含む長い一覧を JSON::PP で読むと何分もかかるので、多い一覧は $jq で要る行と欄だけにして受け取る
sub gh_list {
    my ($path, $jq) = @_;
    my $json = JSON::PP->new->utf8;
    my @pages = eval { $json->incr_parse(gh_read('api', '--paginate', $path, defined $jq ? ('--jq', $jq) : ())) };
    die "gh api $path の出力を読めない" . ($@ ? "($@)" : '') . "\n" if $@ || grep { ref $_ ne 'ARRAY' } @pages;
    return map { @$_ } @pages;
}

# 記録の Issue の番号。書き手がこのリポジトリの関係者のものだけを使う。ほかの人が書いた数を読まないためである
sub record_issue {
    my ($create) = @_;
    my $f = state_dir() . '/record-issue';
    return $1 if -s $f && read_file($f) =~ /\A(\d+)\s*\z/;
    my ($i) = sort { $a->{number} <=> $b->{number} }
        grep { !$_->{pull_request} && ($_->{title} // '') eq RECORD_TITLE && $TRUSTED{ $_->{author_association} // '' } }
        gh_list('repos/{owner}/{repo}/issues?state=all&per_page=100',
            '[.[] | select(.title == "' . RECORD_TITLE . '") | {number, title, author_association, state, locked, pull_request}]');
    my $n = $i ? $i->{number} : undef;
    return undef unless defined $n || $create;
    if (!defined $n) {
        my $body = body_file("週1回の振り返りが、つまずきの種類ごとの数と、進め方の変更が効いたかを、1回に1つのコメントで残す Issue である。\n\n"
            . "Claude が `.claude/scripts/retro/retro.pl` で書く。会話の文は書かない。手で書き足さない。\n");
        ($n) = command('gh', 'issue', 'create', '--title', RECORD_TITLE, '--body-file', $body->filename) =~ m{/issues/(\d+)\s*\z}
            or die "作った記録の Issue の番号を読めない\n";
        $i = { state => 'open' };
    }
    # 前の回が作った直後に失敗していると、開いたままかロックの無いままで残っている
    if ($create) {
        command('gh', 'issue', 'close', $n, '--reason', 'not planned') if $i->{state} eq 'open';
        command('gh', 'issue', 'lock', $n) unless $i->{locked};
    }
    write_file($f, "$n\n") if $i->{state} eq 'closed' && $i->{locked} || $create;
    return $n;
}

# Windows の gh は、Git Bash の perl が返す /tmp/… の場所を開けないので、C:/… の形で返るフォルダに作る
sub body_file {
    my $f = File::Temp->new(DIR => state_dir(), SUFFIX => ".md");
    binmode $f, ':raw';
    print {$f} encode('UTF-8', $_[0]);
    close $f;
    return $f;
}

sub marked {
    my ($text, $mark) = @_;
    my $at = index($text // '', $mark);
    return undef if $at < 0;
    my ($json) = substr($text, $at + length $mark) =~ /\A(\{.*?\}) -->/s or return undef;
    my $d = eval { $TEXT_JSON->decode($json) };
    return ref $d eq 'HASH' ? $d : undef;
}

# この PC の振り返りが書いた記録と、進め方を変えた PR と、戻した PR
sub history {
    my $pc = pc_id();
    my $n = record_issue(0);
    my @records = !defined $n ? () : grep { $_ && $_->{pc} eq $pc }
        map { marked($_->{body}, RECORD_MARK) } grep { $TRUSTED{ $_->{author_association} // '' } }
        gh_list("repos/{owner}/{repo}/issues/$n/comments?per_page=100");
    my $from = substr iso(now() - 120 * DAY), 0, 10;
    my $out = gh_read('pr', 'list', '--state', 'all', '--limit', '1000', '--search', "created:>=$from",
        '--json', 'number,state,body,createdAt,mergedAt,isCrossRepository',
        '--jq', '[.[] | select((.isCrossRepository | not) and (.body | contains("<!-- keirekipro-retro-")))]');
    my $prs = eval { $JSON->decode($out) };
    die "gh pr list の出力を読めない\n" unless ref $prs eq 'ARRAY';
    my (@changes, %reverts);
    for my $p (sort { $a->{number} <=> $b->{number} } @$prs) {
        if (my $c = marked($p->{body}, CHANGE_MARK)) {
            push @changes, { %$p, change => $c } if ($c->{pc} // '') eq $pc;
        }
        if (my $r = marked($p->{body}, REVERT_MARK)) {
            $reverts{ $r->{pr} } = $p->{number} if defined $r->{pr};
        }
    }
    my %judged = map { $_->{pr} => $_ } map { @{ $_->{evaluations} // [] } } @records;
    return { records => \@records, changes => \@changes, reverts => \%reverts, judged => \%judged };
}

sub is_due {
    my ($h, $c) = @_;
    return $c->{state} eq 'MERGED' && !$h->{judged}{ $c->{number} } && !$h->{reverts}{ $c->{number} }
        && (covered_until() // 0) >= epoch($c->{mergedAt}) + WINDOW * DAY;
}

# 変更の前後28日ずつの数を比べる。後の期間に所有者の文が無ければ、数だけを残し、効いたとも効かなかったともしない
sub evaluate {
    my ($c) = @_;
    my $m = epoch($c->{mergedAt});
    my ($from, $to) = ($m - WINDOW * DAY, $m + WINDOW * DAY);
    die "PR #$c->{number} の前後28日に、まだ数えていない時間がある。collect --since と label で数えてからやり直す\n"
        unless is_covered($from, $to);
    my $kind = $c->{change}{kind};
    my ($b, $a) = (tally($from, $m), tally($m, $to));
    my ($bn, $an) = ($b->{counts}{$kind} // 0, $a->{counts}{$kind} // 0);
    my $judged = $a->{scenes} > 0;
    return {
        pr => $c->{number}, kind => $kind, effective => $judged && $bn && $an <= $bn * EFFECTIVE ? JSON::PP::true : JSON::PP::false,
        judged => $judged ? JSON::PP::true : JSON::PP::false,
        before => { n => $bn, scenes => $b->{scenes} }, after => { n => $an, scenes => $a->{scenes} },
    };
}

sub needs_revert { my ($e) = @_; return $e->{judged} && !$e->{effective} }

sub needs_removal {
    my (@records) = @_;
    my ($first) = sort map { $_->{at} } @records;
    return JSON::PP::false unless defined $first && now() - epoch($first) >= REMOVE_AFTER * DAY;
    my $limit = now() - REMOVE_AFTER * DAY;
    my @good = grep { epoch($_->{at}) >= $limit && grep { $_->{effective} } @{ $_->{evaluations} // [] } } @records;
    return @good ? JSON::PP::false : JSON::PP::true;
}

sub cmd_status {
    my $h = history();
    my @c = @{ $h->{changes} };
    my @watch = grep { $_->{state} eq 'MERGED' && !$h->{judged}{ $_->{number} } && !$h->{reverts}{ $_->{number} } } @c;
    return out_json({
        due => [ map { $_->{number} } grep { is_due($h, $_) } @c ],
        watching => [ map { { pr => $_->{number}, kind => $_->{change}{kind}, merged_at => $_->{mergedAt} } } @watch ],
        to_revert => [ sort { $a <=> $b } grep { needs_revert($h->{judged}{$_}) && !$h->{reverts}{$_} } keys %{ $h->{judged} } ],
        open_changes => [ map { $_->{number} } grep { $_->{state} eq 'OPEN' } @c ],
        propose_removal => needs_removal(@{ $h->{records} }),
        covered_until => defined covered_until() ? iso(covered_until()) : undef,
    });
}

sub per_100 { my $r = rate(@_); return defined $r ? sprintf('%.1f', $r) : '-' }

sub cmd_publish {
    my ($o) = @_;
    need($o, 'scenes');
    my @issues = split /,/, $o->{issues} // '';
    die "--issues は番号を , で区切って渡す\n" if grep { !/\A[1-9]\d*\z/ } @issues;
    refuse('1回の振り返りで起票できる Issue は ' . MAX_ISSUES . '件までである') if @issues > MAX_ISSUES;
    my $meta = read_json("$o->{scenes}/meta.json");
    my ($from, $to) = (epoch($meta->{since}), epoch($meta->{until}));
    die "この期間の種類をまだ手元の記録に足していない。label を先に動かす\n" unless is_covered($from, $to);
    my $t = tally($from, $to);
    my $h = history();
    refuse('この期間の記録は、すでに GitHub に書いてある') if grep { epoch($_->{until}) >= $to } @{ $h->{records} };
    my @ev = map { evaluate($_) } grep { is_due($h, $_) } @{ $h->{changes} };
    my $rec = { pc => pc_id(), at => iso(now()), %$t, evaluations => \@ev, issues => [ map { $_ + 0 } @issues ] };
    my $body = RECORD_MARK . $TEXT_JSON->encode($rec) . " -->\n## " . substr($t->{since}, 0, 10) . ' から ' . substr($t->{until}, 0, 10)
        . " の振り返り\n\n所有者の文は $t->{scenes}件だった。\n\n"
        . "| まとまり | つまずきの種類 | 数 | 所有者の文100件あたり | 前の28日にも同じ種類があった数 |\n|---|---|---|---|---|\n"
        . join('', map { "| $_->{group} | $_->{name} | $t->{counts}{$_->{id}} | " . per_100($t->{counts}{ $_->{id} }, $t->{scenes}) . " | $t->{repeated}{$_->{id}} |\n" } kinds());
    $body .= "\n### 4週間たった変更\n\n| PR | つまずきの種類 | 変える前の28日の数 | 変えた後の28日の数 | 所有者の文100件あたり(前と後) | 判定 |\n|---|---|---|---|---|---|\n"
        . join('', map {
            my $k = kind_by_id($_->{kind});
            "| #$_->{pr} | " . ($k ? $k->{name} : $_->{kind}) . " | $_->{before}{n} | $_->{after}{n} | "
                . per_100(@{ $_->{before} }{qw(n scenes)}) . ' と ' . per_100(@{ $_->{after} }{qw(n scenes)}) . ' | '
                . ($_->{effective} ? '効いた' : $_->{judged} ? '3割以上減っていないので戻す' : '変えた後の28日に所有者の文が無いので、判定できない') . " |\n"
        } @ev) if @ev;
    $body .= "\n起票した検査と CI の不具合: " . join('、', map { "#$_" } @issues) . "\n" if @issues;
    my $n = record_issue(1);
    my $f = body_file($body);
    my ($url) = command('gh', 'issue', 'comment', $n, '--body-file', $f->filename) =~ /(https:\S+)/;
    return out_json({
        url => $url, evaluations => \@ev, counts => $t->{counts}, scenes => $t->{scenes},
        propose_removal => needs_removal(@{ $h->{records} }, $rec),
    });
}

# ---------------------------------------------------------------- GitHub に出す文を確かめる

sub squeeze { my ($s) = @_; $s =~ s/[\s>|`*#]+//g; return $s }

# 会話の文と同じ並びの文字を返す。origin/main の文書と .claude/ にもある並びは、会話に出ていても公開されているので除く
sub leaks {
    my ($text, $dir) = @_;
    my $body = squeeze($text);
    my %at;
    for my $size (OWNER_GRAM, REPLY_GRAM) {
        $at{$size}{ substr $body, $_, $size } = 1 for 0 .. length($body) - $size;
    }
    my %hit;
    for my $r (@{ read_rows("$dir/scenes.jsonl") }) {
        for my $p ([ owner => OWNER_GRAM ], [ reply => REPLY_GRAM ]) {
            my ($key, $size) = @$p;
            next unless defined $r->{$key} && $at{$size};
            my $s = squeeze($r->{$key});
            for my $i (0 .. length($s) - $size) {
                my $g = substr $s, $i, $size;
                $hit{$g} = 1 if $at{$size}{$g};
            }
        }
    }
    return () unless %hit;
    my $public = squeeze(join "\n", decode('UTF-8', command('git', 'grep', '-h', '-I', '-e', '', 'origin/main', '--', '*.md', '.claude')),
        map { ($_->{name}, $_->{group}) } kinds());
    return sort grep { index($public, $_) < 0 } keys %hit;
}

sub no_leak {
    my ($text, $dir) = @_;
    my @hit = leaks($text, $dir);
    refuse('会話の文と同じ並びの文字がある。書き直す: ' . join(' / ', @hit > 5 ? @hit[0 .. 4] : @hit)) if @hit;
    my $mail = eval { git_line('config', 'user.email') } // '';
    refuse('git に設定したメールアドレスがある') if length $mail && index(lc $text, lc $mail) >= 0;
    for my $home (grep { defined && length } @ENV{qw(HOME USERPROFILE)}) {
        my ($user) = decode('UTF-8', $home) =~ m{([^/\\]+)[/\\]*\z};
        refuse('この PC の中の場所がある') if defined $user && $text =~ m{(?:Users|home)[/\\]+\Q$user\E}i;
    }
    return 1;
}

sub cmd_check_text {
    my ($o) = @_;
    need($o, qw(scenes file));
    no_leak(decode('UTF-8', read_file($o->{file})), $o->{scenes});
    return out_json({ ok => JSON::PP::true });
}

# ---------------------------------------------------------------- PR の本文の節

# origin/main のファイルに、引用した文がそのまま入っているかを確かめる
sub check_quote {
    my ($c) = @_;
    die "cause には file と quote が要る\n" unless ref $c eq 'HASH' && length($c->{file} // '') && length($c->{quote} // '');
    my $src = eval { decode('UTF-8', command('git', 'show', "origin/main:$c->{file}")) };
    refuse("$c->{file} が origin/main に無い") unless defined $src;
    refuse("$c->{file} に、引用した文が無い") if index(squeeze($src), squeeze($c->{quote})) < 0;
    return 1;
}

# 作業のブランチが md のファイルに足した行と消した行の数
sub md_lines {
    my $base = git_line('merge-base', 'origin/main', 'HEAD');
    my ($add, $del) = (0, 0);
    for my $l (split /\n/, command('git', 'diff', '--numstat', $base, '--', '*.md')) {
        ($add, $del) = ($add + $1, $del + $2) if $l =~ /\A(\d+)\t(\d+)\t/;
    }
    for my $f (split /\0/, command('git', 'ls-files', '-z', '--others', '--exclude-standard', '--', '*.md')) {
        $add += () = read_file(decode('UTF-8', $f)) =~ /\n/g;
    }
    return ($add, $del);
}

sub cmd_change_body {
    my ($o) = @_;
    need($o, qw(scenes plan out));
    my $p = read_json($o->{plan});
    my $kind = kind_by_id($p->{kind}) or die "kind が kinds.json に無い\n";
    for my $k (qw(trouble old new)) {
        die "$k が無い\n" unless defined $p->{$k} && !ref $p->{$k} && $p->{$k} =~ /\S/;
    }
    die "cause が無い\n" unless ref $p->{cause} eq 'ARRAY' && @{ $p->{cause} };
    die "rule_exists を true か false にする\n" unless JSON::PP::is_bool($p->{rule_exists});
    check_quote($_) for @{ $p->{cause} };

    my %run = (old => [], new => []);
    for my $r (@{ ref $p->{replays} eq 'ARRAY' ? $p->{replays} : [] }) {
        die "replays には way(old か new)と stumbled(true か false)と what が要る\n"
            unless ref $r eq 'HASH' && $run{ $r->{way} // '' } && JSON::PP::is_bool($r->{stumbled}) && length($r->{what} // '');
        push @{ $run{ $r->{way} } }, $r;
    }
    refuse('今の進め方と新しい進め方で、2回ずつやり直していない') if grep { @$_ < 2 } values %run;
    my %bad = map { my $w = $_; $w => scalar grep { $_->{stumbled} } @{ $run{$w} } } keys %run;
    refuse("新しい進め方で良くならなかった(つまずいた回数は、今の進め方が $bad{old}回、新しい進め方が $bad{new}回)")
        unless $bad{new} / @{ $run{new} } < $bad{old} / @{ $run{old} };
    if ($p->{rule_exists}) {
        my ($add, $del) = md_lines();
        refuse("今ある決まりが守られていないことが原因なのに、文書の行が増えている(足した行 ${add}、消した行 ${del})。文を足さずに直す") if $add > $del;
    }

    my $h = history();
    my ($open) = grep { $_->{state} eq 'OPEN' } @{ $h->{changes} };
    refuse("前の変更の PR #$open->{number} が開いたままである") if $open;
    my ($last) = sort { $b cmp $a } map { $_->{at} } @{ $h->{records} };
    my ($same) = grep { defined $last && epoch($_->{createdAt}) >= epoch($last) } @{ $h->{changes} };
    refuse("この回の変更の PR #$same->{number} をすでに出している") if $same;
    my ($busy) = grep { $_->{state} eq 'MERGED' && $_->{change}{kind} eq $kind->{id} && !$h->{judged}{ $_->{number} } && !$h->{reverts}{ $_->{number} } } @{ $h->{changes} };
    refuse("同じ種類のつまずきへの変更 #$busy->{number} が、効いたかを確かめている途中である") if $busy;

    my $to = covered_until() // die "まだ1回も数えていない\n";
    my $from = $to - WINDOW * DAY;
    die "直近の28日に、まだ数えていない時間がある。collect --since と label で数えてからやり直す\n" unless is_covered($from, $to);
    my $t = tally($from, $to);
    my $n = $t->{counts}{ $kind->{id} };
    refuse("直近の28日に「$kind->{name}」が1件も無い") unless $n;

    my $body = CHANGE_MARK . $TEXT_JSON->encode({ pc => pc_id(), kind => $kind->{id}, before => { n => $n, scenes => $t->{scenes}, since => $t->{since}, until => $t->{until} } }) . " -->\n"
        . "## 減らすつまずき\n\n$p->{trouble}\n\n- 種類: $kind->{name}\n- 変える前の28日の数: ${n}件(所有者の文 $t->{scenes}件のうち)\n"
        . "- マージから28日たったあとの振り返りが、同じ数え方で数え直す。数が3割以上減っていなければ、この変更を戻す PR を出す\n\n"
        . "## 原因の場所\n\n"
        . join('', map { my $q = $_->{quote}; $q =~ s/^/> /gm; "`$_->{file}` の次の文\n\n$q\n\n" } @{ $p->{cause} })
        . '- 同じ趣旨の決まりが前からあったか: ' . ($p->{rule_exists} ? 'あった。文を足さずに直した' : '無かった') . "\n\n"
        . "## 変えた進め方\n\n- 今の進め方: $p->{old}\n- 新しい進め方: $p->{new}\n\n"
        . "## つまずいた場面をやり直して比べた結果\n\n| 進め方 | つまずいたか | 起きたこと |\n|---|---|---|\n"
        . join('', map { my $w = $_; map { '| ' . ($w eq 'old' ? '今' : '新しい') . ' | ' . ($_->{stumbled} ? 'つまずいた' : 'つまずかなかった') . " | $_->{what} |\n" } @{ $run{$w} } } qw(old new));
    no_leak($body, $o->{scenes});
    write_file($o->{out}, encode('UTF-8', $body));
    return out_json({ out => $o->{out}, kind => $kind->{id}, before => $n });
}

sub cmd_revert_body {
    my ($o) = @_;
    need($o, qw(pr out));
    my $h = history();
    my $e = $h->{judged}{ $o->{pr} } or die "PR #$o->{pr} の判定が記録に無い\n";
    refuse("PR #$o->{pr} は、戻すと判定されていない") unless needs_revert($e);
    refuse("PR #$o->{pr} を戻す PR #$h->{reverts}{$o->{pr}} がすでにある") if $h->{reverts}{ $o->{pr} };
    my $k = kind_by_id($e->{kind});
    write_file($o->{out}, encode('UTF-8', REVERT_MARK . $TEXT_JSON->encode({ pr => $o->{pr} + 0 }) . " -->\n"
        . "## 戻す理由\n\n#$o->{pr} の変更から28日たっても、「" . ($k ? $k->{name} : $e->{kind}) . "」が3割以上減らなかった。\n\n"
        . "| 期間 | 数 | 所有者の文 | 所有者の文100件あたり |\n|---|---|---|---|\n"
        . "| 変える前の28日 | $e->{before}{n} | $e->{before}{scenes} | " . per_100(@{ $e->{before} }{qw(n scenes)}) . " |\n"
        . "| 変えた後の28日 | $e->{after}{n} | $e->{after}{scenes} | " . per_100(@{ $e->{after} }{qw(n scenes)}) . " |\n"));
    return out_json({ out => $o->{out} });
}
