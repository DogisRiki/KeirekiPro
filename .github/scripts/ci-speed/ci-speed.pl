#!/usr/bin/env perl
# =====================================================================
# 週1回の、遅い検査の直し(.github/workflows/weekly-ci-speedup.yaml)が使うプログラム
#
# 使い方: perl .github/scripts/ci-speed/ci-speed.pl <サブコマンド> [引数]
#   measure
#     PR か main への push で動く検査(ワークフローのジョブ)の実行時間を読み、遅い検査を見つけて、記録の Issue に書く。
#     直す検査があれば、Claude に渡す資料を ci-speed-work/ に作る。標準出力に go=<true|false> を書く。
#     前の週までに作った PR のうち、検査が落ちたまま残っているものは閉じる。
#     環境変数: GH_TOKEN(actions と checks を読み、Issue と PR を書くトークン)
#   seal <出力先のフォルダ>
#     Claude に直させた写しの中で動かす。Claude の変更を draft.patch に、結果を result.json に書き出す
#   check <写しのフォルダ>
#     ci-speed-work/ の draft.patch を写しに当て、CI のワークフローとスクリプトの検査とテストを動かす。
#     verdict.json と feedback.md(Claude に直させる文)に書き、標準出力に problems=<true|false> と changed=<true|false> を書く
#   publish
#     検査と審査を通った変更で PR を1つ作り、直せなかった検査の理由を記録の Issue に書く。
#     環境変数: GH_TOKEN(Issue を書くトークン) APP_TOKEN(ブランチと PR を作る GitHub App のトークン)
#       GITHUB_REPOSITORY GITHUB_SERVER_URL GITHUB_RUN_ID
# ファイルは、名前だけで書いたものはすべて ci-speed-work/ にある。
#
# result.json の形は、Claude への指示の文 prompt.md に、review.json の形は review-prompt.md に書いてある。
#
# 終了コード: 0 は成功、1 は失敗(標準エラーに理由を出す)、64 は引数の誤り
# 前提: Linux。perl(JSON::PP)・git・gh。check は docker と、.github/ と .claude/ のテストが使う道具も使う
# テスト: .github/scripts/tests/test-ci-speed.sh
# =====================================================================
use strict;
use warnings;
use utf8;
use Cwd qw(abs_path);
use Encode qw(decode encode);
use File::Basename qw(basename dirname);
use File::Path qw(make_path);
use JSON::PP ();

BEGIN { my $lib = dirname(abs_path(__FILE__)) . '/../lib-weekly-claude.pl'; require $lib }

# 遅いと決める数。直近の回の中央値が SLOW 秒を超えるか、その前の回の中央値の RATIO 倍以上で、LONGER 秒以上長い
use constant { RECENT => 5, BEFORE => 40, SLOW => 300, RATIO => 1.5, LONGER => 60 };
# この日数のうちに成功した回が無いジョブは、名前が変わったか消えたものとして、判定しない
use constant FRESH_DAYS => 14;
# 1つのワークフローで読む実行の数(100件ずつ)。変えた場所によって飛ばされるジョブは、読んだ実行の一部にしか無いので、
# FRESH_DAYS のうちの実行はすべて読み、それより前は、回の数が足りないジョブがあるときだけ PAGES まで読む。
# GitHub は、きっかけで絞った一覧を 1000 件までしか返さない
use constant { PAGES => 4, MAX_PAGES => 10 };
# 順番待ちの時間を比べる、直近の回の前の回の数。1つの実行ごとに GitHub に1回尋ねるので、少なくする
use constant WAIT_BEFORE => 5;
# Claude に渡す検査の数
use constant OFFER => 5;
# 1つの検査に付ける、前に速くした PR の数
use constant OLD_PRS => 5;
use constant LOG_BYTES => 200_000;
use constant TEXT_BYTES => 60_000;
use constant WORK => 'ci-speed-work';
use constant RECORD_TITLE => '週1回の、遅い検査の直しの記録';
use constant RECORD_MARK => '<!-- keirekipro-ci-speed-record:v1 ';
use constant BRANCH => 'weekly-ci-speedup/';

binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

my $JSON = JSON::PP->new->utf8->canonical->pretty;
my $TEXT_JSON = JSON::PP->new->canonical;
# ほかの検査が終わるのを待つだけのジョブ。待つ相手が遅いときに、このジョブも遅くなる。
# checks-ran のジョブは今のワークフローに無いが、過去の実行は FRESH_DAYS の間、読まれる
my %WAITS_FOR_OTHERS = ('gate-guard.yaml|checks-ran' => 1);
my %EVENTS = (pull_request => 'PR', push => 'main への push');
# 所有者の承認を待っている間も落ちる検査。ほかの理由でも落ちる escape-hatch と checks-ran は、waits_for_approval で見分ける
my %APPROVAL_CHECKS = map { $_ => 1 } qw(gate-weakening pre-merge-check dependency-gate);
# 前に検査を速くした PR を、題名から探す言葉
my $SPEED_WORDS = qr/速|遅|短く|縮め|時間|並べ|並行|同時|キャッシュ/;
my $JOBS_QUERY = 'query($ids:[ID!]!){nodes(ids:$ids){... on CheckSuite{workflowRun{databaseId} '
    . 'checkRuns(first:100,filterBy:{checkType:LATEST}){nodes{databaseId name conclusion startedAt completedAt}}}}}';
my $HERE = dirname(abs_path(__FILE__));

my %COMMANDS = (measure => [ \&cmd_measure, 0 ], seal => [ \&cmd_seal, 1 ], check => [ \&cmd_check, 1 ], publish => [ \&cmd_publish, 0 ]);

exit main(map { decode('UTF-8', $_) } @ARGV);

