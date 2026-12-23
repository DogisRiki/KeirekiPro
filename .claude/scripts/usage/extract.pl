#!/usr/bin/env perl
# =====================================================================
# extract.pl: Claude Code の会話の記録(JSONL)から、集計に要る数と名前だけを抜き出す部品
#
# 呼び出し方:
#   perl extract.pl --state <記録の置き場所> --all --skip-locked|--wait [--jobs <数>] --repo <本体の作業フォルダ>
#     このリポジトリの全部の会話の記録の続きを読み、<記録の置き場所>/extract/ に書く。
#     --jobs に2以上を渡すと、先に --skip-locked の子をその数(上限 MAX_JOBS)だけ同時に動かして記録の鍵を読み分けさせ、
#     子がすべて終わってから、子が読み残した記録の鍵を、渡した --skip-locked か --wait のとおりに読む。
#     全部の記録を同時に読み分けるのは、1つの記録の置き場所につき、1つの呼び出しだけである(run_all)
#   perl extract.pl hook
#     フックの入力を標準入力で受け、hook_event_name ごとの仕事をする(run_hook)。失敗しても 0 で終わり、
#     理由を <記録の置き場所>/extract/errors.log に残す
#
# Claude Code が形を決めているもの(会話の記録の欄の名前と値)を読むのは、この部品だけである。
# 抜き出した行は「この仕組みの中の値」で書き、会話の文・道具の引数・結果の中身は書かない。
#
# 終了コード: 0 読み終えた / 1 記録の置き場所に書けなかったか、データのファイル usage-config.json を読めなかったか、
#   --wait で錠を待つ上限を超えたか、--wait で新しい版の extract.pl が書いた記録を見つけた / 64 引数が違う
# 1つの記録の鍵は、錠 <記録の置き場所>/locks/extract-<記録の鍵> を取ってから読む。錠を取れないときは、
# --skip-locked ではその鍵を飛ばし、--wait では錠が外れるまで待つ。
# 自分より新しい版の extract.pl が書いた記録の鍵は、読み直さず、書き換えない。古い版と新しい版の作業フォルダが、
# 同じ記録を互いに最初から読み直し続けないようにするためである。続きは、新しい版の extract.pl が読む。
# 知らない形の行と壊れた行は飛ばし、飛ばした数を extract/<記録の鍵>.pos に残して 0 で終わる。
# =====================================================================
use strict;
use warnings;
use Getopt::Long qw(GetOptionsFromArray);
use JSON::PP ();
use File::Path ();
use Time::Local ();
use File::Basename ();
use File::Spec ();
use Time::HiRes ();
use POSIX ();
use Digest::SHA ();

# 抜き出し方を変えたら、より大きい整数に上げる。.pos の版の番号がこれより小さい記録の鍵は、最初から読み直す
# 過去の行の結果が変わらない変え方(履歴が足されてから効く line_branch の読み替えなど)では上げない
use constant EXTRACT_VERSION => 6;

my $JSON = JSON::PP->new->utf8->canonical;

# 道具の名前と、この仕組みの中の道具の種類の対応。表に無い名前は other にする
my %TOOL_KIND = (
    Agent => 'agent', AskUserQuestion => 'ask', ExitPlanMode => 'ask',
    Bash => 'shell', PowerShell => 'shell', Monitor => 'wait',
);
# turnOrigin の値のうち、意味が分かっている値と、その行を始めた者の対応。表に無い値は unknown にする。
# coordinator は、親の会話が補助役に話しかけて動き直させた行で、その前の時間は親の会話の側で数えるので peer にする。
# host_synthetic は、デスクトップアプリが自分で入れた行で host にする。上限のあとの再開かどうかは report.pl が見分ける。
# auto_continuation は、所有者の新しい書き込みが無いまま会話が続くときに、Claude Code が自分で入れた行で host にする。
# たとえば、所有者が、自動の許可の判定に止められたコマンドを1回だけ許可したときに入る
my %TURN_FROM = (
    human => 'owner', peer => 'peer', coordinator => 'peer',
    task_notification => 'notice', scheduled => 'notice', sdk => 'notice',
    host_synthetic => 'host', auto_continuation => 'host',
);
# resume-after-usage-limit.sh が会話を再開させるときの知らせの印
use constant RESUME_MARK => '[resume-after-usage-limit]';
# 仕事の識別子として書き残してよい値の形(会話の文を書き残さないため、形を限る)
my $ID_RE = qr/\A[A-Za-z0-9_-]{1,64}\z/;
# 別に起こしたセッションの識別子の形
my $LOCAL_RE = qr/(?<![A-Za-z0-9_])(local_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?![0-9a-f])/;
# Bash の道具で、ファイルの中身を読むコマンドの名前。引数のファイルを読んだ印を書く
my %READ_CMDS = map { $_ => 1 } qw(cat head tail sed nl less more);

# データのファイルの wait_categories(待ちの分類)と stage_marks(段階の印の名前)。run_all が読む
my ($WAIT_CATS, $STAGE_MARKS);
# 外の作業フォルダを開いた履歴(gate_records の値)。run_all と hook_event が読む
my $GATE = [];
# 会話の行の cwd ごとの、その作業フォルダから開いた外の作業フォルダ(gates_of の値)
my %GATES_OF;

# --jobs で同時に動かす子の数の上限。裏で読み直している間も、ほかの会話のフックが時間の上限に届かないように小さくしてある
use constant MAX_JOBS => 4;

# 錠を待つ上限、錠を古いとみなす時間、読んでいる間に錠の時刻を直す間隔(秒)。テストだけが環境変数で短くする
my $LOCK_WAIT  = test_secs(q(KP_USAGE_TEST_LOCK_WAIT),  600);
my $LOCK_STALE = test_secs(q(KP_USAGE_TEST_LOCK_STALE), 60);
my $LOCK_TOUCH = test_secs(q(KP_USAGE_TEST_LOCK_TOUCH), 10);
# 今持っている錠。touched は、錠のディレクトリの時刻を最後に直した時刻
my @LOCKS;
my $NEWER_SEEN = 0;

# この部品の場所。SessionStart で、裏の呼び出しを起動するときと、隣の usage.sh を呼ぶときに使う
my $SELF = File::Spec->rel2abs(__FILE__);
# Claude Code が SessionStart のフックの additionalContext に受ける文字の数の上限と、超えたときに最後に置く1行
use constant CONTEXT_MAX => 10000;
my $CONTEXT_CUT = do { my $s = '[usage] 知らせが多いので一部を省いた。`usage.sh pending` で残りを見る'; utf8::decode($s); $s };

exit main(@ARGV);

sub main {
    my @args = @_;
    return run_hook() if @args == 1 && $args[0] eq 'hook';
    my %o;
    my $ok = GetOptionsFromArray(\@args,
        'state=s'     => \$o{state},
        'all'         => \$o{all},
        'skip-locked' => \$o{skip_locked},
        'wait'        => \$o{wait},
        'jobs=i'      => \$o{jobs},
        'repo=s'      => \$o{repo},
    );
    if (!$ok || @args || !$o{all} || !defined $o{state} || !defined $o{repo}
        || ($o{skip_locked} ? 1 : 0) + ($o{wait} ? 1 : 0) != 1
        || (defined $o{jobs} && $o{jobs} < 1)) {
        print STDERR "usage: perl extract.pl --state <記録の置き場所> --all --skip-locked|--wait [--jobs <数>] --repo <本体の作業フォルダ>\n";
        return 64;
    }
    return run_all(\%o);
}

