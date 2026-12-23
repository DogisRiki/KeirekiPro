#!/usr/bin/env perl
# =====================================================================
# 週1回のテスト足し(スキル weekly-mutation-tests)が使うプログラム
#
# 使い方: perl .claude/scripts/mutation/mutation-tests.pl <サブコマンド> [引数]
#   pick
#     今週の分をこの作業フォルダが受け持つことを GitHub の記録に書き、main の最新の全体の測定から、テストを足す箇所を選ぶ。
#     選んだ箇所を <作業の場所>/picked.json に書く。同じ週に始め直せるのは、同じ作業フォルダだけである
#   look --id <箇所の ID>[,<箇所の ID>…]
#     選んだ箇所のうち、書き換えのすべてが見た目か文言だけと分かったものを外し、次の候補に替えて picked.json を書き直す
#   check
#     <作業の場所>/plan.json の形を確かめ、足したテストが、選んだ箇所の書き換えで失敗するかを確かめる
#   body --out <ファイル>
#     PR の本文に入れる節を作る。<ファイル> は、作業フォルダの最上位からの相対の形か、C:/ で始まる形で渡す。
#     check のあとにテストを変えたときと、テストのほかのファイルを変えたときと、ほかのブランチから作られた
#     今週の PR があるときは、作らない
#   publish [--pr <番号>]
#     結果の数と、選んだ箇所の ID を GitHub の記録に書く。テストを足さなかった週は --pr を付けない。
#     出力の review は、上限の数を見直す時期になったときの、それまでの数である
#   reviewed --issue <番号>
#     上限の数を見直す案を出したことを、GitHub の記録に書く
# 作業の場所は frontend/reports/weekly-mutation-tests/ である(git の対象外)。結果は標準出力に JSON の1行で出す。
#
# plan.json は、選んだ箇所のすべての書き換えを1行ずつ持つ。
#   {"rows":[{"id":"<箇所の ID>","mutant":1,"kind":"test","file":"src/…/x.test.ts","name":"<describe> > <it>"},
#            {"id":"<箇所の ID>","mutant":2,"kind":"same","reason":"<理由>"}]}
#   kind は、test(テストを足した)、same(書き換えてもアプリの動きが変わらない)、look(見た目か文言だけ。
#   すべての書き換えが look の箇所は、サブコマンド look で替える)、
#   bug(今の動きが誤りに見える。issue に起票した番号を書く)、held(まだ直していないセキュリティの穴に関わる)の
#   どれかである。same と look と bug には reason が要る。held が1つでもある箇所は、
#   すべての書き換えを held にする。held の箇所は、PR の本文にも記録にも書かない
#
# 終了コード: 0 は成功、1 は失敗、2 は決まりに合わないので進めない、64 は引数の誤り。1 と 2 では標準エラーに理由を出す
# 前提: perl(JSON::PP)・git・gh・docker
# テスト: .claude/scripts/mutation/tests/test-mutation-tests.sh
# =====================================================================
use strict;
use warnings;
use utf8;
use Digest::SHA qw(sha256_hex);
use Encode qw(decode encode);
use File::Basename qw(dirname);
use File::Copy qw(copy);
use File::Path qw(make_path remove_tree);
use File::Temp ();
use Getopt::Long qw(GetOptionsFromArray);
use JSON::PP ();
use POSIX qw(strftime);
use Time::Local qw(timegm);

use constant DAY => 86400;
# 1回に選ぶ箇所の数の上限
use constant LIMIT => 20;
# 上限の数を見直す案を出すまでの週の数
use constant REVIEW_WEEKS => 4;
use constant WORK => 'reports/weekly-mutation-tests';
use constant RECORD_TITLE => '週1回のテスト足しの記録';
use constant RECORD_MARK => '<!-- keirekipro-mutation-tests-record:v1 ';
use constant PR_MARK => '<!-- keirekipro-mutation-tests:v1 ';

binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

my $JSON = JSON::PP->new->utf8->canonical;
my $TEXT_JSON = JSON::PP->new->canonical;
my %TRUSTED = map { $_ => 1 } qw(OWNER MEMBER COLLABORATOR);
my %KINDS = (test => 'テストを足した', same => 'アプリの動きが変わらない', look => '見た目か文言だけ', bug => '不具合として起票した');
my $TEST_FILE = qr{\Afrontend/src/(?:.+/)?(?:__tests__/.+|[^/]+\.test\.tsx?)\z};
my $HERE = dirname(__FILE__);