sub main {
    my ($cmd, @args) = @_;
    my ($run, $count) = @{ $COMMANDS{ $cmd // '' } // [] };
    if (!$run || @args != $count || grep { !length } @args) {
        print STDERR "ci-speed.pl: サブコマンドか引数が違う。使い方はこのファイルの冒頭にある。\n";
        return 64;
    }
    my $ok = eval {
        chdir git_line('rev-parse', '--show-toplevel') or die "作業フォルダの最上位に移れない($!)\n";
        make_path(WORK);
        $run->(@args);
        1;
    };
    return 0 if $ok;
    (my $why = $@ || '理由が分からない') =~ s/\s+\z//;
    print STDERR "ci-speed.pl: $why\n";
    return 1;
}

sub work_file { return WORK . "/$_[0]" }

sub now { return defined $ENV{KP_CI_SPEED_NOW} ? epoch($ENV{KP_CI_SPEED_NOW}) : time }

# 週の番号。日曜の 00:00(UTC)で切り替わるので、日曜の回と、月曜の早朝(日本時間)のやり直しが同じ週になる。
# 1970-01-04 が日曜である
sub week_of { return int(($_[0] - 3 * DAY) / (7 * DAY)) }

sub week_date { return substr iso(($_[0] * 7 + 3) * DAY), 0, 10 }

sub week_branch { return BRANCH . week_date($_[0]) }

sub median {
    my @s = sort { $a <=> $b } @_;
    return ($s[ $#s / 2 ] + $s[ @s / 2 ]) / 2;
}

sub span {
    my ($sec) = @_;
    return 'なし' unless defined $sec;
    $sec = int($sec + 0.5);
    return $sec < 60 ? "${sec}秒" : int($sec / 60) . '分' . ($sec % 60 ? $sec % 60 . '秒' : '');
}

sub grown {
    my ($now, $then) = @_;
    return defined $now && defined $then && $now >= $then * RATIO && $now - $then >= LONGER;
}

# ログでは、始めの準備と終わりの結果に、遅い理由の手がかりが多い
sub shorten {
    my ($bytes, $max) = @_;
    return $bytes if length $bytes <= $max;
    my $head = int($max / 3);
    return substr($bytes, 0, $head) . encode('UTF-8', "\n…(長いので、途中を省いた)…\n") . substr($bytes, $head - $max);
}

# 記録の JSON を入れた HTML のコメントが、文の途中で終わらないようにする
sub note { my $s = plain(@_); $s =~ s/-->/--/g; return $s }

sub note_issue {
    return record_note(RECORD_TITLE, "PR か main への push で動く検査の実行時間と、遅い検査の扱いを、1週間に1つのコメントで残す Issue である。\n\n"
        . "ワークフロー `weekly-ci-speedup.yaml` が書く。手で書き足さない。\n", $_[0]);
}

sub label { my ($check) = @_; my ($file, $job) = split /\|/, $check, 2; return '`' . cell($job) . "`($file)" }

sub record_text {
    my ($r) = @_;
    my %r = %$r;
    delete $r{comment};
    my $text = RECORD_MARK . $TEXT_JSON->encode(\%r) . " -->\n## " . week_date($r{week}) . " からの週\n\n";
    my $table = sub {
        my ($title, $head, @rows) = @_;
        $text .= "### $title\n\n| " . join(' | ', @$head) . " |\n" . '|---' x @$head . "|\n" . join('', map { '| ' . join(' | ', @$_) . " |\n" } @rows) . "\n" if @rows;
    };
    my @time = ('検査', '動いたきっかけ', '直近5回の中央値', 'その前の中央値');
    my $row = sub { my ($s, @pair) = @_; return label($s->{check}), $EVENTS{ $s->{event} }, map { span($_) } @pair };
    my @slow = grep { $_->{slow} } @{ $r{series} };
    $text .= "遅い検査は無かった。\n\n" unless @slow;
    $table->('遅い検査', [ @time, '扱い' ], map { [ $row->($_, $_->{recent}, $_->{before}), $r{handling}{ $_->{check} } // '次の週に回す' ] } @slow);
    $table->('順番待ちが延びた検査(PR は作らない)', \@time, map { [ $row->($_, $_->{wait}, $_->{wait_before}) ] } grep { $_->{wait_slow} } @{ $r{series} });
    $text .= "PR: #$r{pr}\n\n" if $r{pr};
    $text .= "$r{failed}\n\n" if $r{failed};
    $text .= "PR #$_->{pr} は、検査が落ちたまま次の週まで残ったので閉じた。落ちた検査: " . cell($_->{failed}) . "\n\n" for @{ $r{closed} // [] };
    $text .= '- ' . label($_->{check}) . 'は直せなかった。理由: ' . $_->{reason} . "\n" for @{ $r{reasons} // [] };
    $text .= "\n<details><summary>読んだ検査のすべて</summary>\n\n";
    $table->('実行時間', \@time, map { [ $row->($_, $_->{recent}, $_->{before}) ] } @{ $r{series} });
    $table->('順番待ちの時間', \@time, map { [ $row->($_, $_->{wait}, $_->{wait_before}) ] } grep { defined $_->{wait} } @{ $r{series} });
    return $text . "</details>\n";
}

sub write_record { my ($issue, $r) = @_; $r->{comment} = write_comment($issue, $r->{comment}, record_text($r)) }

# 記録を古い順に返す。PR を作ったあとに失敗して、終わったことを書けなかった週は、PR の本文に入れた同じ記録で補う
sub records {
    my ($issue) = @_;
    return map {
        my $r = $_;
        my $pr = $r->{done} ? undef : branch_pr(week_branch($r->{week}));
        my $kept = $pr && marked($pr->{body}, RECORD_MARK);
        $kept ? { %$kept, comment => $r->{comment}, pr => $pr->{number}, done => JSON::PP::true, lost => 1 } : $r;
    } sort { $a->{week} <=> $b->{week} } marked_comments($issue, RECORD_MARK);
}

# PR か main への push で動くワークフロー。(<ファイル>, <名前>, [<きっかけ>…]) の並びを返す
sub workflows {
    my @found;
    for my $path (sort glob '.github/workflows/*.y*ml') {
        my $text = decode('UTF-8', read_file($path));
        my ($line, $block) = $text =~ /^["']?on["']?:([^\n]*)\n(.*?)(?=^[^\s#]|\z)/ms or die "$path のきっかけ(on)を読めない\n";
        my %on = map { $_ => 1 } $line =~ /[a-z_]+/g, $block =~ /^ {2}([a-z_]+):/mg;
        my @events = grep { $on{$_} } sort keys %EVENTS or next;
        my ($name) = $text =~ /^name:[ \t]*(.+?)[ \t]*$/m;
        push @found, [ basename($path), $name // basename($path), \@events ];
    }
    return @found;
}

# 1つのワークフローの、成功したジョブの時間。{ <ジョブの名前> => [ {id, run, at, sec}… 新しい順 ] }
# fork から来た PR の実行は読まない。ログの文を、だれでも Claude に渡せることになるためである
sub job_times {
    my ($file, $event) = @_;
    my %times;
    for my $page (1 .. MAX_PAGES) {
        my $got = gh_json('api', "repos/{owner}/{repo}/actions/workflows/$file/runs?event=$event&status=completed&per_page=100&page=$page"
            . ($event eq 'push' ? '&branch=main' : ''), '--jq',
            '{count: (.workflow_runs | length), oldest: .workflow_runs[-1].created_at, suites: [.workflow_runs[] | select(.head_repository.full_name == .repository.full_name) | .check_suite_node_id]}');
        if (@{ $got->{suites} }) {
            my $jobs = gh_json('api', 'graphql', '-f', "query=$JOBS_QUERY", (map { ('-f', "ids[]=$_") } @{ $got->{suites} }), '--jq',
                '{jobs: [.data.nodes[] | select(.workflowRun) | .workflowRun.databaseId as $run | .checkRuns.nodes[] | select(.conclusion == "SUCCESS")'
                . ' | {run: $run, id: .databaseId, name, from: .startedAt, to: .completedAt}]}')->{jobs};
            push @{ $times{ $_->{name} } }, { id => $_->{id}, run => $_->{run}, at => epoch($_->{from}), sec => epoch($_->{to}) - epoch($_->{from}) } for @$jobs;
        }
        last if $got->{count} < 100;
        next if epoch($got->{oldest}) >= now() - FRESH_DAYS * DAY;
        last if $page >= PAGES || !grep { @$_ < RECENT + BEFORE } values %times;
    }
    @$_ = sort { $b->{at} <=> $a->{at} || $b->{id} <=> $a->{id} } @$_ for values %times;
    return \%times;
}

sub read_series {
    my @series;
    for my $w (workflows()) {
        my ($file, $name, $events) = @$w;
        for my $event (@$events) {
            my $times = job_times($file, $event);
            for my $job (sort keys %$times) {
                next if $WAITS_FOR_OTHERS{"$file|$job"} || $times->{$job}[0]{at} < now() - FRESH_DAYS * DAY;
                push @series, { check => "$file|$job", event => $event, workflow => $name, times => $times->{$job} };
            }
        }
    }
    return @series;
}

# 中央値と、遅いかを書き込む。直近の回の数が足りなければ、判定しないで偽を返す。$since は、この時刻のあとに始まった回だけを使う
sub judge {
    my ($s, $since) = @_;
    my @t = grep { !$since || $_->{at} > $since } @{ $s->{times} };
    return 0 if @t < RECENT;
    @{$s}{qw(new old)} = ([ @t[ 0 .. RECENT - 1 ] ], [ grep { defined } my @before = @t[ RECENT .. RECENT + BEFORE - 1 ] ]);
    $s->{recent} = median(map { $_->{sec} } @{ $s->{new} });
    $s->{before} = median(map { $_->{sec} } @{ $s->{old} }) if @{ $s->{old} };
    $s->{slow} = JSON::PP::true if $s->{recent} > SLOW || grown($s->{recent}, $s->{before});
    return 1;
}

# 順番待ちは、ジョブを動かせるようになった時刻(created_at)から、始まった時刻までである。GraphQL には created_at が無い
sub read_waits {
    my @series = @_;
    my %jobs;
    my $wait = sub {
        my ($t) = @_;
        my $all = $jobs{ $t->{run} } //= { map { $_->{id} => epoch($_->{from}) - epoch($_->{ready}) } gh_list("repos/{owner}/{repo}/actions/runs/$t->{run}/jobs?per_page=100",
            '[.jobs[] | select(.started_at) | {id, ready: .created_at, from: .started_at}]') };
        my $sec = $all->{ $t->{id} };
        return defined $sec ? $sec < 0 ? 0 : $sec : ();
    };
    for my $s (@series) {
        my @new = map { $wait->($_) } @{ $s->{new} };
        next if @new < RECENT;
        $s->{wait} = median(@new);
        my @old = @{ $s->{old} };
        splice @old, WAIT_BEFORE if @old > WAIT_BEFORE;
        @old = map { $wait->($_) } @old or next;
        $s->{wait_before} = median(@old);
        $s->{wait_slow} = JSON::PP::true if grown($s->{wait}, $s->{wait_before});
    }
}

sub pull {
    my ($n) = @_;
    return gh_json('api', "repos/{owner}/{repo}/pulls/$n", '--jq', '{number, title, body, state, merged_at, sha: .head.sha}');
}

sub waits_for_approval {
    my ($r, $check) = @_;
    return 1 if $APPROVAL_CHECKS{ $check->{name} };
    return 0 unless $r->{approval};
    # checks-ran は、承認されると PR の側の検査の一覧で判定し直す。一覧を変えていない PR では、承認されても結果が変わらない
    return !!grep { $_ eq '.github/audit/expected-runs.json' } gh_list("repos/{owner}/{repo}/pulls/$r->{pr}/files?per_page=100", '[.[].filename]') if $check->{name} eq 'checks-ran';
    return 0 if $check->{name} ne 'escape-hatch';
    my @steps = @{ gh_json('api', "repos/{owner}/{repo}/actions/jobs/$check->{id}", '--jq', '{steps: [.steps[]? | select(.conclusion == "failure") | .name]}')->{steps} };
    return @steps == 1 && $steps[0] eq 'Run escape hatch check';
}

# 引数には、前の週までの記録を渡す
sub close_broken {
    my @closed;
    for my $r (@_) {
        my $pr = $r->{pr} ? pull($r->{pr}) : next;
        next if $pr->{state} ne 'open';
        my (%last, %status);
        for my $c (gh_list("repos/{owner}/{repo}/commits/$pr->{sha}/check-runs?per_page=100",
            '[.check_runs[] | select(.app.slug == "github-actions") | {id, name, conclusion}]')) {
            $last{ $c->{name} } = $c if !$last{ $c->{name} } || $last{ $c->{name} }{id} < $c->{id};
        }
        # checks-ran の結果は、検査の記録ではなく、コミットのステータスにある
        for my $c (gh_list("repos/{owner}/{repo}/commits/$pr->{sha}/statuses?per_page=100",
            '[.[] | select(.creator.login == "github-actions[bot]" and .context == "checks-ran")
                | {id, name: .context, conclusion: (if .state == "pending" then null elif .state == "success" then "success" else "failure" end)}]')) {
            $status{ $c->{name} } = $c if !$status{ $c->{name} } || $status{ $c->{name} }{id} < $c->{id};
        }
        # ステータスの id と検査の記録の id は別の番号なので、大小を比べない。
        # 古い head には、削除したジョブ checks-ran の検査の記録が残っていることがある
        %last = (%last, %status);
        my @failed = sort grep { ($last{$_}{conclusion} // '') =~ /\A(?:failure|timed_out|cancelled|startup_failure)\z/ } keys %last;
        my %waits = map { $_ => 1 } grep { waits_for_approval($r, $last{$_}) } @failed;
        if (%waits) {
            my ($rc, $out) = try_command('.', 'bash', '.github/scripts/check-owner-approval.sh', $pr->{number}, $pr->{sha});
            die "PR #$pr->{number} を所有者が承認したかを読めない\n" . tail($out, 5) . "\n" if $rc;
            @failed = grep { !$waits{$_} } @failed unless tail($out, 1) eq 'true';
        }
        next unless @failed;
        my $names = join '、', @failed;
        command('gh', 'pr', 'close', $pr->{number}, '--comment', "検査が落ちたまま次の週まで残ったので、週1回の、遅い検査の直しのプログラムが閉じました。落ちた検査: $names");
        push @closed, { pr => $pr->{number}, failed => $names };
    }
    return @closed;
}

# 検査ごとの、いちばん新しい扱いと、作った PR の全部。{ <検査> => { seconds => {<きっかけ> => <秒>}, pr, reason, prs => [<番号>…] } }
sub history {
    my %h;
    for my $r (@_) {
        for my $e (@{ $r->{reasons} // [] }, $r->{pr} ? map { +{ %$_, pr => $r->{pr} } } @{ $r->{fixed} // [] } : ()) {
            my @prs = (@{ ($h{ $e->{check} } // {})->{prs} // [] }, $e->{pr} // ());
            $h{ $e->{check} } = { %$e, seconds => { %{ $e->{seconds} } }, prs => \@prs };
        }
        # 扱いを決めた週に回の数が足りなかったきっかけは、そのあとで初めて読めた週の時間を、比べる相手にする
        for my $s (@{ $r->{series} // [] }) {
            my $h = $h{ $s->{check} } or next;
            $h->{seconds}{ $s->{event} } //= $s->{recent};
        }
    }
    return \%h;
}

sub cmd_measure {
    my $week = week_of(now());
    my $issue = note_issue(1);
    my @records = records($issue);
    delete $_->{lost} && write_record($issue, $_) for @records;
    my ($mine) = grep { $_->{week} == $week } @records;
    if ($mine && $mine->{done}) {
        print STDERR "ci-speed.pl: 今週の分は終わっている\n";
        print "go=false\n";
        return;
    }
    my @before = grep { $_->{week} != $week } @records;
    my @closed = (@{ ($mine // {})->{closed} // [] }, close_broken(@before));
    my $history = history(@before);
    my (%pulls, @series, %handling, %offer);
    for my $s (read_series()) {
        my $h = $history->{ $s->{check} };
        my @prs = map { $pulls{$_} //= pull($_) } $h ? @{ $h->{prs} } : ();
        my ($merged) = sort { $b <=> $a } map { $_->{merged_at} ? epoch($_->{merged_at}) : () } @prs;
        judge($s, $merged) or next;
        push @series, $s;
        next unless $s->{slow};
        my ($open) = grep { $_->{state} eq 'open' } @prs;
        my $last = $h && $h->{pr} ? $pulls{ $h->{pr} } : undef;
        my $then = $h ? $h->{seconds}{ $s->{event} } : undef;
        if ($open) { $handling{ $s->{check} } = "PR #$open->{number} が開いているので待つ" }
        elsif ($h && !($last && $last->{merged_at}) && !grown($s->{recent}, $then)) {
            $handling{ $s->{check} } //= ($last ? "閉じた PR #$last->{number} のときより、さらに遅くなるまで待つ" : '直せない理由を記録したので、さらに遅くなるまで待つ')
                . (defined $then ? '' : '。今週の時間を、次の週から比べる');
        }
        else { push @{ $offer{ $s->{check} } }, $s }
    }
    die "判定できる検査が1つも無い\n" unless @series;
    read_waits(@series);
    my $worst = sub { my ($m) = sort { $b <=> $a } map { $_->{recent} } @{ $offer{ $_[0] } }; return $m };
    my @offer = sort { $worst->($b) <=> $worst->($a) || $a cmp $b } keys %offer;
    delete @handling{@offer};
    splice @offer, OFFER if @offer > OFFER;
    $handling{$_} = 'Claude が調べる' for @offer;
    my $r = {
        week => $week, run => run_url(), handling => \%handling, closed => \@closed, done => @offer ? JSON::PP::false : JSON::PP::true,
        series => [ map { my $s = $_; +{ map { defined $s->{$_} ? ($_ => $s->{$_}) : () } qw(check event recent before slow wait wait_before wait_slow) } } @series ],
        $mine ? (comment => $mine->{comment}) : (),
    };
    write_record($issue, $r);
    if (@offer) {
        my $speedups = speedups();
        my $id = 0;
        my @checks = map { materials(++$id, $_, $offer{$_}, $history->{$_}, old_prs($_, \@before, $speedups), [ grep { $_->{check} eq $offer[ $id - 1 ] } @series ]) } @offer;
        write_file(work_file('checks.json'), $JSON->encode({ checks => \@checks }));
        write_file(work_file('state.json'), $JSON->encode({ week => $week, issue => $issue }));
    }
    print STDERR 'ci-speed.pl: 読んだ検査 ' . @series . '、遅い検査 ' . (grep { $_->{slow} } @series) . '、Claude に渡す検査 ' . @offer . "\n";
    print 'go=' . (@offer ? 'true' : 'false') . "\n";
}

sub job_log {
    my ($id) = @_;
    my @call = ('api', "repos/{owner}/{repo}/actions/jobs/$id/logs");
    my $log = eval { gh_read(@call) };
    # 新しい gh は、制御の文字のある応答を、この引数が無いと出さない。古い gh は、この引数を知らない
    $log = eval { gh_read(@call, '--allow-escape-sequences') } if !defined $log && $@ =~ /--allow-escape-sequences/;
    return encode('UTF-8', "ログを読めなかった: $@") unless defined $log;
    $log =~ s/\e\[[0-9;]*m//g;
    return shorten($log, LOG_BYTES);
}

# 1つの検査の資料を書き、checks.json に入れる中身を返す
sub materials {
    my ($id, $check, $slow, $history, $prs, $all) = @_;
    my $dir = work_file("check-$id");
    make_path($dir);
    my ($file, $job) = split /\|/, $check, 2;
    my ($s) = sort { $b->{recent} <=> $a->{recent} } @$slow;
    my @new = @{ $s->{new} };
    my @old = @{ $s->{old} };
    # 前の回は、近い回から遠い回まで等しい間隔で選ぶ。いつ遅くなったかが分かるようにするためである
    my $count = @old < RECENT ? @old : RECENT;
    my @shown = (@new, map { $old[ int($_ * @old / $count) ] } 0 .. $count - 1);
    my $near = sub { my ($sec, @t) = @_; my ($m) = sort { abs($a->{sec} - $sec) <=> abs($b->{sec} - $sec) } @t; return $m };
    my $slow_run = $near->($s->{recent}, @new);
    my $fast_run = @old ? $near->($s->{before}, @old) : (sort { $a->{sec} <=> $b->{sec} } @new)[0];

    my (@steps, %sec);
    for my $i (0 .. $#shown) {
        for my $step (@{ gh_json('api', "repos/{owner}/{repo}/actions/jobs/$shown[$i]{id}", '--jq',
            '{steps: [.steps[]? | select(.started_at and .completed_at) | {name, from: .started_at, to: .completed_at}]}')->{steps} }) {
            my ($from, $to) = map { my $t = $_; $t =~ s/\.\d+Z\z/Z/; $t =~ s/\.\d+([+-]\d\d:\d\d)\z/$1/; eval { epoch($t) } } @{$step}{qw(from to)};
            next unless defined $from && defined $to;
            push @steps, $step->{name} unless $sec{ $step->{name} };
            $sec{ $step->{name} }[$i] = $to - $from;
        }
    }
    my $url = needed_env('GITHUB_SERVER_URL') . '/' . needed_env('GITHUB_REPOSITORY');
    write_file("$dir/steps.md", encode('UTF-8', "数は秒です。左の5回が直近の回、そのほかが前の回です。\n\n| 手順 | " . join(' | ', map { iso($_->{at}) } @shown) . " |\n"
        . '|---' x (@shown + 1) . "|\n| 全体 | " . join(' | ', map { $_->{sec} } @shown) . " |\n"
        . join('', map { my $n = $_; '| ' . cell($n) . ' | ' . join(' | ', map { $sec{$n}[$_] // '-' } 0 .. $#shown) . " |\n" } @steps)
        . "\n" . join('', map { "- " . iso($_->{at}) . ": $url/actions/runs/$_->{run}/job/$_->{id}\n" } @shown)));
    write_file("$dir/slow.log", job_log($slow_run->{id}));
    write_file("$dir/fast.log", job_log($fast_run->{id}));

    my ($from, $to) = sort { $a <=> $b } $fast_run->{at}, $slow_run->{at};
    write_file("$dir/changes.md", shorten(encode('UTF-8', '速い回(' . iso($fast_run->{at}) . ')と遅い回(' . iso($slow_run->{at}) . ")の間に main に入った変更と、変えたファイルです。\n\n")
        . command('git', '-c', 'core.quotePath=false', 'log', '--first-parent', '--name-only', '--format=%n## %cI %s', '--since=' . iso($from), '--until=' . iso($to)), TEXT_BYTES));

    # 題名から速さの直しと分からない PR も Claude が見つけられるように、ワークフローのファイルを変えたものをすべて、新しい順に渡す
    my @log = ('log', '--first-parent', '--no-ext-diff');
    my $cut = sub { my $bytes = substr encode('UTF-8', $_[0]), 0, LOG_BYTES; $bytes =~ s{[^\n]*\z}{}; return $bytes };
    write_file("$dir/history.md", $cut->(join '', map { substr($_, 0, 1500) . "\n\n" } grep { length } split /\0/, git_text(@log, '--format=%x00## %cs %s%n%n%b', '--', ".github/workflows/$file")));
    write_file("$dir/history.diff", $cut->(git_text(@log, '-p', '--format=## %cs %s', '--', ".github/workflows/$file")));

    for my $n (@$prs) {
        my $pr = pull($n);
        my $state = $pr->{merged_at} ? "マージ済み($pr->{merged_at})" : $pr->{state} eq 'open' ? '開いている' : 'マージしないで閉じた';
        write_file("$dir/pr-$n.md", encode('UTF-8', "# $pr->{title}\n\n$state\n\n" . ($pr->{body} // '') . "\n\n# 差分\n\n") . shorten(gh_read('pr', 'diff', $n), TEXT_BYTES));
    }
    return {
        id => $id, check => $check, workflow => ".github/workflows/$file", job => $job,
        times => [ map { +{ on => $EVENTS{ $_->{event} }, recent => span($_->{recent}), before => span($_->{before}) } } @$slow ],
        seconds => { map { $_->{event} => $_->{recent} } @$all }, events => [ map { $_->{event} } @$all ],
        folder => $dir, old_prs => $prs, $history && defined $history->{reason} ? (last_reason => $history->{reason}) : (),
    };
}

# main に入った PR のうち、題名か説明に速さの言葉があるもの。新しい順に、[ {number, title, body, files, diff}… ] を返し、Claude が読むファイルにも書く。
# スクリプトだけを変えて速くした PR は、どの検査を速くしたかを機械では決めきれないので、すべて渡す
sub speedups {
    my @found;
    for my $entry (split /\0/, git_text('log', '--first-parent', '--name-only', '--format=%x00%H%x01%cs%x01%s%x01%b%x01')) {
        my ($sha, $date, $title, $body, $files) = split /\x01/, $entry or next;
        my ($name, $n) = $title =~ /\A(.*) \(#(\d+)\)\z/ or next;
        next if "$name\n$body" !~ $SPEED_WORDS;
        push @found, { number => $n + 0, date => $date, title => $name, body => $body, files => [ grep { length } split /\n/, $files // '' ],
            diff => git_text('show', '--format=', '--no-ext-diff', $sha) };
    }
    make_path(work_file('speedups'));
    write_file(work_file('speedups/index.md'), encode('UTF-8', join '', map {
        my @files = @{ $_->{files} };
        "- #$_->{number} $_->{date} $_->{title}: " . join('、', @files > 10 ? (@files[ 0 .. 9 ], 'ほか' . (@files - 10) . '件') : @files) . "\n";
    } @found));
    write_file(work_file("speedups/$_->{number}.md"), encode('UTF-8', "# $_->{title}\n\n$_->{body}\n\n# 差分\n\n") . shorten(encode('UTF-8', $_->{diff}), TEXT_BYTES)) for @found;
    return \@found;
}

# $name は、組に分けたジョブの番号を外した名前
sub job_scripts {
    my ($file, $name) = @_;
    my ($jobs) = decode('UTF-8', read_file(".github/workflows/$file")) =~ /^jobs:[ \t]*\n(.*?)(?=^[^\s#]|\z)/ms or return;
    my %scripts;
    for my $block (split /^(?= {2}[\w-]+:[ \t]*$)/m, $jobs) {
        my ($key) = $block =~ /\A {2}([\w-]+):/ or next;
        my ($title) = $block =~ /^ {4}name:[ \t]*["']?(.*?)["']?[ \t]*$/m;
        ($title //= $key) =~ s/\s*\$\{\{.*//;
        next unless $name eq $key || $name eq $title;
        $scripts{$_} = 1 for $block =~ m{(\.(?:github|claude)/scripts/[\w./-]+)}g;
    }
    return keys %scripts;
}

# 同じ検査を前に速くした PR の番号。この仕組みが作った PR と、題名に速さの言葉があり、同じワークフローか、ジョブか、ジョブが呼ぶスクリプトに触れた PR である
sub old_prs {
    my ($check, $records, $speedups) = @_;
    my ($file, $job) = split /\|/, $check, 2;
    my @found = map { $_->{pr} } grep { my $r = $_; $r->{pr} && grep { $_->{check} eq $check } @{ $r->{fixed} // [] } } @$records;
    # 組に分けたジョブの番号と、呼び出し元のジョブの名前を外す
    (my $name = $job) =~ s/\A.* \/ //;
    $name =~ s/\s*(?:\([^)]*\)|\d+)\z//;
    my %touches = map { $_ => 1 } job_scripts($file, $name);
    for my $pr (@$speedups) {
        last if @found >= OLD_PRS;
        next if $pr->{title} !~ $SPEED_WORDS || grep { $_ == $pr->{number} } @found;
        push @found, $pr->{number} if "$pr->{title}\n$pr->{body}\n$pr->{diff}" =~ m{\.github/workflows/\Q$file\E|(?<![\w-])\Q$name\E(?![\w-])}
            || grep { $touches{$_} } @{ $pr->{files} };
    }
    splice @found, OLD_PRS if @found > OLD_PRS;
    return \@found;
}

sub cmd_seal {
    my ($to) = @_;
    make_path($to);
    my $result = eval { read_json(work_file('result.json')) } // {};
    my @mine = ('--', '.', ':(exclude)' . WORK);
    command('git', 'add', '--all', @mine);
    my $patch = command('git', 'diff', '--cached', '--binary', '--no-ext-diff', '--no-renames', 'HEAD', @mine);
    my $json = $JSON->encode($result);
    die "Claude の書いたものに、鍵の形の文字列がある\n" if "$json $patch" =~ /sk-ant-/;
    write_file("$to/draft.patch", $patch);
    write_file("$to/result.json", $json);
}

sub checks_by_id { return { map { $_->{id} => $_ } @{ read_json(work_file('checks.json'))->{checks} } } }

sub text_of { return defined $_[0] && !ref $_[0] && $_[0] =~ /\S/ ? $_[0] : undef }

sub is_id { my ($checks, $id) = @_; return defined $id && !ref $id && $checks->{$id} }

sub result_problems {
    my ($checks, $result, $changed) = @_;
    return 'result.json が無いか、JSON として読めないか、fixed と skipped が無い' unless exists $result->{fixed} && ref $result->{skipped} eq 'ARRAY';
    my (@bad, %seen);
    for my $s (@{ $result->{skipped} }) {
        if (ref $s ne 'HASH' || !is_id($checks, $s->{id})) { push @bad, 'skipped に、checks.json に無い id がある'; next }
        push @bad, "skipped の id $s->{id} に reason が無い" unless defined text_of($s->{reason});
        push @bad, "id $s->{id} が2回書いてある" if $seen{ $s->{id} }++;
    }
    my $f = $result->{fixed};
    if (!defined $f) {
        push @bad, 'ファイルを変えたのに、fixed が null である' if $changed;
        push @bad, map { "id $_ を調べた結果が無い" } grep { !$seen{$_} } sort { $a <=> $b } keys %$checks;
        return @bad;
    }
    return @bad, 'fixed の id が checks.json に無い' unless ref $f eq 'HASH' && is_id($checks, $f->{id});
    push @bad, 'fixed を書いたのに、ファイルを変えていない' unless $changed;
    push @bad, map { "fixed に $_ が無い" } grep { !defined text_of($f->{$_}) } qw(cause change);
    my @also = ref $f->{also} eq 'ARRAY' ? @{ $f->{also} } : ();
    push @bad, 'fixed の also に、checks.json に無い id がある' if grep { !is_id($checks, $_) } @also;
    push @bad, "id $_ が、fixed と skipped の両方にある" for grep { !ref && $seen{$_} } $f->{id}, @also;
    my %fixed = map { $_ => 1 } grep { !ref } $f->{id}, @also;
    push @bad, map { "id $_ は、直した検査より遅いのに、調べた結果が無い" } grep { $_ < $f->{id} && !$seen{$_} && !$fixed{$_} } sort { $a <=> $b } keys %$checks;
    my %read = map { (ref eq 'HASH' && defined $_->{pr} && defined text_of($_->{note})) ? ($_->{pr} => 1) : () } ref $f->{read} eq 'ARRAY' ? @{ $f->{read} } : ();
    push @bad, map { "前に同じ検査を速くした PR #$_ を読んだ結果が、fixed の read に無い" } grep { !$read{$_} } @{ $checks->{ $f->{id} }{old_prs} };
    return @bad;
}

sub forbidden {
    return map {
        my ($f, $gone) = @$_;
        $f =~ m{\A\.claude/} ? "$f: .claude/ のファイルは変えられない"
            : $f eq '.github/workflows/actions.lock' ? "$f: 自動で作り直すファイルなので、変えない"
            : $gone && $f =~ m{(?:\A|/)(?:tests?|__tests__|e2e)/|\.(?:test|spec)\.|_test\.go\z|/test-[^/]+\.sh\z} ? "$f: テストのファイルを消している" : ();
    } @_;
}

# CI の必須の検査 escape-hatch と shellcheck と script-tests が動かすものと同じ検査
sub static_checks {
    my ($main, $dir) = @_;
    my $yaml = decode('UTF-8', read_file('.github/workflows/guardrails.yaml'));
    my %image;
    for my $name (qw(rhysd/actionlint ghcr.io/zizmorcore/zizmor koalaman/shellcheck)) {
        ($image{$name}) = $yaml =~ /(?<![\w.\/])(\Q$name\E:[\w.\@:-]+)/ or die "guardrails.yaml から $name の版を読めない\n";
    }
    my ($limit) = $yaml =~ /^ +CLAUDE_MD_SIZE_LIMIT: '(\d+)'$/m or die "guardrails.yaml から、読み込まれる文書の量の上限を読めない\n";
    my @repo = ('docker', 'run', '--rm', '-v', "$dir:/repo:ro", '-w', '/repo');
    return (
        [ 'actionlint', @repo, $image{'rhysd/actionlint'}, '-no-color' ],
        [ 'zizmor', @repo, $image{'ghcr.io/zizmorcore/zizmor'}, '--offline', '--strict-collection', '--color=never', '.github' ],
        [ 'shellcheck', 'bash', '-c', 'set -o pipefail; git ls-files -z "*.sh" | xargs -0 docker run --rm -v "$PWD:/mnt:ro" "$1"', 'shellcheck', $image{'koalaman/shellcheck'} ],
        [ 'アクションの版の固定', 'bash', "$main/.github/scripts/check-action-pinning.sh" ],
        [ 'CI の道具の版の書き場所', 'bash', "$main/.github/scripts/check-ci-tool-placement.sh" ],
        [ '本番に出すワークフローのテスト test-release-gate.mjs', 'node', '.github/scripts/tests/test-release-gate.mjs' ],
        [ 'ラベルの一覧の検査 sync-labels.sh', 'bash', "$main/.github/scripts/sync-labels.sh", '--check' ],
        [ '読み込まれる文書の量の検査 check-claude-md-size.sh', 'env', "CLAUDE_MD_SIZE_LIMIT=$limit", 'bash', "$main/.github/scripts/check-claude-md-size.sh" ],
        [ 'AI への指示のファイルの検査 check-agents-md.sh', 'bash', "$main/.github/scripts/check-agents-md.sh" ],
        [ 'スキルの案内の検査 agents-skills.sh', 'bash', "$main/.github/scripts/agents-skills.sh" ],
    );
}

sub cmd_check {
    my ($target) = @_;
    my $dir = abs_path($target) // die "$target が無い\n";
    my $main = abs_path('.');
    my $checks = checks_by_id();
    my $patch = work_file('draft.patch');
    my @changes = patch_changes($patch);
    my @bad = result_problems($checks, read_json(work_file('result.json')), scalar @changes);
    my @no = forbidden(@changes);
    push @bad, @no;
    my %approval;
    if (@changes && !@no) {
        # main のスクリプトで判定する。直した側のスクリプトで判定すると、直しが判定も変えられる
        my $run = sub { my ($script, @args) = @_; return try_command($dir, 'bash', "$main/.github/scripts/$script", @args) };
        my $git = sub { return git_line('-C', $dir, '-c', 'user.name=check', '-c', 'user.email=check@example.invalid', '-c', 'commit.gpgsign=false', @_) };
        my $base = $git->('rev-parse', 'HEAD');
        $git->('apply', '--index', '--binary', abs_path($patch));
        $git->('commit', '--quiet', '--no-verify', '-m', 'check');
        my $head = $git->('rev-parse', 'HEAD');
        for my $c (static_checks($main, $dir)) {
            my ($name, @cmd) = @$c;
            my ($rc, $out) = try_command($dir, @cmd);
            push @bad, "$name が落ちた\n\n```\n" . tail($out, 60) . "\n```" if $rc;
        }
        local $ENV{GITHUB_STEP_SUMMARY} = '/dev/null';
        local $ENV{PR_BODY} = '';
        local $ENV{GATE_BASE_REF} = $base;
        local $ENV{OWNER_APPROVED} = 'true';
        my ($rc, $out) = $run->('check-escape-hatches.sh', $base, $head);
        push @bad, "検査を外す書き方を足したか、テストの確かめを変えている\n\n```\n" . tail($out, 40) . "\n```" if $rc;
        $ENV{OWNER_APPROVED} = 'false';
        if (!$rc) {
            ($rc, $out) = $run->('check-escape-hatches.sh', $base, $head);
            while ($out =~ /^::error::\[([^\]]+?)\(所有者未承認\)\][^\n]*\n(.*?)(?=^::error::|^[^\S\n]*$)/msg) {
                $approval{ "$1: " . join '、', split /\n/, $2 } = 1;
            }
            die "承認が要る理由を読めない\n" . tail($out, 10) . "\n" if $rc && !%approval;
        }
        ($rc, $out) = $run->('check-dependency-additions.sh', $base, $head);
        $approval{'依存の入手先か、開発環境の道具の版か、品質チェックの設定を変えている'} = 1 if $rc;
        my @screens = grep { m{\Afrontend/src/(?:(?:pages|components|routes)/|features/[^/]+/components/)} && !m{/__tests__/|\.test\.|\.stories\.} } map { $_->[0] } @changes;
        $approval{ '画面のファイルを変えている: ' . join '、', @screens } = 1 if @screens;
        ($rc, $out) = $run->('check-gate-weakening.sh', 'diff', $head);
        die "承認が要るかを調べられない\n" . tail($out, 10) . "\n" if $rc && $rc >> 8 != 1;
        if ($rc) { $approval{ s/%25/%/gr } = 1 for $out =~ /^::error::(.+)$/mg }
        if (grep { $_->[0] =~ m{\A\.(?:github|claude)/} } @changes) {
            # 上で入れた環境変数は、CI でテストを流すときには無い
            my ($tests_rc, $tests) = do {
                delete local @ENV{qw(PR_BODY GATE_BASE_REF OWNER_APPROVED)};
                try_command($dir, 'bash', '.github/scripts/run-script-tests.sh', 1, 1, $base, $head);
            };
            push @bad, "スクリプトのテストが落ちた\n\n```\n" . tail($tests, 150) . "\n```" if $tests_rc;
            if (!$tests_rc) {
                ($rc, $out) = $run->('check-gate-weakening.sh', 'old-tests', $head);
                die "承認が要るかを調べられない\n" . tail($out, 10) . "\n" if $rc && $rc >> 8 != 1;
                $approval{'変える前のテストが、直したスクリプトで落ちる'} = 1 if $rc;
            }
        }
    }
    write_file(work_file('verdict.json'), $JSON->encode({ problems => \@bad, approval => [ sort keys %approval ] }));
    write_file(work_file('feedback.md'), encode('UTF-8', join '', map { "## 誤り\n\n$_\n\n" } @bad));
    print STDERR 'ci-speed.pl: 変えたファイル ' . @changes . '、誤り ' . @bad . '、承認が要る理由 ' . keys(%approval) . "\n";
    print 'problems=' . (@bad ? 'true' : 'false') . "\nchanged=" . (@changes ? 'true' : 'false') . "\n";
}

sub rejected {
    my $v = read_json(work_file('review.json'));
    die "review.json の形が違う\n" if !defined text_of($v->{reason}) || grep { !JSON::PP::is_bool($v->{$_}) } qw(reduced one_cause);
    my @why = ($v->{reduced} ? '検査かテストが減る' : (), $v->{one_cause} ? () : '2つ以上の原因を直している');
    return @why ? join('、', @why) . 'と、別の Claude が審査で判定した。' . $v->{reason} : undef;
}

sub pr_body {
    my ($r, $checks, $fixed, $approval) = @_;
    my $f = $checks->{ $fixed->{id} };
    my $text = "週1回の、遅い検査の直しのワークフローが作った PR です。\n\n## 所有者の承認\n\n"
        . (@$approval ? "要ります。所有者が承認するまで、マージされません。理由は次のとおりです。\n\n" . join('', map { '- ' . note($_) . "\n" } @$approval)
            : "要る理由は見つかりませんでした。検査がすべて通ると、自動でマージされます。\n");
    $text .= "\n## 遅い検査\n\n| 検査 | 動いたきっかけ | 直近5回の中央値 | その前の中央値 |\n|---|---|---|---|\n";
    for my $c (map { $checks->{$_} } $fixed->{id}, @{ $fixed->{also} }) {
        $text .= '| ' . label($c->{check}) . " | $_->{on} | $_->{recent} | $_->{before} |\n" for @{ $c->{times} };
    }
    $text .= "\nこの検査は main への push でだけ動くので、速くなったかは、マージのあとに分かります。\n" unless grep { $_ eq 'pull_request' } @{ $f->{events} };
    $text .= "\n## 遅い原因\n\n" . note($fixed->{cause}) . "\n\n## 修正方法\n\n" . note($fixed->{change}) . "\n";
    $text .= "\n## 前に同じ検査を速くした PR\n\n" . join('', map { "- #$_->{pr}: " . note($_->{note}) . "\n" } @{ $fixed->{read} }) if @{ $fixed->{read} };
    return $text . "\n別の Claude が、検査とテストが減っていないことと、直した原因が1つだけであることを審査しました。\n\n実行の記録: " . run_url()
        . "\n\n" . RECORD_MARK . $TEXT_JSON->encode($r) . " -->\n";
}

# 必須の検査 gate-weakening が、わざと間違えた PR の判定(gate-canary.yaml)のために所有者の承認を求める理由。求めなければ空を返す。
# PR の中身では決まらず、GitHub に尋ねるので、直しを動かすジョブではなく、PR を作る直前に調べる
sub canary_reasons {
    my $commit = git_line('-c', 'user.name=check', '-c', 'user.email=check@example.invalid', '-c', 'commit.gpgsign=false',
        'commit-tree', git_line('write-tree'), '-p', 'HEAD', '-m', 'check');
    my ($rc, $out) = try_command('.', 'bash', '.github/scripts/gate-canary.sh', 'state', $commit);
    die "承認が要るかを調べられない\n" . tail($out, 10) . "\n" if $rc && $rc >> 8 != 1;
    return $rc ? $out =~ /^::error::(.+)$/mg : ();
}

sub open_pr {
    my ($r, $checks, $fixed, $approval) = @_;
    my $job = plain($checks->{ $fixed->{id} }{job});
    return open_index_pr('weekly-ci-speedup-bot', week_branch($r->{week}), "ci: 遅くなった検査 $job を速くする(" . week_date($r->{week}) . ' の週)',
        'Changes:' . "\n- 検査 $job の遅い原因を1つ直す\n\nReason:\n- 検査が遅いと、マージまでの待ち時間が延びるため\n\nBREAKING CHANGE: N/A\nRelated: N/A\nRefs: N/A\n",
        pr_body($r, $checks, $fixed, $approval));
}

sub cmd_publish {
    my $state = read_json(work_file('state.json'));
    # 失敗したジョブだけの動かし直しは measure を通らないので、週に1つまでであることを、ここでも確かめる
    die "検査の時間を読んだ週が終わっている。ワークフローを始めから動かす\n" if week_of(now()) != $state->{week};
    my ($r) = grep { $_->{week} == $state->{week} } records($state->{issue}) or die "今週の記録が無い\n";
    my $made = branch_pr(week_branch($state->{week}));
    if ($r->{done} && !$r->{lost} || $made && $made->{body} !~ m{\Q${\ run_url()}\E(?!\d)}) {
        print STDERR "今週の分は、すでに終わっているか、別の実行が PR を作っている\n";
        return;
    }
    if (delete $r->{lost}) { write_record($state->{issue}, $r); return }

    my $checks = checks_by_id();
    my $result = read_json(work_file('result.json'));
    my $verdict = read_json(work_file('verdict.json'));
    my $entry = sub { my ($id, @more) = @_; return { check => $checks->{$id}{check}, seconds => $checks->{$id}{seconds}, @more } };
    my (@reasons, %seen);
    my $give_up = sub { my ($why, @ids) = @_; push @reasons, $entry->($_, reason => note($why)) for grep { !$seen{$_}++ } @ids };
    my $fixed = $result->{fixed};
    $fixed = undef unless ref $fixed eq 'HASH' && is_id($checks, $fixed->{id});
    if ($fixed) {
        $fixed->{also} = [ grep { is_id($checks, $_) && $_ != $fixed->{id} } ref $fixed->{also} eq 'ARRAY' ? @{ $fixed->{also} } : () ];
        $fixed->{read} = [ grep { ref eq 'HASH' && ($_->{pr} // '') =~ /\A\d+\z/ } ref $fixed->{read} eq 'ARRAY' ? @{ $fixed->{read} } : () ];
        my $why = @{ $verdict->{problems} } ? '直したが、PR を作る前の検査に2回とも落ちた。' . join(' ', @{ $verdict->{problems} }) : rejected();
        if (defined $why) {
            $give_up->($why, $fixed->{id}, @{ $fixed->{also} });
            $fixed = undef;
        }
    }
    $give_up->($_->{reason}, $_->{id}) for grep { ref eq 'HASH' && is_id($checks, $_->{id}) && defined text_of($_->{reason}) } ref $result->{skipped} eq 'ARRAY' ? @{ $result->{skipped} } : ();
    if (!$fixed && !@reasons) {
        # 終わった週にしないで失敗で終わり、月曜にやり直せるようにする
        $r->{failed} = note(join ' ', 'Claude の結果を使えなかったので、PR を作らなかった。', @{ $verdict->{problems} });
        write_record($state->{issue}, $r);
        die "Claude が、どの検査の結果も書かなかった\n";
    }

    $r->{reasons} = \@reasons;
    $r->{handling}{ $_->{check} } = '直せない理由を記録した' for @reasons;
    if ($fixed) {
        if (!$made) {
            command('git', 'apply', '--index', '--binary', work_file('draft.patch'));
            push @{ $verdict->{approval} }, canary_reasons();
        }
        $r->{approval} = @{ $verdict->{approval} } ? JSON::PP::true : JSON::PP::false;
        $r->{fixed} = [ map { $entry->($_) } $fixed->{id}, @{ $fixed->{also} } ];
        $r->{handling}{ $_->{check} } = '速くする PR を作った' for @{ $r->{fixed} };
        my %body = %$r;
        delete $body{comment};
        $r->{pr} = $made ? $made->{number} : open_pr(\%body, $checks, $fixed, $verdict->{approval});
    }
    for my $c (values %$checks) { delete $r->{handling}{ $c->{check} } if ($r->{handling}{ $c->{check} } // q{}) eq 'Claude が調べる' }
    $r->{done} = JSON::PP::true;
    write_record($state->{issue}, $r);
    print STDERR 'ci-speed.pl: 直せなかった検査 ' . @reasons . ($r->{pr} ? "、PR #$r->{pr}" : '、PR なし') . "\n";
}