# フックから呼ばれたとき: 標準入力のフックの入力の hook_event_name で、することを分ける
# 会話を止めないため、どの失敗でも 0 で終わる。記録の置き場所が決まるまでの失敗は、残す場所が無いので捨てる
sub run_hook {
    open(STDERR, '>', File::Spec->devnull);
    binmode STDIN;
    my $in = do { local $/; <STDIN> };
    $in = '' unless defined $in;
    eval { hook_event($in); 1 } or do {
        (my $e = $@ // '') =~ s/\s+/ /g;
        print STDERR "extract.pl: フックの仕事が途中で止まった: $e\n";
    };
    return 0;
}

sub hook_event {
    my ($in) = @_;
    my ($ev) = $in =~ /"hook_event_name"\s*:\s*"([A-Za-z]+)"/;
    return unless defined $ev && $ev =~ /\A(?:PostToolUse|Stop|SessionEnd|SubagentStop|SessionStart)\z/;
    # 記録の置き場所は、入力の cwd の git の共通ディレクトリの下に決める(worktree を消しても残るように)
    my $cwd = hook_str($in, 'cwd');
    return unless defined $cwd && length $cwd;
    my $common = git_common_dir($cwd);
    return unless defined $common;
    my $state = "$common/keirekipro-usage";
    my $exdir = "$state/extract";
    eval { File::Path::mkpath($exdir) } unless -d $exdir;
    return unless -d $exdir;
    open(STDERR, '>>', "$exdir/errors.log") or return;
    # PostToolUse は道具を使うたびに動くので、道具の結果の中身が大きい入力でも速く終えるよう、JSON として解かない
    return hook_duration($in, $state) if $ev eq 'PostToolUse';
    my $d = eval { $JSON->decode($in) };
    if (ref $d ne 'HASH') {
        print STDERR "extract.pl: $ev のフックの入力を JSON として読めない\n";
        return;
    }
    return hook_session_start($state, $common) if $ev eq 'SessionStart';
    # Stop と SessionEnd は本体の会話の記録、SubagentStop は補助役の会話の記録の続きを読む
    my ($path, $key);
    if ($ev eq 'SubagentStop') {
        $path = hook_path($d->{agent_transcript_path});
        $key = "$1.$2" if defined $path && $path =~ m{([A-Za-z0-9_-]+)/subagents/(agent-[A-Za-z0-9_-]+)\.jsonl\z};
    } else {
        $path = hook_path($d->{transcript_path});
        $key = $1 if defined $path && $path =~ m{(?:\A|/)([A-Za-z0-9_-]+)\.jsonl\z};
    }
    if (!defined $key) {
        print STDERR "extract.pl: $ev のフックの入力に、読める形の会話の記録の場所が無い\n";
        return;
    }
    ($WAIT_CATS, $STAGE_MARKS) = load_config();
    if (!$WAIT_CATS) {
        print STDERR "extract.pl: データのファイル usage-config.json の wait_categories か stage_marks を読めない\n";
        return;
    }
    $GATE = gate_records($common);
    # ほかの呼び出しが同じ記録を読んでいれば、その呼び出しが続きを読むので飛ばす
    return with_lock({ state => $state, skip_locked => 1 }, $key, sub { read_record($path, $key, $exdir) });
}

# PostToolUse: 道具の呼び出しの識別子と実行時間を durations/<session_id>.tsv に1行で追記する
# 道具の結果の中にも同じ名前の欄がありうる。Claude Code は上の層の tool_use_id と duration_ms を最後に置くので、
# 最後に出てくる値を使う。session_id は最初に置くので、最初に出てくる値を使う
sub hook_duration {
    my ($in, $state) = @_;
    my ($sid) = $in =~ /"session_id"\s*:\s*"([A-Za-z0-9_-]{1,128})"/;
    my @ids = $in =~ /"tool_use_id"\s*:\s*"([A-Za-z0-9_-]{1,128})"/g;
    my @ms  = $in =~ /"duration_ms"\s*:\s*([0-9]+(?:\.[0-9]+)?)/g;
    return unless defined $sid && @ids && @ms;
    my $dir = "$state/durations";
    eval { File::Path::mkpath($dir) } unless -d $dir;
    my $f = "$dir/$sid.tsv";
    open(my $fh, '>>:raw', $f) or return write_failed($f);
    print $fh "$ids[-1]\t$ms[-1]\n" or return write_failed($f);
    close $fh or return write_failed($f);
    return 0;
}

# SessionStart: 裏で --all --skip-locked を起動し、隣の usage.sh session-context の行を additionalContext に入れて出す
sub hook_session_start {
    my ($state, $common) = @_;
    # 本体の作業フォルダは、git の共通ディレクトリの親とする(worktree の場所を渡すと、消した worktree の会話を読まない)
    my $repo = File::Basename::dirname($common);
    my $pid = fork;
    if (!defined $pid) {
        print STDERR "extract.pl: 裏の --all の呼び出しを起動できない: $!\n";
    } elsif ($pid == 0) {
        # 標準入力と標準出力を閉じないと、Claude Code がフックの終わりを待ち続ける。標準エラーは errors.log のまま
        open(STDIN, '<', File::Spec->devnull);
        open(STDOUT, '>', File::Spec->devnull);
        POSIX::setsid();
        # 抜き出し方の版が上がったあとの会話の始めでは全部の記録を読み直すので、同時に読み分けさせる
        { exec($^X, $SELF, '--state', $state, '--all', '--skip-locked', '--jobs', cpu_count(), '--repo', $repo) };
        print STDERR "extract.pl: 裏の --all の呼び出しを起動できない: $!\n";
        POSIX::_exit(1);
    }
    my $usage = File::Spec->catfile(File::Basename::dirname($SELF), 'usage.sh');
    my $ph;
    if (!open($ph, '-|', 'bash', $usage, 'session-context')) {
        print STDERR "extract.pl: usage.sh session-context を呼べない: $!\n";
        return;
    }
    binmode $ph;
    my @lines;
    while (my $l = <$ph>) {
        $l =~ s/\r?\n\z//;
        next unless length $l;
        utf8::decode($l);
        push @lines, $l;
    }
    if (!close $ph) {
        print STDERR "extract.pl: usage.sh session-context が失敗した\n";
        return;
    }
    return unless @lines;
    my $ctx = join "\n", @lines;
    if (length $ctx > CONTEXT_MAX) {
        my (@keep, $len);
        $len = length $CONTEXT_CUT;
        for my $l (@lines) {
            last if $len + length($l) + 1 > CONTEXT_MAX;
            push @keep, $l;
            $len += length($l) + 1;
        }
        $ctx = join "\n", @keep, $CONTEXT_CUT;
    }
    print STDOUT $JSON->encode({ hookSpecificOutput => { hookEventName => 'SessionStart', additionalContext => $ctx } }), "\n";
    return;
}

# フックの入力から、文字の列の欄の値を、JSON として解かずに取り出す(最初に出てくる欄。上の層の欄は道具の欄より先に来る)
# 返す値は、ファイルの場所に使えるバイトの列
sub hook_str {
    my ($in, $name) = @_;
    return undef unless $in =~ /"\Q$name\E"\s*:\s*("(?:[^"\\]|\\.)*")/s;
    my $v = eval { JSON::PP->new->utf8->allow_nonref->decode($1) };
    return undef if !defined $v || ref $v;
    utf8::encode($v);
    return $v;
}

# フックの入力の会話の記録の場所を、ファイルを開ける形にする(Windows の C:\... は C:/... にそろえる)
sub hook_path {
    my ($p) = @_;
    return undef if !defined $p || ref $p || !length $p;
    utf8::encode($p);
    $p =~ tr{\\}{/} if $p =~ m{\A[A-Za-z]:[\\/]} || $p =~ m{\A\\\\};
    return $p;
}

sub git_common_dir {
    my ($cwd) = @_;
    open(my $g, '-|', 'git', '-C', $cwd, 'rev-parse', '--path-format=absolute', '--git-common-dir') or return undef;
    my $dir = <$g>;
    close $g or return undef;
    return undef unless defined $dir;
    $dir =~ s/\r?\n\z//;
    return length $dir ? $dir : undef;
}

sub run_all {
    my ($o) = @_;
    # 待ちの分類と段階の印の名前が分からないまま抜き出すと、分類と印の無い行が残るので、何も書かずに終わる
    ($WAIT_CATS, $STAGE_MARKS) = load_config();
    if (!$WAIT_CATS) {
        print STDERR "extract.pl: データのファイル usage-config.json の wait_categories か stage_marks を読めない\n";
        return 1;
    }
    my $exdir = "$o->{state}/extract";
    if (!-d $exdir) {
        eval { File::Path::mkpath($exdir) };
        if (!-d $exdir) {
            print STDERR "extract.pl: 記録の置き場所に書けない: $exdir\n";
            return 1;
        }
    }
    # 版が上がった直後に会話がいくつも始まっても、読み直しが重なって PC を遅くしないように、全体の錠を取れた呼び出しだけが読む。
    # --wait は、全体の錠を取れなければ、外れるのを待たずに、子を動かさないで読む。全部の読み直しは、錠を待つ上限より長くかかることがあるため
    my $got = 0;
    my $rc = with_lock_dir({ %$o, skip_locked => 1 }, 'all', sub { $got = 1; read_all($o, $exdir) });
    return $rc if $rc || $got || $o->{skip_locked};
    return read_all({ %$o, jobs => 1 }, $exdir);
}