my %COMMANDS = (
    pick => \&cmd_pick, look => \&cmd_look, check => \&cmd_check, body => \&cmd_body, publish => \&cmd_publish, reviewed => \&cmd_reviewed,
);

exit main(map { decode('UTF-8', $_) } @ARGV);

sub main {
    my ($cmd, @args) = @_;
    my $run = defined $cmd ? $COMMANDS{$cmd} : undef;
    my %o;
    if (!$run || !GetOptionsFromArray(\@args, \%o, map { "$_=s" } qw(out pr issue id)) || @args) {
        print STDERR "mutation-tests.pl: サブコマンドか引数が違う。使い方はこのファイルの冒頭にある。\n";
        return 64;
    }
    my $rc = eval {
        chdir git_line('rev-parse', '--show-toplevel') or die "作業フォルダの最上位に移れない($!)\n";
        $run->(\%o);
    };
    return $rc if defined $rc;
    (my $why = $@ || '理由が分からない') =~ s/\s+\z//;
    my $refused = $why =~ s/\AREFUSED: //;
    print STDERR "mutation-tests.pl: $why\n";
    return $refused ? 2 : 1;
}

sub refuse { die "REFUSED: $_[0]\n" }

sub number {
    my ($o, $n) = @_;
    die "--$n に番号を渡す\n" unless ($o->{$n} // '') =~ /\A[1-9]\d*\z/;
    return $o->{$n} + 0;
}

sub out_json { print $TEXT_JSON->encode($_[0]), "\n"; return 0 }

sub now { return defined $ENV{KP_MUTATION_TEST_NOW} ? epoch($ENV{KP_MUTATION_TEST_NOW}) : time }

sub epoch {
    my ($s) = @_;
    die '時刻を読めない: ' . ($s // '(空)') . "\n"
        unless defined $s && $s =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)Z\z/;
    return timegm($6, $5, $4, $3, $2 - 1, $1);
}

sub iso { return strftime('%Y-%m-%dT%H:%M:%SZ', gmtime $_[0]) }

# 週の番号。全体の測定が始まる土曜の 00:00(UTC)で切り替わる。1970-01-03 が土曜である
sub week_of { return int(($_[0] - 2 * DAY) / (7 * DAY)) }

sub read_file {
    my ($f) = @_;
    open(my $h, '<:raw', $f) or die "$f を読めない($!)\n";
    local $/;
    return scalar(<$h>) // '';
}

sub write_file {
    my ($f, $bytes) = @_;
    open(my $h, '>:raw', $f) or die "$f に書けない($!)\n";
    (print {$h} $bytes) && close($h) or die "$f に書けない($!)\n";
}

sub read_json {
    my ($f) = @_;
    my $d = eval { $JSON->decode(read_file($f)) };
    die "$f を JSON として読めない\n" unless ref $d eq 'HASH';
    return $d;
}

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
    my @lines = grep { /\S/ } split /\n/, decode('UTF-8', read_file($errf->filename)) || decode('UTF-8', $out);
    die join(' ', @cmd[0 .. ($#cmd < 2 ? $#cmd : 2)]) . ' に失敗した(' . ($lines[-1] // '理由の出力なし') . ")\n";
}

sub git_line { my $s = decode('UTF-8', command('git', @_)); $s =~ s/\r?\n\z//; return $s }

sub gh_read { return command($^X, "$HERE/../usage/read-retry.pl", 'gh', @_) }

# 本文まで含む長い一覧を JSON::PP で読むと何分もかかるので、$jq で要る行と欄だけにして受け取る
sub gh_list {
    my ($path, $jq) = @_;
    my $json = JSON::PP->new->utf8;
    my @pages = eval { $json->incr_parse(gh_read('api', '--paginate', $path, '--jq', $jq)) };
    die "gh api $path の出力を読めない" . ($@ ? "($@)" : '') . "\n" if $@ || grep { ref $_ ne 'ARRAY' } @pages;
    return map { @$_ } @pages;
}

sub gh_json {
    my (@args) = @_;
    my $d = eval { $JSON->decode(gh_read(@args)) };
    die join(' ', 'gh', @args[0, 1]) . ' の出力を読めない' . ($@ ? "($@)" : '') . "\n" unless ref $d;
    return $d;
}

sub state_dir {
    my $d = git_line('rev-parse', '--path-format=absolute', '--git-dir') . '/keirekipro-mutation-tests';
    make_path($d) unless -d $d;
    return $d;
}

# この作業フォルダを表す乱数の名前。同じ PC の2つの会話が、同じ週の分を別々に進めないように、worktree ごとに分ける。
# 乱数にするのは、PC の名前や利用者の名前を公開の記録に書かないためである
sub folder_id {
    my $f = state_dir() . '/folder-id';
    write_file($f, join('', map { sprintf '%02x', int rand 256 } 1 .. 6) . "\n") unless -s $f;
    my ($id) = read_file($f) =~ /\A([0-9a-f]{12})\s*\z/ or die "$f の中身が違う\n";
    return $id;
}

# Windows の gh は、Git Bash の perl が返す /tmp/… の場所を開けないので、C:/… の形で返るフォルダに作る
sub body_file {
    my $f = File::Temp->new(DIR => state_dir(), SUFFIX => '.md');
    binmode $f, ':raw';
    print {$f} encode('UTF-8', $_[0]);
    close $f;
    return $f;
}

# 記録の Issue の番号。書き手がこのリポジトリの関係者のものだけを使う。ほかの人が書いた記録を読まないためである
sub record_issue {
    my ($create) = @_;
    my ($i) = sort { $a->{number} <=> $b->{number} } grep { $TRUSTED{ $_->{author_association} // '' } }
        gh_list('repos/{owner}/{repo}/issues?state=all&per_page=100',
            '[.[] | select(.title == "' . RECORD_TITLE . '" and .pull_request == null) | {number, author_association, state, locked}]');
    return $i ? $i->{number} : undef unless $create;
    if (!$i) {
        my $body = body_file("週1回のテスト足しが、選んだ箇所の数と結果の数を、1週間に1つのコメントで残す Issue である。\n\n"
            . "Claude が `.claude/scripts/mutation/mutation-tests.pl` で書く。手で書き足さない。\n");
        my ($n) = command('gh', 'issue', 'create', '--title', RECORD_TITLE, '--body-file', $body->filename) =~ m{/issues/(\d+)\s*\z}
            or die "作った記録の Issue の番号を読めない\n";
        $i = { number => $n, state => 'open' };
    }
    # 前の回が作った直後に失敗していると、開いたままかロックの無いままで残っている
    command('gh', 'issue', 'close', $i->{number}, '--reason', 'not planned') if $i->{state} eq 'open';
    command('gh', 'issue', 'lock', $i->{number}) unless $i->{locked};
    return $i->{number};
}

sub marked {
    my ($text, $mark) = @_;
    my ($json) = ($text // '') =~ /\Q$mark\E(\{.*?\}) -->/s or return undef;
    my $d = eval { $TEXT_JSON->decode($json) };
    return ref $d eq 'HASH' ? $d : undef;
}

# 記録のコメントを、書かれた順に返す
sub records {
    my ($issue) = @_;
    return () unless defined $issue;
    return map { my $r = marked($_->{body}, RECORD_MARK); $r ? { %$r, comment => $_->{id} } : () }
        sort { $a->{id} <=> $b->{id} } grep { $TRUSTED{ $_->{author_association} // '' } }
        gh_list("repos/{owner}/{repo}/issues/$issue/comments?per_page=100", '[.[] | {id, author_association, body}]');
}

sub record_text {
    my ($r) = @_;
    my %r = %$r;
    delete $r{comment};
    my $text = RECORD_MARK . $TEXT_JSON->encode(\%r) . " -->\n## " . substr(iso(($r{week} * 7 + 2) * DAY), 0, 10) . " からの週\n\n";
    return $text . "テストを足す箇所を選んでいる途中である。\n" unless $r{done};
    $text .= "| 結果 | 箇所の数 |\n|---|---|\n" . join('', map { "| $KINDS{$_} | $r{counts}{$_} |\n" } qw(test same look bug));
    $text .= "\n" . ($r{pr} ? "テストを足した PR: #$r{pr}\n" : "足すテストが無かったので、PR は無い。\n");
    $text .= "\n上限の数を見直す案: #$r{review_issue}\n" if $r{review_issue};
    return $text;
}

sub write_record {
    my ($issue, $r) = @_;
    my $body = body_file(record_text($r));
    my @to = $r->{comment} ? ('-X', 'PATCH', "repos/{owner}/{repo}/issues/comments/$r->{comment}") : "repos/{owner}/{repo}/issues/$issue/comments";
    my $id = command('gh', 'api', @to, '-F', 'body=@' . $body->filename, '--jq', '.id');
    ($r->{comment}) = $id =~ /\A(\d+)\s*\z/ or die "書いた記録のコメントの番号を読めない\n";
}

# 今週作られた、テストを足す PR。前の週に選んだ箇所の PR が遅れて作られることがあるので、本文に書いた週でなく、
# 作られた時刻で数える
sub prs_this_week {
    my $week = week_of(now());
    my $from = substr iso(($week * 7 + 2) * DAY), 0, 10;
    my $prs = gh_json('pr', 'list', '--state', 'all', '--limit', '1000', '--search', "created:>=$from",
        '--json', 'number,body,isCrossRepository,createdAt,headRefName',
        '--jq', '[.[] | select((.isCrossRepository | not) and (.body | contains("' . PR_MARK . '"))) | {number, createdAt, headRefName}]');
    return grep { week_of(epoch($_->{createdAt})) == $week } @$prs;
}

# 測ったコミットまでの7日に変わった行。{"src/a.ts":[[<始め>,<終わり>],…]}
sub changed_lines {
    my ($sha, $measured) = @_;
    my $base = git_line('rev-list', '-1', '--first-parent', '--before=' . iso($measured - 7 * DAY), $sha);
    return {} unless length $base;
    my (%lines, $file);
    for my $l (split /\n/, decode('UTF-8', command('git', '-c', 'core.quotePath=false', 'diff', '-U0', '--no-color', '--no-ext-diff', $base, $sha, '--', 'frontend/src'))) {
        if ($l =~ m{\A\+\+\+ (?:b/frontend/(.+?)|/dev/null)\t?\r?\z}) { $file = $1 }
        elsif (defined $file && $l =~ /\A\@\@ -\S+ \+(\d+)(?:,(\d+))? \@\@/) {
            my $n = $2 // 1;
            push @{ $lines{$file} }, [ $1 + 0, $1 + $n - 1 ] if $n;
        }
    }
    return \%lines;
}

sub run_node {
    my ($name) = @_;
    copy("$HERE/$name", 'frontend/' . WORK . "/$name") or die "$name を作業の場所に写せない($!)\n";
    command('bash', '.claude/scripts/parallel/run-check.sh', '--wait', 'frontend', 'node', WORK . "/$name", WORK);
}

sub work_file { return 'frontend/' . WORK . "/$_[0]" }

# すべての組の結果がそろった、いちばん新しい測定を取り出す。backend だけを測れなかった実行は失敗で終わるが、
# frontend の結果は使えるので、実行の成否でなく、結果がそろっているかで選ぶ
sub download_reports {
    my ($used) = @_;
    my ($shards) = read_file('.github/workflows/mutation-report.yaml') =~ /^\s*STRYKER_SHARDS:\s*'(\d+)'/m
        or die "mutation-report.yaml から組の数を読めない\n";
    my $reports = 'frontend/' . WORK . '/reports';
    my $runs = gh_json('run', 'list', '--workflow', 'mutation-report.yaml', '--branch', 'main', '--status', 'completed',
        '--limit', '10', '--json', 'databaseId,headSha,createdAt');
    for my $run (@$runs) {
        last if $run->{databaseId} <= $used;
        my %has = map { $_ => 1 } gh_list("repos/{owner}/{repo}/actions/runs/$run->{databaseId}/artifacts?per_page=100",
            '[.artifacts[] | select(.expired | not) | .name]');
        next if grep { !$has{"stryker-report-$_"} } 1 .. $shards;
        remove_tree($reports, { error => \my $left });
        die "$reports を空にできない\n" if @$left;
        make_path($reports);
        gh_read('run', 'download', $run->{databaseId}, '--pattern', 'stryker-report-*', '--dir', $reports);
        return $run unless grep { !-s "$reports/stryker-report-$_/mutation/mutation.json" } 1 .. $shards;
    }
    refuse('まだ使っていない、frontend のコードをすべて測り終えた測定が無い');
}

# 見た目か文言だけと分かった箇所を除き、候補の並びの先頭から選び直す
sub repick {
    my (@look) = @_;
    my %look = map { $_ => 1 } @look;
    my @spots = grep { !$look{ $_->{id} } } @{ read_json(work_file('candidates.json'))->{spots} };
    my $picked = read_json(work_file('picked.json'));
    $picked->{spots} = [ @spots[0 .. (@spots < LIMIT ? @spots : LIMIT) - 1] ];
    my $layers = $picked->{counts}{picked};
    $_ = 0 for values %$layers;
    $layers->{ $_->{layer} }++ for @{ $picked->{spots} };
    write_file(work_file('picked.json'), $JSON->encode($picked));
    return $picked;
}

sub cmd_look {
    my ($o) = @_;
    my $state = read_json(work_file('state.json'));
    my %old = map { $_->{id} => 1 } @{ read_json(work_file('picked.json'))->{spots} };
    my @ids = split /,/, $o->{id} // '';
    die "--id に、選んだ箇所の ID を渡す\n" if !@ids || grep { !$old{$_} } @ids;
    my %look = map { $_ => 1 } @{ $state->{look} // [] }, @ids;
    $state->{look} = [ sort keys %look ];
    write_file(work_file('state.json'), $JSON->encode($state));
    my $picked = repick(@{ $state->{look} });
    return out_json({ picked => scalar @{ $picked->{spots} }, added => [ grep { !$old{$_} } map { $_->{id} } @{ $picked->{spots} } ], look => scalar @{ $state->{look} } });
}

sub cmd_pick {
    my $week = week_of(now());
    my $folder = folder_id();
    my @records = records(record_issue(0));
    my ($mine) = grep { $_->{week} == $week } @records;
    refuse('今週のテスト足しは終わっている') if $mine && $mine->{done};
    refuse('今週のテスト足しは、ほかの会話か、ほかの PC が進めている') if $mine && $mine->{folder} ne $folder;
    my ($pr) = prs_this_week();
    refuse("今週のテストを足す PR は、すでに作られている(#$pr->{number})") if $pr;

    my ($used) = sort { $b <=> $a } 0, map { $_->{run} } grep { $_->{done} } @records;
    my $run = download_reports($used);

    my $issue = record_issue(1);
    if (!$mine) {
        $mine = { week => $week, folder => $folder, run => $run->{databaseId}, commit => $run->{headSha}, at => iso(now()) };
        write_record($issue, $mine);
        # 2つの作業フォルダが同時に書いたときは、先に書いたほうだけが進める
        my ($first) = grep { $_->{week} == $week } records($issue);
        refuse('今週のテスト足しは、ほかの会話か、ほかの PC が進めている') if $first && $first->{comment} != $mine->{comment};
    }

    my $work = 'frontend/' . WORK;
    # 同じ週に始め直したときは、前に見た目か文言だけと分かった箇所を、もう一度選ばない
    my $before = -e "$work/state.json" ? read_json("$work/state.json") : {};
    my @look = ($before->{record}{week} // 0) == $week ? @{ $before->{look} // [] } : ();
    unlink map { "$work/$_.json" } qw(plan checked result);
    my %handled = map { $_ => 1 } map { @{ $_->{handled} // [] } } @records;
    write_file("$work/request.json", $JSON->encode({
        limit => LIMIT, handled => [ sort keys %handled ], changed => changed_lines($run->{headSha}, epoch($run->{createdAt})),
    }));
    run_node('select.mjs');
    my $picked = repick(@look);
    write_file("$work/state.json", $JSON->encode({
        look => \@look, issue => $issue, record => { %$mine, run => $run->{databaseId}, commit => $run->{headSha} },
    }));
    return out_json({ picked => scalar @{ $picked->{spots} }, counts => $picked->{counts}, file => "$work/picked.json", run => $run->{databaseId} });
}

# この作業で変えたファイル。まだコミットしていないものも含める
sub changed_files {
    my $base = git_line('merge-base', 'origin/main', 'HEAD');
    my %f = map { $_ => 1 } map { split /\n/, decode('UTF-8', $_) }
        command('git', '-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames', $base),
        command('git', '-c', 'core.quotePath=false', 'ls-files', '--others', '--exclude-standard');
    return sort keys %f;
}

# 変えたファイルを調べ、すべてテストのファイルなら、中身の値を返す
sub tests_digest {
    my @files = changed_files();
    my @other = grep { $_ !~ $TEST_FILE } @files;
    refuse('テストのほかのファイルを変えている: ' . join(', ', @other)) if @other;
    return sha256_hex(map { encode('UTF-8', $_) . "\n" . (-e $_ ? sha256_hex(read_file($_)) : 'deleted') . "\n" } @files);
}

# plan.json の誤りの一覧。選んだ箇所のすべての書き換えに、ちょうど1つの結果があるかも確かめる
sub plan_errors {
    my ($picked, $plan) = @_;
    my %open = map { my $s = $_; map { ("$s->{id} の $_->{n}" => 1) } @{ $s->{mutants} } } @{ $picked->{spots} };
    my %changed = map { $_ => 1 } changed_files();
    my @bad;
    for my $r (ref $plan->{rows} eq 'ARRAY' ? @{ $plan->{rows} } : ()) {
        my $key = ($r->{id} // '?') . ' の ' . ($r->{mutant} // '?');
        push @bad, "$key: 選んだ箇所に無いか、2回書いてある" unless delete $open{$key};
        my $kind = $r->{kind} // '';
        if ($kind eq 'held') { }
        elsif (!$KINDS{$kind}) { push @bad, "$key: kind が違う" }
        elsif ($kind eq 'test') {
            push @bad, "$key: name が無い" unless length($r->{name} // '');
            push @bad, "$key: file が、この作業で変えたテストのファイルでない" unless $changed{ 'frontend/' . ($r->{file} // '') };
        }
        else {
            push @bad, "$key: reason が無い" unless ($r->{reason} // '') =~ /\S/;
            push @bad, "$key: 起票した番号が issue に無い" if $kind eq 'bug' && ($r->{issue} // '') !~ /\A[1-9]\d*\z/;
        }
    }
    my %kinds;
    $kinds{ $_->{id} // '?' }{ $_->{kind} // '' } = 1 for ref $plan->{rows} eq 'ARRAY' ? @{ $plan->{rows} } : ();
    push @bad, map { "$_: held のある箇所は、すべての書き換えを held にする" } grep { $kinds{$_}{held} && keys %{ $kinds{$_} } > 1 } sort keys %kinds;
    push @bad, map { "$_: 見た目か文言だけの箇所は、look で次の候補に替える" } grep { $kinds{$_}{look} && keys %{ $kinds{$_} } == 1 } sort keys %kinds;
    return @bad, map { "$_: 結果が無い" } sort keys %open;
}

sub cmd_check {
    my $picked = read_json(work_file('picked.json'));
    my $plan = read_json(work_file('plan.json'));
    my $digest = tests_digest();
    my @bad = plan_errors($picked, $plan);
    refuse("plan.json に誤りがある\n" . join("\n", @bad)) if @bad;
    unlink work_file('result.json'), work_file('checked.json');
    if (grep { $_->{kind} eq 'test' } @{ $plan->{rows} }) { run_node('check.mjs') }
    else { write_file(work_file('result.json'), $JSON->encode({ rows => [] })) }
    my $result = read_json(work_file('result.json'));
    my @failed = grep { !$_->{ok} } @{ $result->{rows} };
    refuse("書き換えに気づかないテストがある\n" . join("\n", map { "$_->{id} の $_->{mutant}: $_->{detail}" } @failed)) if @failed;
    write_file(work_file('checked.json'), $JSON->encode({ tests => $digest, plan => sha256_hex(read_file(work_file('plan.json'))) }));
    return out_json({ checked => scalar @{ $result->{rows} }, held => scalar grep { $_->{kind} eq 'held' } @{ $plan->{rows} } });
}

# check を通ったあとに、テストも plan.json も変わっていなければ、選んだ箇所と結果を返す
sub checked {
    my $c = -e work_file('checked.json') ? read_json(work_file('checked.json')) : {};
    refuse('check を通していないか、通したあとにテストか plan.json が変わった。check をもう一度動かす')
        unless ($c->{tests} // '') eq tests_digest() && ($c->{plan} // '') eq sha256_hex(read_file(work_file('plan.json')));
    my %rows;
    push @{ $rows{ $_->{id} } }, $_ for @{ read_json(work_file('plan.json'))->{rows} };
    return read_json(work_file('picked.json'))->{spots}, \%rows;
}

sub cell { my ($s) = @_; $s =~ s/\s+/ /g; $s =~ s/\|/\\|/g; return $s }

sub cmd_body {
    my ($o) = @_;
    die "--out が無い\n" unless length($o->{out} // '');
    my ($spots, $rows) = checked();
    my $branch = git_line('branch', '--show-current');
    my ($pr) = grep { $_->{headRefName} ne $branch } prs_this_week();
    refuse("今週のテストを足す PR は、すでに作られている(#$pr->{number})") if $pr;
    my $r = read_json(work_file('state.json'))->{record};
    my (@tests, @none);
    for my $s (@$spots) {
        my %mutants = map { $_->{n} => $_ } @{ $s->{mutants} };
        for my $row (@{ $rows->{ $s->{id} } }) {
            next if $row->{kind} eq 'held';
            my $m = $mutants{ $row->{mutant} };
            if ($row->{kind} eq 'test') {
                push @tests, "| `$s->{file}:$s->{line}` | $m->{mutator} | " . cell($row->{name}) . " |\n";
            }
            else {
                my $kind = $KINDS{ $row->{kind} } . ($row->{issue} ? "(#$row->{issue})" : '');
                push @none, "- `$s->{file}:$s->{line}` $m->{mutator}: $kind。理由: $row->{reason}\n";
            }
        }
    }
    my $text = PR_MARK . $TEXT_JSON->encode({ week => $r->{week}, run => $r->{run} }) . " -->\n"
        . "## 足したテスト\n\n選んだ箇所を1つずつ書き換え、次のテストが失敗することを確かめた。\n\n"
        . "| 書き換えた箇所 | 書き換えの種類 | 失敗したテスト |\n|---|---|---|\n" . join('', @tests);
    $text .= "\n## テストを足さなかった変異\n\n" . join('', @none) if @none;
    write_file($o->{out}, encode('UTF-8', $text));
    return out_json({ tests => scalar @tests, without_test => scalar @none });
}

# 上限の数を見直す時期なら、それまでの数。時期でないか、すでに案を出していれば undef
sub review {
    my @done = sort { $a->{week} <=> $b->{week} } grep { $_->{done} } @_;
    return undef if !@done || $done[-1]{week} - $done[0]{week} < REVIEW_WEEKS || grep { $_->{review_issue} } @done;
    return {
        limit => LIMIT,
        weeks => [ map { { week => substr(iso(($_->{week} * 7 + 2) * DAY), 0, 10), counts => $_->{counts}, candidates => $_->{candidates}, pr => $_->{pr} } } @done ],
    };
}

sub cmd_publish {
    my ($o) = @_;
    my $state = read_json(work_file('state.json'));
    my $r = $state->{record};
    my ($spots, $rows) = checked();
    my %counts = map { $_ => 0 } keys %KINDS;
    my @handled = @{ $state->{look} // [] };
    $counts{look} = @handled;
    for my $s (@$spots) {
        my %k = map { $_->{kind} => 1 } @{ $rows->{ $s->{id} } };
        my ($kind) = grep { $k{$_} } qw(test bug same);
        $counts{$kind}++ if $kind;
        push @handled, $s->{id} unless $k{held};
    }
    if ($counts{test}) {
        my $n = number($o, 'pr');
        my $pr = gh_json('pr', 'view', $n, '--json', 'body,files');
        my $mark = marked($pr->{body}, PR_MARK);
        refuse("PR #$n の本文に、body で作った今週の節が無い") unless $mark && $mark->{week} == $r->{week};
        my @other = grep { $_ !~ $TEST_FILE } map { $_->{path} } @{ $pr->{files} };
        refuse("PR #$n が、テストのほかのファイルを変えている: " . join(', ', @other)) if @other;
        $r->{pr} = $n;
    }
    elsif (defined $o->{pr}) { die "足したテストが無いので、--pr を付けない\n" }
    my $candidates = 0;
    $candidates += $_ for values %{ read_json(work_file('picked.json'))->{counts}{candidates} };
    %$r = (%$r, done => JSON::PP::true, counts => \%counts, candidates => $candidates, handled => \@handled);
    # 見直しの案を出したあとに publish をやり直しても、案の番号を消さない
    my ($now) = grep { $_->{comment} == $r->{comment} } records($state->{issue});
    $r->{review_issue} = $now->{review_issue} if $now && $now->{review_issue};
    write_record($state->{issue}, $r);
    return out_json({ counts => \%counts, record => $state->{issue}, review => review(records($state->{issue})) });
}

sub cmd_reviewed {
    my ($o) = @_;
    my $n = number($o, 'issue');
    my $issue = record_issue(0);
    my ($last) = grep { $_->{done} } reverse records($issue);
    refuse('終わった週の記録が無い') unless $last;
    $last->{review_issue} = $n;
    write_record($issue, $last);
    return out_json({ review_issue => $n });
}