sub read_all {
    my ($o, $exdir) = @_;
    $GATE = gate_records(git_common_dir($o->{repo}) // "$o->{repo}/.git");
    my @bases = repo_bases($o->{repo});
    # 読む記録の [会話の記録の場所, 記録の鍵] を、読む順に集める
    my (%seen, %repo_keys, @items);
    for my $projects (project_dirs()) {
        opendir(my $pd, $projects) or next;
        my @dirs = sort grep { !/^\./ && -d "$projects/$_" } readdir $pd;
        closedir $pd;
        for my $dir (@dirs) {
            opendir(my $dd, "$projects/$dir") or next;
            my @files = sort grep { /^[A-Za-z0-9_-]+\.jsonl\z/ && -f "$projects/$dir/$_" } readdir $dd;
            closedir $dd;
            for my $file (@files) {
                keep_lock();
                (my $key = $file) =~ s/\.jsonl\z//;
                next if $seen{$key}++;
                my $path = "$projects/$dir/$file";
                # .pos がある記録の鍵は、前にこのリポジトリの会話と見分けたもの
                next unless -e "$exdir/$key.pos" || is_repo_record($path, \@bases);
                $repo_keys{$key} = 1;
                push @items, [$path, $key];
                # 補助役の記録は、本体の会話の記録と同じフォルダの <sessionId>/subagents/ の下にある
                my $sub = "$projects/$dir/$key/subagents";
                opendir(my $sd, $sub) or next;
                my @agents = sort grep { /^agent-[A-Za-z0-9_-]+\.jsonl\z/ && -f "$sub/$_" } readdir $sd;
                closedir $sd;
                for my $af (@agents) {
                    (my $akey = "$key.$af") =~ s/\.jsonl\z//;
                    next if $seen{$akey}++;
                    push @items, ["$sub/$af", $akey];
                }
            }
        }
    }
    run_children($o, \@items, $exdir) if ($o->{jobs} // 1) > 1;
    for my $it (@items) {
        my ($path, $key) = @$it;
        my $rc = with_lock($o, $key, sub {
            read_record($path, $key, $exdir) || rewrite_unknown("$exdir/$key.jsonl");
        });
        return $rc if $rc;
    }
    # 会話の記録のファイルが消えた記録の鍵(.pos だけが残る鍵)も、unknown の行を書き直す
    if (opendir(my $ed, $exdir)) {
        my @gone = sort grep { defined && !$seen{$_} } map { /\A([A-Za-z0-9_.-]+)\.pos\z/ ? $1 : undef } readdir $ed;
        closedir $ed;
        for my $key (@gone) {
            my $rc = with_lock($o, $key, sub { rewrite_unknown("$exdir/$key.jsonl") });
            return $rc if $rc;
        }
    }
    if ($NEWER_SEEN) {
        return 0 if $o->{skip_locked};
        # 飛ばした記録の鍵の続きを読んでいないので、数の足りない集計を作らせないように失敗で終わる
        print STDERR "extract.pl: この作業フォルダの extract.pl が、記録を書いた extract.pl より古い。git fetch origin と git merge origin/main で main を取り込んでから、もう一度動かす\n";
        return 1;
    }
    return write_desktop($exdir, \%repo_keys);
}

# PC の論理コアの数。分からなければ 1
sub cpu_count {
    my $n = `getconf _NPROCESSORS_ONLN 2>/dev/null`;
    $n = $ENV{NUMBER_OF_PROCESSORS} unless defined $n && $n =~ /\A\s*[1-9][0-9]*\s*\z/;
    return defined $n && $n =~ /\A\s*([1-9][0-9]*)\s*\z/ ? $1 : 1;
}

# 読む行が残る記録の鍵が2つ以上あれば、--skip-locked の子を同時に動かし、すべて終わるまで待つ。
# 子は、読む行が残る記録の鍵だけを、残りの大きい順にたどり、錠を取れた鍵だけを読むので、別々の鍵を読み分ける。
# 子の終了コードは見ない。子が読めなかった記録の鍵は、このあとの呼び出し元の読み直しが読むか、失敗として返すため
sub run_children {
    my ($o, $items, $exdir) = @_;
    my @todo;
    for my $it (@$items) {
        keep_lock();
        my $size = -s $it->[0] // 0;
        my $pos = read_pos("$exdir/$it->[1].pos");
        next if is_newer($pos);
        my $done = ($pos && defined $pos->{version} && $pos->{version} eq EXTRACT_VERSION
            && -e "$exdir/$it->[1].jsonl" && $size >= $pos->{size}) ? $pos->{offset} : 0;
        push @todo, [@$it, $size - $done] if $size > $done;
    }
    return if @todo < 2;
    @todo = sort { $b->[2] <=> $a->[2] || $a->[1] cmp $b->[1] } @todo;
    my $n = $o->{jobs} > MAX_JOBS ? MAX_JOBS : $o->{jobs};
    $n = @todo if $n > @todo;
    my $child = { %$o, skip_locked => 1, wait => 0 };
    my @pids;
    for (1 .. $n) {
        my $pid = fork;
        if (!defined $pid) {
            print STDERR "extract.pl: 同時に読む子を起動できない: $!\n";
            last;
        }
        if ($pid == 0) {
            for my $it (@todo) {
                my ($path, $key) = @$it;
                eval { with_lock($child, $key, sub { read_record($path, $key, $exdir) }) };
            }
            POSIX::_exit(0);
        }
        push @pids, $pid;
    }
    waitpid($_, 0) for @pids;
    return;
}

# 記録の鍵の錠 locks/extract-<記録の鍵> を mkdir で取ってから $work を動かし、終わったら錠を外す
# 錠を取れないときは、--skip-locked では飛ばして 0 を返し、--wait では待つ。待つ上限を超えたら 1 を返す
# 錠の時刻が古いとみなす時間より古ければ、錠の持ち主が止まったとみなして取り直す(lib.sh の _kp_lock と同じ決まり)
sub with_lock {
    my ($o, $key, $work) = @_;
    return with_lock_dir($o, "extract-$key", $work);
}

# 錠を持ったまま、別の名前の錠のために重ねて呼べる
sub with_lock_dir {
    my ($o, $name, $work) = @_;
    my $locks = "$o->{state}/locks";
    if (!-d $locks) {
        eval { File::Path::mkpath($locks) };
        return write_failed($locks) unless -d $locks;
    }
    my $dir = "$locks/$name";
    my $start = Time::HiRes::time();
    until (mkdir $dir) {
        return write_failed($dir) unless $!{EEXIST};
        my $mtime = (stat $dir)[9];
        next if defined $mtime && time - $mtime > $LOCK_STALE && (rmdir($dir) || !-e $dir);
        # 錠の持ち主が今外したときは、すぐに取り直す
        next unless defined $mtime;
        return 0 if $o->{skip_locked};
        if (Time::HiRes::time() - $start >= $LOCK_WAIT) {
            print STDERR "extract.pl: 錠が外れるのを待つ上限を超えた: $dir\n";
            return 1;
        }
        # 全体の錠を持ったまま記録の鍵の錠を待つ間も、全体の錠をほかの呼び出しに取り直させない
        keep_lock();
        Time::HiRes::sleep(0.2);
    }
    push @LOCKS, { dir => $dir, touched => Time::HiRes::time(), pid => $$ };
    my $stop = sub { rmdir $_->{dir} for grep { $_->{pid} == $$ } @LOCKS; exit 1 };
    local $SIG{INT}  = $stop;
    local $SIG{TERM} = $stop;
    my $rc = eval { $work->() };
    my $err = $@;
    rmdir $dir;
    pop @LOCKS;
    die $err if $err;
    return $rc;
}

# 大きな記録を読むのに古いとみなす時間より長くかかっても、ほかの呼び出しが錠を取り直さないようにするため。
# 親は子の終わりを待つ間に時刻を直せないので、親から受け継いだ全体の錠の時刻は、子が直す
sub keep_lock {
    return unless @LOCKS;
    my $now = Time::HiRes::time();
    for my $l (@LOCKS) {
        next if $now - $l->{touched} < $LOCK_TOUCH;
        utime(undef, undef, $l->{dir});
        $l->{touched} = $now;
    }
}

sub is_newer {
    my ($pos) = @_;
    my $v = $pos ? $pos->{version} : undef;
    return defined $v && $v =~ /\A[0-9]+\z/ && $v > EXTRACT_VERSION ? 1 : 0;
}

# 抜き出した記録の unknown の行のうち、raw の値がいまの値の一覧(%TURN_FROM)にある行を、値の一覧のとおりに書き直す
# 値の一覧に値を足したあと、古い extract.pl が書いた行と、会話の記録のファイルが消えた古い会話の行を数え直すため
sub rewrite_unknown {
    my ($exf) = @_;
    (my $posf = $exf) =~ s/\.jsonl\z/.pos/;
    if (is_newer(read_pos($posf))) {
        $NEWER_SEEN = 1;
        return 0;
    }
    open(my $in, '<:raw', $exf) or return 0;
    my @all = <$in>;
    close $in;
    # 書き直した行が、ファイルのどこかにすでにある行と同じになったら、同じ行を2つ残さない
    my %have = map { $_ => 1 } grep { /\n\z/ && index($_, '"from":"unknown"') < 0 } @all;
    my (@lines, $changed);
    for my $line (@all) {
        keep_lock();
        if ($line =~ /\n\z/ && index($line, '"from":"unknown"') >= 0) {
            my $d = eval { $JSON->decode($line) };
            if (ref $d eq 'HASH' && ($d->{k} // '') eq 'turn' && ($d->{from} // '') eq 'unknown'
                && defined $d->{raw} && !ref $d->{raw} && defined $TURN_FROM{ $d->{raw} }) {
                $d->{from} = $TURN_FROM{ delete $d->{raw} };
                $line = $JSON->encode($d) . "\n";
                $changed = 1;
                next if $have{$line};
            }
        }
        $have{$line} = 1;
        push @lines, $line;
    }
    return 0 unless $changed;
    my $tmp = "$exf.tmp.$$";
    my $ok = open(my $out, '>:raw', $tmp);
    $ok &&= print $out @lines;
    $ok &&= close $out;
    if (!$ok || !rename($tmp, $exf)) {
        unlink $tmp;
        return write_failed($exf);
    }
    return 0;
}

# デスクトップアプリの手元の記録の置き場所の候補(claude-code-sessions のフォルダ)
# 確かめた置き場所は Windows の %LOCALAPPDATA%\Claude-Data\<名前>\claude-code-sessions だけである
sub desktop_dirs {
    my @locals = ($ENV{LOCALAPPDATA});
    push @locals, "$ENV{USERPROFILE}/AppData/Local"
        if $^O =~ /^(?:MSWin32|msys|cygwin)\z/ && defined $ENV{USERPROFILE} && length $ENV{USERPROFILE};
    my (@dirs, %dup);
    for my $l (grep { defined && length } @locals) {
        my $data = "$l/Claude-Data";
        opendir(my $dh, $data) or next;
        for my $n (sort grep { !/^\./ } readdir $dh) {
            my $d = "$data/$n/claude-code-sessions";
            next if !-d $d || $dup{norm_path($d)}++;
            push @dirs, $d;
        }
        closedir $dh;
    }
    return @dirs;
}

# デスクトップアプリの手元の記録 local_<uuid>.json から、別に起こしたセッションの local_<uuid> と
# 会話の記録の鍵(cliSessionId)の対応を読み、このリポジトリの会話のものだけを extract/desktop.jsonl に書き直す
# 置き場所の候補が1つも無い PC(デスクトップアプリを入れていない PC)では、desktop.jsonl を作らない
sub write_desktop {
    my ($exdir, $repo_keys) = @_;
    my @dirs = desktop_dirs();
    return 0 unless @dirs;
    my %map;
    my @todo = @dirs;
    while (defined(my $d = shift @todo)) {
        opendir(my $dh, $d) or next;
        my @names = sort grep { !/^\./ } readdir $dh;
        closedir $dh;
        for my $n (@names) {
            my $p = "$d/$n";
            if (-d $p) {
                push @todo, $p;
                next;
            }
            next unless $n =~ /\Alocal_[0-9a-f-]+\.json\z/ && -f $p;
            open(my $fh, '<:raw', $p) or next;
            my $text = do { local $/; <$fh> };
            close $fh;
            my $j = eval { $JSON->decode($text) };
            next unless ref $j eq 'HASH';
            my ($local, $session) = ($j->{sessionId}, $j->{cliSessionId});
            next unless defined $local && !ref $local && $local =~ /\A$LOCAL_RE\z/;
            next unless defined $session && !ref $session && $session =~ /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/;
            # 会話の記録のファイルが消えた鍵も、前にこのリポジトリの会話と見分けた鍵(.pos がある鍵)なら残す
            next unless $repo_keys->{$session} || -e "$exdir/$session.pos";
            $map{$local} //= $session;
        }
    }
    my $file = "$exdir/desktop.jsonl";
    my $tmp = "$file.tmp.$$";
    my $ok = open(my $out, '>:raw', $tmp);
    if ($ok) {
        for my $l (sort keys %map) {
            $ok = print $out $JSON->encode({ local => $l, session => $map{$l} }), "\n" or last;
        }
        $ok = close($out) && $ok;
    }
    if (!$ok || !rename($tmp, $file)) {
        unlink $tmp;
        print STDERR "extract.pl: 記録の置き場所に書けない: $file\n";
        return 1;
    }
    return 0;
}

# 会話の記録の置き場所の候補。Windows では ~ が %USERPROFILE% のこともあるので、両方を見る
sub project_dirs {
    my @homes = ($ENV{HOME});
    push @homes, $ENV{USERPROFILE} if $^O =~ /^(?:MSWin32|msys|cygwin)\z/;
    my (@dirs, %dup);
    for my $h (grep { defined && length } @homes) {
        my $d = "$h/.claude/projects";
        next if $dup{norm_path($d)}++;
        push @dirs, $d if -d $d;
    }
    return @dirs;
}

# このリポジトリの作業フォルダ: 本体の作業フォルダと、git worktree list に載った作業フォルダ
# worktree は本体の下の .claude/worktrees/ に作られるので、消した worktree の会話も本体で見分ける
sub repo_bases {
    my ($repo) = @_;
    # cwd は JSON から解いた文字の列なので、引数の場所も文字の列にしてから比べる
    my $r = $repo;
    utf8::decode($r);
    my @bases = (norm_path($r));
    if (open(my $git, '-|', 'git', '-C', $repo, 'worktree', 'list', '--porcelain')) {
        while (my $l = <$git>) {
            $l =~ s/\r?\n\z//;
            next unless $l =~ s/^worktree //;
            utf8::decode($l);
            push @bases, norm_path($l);
        }
        close $git or print STDERR "extract.pl: git worktree list に失敗した。本体の作業フォルダだけで見分ける\n";
    }
    my %u;
    return grep { length && !$u{$_}++ } @bases;
}

# 場所をそろえて比べられる形にする
# Windows の場所(ドライブ文字か \\ で始まるもの)は、\ を / にそろえ、大文字と小文字を区別しない
sub norm_path {
    my ($p) = @_;
    if ($^O eq 'msys' || $^O eq 'cygwin') {
        $p =~ s{^/cygdrive/([A-Za-z])(?=/|\z)}{$1:};
        $p =~ s{^/([A-Za-z])(?=/|\z)}{$1:};
    }
    if ($p =~ m{^[A-Za-z]:(?:[\\/]|\z)} || $p =~ m{^\\\\}) {
        $p =~ tr{\\}{/};
        $p = lc $p;
    }
    $p =~ s{/+\z}{};
    return $p;
}

sub under_base {
    my ($p, $base) = @_;
    return $p eq $base || index($p, "$base/") == 0;
}

# cwd の欄を持つ最初の行の cwd が、このリポジトリの作業フォルダかその下にあるか
# 会話の記録の最初の数行は cwd の欄を持たないので、cwd の欄を持つ行まで読み進める
sub is_repo_record {
    my ($path, $bases) = @_;
    open(my $fh, '<:raw', $path) or return 0;
    while (my $line = <$fh>) {
        last unless $line =~ /\n\z/;
        next unless index($line, '"cwd"') >= 0;
        my $d = eval { $JSON->decode($line) };
        next unless ref $d eq 'HASH' && defined $d->{cwd} && !ref $d->{cwd};
        my $cwd = norm_path($d->{cwd});
        return scalar grep { under_base($cwd, $_) } @$bases;
    }
    return 0;
}

# 1つの記録の鍵の続きを読む。.pos は offset(読んだバイト数)size(そのときの大きさ)skipped version を持つ
sub read_record {
    my ($path, $key, $exdir) = @_;
    my $posf = "$exdir/$key.pos";
    my $exf  = "$exdir/$key.jsonl";
    my $pos  = read_pos($posf);
    if (is_newer($pos)) {
        $NEWER_SEEN = 1;
        return 0;
    }
    my $size = -s $path;
    $size = 0 unless defined $size;
    if (!$pos || $size < $pos->{size} || $pos->{offset} > $size
        || !defined $pos->{version} || $pos->{version} ne EXTRACT_VERSION) {
        $pos = { offset => 0, size => 0, skipped => 0 };
    }
    # 前に読んだところから大きさが変わっていなければ、読む行が無いので、開かずに終える
    return 0 if $pos->{offset} && $size == $pos->{offset} && -e $exf;
    open(my $in, '<:raw', $path) or do {
        print STDERR "extract.pl: 会話の記録を開けない: $path\n";
        return 0;
    };
    seek($in, $pos->{offset}, 0) or return 0;
    my $out;
    if ($pos->{offset} == 0) {
        open($out, '>:raw', $exf) or return write_failed($exf);
        print $out $JSON->encode(meta_line($key, $path)), "\n" or return write_failed($exf);
    } else {
        trim_partial($exf) or return write_failed($exf);
        open($out, '>>:raw', $exf) or return write_failed($exf);
    }
    my ($offset, $skipped) = ($pos->{offset}, $pos->{skipped});
    my $st = $pos->{offset} ? read_state($exf, $path, $pos->{offset}) : { ids => {}, rows => {}, branch => undef };
    # calls は、この呼び出しで読んだ道具の呼び出しのうち、結果をまだ読んでいないもの
    # 結果が届いたときに呼び出しが calls に無ければ、読み始めた位置より前の行から探す
    @$st{qw(calls path start)} = ({}, $path, $pos->{offset});
    while (my $line = <$in>) {
        keep_lock();
        # 改行の無い最後の行は書きかけなので、次の呼び出しで読む
        last unless $line =~ /\n\z/;
        $offset += length $line;
        my $d = eval { $JSON->decode($line) };
        if (ref $d ne 'HASH') {
            $skipped++;
            next;
        }
        my ($rows, $unknown) = extract_line($d, $st);
        $skipped++ if $unknown;
        for my $row (@$rows) {
            my $enc = $JSON->encode($row);
            next if $st->{rows}{$enc}++;
            print $out $enc, "\n" or return write_failed($exf);
        }
    }
    close $in;
    close $out or return write_failed($exf);
    my $now = -s $path;
    my $new = {
        offset  => $offset,
        size    => (defined $now && $now > $offset) ? $now : $offset,
        skipped => $skipped,
        version => EXTRACT_VERSION,
    };
    return write_pos($posf, $new);
}

# 書き足しの途中で止まると、抜き出した記録の最後に改行の無い書きかけの行が残る
# 続きを書き足す前に、最後の改行の直後まで切り詰める(書きかけの行は、読み直しで作り直して書く)
sub trim_partial {
    my ($exf) = @_;
    my $size = -s $exf;
    return 1 unless $size;
    open(my $fh, '+<:raw', $exf) or return 0;
    my $end = $size;
    my $keep = 0;
    while ($end > 0) {
        my $n = $end < 4096 ? $end : 4096;
        $end -= $n;
        seek($fh, $end, 0) or return 0;
        my $buf;
        return 0 unless defined read($fh, $buf, $n) && length $buf == $n;
        my $i = rindex($buf, "\n");
        if ($i >= 0) {
            $keep = $end + $i + 1;
            last;
        }
    }
    if ($keep < $size) {
        truncate($fh, $keep) or return 0;
    }
    close $fh or return 0;
    return 1;
}

# 続きを読む前に、前に抜き出した記録から、抜き出し済みの行と message.id を読み、
# 会話の記録の読んだ位置より前から、最後の gitBranch を読む
# 同じ応答は1つの message.id で2行以上に書かれ、その行が前の呼び出しと今の呼び出しにまたがることがあるため
# 書き足したあと .pos を書く前に止まると、次の呼び出しは同じ行をもう一度読む。抜き出し済みの行と同じ行は書かない
# そのときの gitBranch は、抜き出した記録の最後の branch の行ではなく、読み直す位置の直前の値でなければならない
sub read_state {
    my ($exf, $path, $offset) = @_;
    my $st = { ids => {}, rows => {}, branch => branch_before($path, $offset), gate => gate_before($path, $offset) };
    open(my $fh, '<:raw', $exf) or return $st;
    while (my $l = <$fh>) {
        (my $enc = $l) =~ s/\n\z//;
        $st->{rows}{$enc} = 1;
        next unless index($l, '"k":"msg"') >= 0;
        my $d = eval { $JSON->decode($l) };
        $st->{ids}{$d->{id}} = 1 if ref $d eq 'HASH' && defined $d->{id};
    }
    close $fh;
    return $st;
}

# 会話の記録の $offset より前の行のうち、gitBranch を持つ最後の行のブランチ
sub branch_before {
    my ($path, $offset) = @_;
    return scan_back($path, $offset, '"gitBranch"', sub { line_branch($_[0]) });
}

# 会話の記録の $offset より前の行のうち、cwd と時刻を持つ最後の行の外の作業フォルダ(line_gate の値)。無ければ undef
sub gate_before {
    my ($path, $offset) = @_;
    return undef unless @$GATE;
    my $found = scan_back($path, $offset, '"cwd"', sub { my @g = line_gate($_[0]); return @g ? \@g : undef });
    return $found ? $found->[0] : undef;
}

# 会話の記録の1行のブランチ。gitBranch が無ければ undef
# 会話の設定とフックを変えている間、会話の作業フォルダはブランチを取り出していないので、gitBranch は HEAD になる。
# そのままでは、会話をクリアしたあとの行がどの Issue にも入らない。そこで、その作業フォルダから、行の時刻までに開いた
# 外の作業フォルダ(gate-work.sh open が作る)のうち、最も新しいもののブランチにする。当たるものが無いときと、
# その外の作業フォルダを、行の時刻までに別の会話の作業フォルダが引き継いだときは、HEAD のままにする
sub line_branch {
    my ($d) = @_;
    my $br = $d->{gitBranch};
    return undef unless defined $br && !ref $br && length $br;
    return $br unless $br eq 'HEAD';
    my ($g) = line_gate($d);
    return $g ? $g->{branch} : $br;
}

# 会話の記録の1行の作業フォルダから、行の時刻までに開いた外の作業フォルダのうち、最も新しいもの(gate_records の要素)。
# 当たるものが無いときと、行の時刻までに別の会話の作業フォルダが引き継いだときは undef。行に cwd か時刻が無ければ空の配列を返す
sub line_gate {
    my ($d) = @_;
    return () unless @$GATE && defined $d->{cwd} && !ref $d->{cwd};
    my $ts = iso_ts($d->{timestamp});
    return () unless defined $ts;
    for my $g (@{ $GATES_OF{ $d->{cwd} } ||= gates_of(norm_path($d->{cwd})) }) {
        next unless $g->{ts} <= $ts;
        return defined $g->{taken} && $g->{taken} <= $ts ? undef : $g;
    }
    return undef;
}

# 外の作業フォルダ $g を開いている間の道具の呼び出しが、どちらの作業フォルダの作業かを表す行。どちらとも言えない呼び出しでは返さない。
# 会話の作業フォルダのファイルを読むだけの呼び出しは、外の作業フォルダで作業している間もするので、どちらの印にもしない。
# ファイルの場所とコマンドは、見分けるためだけに読み、書かない
sub place_row {
    my ($ts, $g, $name, $in) = @_;
    my $gate_name = 'gate-work-' . ($g->{branch} =~ tr{/}{-}r);
    my $at;
    if ($name =~ /\A(?:Read|Edit|Write|NotebookEdit)\z/) {
        my $p = $in->{file_path} // $in->{notebook_path};
        return () unless defined $p && !ref $p;
        $p = norm_path($p);
        my $trees = "$g->{origin}/.claude/worktrees";
        if (under_base($p, norm_path("$trees/$gate_name"))) {
            $at = 'gate';
        } elsif ($name ne 'Read' && under_base($p, $g->{origin}) && !under_base($p, $trees)) {
            $at = 'session';
        }
    } elsif ($name eq 'Bash' && defined $in->{command} && !ref $in->{command}) {
        my $cmd = $in->{command};
        if ($cmd =~ /\bgate-work\.sh[ \t]+(?:git|run|commit|push|shellcheck)\b/ || index($cmd, $gate_name) >= 0) {
            $at = 'gate';
        } elsif ($cmd =~ /\bgit[ \t]+(?:add|commit|push)\b|\brun-check\.sh\b/
            && grep { ($_->[0] eq 'git' && ($_->[1] // '') =~ /\A(?:add|commit|push)\z/) || grep({ /\brun-check\.sh\z/ } grep { defined } @$_[0, 1]) } bash_commands($cmd)) {
            $at = 'session';
        }
    }
    return defined $at ? { k => 'place', ts => $ts, at => $at } : ();
}

# 作業フォルダ $cwd から開いた外の作業フォルダを、新しい順に返す
sub gates_of {
    my ($cwd) = @_;
    # 本体の作業フォルダの下には、ほかの worktree もある
    return [ grep { under_base($cwd, $_->{origin}) && index($cwd, "$_->{origin}/.claude/worktrees/") != 0 } @$GATE ];
}

# gate-work.sh の履歴の、読める行の branch・origin(会話の作業フォルダ)・ts(開いた時刻)・taken(同じブランチの次の行の時刻。
# 無ければ undef)を、新しい順に返す
sub gate_records {
    my ($common) = @_;
    open(my $fh, '<:raw', "$common/keirekipro-gate-work/history.jsonl") or return [];
    my @g;
    while (my $l = <$fh>) {
        my $r = eval { $JSON->decode($l) };
        next unless ref $r eq 'HASH';
        my ($branch, $origin, $ts) = (@$r{qw(branch origin_folder)}, iso_ts($r->{created_at}));
        next if grep { !defined $_ || ref $_ || !length $_ } $branch, $origin, $ts;
        push @g, { branch => $branch, origin => norm_path($origin), ts => $ts };
    }
    close $fh;
    # 同じ秒に書いた行は、あとから足した行を先にする
    @g = map { $g[$_] } sort { $g[$b]{ts} <=> $g[$a]{ts} || $b <=> $a } 0 .. $#g;
    my %next;
    for my $g (@g) {
        $g->{taken} = $next{ $g->{branch} };
        $next{ $g->{branch} } = $g->{ts};
    }
    return \@g;
}

# 結果が届いた道具の呼び出しを、会話の記録の読み始めた位置より前の行から探す
# 呼び出しを読んだあと、結果を読む前に、前の呼び出しが読み終えたとき(道具が動いている間に読んだとき)に当たる
sub call_before {
    my ($st, $id) = @_;
    return undef unless $st->{start};
    return scan_back($st->{path}, $st->{start}, $id, sub {
        my ($d) = @_;
        return undef unless ($d->{type} // '') eq 'assistant' && ref $d->{message} eq 'HASH'
            && ref $d->{message}{content} eq 'ARRAY';
        for my $b (@{ $d->{message}{content} }) {
            next unless ref $b eq 'HASH' && ($b->{type} // '') eq 'tool_use' && ($b->{id} // '') eq $id;
            return tool_call($b, iso_ts($d->{timestamp}));
        }
        return undef;
    });
}

# 会話の記録の $offset より前の行を後ろから見て、$needle を含む行を解き、$pick が値を返した最初の値を返す
# 最後の数行で見つかることが多いので、ファイルの後ろから 64KB ずつ読む
sub scan_back {
    my ($path, $offset, $needle, $pick) = @_;
    open(my $fh, '<:raw', $path) or return undef;
    my ($end, $tail) = ($offset, '');
    while ($end > 0) {
        keep_lock();
        my $n = $end < 65536 ? $end : 65536;
        $end -= $n;
        seek($fh, $end, 0) or last;
        my $buf;
        last unless defined read($fh, $buf, $n) && length $buf == $n;
        my @lines = split /\n/, $buf . $tail, -1;
        # 読んだ塊の先頭は前の行の途中のことがあるので、前の塊と合わせてから見る
        $tail = $end > 0 ? shift @lines : '';
        for my $l (reverse @lines) {
            next unless index($l, $needle) >= 0;
            my $d = eval { $JSON->decode($l) };
            next unless ref $d eq 'HASH';
            my $v = $pick->($d);
            return $v if defined $v;
        }
    }
    close $fh;
    return undef;
}

# 会話の記録の1行から、抜き出す行を作る。会話の文、道具の引数と結果の中身は読まない
# 返す値: 抜き出す行の配列と、知らない形の行かどうか
sub extract_line {
    my ($d, $st) = @_;
    my @rows;
    my $ts = iso_ts($d->{timestamp});
    # 会話の作業フォルダがほかのブランチを取り出したまま外の作業フォルダを開くと、gitBranch は変わらない。
    # report.pl が、開く直前のブランチと比べられるように、branch の行より先に書く
    my @gate = line_gate($d);
    if (@gate && ($gate[0] // 0) != ($st->{gate} // 0)) {
        $st->{gate} = $gate[0];
        push @rows, { k => 'gate', ts => $ts, name => $gate[0] && $gate[0]{branch}, at => $gate[0] && $gate[0]{ts} };
    }
    my $br = line_branch($d);
    if (defined $br && (!defined $st->{branch} || $st->{branch} ne $br)) {
        $st->{branch} = $br;
        push @rows, { k => 'branch', ts => $ts, name => $br };
    }
    my $type = defined $d->{type} && !ref $d->{type} ? $d->{type} : '';
    if ($type eq 'assistant') {
        my $m = $d->{message};
        return (\@rows, 1) unless ref $m eq 'HASH';
        my $model = defined $m->{model} && !ref $m->{model} ? $m->{model} : undef;
        if (defined $model && $model eq '<synthetic>') {
            # Claude Code が自分で作った行。トークン数は数えず、上限で止まった印だけを残す
            if (($d->{error} // '') eq 'rate_limit') {
                my $q = ref $d->{quotaLimits} eq 'HASH' ? $d->{quotaLimits} : {};
                push @rows, { k => 'limit', ts => $ts, resets_at => num_or_undef($q->{resetsAt}) };
            }
            return (\@rows, 0);
        }
        # 道具の行は、結果の行を読んだときに書く。所有者が権限の確認に答えたかは、結果の行にあるため
        if (ref $m->{content} eq 'ARRAY') {
            for my $b (@{ $m->{content} }) {
                next unless ref $b eq 'HASH' && ($b->{type} // '') eq 'tool_use';
                my $call = tool_call($b, $ts);
                $st->{calls}{$call->{id}} = $call if $call;
                my $name = $b->{name} // '';
                my $in = ref $b->{input} eq 'HASH' ? $b->{input} : {};
                push @rows, read_rows($ts, $d->{cwd}, $name, $in);
                push @rows, place_row($ts, $gate[0], $name, $in) if $gate[0] && defined $br && ($d->{gitBranch} // '') ne 'HEAD';
                if ($name eq 'Skill') {
                    # 審査の印は、あとの分をすべて出荷の段階にするので、審査が動いたと分かる結果を読んだときに書く(tool_call の ev)
                    push @rows, stage_row($ts, $in->{skill}, $in->{args}) unless is_review($in->{skill});
                } elsif ($name eq 'Read' && defined(my $sk = skill_of_path($in->{file_path}))) {
                    # スキルの手順の本文を読んだ時点も段階の印にする。Skill の道具を使わずに手順を進めることがあるため
                    push @rows, stage_row($ts, $sk, '', 'read');
                } elsif (($name eq 'Edit' || $name eq 'Write') && defined(my $ek = skill_of_path($in->{file_path}))) {
                    # 手順の本文を書き換えた印。同じ会話でその本文を読んだ印を、report.pl が段階の印に数えない
                    push @rows, { k => 'skill_edit', ts => $ts, name => $ek } if is_stage_mark($ek);
                }
            }
        }
        my $u  = $m->{usage};
        my $id = $m->{id};
        return (\@rows, 1) unless ref $u eq 'HASH' && defined $id && !ref $id && length $id;
        return (\@rows, 0) if $st->{ids}{$id}++;
        my ($cw5, $cw1h);
        if (ref $u->{cache_creation} eq 'HASH') {
            $cw5  = count($u->{cache_creation}{ephemeral_5m_input_tokens});
            $cw1h = count($u->{cache_creation}{ephemeral_1h_input_tokens});
        } else {
            # 内訳の無い記録では、書き込みの全部を既定の5分に数える
            ($cw5, $cw1h) = (count($u->{cache_creation_input_tokens}), 0);
        }
        my $stu = ref $u->{server_tool_use} eq 'HASH' ? $u->{server_tool_use} : {};
        push @rows, {
            k    => 'msg', ts => $ts, id => $id, model => $model,
            in   => count($u->{input_tokens}), cw5 => $cw5, cw1h => $cw1h,
            cr   => count($u->{cache_read_input_tokens}), out => count($u->{output_tokens}),
            ws   => count($stu->{web_search_requests}),
            fast => is_value($u->{speed}, 'fast'),
            us   => is_value($u->{inference_geo}, 'us'),
            end  => is_value($m->{stop_reason}, 'end_turn'),
        };
    } elsif ($type eq 'user') {
        push @rows, turn_row($d, $ts);
        # 所有者か開発者が打ったコマンド。文は、コマンドの名前と引数を探すためだけに読む
        # コマンドの行は <command-message> か <command-name> で始まる。文の途中の <command-name> は、依頼文などに書かれた例である
        my $text = message_text($d->{message});
        if ($text =~ m{\A\s*(?:<command-message>[^<]*</command-message>\s*)?<command-name>/?([^<\s]+)</command-name>}) {
            my $name = $1;
            my $args = $text =~ m{<command-args>(.*?)</command-args>}s ? $1 : '';
            push @rows, stage_row($ts, $name, $args);
        }
        push @rows, result_rows($d, $ts, $st);
    } elsif ($type eq 'system' && ($d->{subtype} // '') eq 'compact_boundary') {
        # 会話の要約の区切り。要約のあとに手順の本文を読み直した印を、report.pl が見分けるために使う
        push @rows, { k => 'compact', ts => $ts };
    } elsif ($type eq 'system' && ($d->{subtype} // '') eq 'api_error') {
        my $ms = num_or_undef($d->{retryInMs});
        push @rows, { k => 'retry', ts => $ts, ms => $ms } if defined $ms;
    } elsif ($type eq 'queue-operation' && ($d->{operation} // '') eq 'enqueue') {
        push @rows, job_end_row($d, $ts);
    }
    my $pr = $d->{prNumber};
    push @rows, { k => 'pr', ts => $ts, number => $pr + 0 } if defined $pr && !ref $pr && $pr =~ /^\d+\z/;
    return (\@rows, 0);
}

# user の行を始めた者。turnOrigin の無い行(道具の結果と、ローカルのコマンドの行)は返さない
sub turn_row {
    my ($d, $ts) = @_;
    my $o = $d->{turnOrigin};
    # turnOrigin を持たない行(v2.1.275 までの所有者の行、今の版にもある task-notification の行、
    # 補助役の記録の coordinator の行)は、同じ値を origin.kind に - でつないで書く
    if (!defined $o && ref $d->{origin} eq 'HASH') {
        $o = $d->{origin}{kind};
        $o =~ tr/-/_/ if defined $o && !ref $o;
    }
    return () unless defined $o && !ref $o;
    my $row = { k => 'turn', ts => $ts, from => $TURN_FROM{$o}, job => undef };
    if ($o eq 'task_notification') {
        # 文は、印を含むかと、知らせの元の仕事の識別子を見るためだけに読み、書かない
        my $text = message_text($d->{message});
        if (index($text, RESUME_MARK) >= 0) {
            $row->{from} = 'limit';
        } elsif ($text =~ m{<task-id>([^<]*)</task-id>}) {
            my $job = $1;
            $row->{job} = $job if $job =~ $ID_RE;
        }
    }
    if (!defined $row->{from}) {
        # 会話の文が入らないように、英字と数字と _ と - だけの40文字以内の値だけを残す
        $row->{from} = 'unknown';
        $row->{raw} = $o =~ /\A[A-Za-z0-9_-]{1,40}\z/ ? $o : '';
    }
    return $row;
}

# 裏で動かした仕事が終わった時刻の行。会話が動いている間に仕事が終わると、終わりの知らせが user の行にならず、
# 知らせを待ち行列に入れた queue-operation の行だけが残ることがあるので、その行から作る。
# 仕事の途中の知らせ(Monitor の出来事など)は <status> を持たないので、終わりとみなさない。文は書かない
sub job_end_row {
    my ($d, $ts) = @_;
    my $text = defined $d->{content} && !ref $d->{content} ? $d->{content} : '';
    return () unless $text =~ /\A\s*<task-notification>/ && $text =~ /<status>/;
    my ($job) = $text =~ m{<task-id>([^<]*)</task-id>};
    return () unless defined $job && $job =~ $ID_RE;
    return { k => 'job_end', ts => $ts, job => $job };
}

# 段階の印の行。stage_marks に載った名前だけを残し、引数からは Issue の番号だけを取り出す
# $via は、手順の本文を読んだ印なら read。コマンドと Skill の道具の印には付けない
sub stage_row {
    my ($ts, $name, $args, $via) = @_;
    return () unless defined $name && !ref $name;
    $name =~ s{\A/}{};
    return () unless length $name && is_stage_mark($name);
    $args = '' unless defined $args && !ref $args;
    my $issue = $args =~ /#(\d{1,9})(?!\d)/ ? $1 + 0 : undef;
    my $row = { k => 'stage', ts => $ts, name => $name, issue => $issue };
    $row->{via} = $via if defined $via;
    return $row;
}

# リポジトリの .claude/skills/<名前>/SKILL.md の場所なら、スキルの名前。ほかの場所なら undef
sub skill_of_path {
    my ($p) = @_;
    return undef unless defined $p && !ref $p;
    return $p =~ m{(?:\A|[/\\])\.claude[/\\]skills[/\\]([A-Za-z0-9_-]+)[/\\]SKILL\.md\z} ? $1 : undef;
}

# ファイルを読んだ行。Read の道具の file_path と、Bash の道具のファイルを読むコマンドの引数から作る。
# report.pl が、要約のあとに同じファイルを読み直した回数を数えるために使う。
# ファイルの場所は書かず、そろえた場所の SHA-1 の先頭16文字だけを書く
sub read_rows {
    my ($ts, $cwd, $name, $in) = @_;
    $cwd = undef if ref $cwd;
    my @p;
    if ($name eq 'Read' && defined $in->{file_path} && !ref $in->{file_path}) {
        @p = (abs_path_of($cwd, $in->{file_path}));
    } elsif ($name eq 'Bash' && defined $in->{command} && !ref $in->{command}) {
        @p = bash_read_paths($in->{command}, $cwd);
    }
    return map { my $b = $_; utf8::encode($b); { k => 'read', ts => $ts, f => substr(Digest::SHA::sha1_hex($b), 0, 16) } } grep { defined } @p;
}

# 場所を、$cwd を基にした絶対の場所にし、区切りを / に、Git Bash の /c/ の形をドライブ文字の形にそろえ、. と .. を畳む。
# ドライブ文字の場所は小文字にし、.claude/worktrees/<名前> を除いて、本体のフォルダと worktree の同じファイルをそろえる。
# 変数・置き換え・ワイルドカード・~ を含む場所と、$cwd が分からない相対の場所は undef を返す
sub abs_path_of {
    my ($cwd, $p) = @_;
    return undef unless defined $p && length $p && $p ne '-' && $p !~ /[\$`*?]|\A~/;
    $p =~ tr{\\}{/};
    $p =~ s{\A/([A-Za-z])(?=/|\z)}{$1:};
    if ($p !~ m{\A(?:[A-Za-z]:)?/}) {
        my $base = abs_path_of(undef, $cwd);
        return undef unless defined $base;
        $p = "$base/$p";
    }
    my ($root, $rest) = $p =~ m{\A([A-Za-z]:)?/(.*)\z}s or return undef;
    my @seg;
    for (split m{/}, $rest) {
        next if $_ eq '' || $_ eq '.';
        if ($_ eq '..') { pop @seg } else { push @seg, $_ }
    }
    my $out = join '/', $root // '', @seg;
    $out = lc $out if defined $root;
    $out =~ s{/\.claude/worktrees/[^/]+(?=/|\z)}{};
    return $out;
}

# Bash のコマンドの文字列から、ファイルを読むコマンド(%READ_CMDS)の引数のファイルの場所を、絶対の場所にして返す。
# cd の行き先を追う。sed のスクリプト、head と tail の -n -c の値は場所にしない
sub bash_read_paths {
    my ($cmd, $cwd) = @_;
    my ($dir, @paths) = ($cwd);
    for my $w (bash_commands($cmd)) {
        my ($c, @a) = @$w;
        if ($c eq 'cd') { $dir = @a == 1 ? abs_path_of($dir, $a[0]) : undef; next }
        next unless $READ_CMDS{$c};
        next if $c eq 'sed' && grep { /\A-[A-Za-z]*i|\A--in-place/ } @a;
        my $script = $c eq 'sed' && !grep { /\A-[ef]\z|\A--(?:expression|file)/ } @a;
        while (defined(my $w = shift @a)) {
            if ($w =~ /\A-./) {
                shift @a if (($c eq 'head' || $c eq 'tail') && $w =~ /\A-[nc]\z/) || ($c eq 'sed' && $w =~ /\A-[ef]\z/);
                next;
            }
            if ($script) { $script = 0; next }
            push @paths, abs_path_of($dir, $w);
        }
    }
    return @paths;
}

# Bash のコマンドの文字列を、区切り(改行 && || ; | & 括弧)ごとのコマンドに分け、コマンドごとの単語の配列にして返す。
# 引用符をくくりとして読む。コマンドの名前の前の変数の代入と then などの語、リダイレクトの後ろの単語、
# ヒアドキュメントの本文は、単語に入れない。二重引用符の中の $( ) は単語の一部とし、その中身の文字列を @$inner に足す
sub bash_commands {
    my ($cmd, $inner) = @_;
    $inner //= [];
    my (@words, @cmds, @heredoc);
    my $flush = sub {
        my @w = splice @words;
        shift @w while @w && $w[0] =~ /\A(?:if|elif|while|until|then|do|else|time|!|\{|[A-Za-z_][A-Za-z0-9_]*=.*)\z/s;
        push @cmds, \@w if @w;
    };
    pos($cmd) = 0;
    while (pos($cmd) < length $cmd) {
        next if $cmd =~ /\G(?:[ \t]+|\\\n|#[^\n]*)/gc;
        if ($cmd =~ /\G\n/gc) {
            $flush->();
            for my $end (splice @heredoc) {
                $cmd =~ /\G.*?^[ \t]*\Q$end\E[ \t]*(?:\n|\z)/gcms or pos($cmd) = length $cmd;
            }
        } elsif ($cmd =~ /\G<<-?[ \t]*(['"]?)([A-Za-z0-9_]+)\1/gc) {
            push @heredoc, $2;
        } elsif ($cmd =~ /\G(?:<<<|[0-9]*(?:>>?|<|&>>?|>&))[ \t]*/gc) {
            bash_word(\$cmd, $inner);
        } elsif ($cmd =~ /\G(?:&&|\|\||;;?|\||&|\(|\))/gc) {
            $flush->();
        } elsif (defined(my $w = bash_word(\$cmd, $inner))) {
            push @words, $w;
        } else {
            $cmd =~ /\G./gcs;
        }
    }
    $flush->();
    return @cmds;
}

# $$s の今の位置から単語を1つ読み、引用符を外して返す。単語が無ければ、位置を変えずに undef を返す
sub bash_word {
    my ($s, $inner) = @_;
    my $w;
    while (1) {
        if ($$s =~ /\G([^ \t\n;&|<>()'"\\]+)/gc || $$s =~ /\G'([^']*)'/gc || $$s =~ /\G\\(.)/gcs) {
            $w .= $1;
            next;
        }
        my $p = pos($$s) // 0;
        last unless $$s =~ /\G"/gc;
        my @in;
        if (skip_dquote($s, \@in)) {
            push @$inner, @in;
            $w .= substr($$s, $p + 1, pos($$s) - $p - 2) =~ s/\\(.)/$1/gsr;
            next;
        }
        # $( ) の終わりが見つからないときは、$( ) を見ずに、次の引用符までを読む
        pos($$s) = $p;
        last unless $$s =~ /\G"((?:[^"\\]|\\.)*)"/gcs;
        $w .= $1 =~ s/\\(.)/$1/gsr;
    }
    return $w;
}

# 二重引用符の中の位置から、閉じる引用符の直後まで進み、中の $( ) の中身を @$inner に足す。閉じていなければ 0 を返す
sub skip_dquote {
    my ($s, $inner) = @_;
    while (1) {
        next if $$s =~ /\G(?:[^"\\\$]+|\\.|\$(?!\())/gcs;
        return 1 if $$s =~ /\G"/gc;
        return 0 unless $$s =~ /\G\$\(/gc;
        my $p = pos $$s;
        return 0 unless skip_paren($s);
        push @$inner, substr($$s, $p, pos($$s) - $p - 1);
    }
}

# 括弧の中の位置から、閉じる括弧の直後まで進む。引用符、コメント、ヒアドキュメントの本文の中の括弧は数えない。
# 閉じていなければ 0 を返す
sub skip_paren {
    my ($s) = @_;
    my @heredoc;
    while (1) {
        if ($$s =~ /\G\n/gc) {
            for my $end (splice @heredoc) {
                $$s =~ /\G.*?^[ \t]*\Q$end\E[ \t]*$/gcms or return 0;
            }
        } elsif ($$s =~ /\G<<-?[ \t]*(['"]?)([A-Za-z0-9_]+)\1/gc) {
            push @heredoc, $2;
        } elsif ($$s =~ /\G"/gc) {
            skip_dquote($s, []) or return 0;
        } elsif ($$s =~ /\G\(/gc) {
            skip_paren($s) or return 0;
        } elsif ($$s =~ /\G\)/gc) {
            return 1;
        } else {
            $$s =~ /\G(?:(?<=[ \t\n;(])#[^\n]*|'[^']*'|\\.|[^ \t\n;()'"\\<]+|[ \t;<])/gcs or return 0;
        }
    }
}

# 受け持ちの出来事(recv)と、PR を作った出来事(pr_create)の配列。結果が失敗でないときだけ、結果を読んだときに書く
# コマンドの文字列は、出来事の形を見るためだけに読み、書かない
sub shell_events {
    my ($cmd) = @_;
    return [] unless defined $cmd;
    my @ev;
    if ($cmd =~ /session\.sh[ \t]+(check-start|claim|takeover)[ \t]+#?(\d{1,9})(?![\w-])([^\n;&|]*)/) {
        my ($how, $n, $rest) = ($1, $2, $3);
        my $branch;
        if ($rest =~ /--branch(?:[ \t]+|=)(["']?)([A-Za-z0-9._\/-]{1,200})\1(?![^ \t])/) {
            $branch = $2;
        }
        push @ev, { k => 'recv', how => $how, issue => $n + 0, branch => $branch };
    }
    # 文字列の全部を単語に分けるのは遅いので、当たりうるコマンドだけを分ける
    push @ev, { k => 'pr_create' } if $cmd =~ /\bgh[ \t]+pr[ \t]+create\b/ && has_pr_create($cmd);
    return \@ev;
}

# コマンドの文字列が PR を作るか。二重引用符の中の $( ) の中身も見る
sub has_pr_create {
    my ($cmd) = @_;
    my @inner;
    return 1 if grep { is_pr_create($_) } bash_commands($cmd, \@inner);
    return scalar grep { has_pr_create($_) } @inner;
}

# 単語に分けたコマンドが、PR を作る gh pr create か。使い方を出すだけの形と、作らずに試す形は当てない
sub is_pr_create {
    my ($w) = @_;
    return 0 unless @$w >= 3 && join(' ', @$w[0 .. 2]) eq 'gh pr create';
    return !grep { /\A(?:-h|--help|--dry-run)\z/ } @$w[3 .. $#$w];
}

# 道具の結果の行から、道具の行と結果の行を作る
sub result_rows {
    my ($d, $ts, $st) = @_;
    my $c = ref $d->{message} eq 'HASH' ? $d->{message}{content} : undef;
    return () unless ref $c eq 'ARRAY';
    my $pd = $d->{permissionDecision};
    my $src = ref $pd eq 'HASH' ? $pd->{source} : undef;
    my $perm = defined $src && !ref $src && $src =~ /^user_/ ? 'user' : 'other';
    my ($job, $job_kind) = job_of($d->{toolUseResult});
    my @rows;
    for my $b (@$c) {
        next unless ref $b eq 'HASH' && ($b->{type} // '') eq 'tool_result';
        my $id = $b->{tool_use_id};
        next unless defined $id && !ref $id && length $id;
        my $call = delete $st->{calls}{$id};
        $call = call_before($st, $id) unless $call;
        push @rows, { k => 'tool', ts => $call->{ts}, id => $id, kind => $call->{kind}, cat => $call->{cat},
            perm => $perm, bg => $call->{bg} } if $call;
        push @rows, { k => 'result', ts => $ts, id => $id, err => $b->{is_error} ? JSON::PP::true : JSON::PP::false,
            job => $job, job_kind => $job_kind };
        next unless $call;
        if ($b->{is_error}) {
            # PR を作ったあとに、同じコマンドの後ろの処理が失敗することがある。gh が出した PR の URL の行があれば、PR はできている。
            # 結果の文は、この行を探すためだけに読み、書かない
            my @pr = grep { $_->{k} eq 'pr_create' } @{ $call->{ev} };
            my $text = @pr ? tool_result_text($b->{content}) : '';
            push @rows, map { +{ %$_, ts => $call->{ts} } } @pr
                if $text =~ m{^https://\S+/pull/[0-9]+[ \t\r]*$}m && $text !~ /already exists:/;
            next;
        }
        push @rows, map { +{ %$_, ts => $call->{ts} } } @{ $call->{ev} };
        # 別に起こしたセッションの識別子は、結果の文から探すためだけに読み、ほかは書かない
        if ($call->{spawn}) {
            my %child;
            my $text = tool_result_text($b->{content});
            push @rows, map { { k => 'spawn', ts => $ts, child => $_ } } grep { !$child{$_}++ } $text =~ /$LOCAL_RE/g;
        }
    }
    return @rows;
}

# 出荷の前の審査のスキルの名前か
sub is_review {
    my ($name) = @_;
    return defined $name && !ref $name && $name =~ m{\A/?code-review\z} ? 1 : 0;
}

# 道具の呼び出しの、時刻と、道具の種類と、待ちの分類の名前と、裏で動かしたかどうか
# コマンドの文字列は、待ちの分類を決めるためだけに読み、書かない
sub tool_call {
    my ($b, $ts) = @_;
    my $id = $b->{id};
    return undef unless defined $id && !ref $id && length $id;
    my $name = defined $b->{name} && !ref $b->{name} ? $b->{name} : '';
    my $in = ref $b->{input} eq 'HASH' ? $b->{input} : {};
    my $kind = $TOOL_KIND{$name} // 'other';
    my $cmd = $kind eq 'shell' && defined $in->{command} && !ref $in->{command} ? $in->{command} : undef;
    my $bg = $in->{run_in_background};
    $bg = JSON::PP::is_bool($bg) ? ($bg ? 1 : 0) : (defined $bg && !ref $bg && $bg eq 'true');
    return { ts => $ts, id => $id, kind => $kind, cat => wait_category($kind, $cmd),
        bg => $bg ? JSON::PP::true : JSON::PP::false,
        ev => $name eq 'Skill' && is_review($in->{skill}) ? [ stage_row($ts, $in->{skill}, $in->{args}) ] : shell_events($cmd),
        spawn => $name eq 'mcp__ccd_session__start_session' };
}

# データのファイルの wait_categories の表で、道具の種類と、コマンドの文字列を照らす。当たらなければ空
sub wait_category {
    my ($kind, $cmd) = @_;
    for my $c (@$WAIT_CATS) {
        next unless $c->{kind} eq $kind;
        next if $c->{re} && !(defined $cmd && $cmd =~ $c->{re});
        return $c->{name};
    }
    return '';
}

# 裏で動かした仕事の識別子と仕事の種類。補助役は agentId、裏で動かしたコマンドは backgroundTaskId
sub job_of {
    my ($r) = @_;
    return (undef, undef) unless ref $r eq 'HASH';
    for ([agentId => 'agent'], [backgroundTaskId => 'other']) {
        my $v = $r->{ $_->[0] };
        return ($v, $_->[1]) if defined $v && !ref $v && $v =~ $ID_RE;
    }
    return (undef, undef);
}

# user の行の文。印と識別子を探すためだけに使う
sub message_text {
    my ($m) = @_;
    return '' unless ref $m eq 'HASH';
    my $c = $m->{content};
    return $c if defined $c && !ref $c;
    return '' unless ref $c eq 'ARRAY';
    return join "\n", map { $_->{text} } grep { ref $_ eq 'HASH' && defined $_->{text} && !ref $_->{text} } @$c;
}

# 道具の結果の文。文字列か、text を持つ塊の配列で書かれる
sub tool_result_text {
    my ($c) = @_;
    return $c if defined $c && !ref $c;
    return '' unless ref $c eq 'ARRAY';
    return join "\n", map { $_->{text} } grep { ref $_ eq 'HASH' && defined $_->{text} && !ref $_->{text} } @$c;
}

# データのファイルは、この部品と同じディレクトリに置く
# 返す値: 待ちの分類の配列と、段階の印の名前の表(名前の最後の * は、その前までが同じ名前のどれにも当たる)
sub load_config {
    my $f = File::Spec->catfile(File::Basename::dirname(File::Spec->rel2abs(__FILE__)), 'usage-config.json');
    open(my $fh, '<:raw', $f) or return;
    local $/;
    my $s = <$fh>;
    close $fh;
    my $d = eval { $JSON->decode($s) };
    return unless ref $d eq 'HASH' && ref $d->{wait_categories} eq 'ARRAY' && ref $d->{stage_marks} eq 'HASH';
    my @cats;
    for my $c (@{ $d->{wait_categories} }) {
        return unless ref $c eq 'HASH' && defined $c->{name} && defined $c->{kind};
        my $re;
        if (defined $c->{pattern}) {
            $re = eval { qr/$c->{pattern}/ } or return;
        }
        push @cats, { name => $c->{name}, kind => $c->{kind}, re => $re };
    }
    my %marks = (exact => {}, prefix => []);
    for my $k (keys %{ $d->{stage_marks} }) {
        if ($k =~ /\A(.+)\*\z/) {
            push @{ $marks{prefix} }, $1;
        } else {
            $marks{exact}{$k} = 1;
        }
    }
    return (\@cats, \%marks);
}

sub is_stage_mark {
    my ($name) = @_;
    return 1 if $STAGE_MARKS->{exact}{$name};
    return scalar grep { index($name, $_) == 0 && length $name > length $_ } @{ $STAGE_MARKS->{prefix} };
}

# 会話の記録の時刻(協定世界時の ISO 8601)を、UNIX 秒(小数3桁まで)にする
sub iso_ts {
    my ($s) = @_;
    return undef unless defined $s && !ref $s
        && $s =~ /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(\.\d+)?Z\z/;
    my $t = eval { Time::Local::timegm($6, $5, $4, $3, $2 - 1, $1) };
    return undef unless defined $t;
    return sprintf('%.3f', $t + ($7 // 0)) + 0;
}

sub count {
    my ($v) = @_;
    return defined $v && !ref $v && $v =~ /^\d+\z/ ? $v + 0 : 0;
}

sub num_or_undef {
    my ($v) = @_;
    return defined $v && !ref $v && $v =~ /^\d+(?:\.\d+)?\z/ ? $v + 0 : undef;
}

sub is_value {
    my ($v, $want) = @_;
    return defined $v && !ref $v && $v eq $want ? JSON::PP::true : JSON::PP::false;
}

sub meta_line {
    my ($key, $path) = @_;
    my $meta = {
        k => 'meta', session => $key, agent_id => undef, agent_type => undef, model => undef,
        cwd_is_repo => JSON::PP::true,
    };
    return $meta unless $key =~ /\.agent-([A-Za-z0-9_-]+)\z/;
    # 補助役の記録: agent-<id>.meta.json の agentType とモデル
    $meta->{agent_id} = $1;
    (my $mf = $path) =~ s/\.jsonl\z/.meta.json/;
    if (open(my $fh, '<:raw', $mf)) {
        local $/;
        my $d = eval { $JSON->decode(scalar <$fh>) };
        close $fh;
        if (ref $d eq 'HASH') {
            $meta->{agent_type} = name_or_undef($d->{agentType});
            $meta->{model} = name_or_undef($d->{model});
        }
    }
    return $meta;
}

# 補助役の種類とモデルの名前。会話の文が入らないように、名前の形の値だけを残す
sub name_or_undef {
    my ($v) = @_;
    return defined $v && !ref $v && $v =~ /\A[A-Za-z0-9_.:\[\]-]{1,64}\z/ ? $v : undef;
}

# テストのための上書き。環境変数 $name が秒の数なら、その値を使う。無ければ既定の値 $default を使う
sub test_secs {
    my ($name, $default) = @_;
    my $v = $ENV{$name};
    return defined $v && $v =~ /\A[0-9]+(?:\.[0-9]+)?\z/ ? $v : $default;
}

sub read_pos {
    my ($f) = @_;
    open(my $fh, '<:raw', $f) or return undef;
    local $/;
    my $s = <$fh>;
    close $fh;
    my $d = eval { $JSON->decode($s) };
    return undef unless ref $d eq 'HASH';
    for my $k (qw(offset size skipped)) {
        return undef unless defined $d->{$k} && $d->{$k} =~ /^\d+\z/;
    }
    return $d;
}

# .pos は、一時のファイルに書いてから置き換える(途中で止まっても壊れた .pos を残さない)
sub write_pos {
    my ($f, $d) = @_;
    my $tmp = "$f.tmp.$$";
    open(my $fh, '>:raw', $tmp) or return write_failed($tmp);
    print $fh $JSON->encode($d), "\n" or return write_failed($tmp);
    close $fh or return write_failed($tmp);
    rename($tmp, $f) or return write_failed($f);
    return 0;
}

sub write_failed {
    my ($f) = @_;
    print STDERR "extract.pl: 記録の置き場所に書けない: $f\n";
    return 1;
}
