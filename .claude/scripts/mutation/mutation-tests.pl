#!/usr/bin/env perl
# =====================================================================
# 週1回のテスト足し(.github/workflows/weekly-mutation-tests.yaml)が使うプログラム
#
# 使い方: perl .claude/scripts/mutation/mutation-tests.pl <サブコマンド> [引数]
#   pick
#     main の最新の全体の測定から、テストを足す箇所を選び、picked.json と state.json に書く。
#     標準出力に go=<true|false> を書く。今週の分が終わっているときと、選べる箇所が無いときは false にする
#   apply <差分のファイル>
#     前のジョブが作ったテストの差分を、作業フォルダに当てる。テストのほかのファイルを変える差分は受け付けない
#   seal --patch <差分の出力先> --held <公開できない箇所の出力先>
#     Claude の書いた plan.json から、公開できない箇所(held)を抜き出して別のファイルに書く。残った行が使う
#     テストのファイルだけを、差分に書き出す。成果物は誰でも読めるので、成果物を上げる前に必ず動かす
#   report-held <公開できない箇所のファイル>
#     公開できない箇所があれば、非公開のリポジトリに脆弱性の Issue を起票する。あってもなくても、同じことだけをログに出す。
#     環境変数: GH_TOKEN(非公開のリポジトリに書くトークン) FINDINGS_REPO
#   pack --patch <差分の出力先>
#     変えたテストのファイルの書式と lint を自動で直し、差分に書き出す
#   check
#     テストのファイルごとに、lint、型、検査を外す書き方、テストの合否、選んだ箇所の書き換えで失敗するかを確かめる。
#     verdict.json と feedback.md(Claude に直させる文)に書き、標準出力に problems=<true|false> を書く
#   publish
#     確かめを通ったテストだけで PR を作り、不具合を起票し、結果の数を記録の Issue に書く。
#     環境変数: GH_TOKEN(Issue を書くトークン) APP_TOKEN(ブランチと PR を作る GitHub App のトークン)
#       GITHUB_REPOSITORY GITHUB_SERVER_URL GITHUB_RUN_ID
# ファイルは、名前だけで書いたものはすべて frontend/reports/weekly-mutation-tests/ にある(git の対象外)。
#
# plan.json の形は、Claude への指示の文 prompt.md に書いてある。
#
# 終了コード: 0 は成功、1 は失敗(標準エラーに理由を出す)、64 は引数の誤り
# 前提: Linux。perl(JSON::PP)・git・gh・node。pack と check は、frontend/ の依存と pnpm も使う
# テスト: .claude/scripts/mutation/tests/test-mutation-tests.sh
# =====================================================================
use strict;
use warnings;
use utf8;
use Cwd qw(abs_path);
use Encode qw(decode encode);
use File::Basename qw(dirname);
use File::Path qw(make_path remove_tree);
use File::Temp ();
use Getopt::Long qw(GetOptionsFromArray);
use JSON::PP ();
use POSIX qw(strftime);

BEGIN { my $lib = dirname(abs_path(__FILE__)) . '/../../../.github/scripts/lib-weekly-claude.pl'; require $lib }

# 1回に扱う箇所の数の上限。書き換えのすべてが見た目か文言だけの箇所は、数えない
use constant LIMIT => 20;
# Claude に渡す箇所の数。見た目か文言だけの箇所が混ざっても、上限の数まで扱えるように多めに渡す
use constant OFFER => 40;
# 上限の数を見直す案を出すまでの週の数
use constant REVIEW_WEEKS => 4;
# テストを書けなかった箇所を、この回数で選ばなくする
use constant GIVE_UP => 2;
use constant WORK => 'reports/weekly-mutation-tests';
use constant RECORD_TITLE => '週1回のテスト足しの記録';
use constant RECORD_MARK => '<!-- keirekipro-mutation-tests-record:v1 ';
use constant BUG_MARK => '<!-- keirekipro-mutation-tests-bug:v1 ';
use constant FINDINGS => '.github/scripts/vuln-findings.pl';
use constant BRANCH => 'weekly-mutation-tests/';
use constant LABEL => 'mutation-survivors';

binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

my $JSON = JSON::PP->new->utf8->canonical;
my $TEXT_JSON = JSON::PP->new->canonical;
my @OUTCOMES = (
    [ test => 'テストを足した' ], [ same => 'アプリの動きが変わらない' ], [ look => '見た目か文言だけ' ],
    [ bug => '不具合として起票した' ], [ failed => 'テストを書けなかった' ],
);
my %KINDS = map { @$_ } @OUTCOMES;
# git apply の --include がファイル名を glob として読むので、glob の記号を含む名前を受け付けない
my $TEST_FILE = qr{\Afrontend/src/(?:[\w.-]+/)*[\w.-]+\.test\.tsx?\z}a;
my $HERE = dirname(abs_path(__FILE__));

my %COMMANDS = (
    pick => [ \&cmd_pick, 0 ], apply => [ \&cmd_apply, 1 ], seal => [ \&cmd_seal, 0, qw(patch held) ],
    'report-held' => [ \&cmd_report_held, 1 ], pack => [ \&cmd_pack, 0, 'patch' ], check => [ \&cmd_check, 0 ], publish => [ \&cmd_publish, 0 ],
);

exit main(map { decode('UTF-8', $_) } @ARGV);

sub main {
    my ($cmd, @args) = @_;
    my ($run, $count, @need) = @{ $COMMANDS{ $cmd // '' } // [] };
    my %o;
    if (!$run || !GetOptionsFromArray(\@args, \%o, map { "$_=s" } @need) || @args != $count || grep { !length($o{$_} // '') } @need) {
        print STDERR "mutation-tests.pl: サブコマンドか引数が違う。使い方はこのファイルの冒頭にある。\n";
        return 64;
    }
    my $ok = eval {
        chdir git_line('rev-parse', '--show-toplevel') or die "作業フォルダの最上位に移れない($!)\n";
        make_path('frontend/' . WORK);
        $run->(\%o, @args);
        1;
    };
    return 0 if $ok;
    (my $why = $@ || '理由が分からない') =~ s/\s+\z//;
    print STDERR "mutation-tests.pl: $why\n";
    return 1;
}

sub work_file { return 'frontend/' . WORK . "/$_[0]" }

sub now { return defined $ENV{KP_MUTATION_TEST_NOW} ? epoch($ENV{KP_MUTATION_TEST_NOW}) : time }

# 週の番号。全体の測定が始まる土曜の 00:00(UTC)で切り替わる。1970-01-03 が土曜である
sub week_of { return int(($_[0] - 2 * DAY) / (7 * DAY)) }

# 週の始めの土曜の日付
sub week_date { return substr iso(($_[0] * 7 + 2) * DAY), 0, 10 }

sub node { my ($name) = @_; my ($rc, $out) = try_command('frontend', 'node', "$HERE/$name", WORK); die "$name に失敗した\n$out" if $rc }

sub owner { my ($o) = needed_env('GITHUB_REPOSITORY') =~ m{\A([\w.-]+)/} or die "GITHUB_REPOSITORY の形が違う\n"; return $o }

sub record_issue {
    return record_note(RECORD_TITLE, "週1回のテスト足しが、扱った箇所の結果の数を、1週間に1つのコメントで残す Issue である。\n\n"
        . "ワークフロー `weekly-mutation-tests.yaml` が書く。手で書き足さない。\n", $_[0]);
}

sub records { return marked_comments($_[0], RECORD_MARK) }

sub record_text {
    my ($r) = @_;
    my %r = %$r;
    delete $r{comment};
    return RECORD_MARK . $TEXT_JSON->encode(\%r) . " -->\n## " . week_date($r{week}) . " からの週\n\n"
        . "| 結果 | 箇所の数 |\n|---|---|\n" . join('', map { "| $_->[1] | $r{counts}{$_->[0]} |\n" } @OUTCOMES)
        . "\n" . ($r{pr} ? "テストを足した PR: #$r{pr}\n" : "足すテストが無かったので、PR は無い。\n")
        . ($r{review_issue} ? "\n上限の数を見直す案: #$r{review_issue}\n" : '');
}

sub write_record { my ($issue, $r) = @_; $r->{comment} = write_comment($issue, $r->{comment}, record_text($r)) }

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

# 今週の測定のうち、すべての組の結果がそろった、いちばん新しいものを取り出す。backend だけを測れなかった実行は失敗で終わるが、
# frontend の結果は使えるので、実行の成否でなく、結果がそろっているかで選ぶ
sub download_reports {
    my ($week) = @_;
    my ($shards) = read_file('.github/workflows/mutation-report.yaml') =~ /^\s*STRYKER_SHARDS:\s*'(\d+)'/m
        or die "mutation-report.yaml から組の数を読めない\n";
    my $reports = work_file('reports');
    my $runs = gh_json('run', 'list', '--workflow', 'mutation-report.yaml', '--branch', 'main', '--status', 'completed',
        '--limit', '10', '--json', 'databaseId,headSha,createdAt');
    for my $run (@$runs) {
        next if week_of(epoch($run->{createdAt})) != $week;
        my %has = map { $_ => 1 } gh_list("repos/{owner}/{repo}/actions/runs/$run->{databaseId}/artifacts?per_page=100",
            '[.artifacts[] | select(.expired | not) | .name]');
        next if grep { !$has{"stryker-report-$_"} } 1 .. $shards;
        remove_tree($reports, { error => \my $left });
        die "$reports を空にできない\n" if @$left;
        make_path($reports);
        gh_read('run', 'download', $run->{databaseId}, '--pattern', 'stryker-report-*', '--dir', $reports);
        return $run unless grep { !-s "$reports/stryker-report-$_/mutation/mutation.json" } 1 .. $shards;
    }
    die "frontend のコードをすべて測り終えた、今週の測定が無い\n";
}

sub week_branch { return BRANCH . week_date($_[0]) }

# ラベルを付ける前に失敗した PR も見つけるように、ラベルではなく、週ごとに1つに決まるブランチの名前で探す
sub week_pr { return branch_pr(week_branch($_[0])) }

# PR を作ったあとに失敗して、記録のコメントが無い週の記録。同じ中身を PR の本文にも書いてある
sub lost_records {
    my ($week, @records) = @_;
    my %has = map { $_->{week} => 1 } @records;
    return map {
        my $pr = week_pr($_);
        my $r = $pr && marked($pr->{body}, RECORD_MARK);
        $r ? { %$r, pr => $pr->{number} } : ();
    } grep { !$has{$_} } $week - REVIEW_WEEKS .. $week - 1;
}

sub cmd_pick {
    my $week = week_of(now());
    my $stop = sub { print STDERR "mutation-tests.pl: $_[0]\n"; print "go=false\n" };
    my @records = records(record_issue(0));
    return $stop->('今週のテスト足しは終わっている') if grep { $_->{week} == $week } @records;
    my $pr = week_pr($week);
    return $stop->("今週のテストを足す PR は、すでに作られている(#$pr->{number})") if $pr;

    my $run = download_reports($week);
    push @records, lost_records($week, @records);
    my %failed;
    $failed{$_}++ for map { @{ $_->{failed} } } @records;
    my %handled = map { $_ => 1 } (map { @{ $_->{handled} } } @records), grep { $failed{$_} >= GIVE_UP } keys %failed;
    write_file(work_file('request.json'), $JSON->encode({
        limit => OFFER, handled => [ sort keys %handled ], changed => changed_lines($run->{headSha}, epoch($run->{createdAt})),
    }));
    node('select.mjs');
    my $picked = read_json(work_file('picked.json'));
    return $stop->('テストを足す箇所が、もう残っていない') unless @{ $picked->{spots} };
    my $candidates = 0;
    $candidates += $_ for values %{ $picked->{counts}{candidates} };
    write_file(work_file('state.json'), $JSON->encode({ week => $week, run => $run->{databaseId}, candidates => $candidates }));
    print STDERR 'Claude に渡す箇所: ' . @{ $picked->{spots} } . "、候補: $candidates\n";
    print "go=true\n";
}

sub changed_files { return grep { length } split /\0/, git_text('diff', '-z', '--name-only', '--no-renames', 'HEAD') . git_text('ls-files', '-z', '--others', '--exclude-standard', '--', 'frontend') }

sub write_patch {
    my ($to, @files) = @_;
    command('git', 'add', '--intent-to-add', '--', @files) if @files;
    write_file($to, @files ? command('git', 'diff', '--binary', '--no-ext-diff', '--no-renames', 'HEAD', '--', @files) : '');
}

sub patch_files {
    my ($patch) = @_;
    return () unless -s $patch;
    my @files = map { (split /\t/, $_, 3)[2] } split /\0/, git_text('apply', '--numstat', '-z', $patch);
    my @other = grep { !defined || $_ !~ $TEST_FILE } @files;
    die "差分がテストのほかのファイルを変えている\n" if @other || !@files;
    return @files;
}

sub cmd_apply {
    my (undef, $patch) = @_;
    command('git', 'apply', '--binary', $patch) if patch_files($patch);
}

# look は、見た目か文言だけの書き換えを表す
sub only_look { return !grep { ($_->{kind} // '') ne 'look' } @_ }

sub cmd_seal {
    my ($o) = @_;
    my $plan = read_json(work_file('plan.json'));
    die "plan.json の rows が並びでない\n" unless ref $plan->{rows} eq 'ARRAY';
    my $picked = read_json(work_file('picked.json'));
    my (%spots, %rows, @held, @kept, $used);
    my $files_of = sub { return map { 'frontend/' . ($_->{file} // '') => 1 } grep { ($_->{kind} // '') eq 'test' } @_ };
    $spots{ $_->{id} } = $_ for @{ $picked->{spots} };
    for my $r (grep { ref eq 'HASH' && defined $_->{id} && $spots{ $_->{id} } } @{ $plan->{rows} }) {
        my %r = map { $_ => "$r->{$_}" } grep { defined $r->{$_} && !ref $r->{$_} } qw(id mutant kind file name title reason vuln);
        push @{ $rows{ $r{id} } }, \%r;
    }
    for my $s (@{ $picked->{spots} }) {
        my @rows = @{ $rows{ $s->{id} } // [] } or next;
        if (grep { ($_->{kind} // '') eq 'held' } @rows) { push @held, { spot => $s, rows => \@rows }; next }
        $used++ unless only_look(@rows);
        push @kept, @rows;
    }
    die 'Claude が、1回に扱う箇所の上限(' . LIMIT . ")を超えて扱った\n" if ($used // 0) > LIMIT;
    my %files = $files_of->(@kept);
    # 公開できない箇所のためのテストが入ったファイルは、ほかの箇所のテストが入っていても出さない
    delete @files{ keys %{ { $files_of->(map { @{ $_->{rows} } } @held) } } };
    write_patch($o->{patch}, grep { $files{$_} && $_ =~ $TEST_FILE } changed_files());
    my $kept = $JSON->encode({ rows => \@kept });
    die "Claude の書いたものに、鍵の形の文字列がある\n" if ("$kept " . read_file($o->{patch})) =~ /sk-ant-/;
    write_file(work_file('plan.json'), $kept);
    write_file($o->{held}, $JSON->encode({ held => \@held }));
}

sub cmd_report_held {
    my (undef, $file) = @_;
    my $repo = needed_env('FINDINGS_REPO');
    die "FINDINGS_REPO の形が違う\n" unless $repo =~ m{\A([\w.-]+)/([\w.-]+)\z};
    my ($owner, $name) = ($1, $2);
    # 失敗の理由から、公開できない箇所があったことが分からないように、読むところまでは、いつも同じに行う
    my $ok = eval {
        my $commit = git_line('rev-parse', 'HEAD');
        chomp(my $tree = command($^X, '.github/scripts/vuln-review-app-tree.pl', $commit));
        my $query = decode('UTF-8', command($^X, FINDINGS, 'query'));
        my $issues = File::Temp->new;
        write_file($issues->filename, gh_read('api', 'graphql', '--paginate', '-f', "owner=$owner", '-f', "name=$name", '-f', "query=$query"));
        my $people = File::Temp->new;
        write_file($people->filename, findings_people($repo));
        my @spots = grep { defined } map { held_report($_, $issues->filename, $people->filename, $commit, $tree) } @{ read_json($file)->{held} };
        if (@spots) {
            eval { gh_read('api', "repos/$repo/labels/origin%2Fexisting"); 1 }
                or command('gh', 'api', '--method', 'POST', "repos/$repo/labels", '-f', 'name=origin/existing');
        }
        command('gh', 'api', '--method', 'POST', "repos/$repo/issues", '--input', $_->filename) for @spots;
        1;
    };
    die "非公開のリポジトリを読めないか、書けない\n" unless $ok;
    print STDERR "非公開のリポジトリとのやり取りを終えた\n";
}

# 非公開のリポジトリに参加している開発者の名前を、1行ずつの文で返す。読めなければ失敗にする。
# 名前の無い Issue は、誰にも知らせが届かず、あとの週も書き足さないためである
sub findings_people {
    my ($repo) = @_;
    for my $list (qw(collaborators assignees)) {
        my $users = File::Temp->new;
        eval { write_file($users->filename, gh_read('api', '--paginate', "repos/$repo/$list?per_page=100")); 1 } or next;
        open(STDIN, '<:raw', $users->filename) or die "名前の一覧を読めない($!)\n";
        my $names = command($^X, FINDINGS, 'people', '--accounts=.github/vuln-review/claude-accounts');
        return $names if length $names;
    }
    die "知らせる開発者が見つからない\n";
}

# 公開できない箇所の Issue の JSON を入れたファイルを返す。同じ脆弱性の Issue があれば undef を返す
sub held_report {
    my ($held, $issues, $people, $commit, $tree) = @_;
    my $s = $held->{spot};
    my @rows = grep { ($_->{kind} // '') =~ /\A(?:held|bug)\z/ } @{ $held->{rows} };
    my ($title) = grep { /\S/ } map { $_->{title} // '' } @rows;
    my ($kind) = grep { /\A[a-z-]+\z/ } map { $_->{vuln} // '' } @rows;
    my $text = body_file("週1回のテスト足しが、まだ直していない脆弱性に関わると判断した箇所です。\n\n"
        . join('', map { '- ' . ($_->{title} // '') . ': ' . ($_->{reason} // '') . "\n" } @rows));
    my $report = sub {
        return $JSON->decode(command($^X, FINDINGS, 'report', "--issues=$issues", "--people=$people", '--accounts=.github/vuln-review/claude-accounts',
            "--commit=$commit", "--tree=$tree", "--place=frontend/$s->{file}:$s->{line}", "--kind=$_[0]",
            '--title=' . plain($title // '週1回のテスト足しが見つけた脆弱性') =~ s/\A(.{200}).+\z/$1/sr, '--text=' . $text->filename));
    };
    # Claude が、決まった名前のほかの種類を書いたときは、その他にする
    my $d = eval { $report->($kind // 'other') } // $report->('other');
    return $d->{same} ? undef : body_file($TEXT_JSON->encode($d));
}

sub test_files {
    my @files = grep { $_ =~ $TEST_FILE } changed_files();
    return map { s{\Afrontend/}{}r } @files;
}

sub cmd_pack {
    my ($o) = @_;
    my @files = test_files();
    if (@files) {
        # 自動で直せない誤りは、check がファイルごとに見つける
        try_command('frontend', 'pnpm', 'exec', 'oxlint', '--type-aware', '--fix', @files);
        try_command('frontend', 'pnpm', 'exec', 'oxfmt', @files);
    }
    write_patch($o->{patch}, map { "frontend/$_" } @files);
}

sub plan_problems {
    my ($spots, $rows, $changed) = @_;
    my %bad;
    for my $id (sort keys %$rows) {
        my %open = map { $_->{n} => 1 } @{ $spots->{$id}{mutants} };
        for my $r (@{ $rows->{$id} }) {
            my ($n, $kind) = ($r->{mutant} // '?', $r->{kind} // '');
            my $say = sub { push @{ $bad{$id} }, "書き換え $n: $_[0]" };
            $say->('この箇所に無いか、2回書いてある') unless delete $open{$n};
            if ($kind eq 'test') {
                $say->('name が無い') unless length($r->{name} // '');
                $say->('file が、あなたの変えたテストのファイルでない') unless $changed->{ $r->{file} // '' };
            }
            elsif ($kind =~ /\A(?:same|look|bug)\z/) {
                $say->('reason が無い') unless ($r->{reason} // '') =~ /\S/;
                $say->('title が無い') if $kind eq 'bug' && ($r->{title} // '') !~ /\S/;
            }
            else { $say->('kind が違う') }
        }
        push @{ $bad{$id} }, "書き換え $_: 行が無い" for sort { $a <=> $b } keys %open;
    }
    return \%bad;
}

# CI の必須の検査 escape-hatch と同じスクリプトを、1つのファイルだけを変えたコミットに当てる
sub escape_hatch {
    my ($file) = @_;
    my $index = File::Temp->new;
    local $ENV{GIT_INDEX_FILE} = $index->filename . '.index';
    command('git', 'read-tree', 'HEAD');
    command('git', 'add', '--', "frontend/$file");
    my $tree = git_line('write-tree');
    my $commit = git_line('-c', 'user.name=check', '-c', 'user.email=check@example.invalid', 'commit-tree', $tree, '-p', 'HEAD', '-m', 'check');
    unlink $ENV{GIT_INDEX_FILE};
    delete local $ENV{GIT_INDEX_FILE};
    local $ENV{GITHUB_STEP_SUMMARY} = '/dev/null';
    local $ENV{PR_BODY} = '';
    local $ENV{OWNER_APPROVED} = 'false';
    my ($rc, $out) = try_command('.', 'bash', '.github/scripts/check-escape-hatches.sh', git_line('rev-parse', 'HEAD'), $commit);
    return $rc ? "検査を外す書き方を足したか、もとからあるアサーションを変えている\n" . tail($out, 20) : ();
}

sub test_name { return join ' > ', @{ $_[0]{ancestorTitles} }, $_[0]{title} }

sub vitest {
    my ($files, @options) = @_;
    my $report = work_file('vitest.json');
    unlink $report;
    my ($rc, $out) = try_command('frontend', 'pnpm', 'exec', 'vitest', 'run', '--reporter=json', '--outputFile=' . WORK . '/vitest.json', @options, @$files);
    die "テストを動かせない\n" . tail($out, 40) . "\n" unless -s $report;
    my %seen;
    for my $t (@{ read_json($report)->{testResults} }) {
        my ($file) = grep { substr($t->{name}, -length($_) - 1) eq "/$_" } @$files or next;
        $seen{$file} = $t;
    }
    return \%seen;
}

# main にあるテストの名前の数。{ <ファイル> => { <名前> => <数> } }
sub old_names {
    my (@files) = @_;
    my %in_head = map { $_ => 1 } split /\0/, git_text('ls-tree', '-r', '-z', '--name-only', 'HEAD', '--', map { "frontend/$_" } @files);
    my @old = grep { $in_head{"frontend/$_"} } @files or return {};
    my %now = map { $_ => read_file("frontend/$_") } @old;
    write_file("frontend/$_", command('git', 'cat-file', 'blob', "HEAD:frontend/$_")) for @old;
    # どの名前にも当たらない条件を渡し、テストを動かさずに名前だけを読む
    my $seen = eval { vitest(\@old, '-t', '(?!)') };
    my $why = $@;
    write_file("frontend/$_", $now{$_}) for @old;
    die $why unless $seen;
    my %names;
    for my $f (@old) { $names{$f}{ test_name($_) }++ for @{ ($seen->{$f} // {})->{assertionResults} // [] } }
    return \%names;
}

# plan.json に無いテストは、書き換えで失敗するかを確かめていないので、PR に入れない
sub unlisted_tests {
    my ($problem, $seen, $listed, @files) = @_;
    my $old = old_names(@files);
    for my $f (@files) {
        my %now;
        $now{ test_name($_) }++ for @{ ($seen->{$f} // {})->{assertionResults} // [] };
        for my $n (sort grep { $now{$_} > ($old->{$f}{$_} // 0) } keys %now) {
            $problem->($f, "足したテスト「$n」が plan.json に無い。書き換えに気づくテストなら行に書き、そうでなければ消す") unless $listed->{$f}{$n};
            $problem->($f, "同じ名前のテスト「$n」が2つ以上ある。足したテストの名前を変える") if $now{$n} > 1;
        }
    }
}

sub run_vitest {
    my ($problem, @files) = @_;
    my $seen = vitest(\@files);
    for my $file (sort keys %$seen) {
        my $t = $seen->{$file};
        my @failed = grep { $_->{status} ne 'passed' } @{ $t->{assertionResults} };
        next if $t->{status} eq 'passed' && !@failed;
        $problem->($file, join "\n", 'テストが通らない', tail($t->{message} // '', 20),
            map { test_name($_) . "\n" . join("\n", (split /\n/, $_->{failureMessages}[0] // '')[0 .. 14] ) } @failed);
    }
    $problem->($_, 'テストのファイルが動かない') for grep { !$seen->{$_} } @files;
    return $seen;
}

sub cmd_check {
    no warnings 'uninitialized';
    my @files = test_files();
    my %spots = map { $_->{id} => $_ } @{ read_json(work_file('picked.json'))->{spots} };
    my %rows;
    push @{ $rows{ $_->{id} } }, $_ for @{ read_json(work_file('plan.json'))->{rows} };
    my $by_spot = plan_problems(\%spots, \%rows, { map { $_ => 1 } @files });
    my %by_file = map { $_ => [] } @files;
    my $problem = sub { my ($f, $why) = @_; push @{ $by_file{$f} }, $why if $by_file{$f} };

    my ($type_rc, $types) = try_command('frontend', 'pnpm', 'typecheck');
    my $typed;
    for my $l (split /\n/, $types) {
        my ($f) = $l =~ /\A(src\/[^(]+)\(\d+,\d+\): error / or next;
        $typed ||= $by_file{$f};
        $problem->($f, "型の誤り: $l");
    }
    die "型の検査が、足したテストのほかの理由で失敗した\n" . tail($types, 40) . "\n" if $type_rc && !$typed;
    for my $f (@files) {
        my ($rc, $out) = try_command('frontend', 'pnpm', 'exec', 'oxlint', '--type-aware', $f);
        $problem->($f, "lint の誤り\n" . tail($out, 40)) if $rc;
        $problem->($f, $_) for escape_hatch($f);
    }
    if (@files) {
        my %listed;
        $listed{ $_->{file} }{ $_->{name} } = 1 for grep { $_->{kind} eq 'test' } map { @$_ } values %rows;
        unlisted_tests($problem, run_vitest($problem, @files), \%listed, @files);
    }

    my @tests = grep { $_->{kind} eq 'test' && !$by_spot->{ $_->{id} } } map { @$_ } values %rows;
    if (@tests) {
        write_file(work_file('tests.json'), $JSON->encode({ rows => [map { { %$_, mutant => $_->{mutant} + 0 } } @tests] }));
        node('check.mjs');
        for my $r (grep { !$_->{ok} } @{ read_json(work_file('result.json'))->{rows} }) {
            my ($t) = grep { $_->{id} eq $r->{id} && $_->{mutant} == $r->{mutant} } @tests;
            $problem->($t->{file}, "箇所 $r->{id} の書き換え $r->{mutant}(テスト「$t->{name}」): $r->{detail}");
        }
    }
    # 誤りのある箇所のためのテストを、確かめないまま PR に入れない
    for my $id (sort keys %$by_spot) {
        $problem->($_->{file}, "箇所 $id の plan.json の行に誤りがある") for grep { $_->{kind} eq 'test' } @{ $rows{$id} };
    }
    my @bad = grep { @{ $by_file{$_} } } sort keys %by_file;
    write_file(work_file('verdict.json'), $JSON->encode({ files => \%by_file, spots => $by_spot }));
    write_file(work_file('feedback.md'), encode('UTF-8', join "\n",
        (map { ("## 箇所 $_ の plan.json の行", '', (map { "- $_" } @{ $by_spot->{$_} }), '') } sort keys %$by_spot),
        (map { ("## frontend/$_", '', @{ $by_file{$_} }, '') } @bad)));
    print STDERR 'テストのファイル: ' . @files . '、直す必要のあるファイル: ' . @bad . '、plan.json に誤りのある箇所: ' . keys(%$by_spot) . "\n";
    print 'problems=' . (@bad || %$by_spot ? 'true' : 'false') . "\n";
}

sub file_bug {
    my ($known, $spot, @rows) = @_;
    return $known->{ $spot->{id} } if $known->{ $spot->{id} };
    my $body = body_file(BUG_MARK . $TEXT_JSON->encode({ id => $spot->{id} }) . " -->\n## きっかけ\n\n"
        . substr(iso(now()), 0, 10) . " に、週1回のテスト足しの作業中に AI が見つけた\n\n## 調べた事実\n\n"
        . join('', map { '- ' . plain($_->{reason}) . "。根拠: `frontend/$spot->{file}` L$spot->{line}(コミット " . git_line('rev-parse', '--short', 'HEAD') . ")\n" } @rows));
    # GitHub は、256字を超える題名を拒む
    return created('issue', '--title', substr(plain($rows[0]{title}), 0, 200), '--body-file', $body->filename, '--label', 'kind/bug', '--label', 'area/app');
}

sub open_pr {
    my ($state, $body, @files) = @_;
    my ($date, $branch) = (week_date($state->{week}), week_branch($state->{week}));
    command('git', 'apply', '--index', '--binary', (map { "--include=frontend/$_" } @files), work_file('tests.patch'));
    my $title = "test: 変異テストで見つけた、壊れても気づけない箇所のテストを足す($date の週)";
    my $message = "Changes:\n- 全体の変異テストの結果から選んだ箇所のテストを足す\n\n"
        . "Reason:\n- 選んだ箇所は、書き換えてもテストが失敗せず、壊れても気づけないため\n\nBREAKING CHANGE: N/A\nRelated: N/A\nRefs: N/A\n";
    return open_index_pr('weekly-mutation-tests-bot', $branch, $title, $message, $body, '--label', LABEL);
}

sub pr_body {
    my ($record, $tests, $none) = @_;
    my $text = "週1回のテスト足しのワークフローが作った PR です。中身は、テストのファイルだけです。\n\n"
        . "## 足したテスト\n\n箇所を1つずつ書き換え、次のテストが失敗することを確かめました。\n\n"
        . "| 書き換えた箇所 | 書き換えの種類 | 失敗したテスト |\n|---|---|---|\n" . join('', @$tests);
    $text .= "\n## テストを足さなかった変異\n\n" . join('', @$none) if @$none;
    return $text . "\n実行の記録: " . run_url() . "\n\n" . RECORD_MARK . $TEXT_JSON->encode($record) . " -->\n";
}

sub cmd_publish {
    my $state = read_json(work_file('state.json'));
    # 失敗したジョブだけの動かし直しは pick を通らないので、週に1つまでであることを、ここでも確かめる
    die "箇所を選んだ週が終わっている。ワークフローを始めから動かす\n" if week_of(now()) != $state->{week};
    my $made = week_pr($state->{week});
    if ((grep { $_->{week} == $state->{week} } records(record_issue(0))) || ($made && $made->{body} !~ m{\Q${\ run_url()}\E(?!\d)})) {
        print STDERR "今週のテスト足しは、すでに終わっているか、別の実行が PR を作っている\n";
        return;
    }
    my $verdict = read_json(work_file('verdict.json'));
    my @spots = @{ read_json(work_file('picked.json'))->{spots} };
    my %rows;
    push @{ $rows{ $_->{id} } }, $_ for @{ read_json(work_file('plan.json'))->{rows} };
    my %in_patch = map { s{\Afrontend/}{}r => 1 } patch_files(work_file('tests.patch'));
    my %good = map { $_ => 1 } grep { $in_patch{$_} && !@{ $verdict->{files}{$_} } } keys %{ $verdict->{files} };
    my %bugs = map { my $m = marked($_->{body}, BUG_MARK); $m ? ($m->{id} => $_->{number}) : () }
        bot_issues('.body // "" | contains("' . BUG_MARK . '")', 'number, body');

    my %counts = map { $_ => 0 } keys %KINDS;
    my (@handled, @failed, @tests, @none);
    for my $s (@spots) {
        my @rows = @{ $rows{ $s->{id} } // [] } or next;
        my %mutants = map { $_->{n} => $_->{mutator} } @{ $s->{mutants} };
        # 同じ箇所のほかの書き換えのテストを書けなかったときも、見つけた不具合は知らせる
        my @bug = grep { $_->{kind} eq 'bug' && ($_->{title} // '') =~ /\S/ && ($_->{reason} // '') =~ /\S/ } @rows;
        my $issue = @bug ? file_bug(\%bugs, $s, @bug) : undef;
        if ($verdict->{spots}{ $s->{id} } || grep { $_->{kind} eq 'test' && !$good{ $_->{file} } } @rows) {
            $counts{failed}++;
            push @failed, $s->{id};
            next;
        }
        my %k = map { $_->{kind} => 1 } @rows;
        my ($kind) = grep { $k{$_} } qw(test bug same look);
        $counts{$kind}++;
        push @handled, $s->{id};
        for my $r (@rows) {
            my $where = "`$s->{file}:$s->{line}`";
            if ($r->{kind} eq 'test') { push @tests, "| $where | $mutants{ $r->{mutant} } | " . cell($r->{name}) . " |\n" }
            else { push @none, "- $where $mutants{ $r->{mutant} }: $KINDS{ $r->{kind} }" . ($r->{kind} eq 'bug' ? "(#$issue)" : '') . '。理由: ' . plain($r->{reason}) . "\n" }
        }
    }
    die "Claude が、どの箇所の結果も書かなかった\n" unless @handled || @failed;
    my %used = map { $_->{file} => 1 } grep { $_->{kind} eq 'test' } map { @{ $rows{$_} } } @handled;
    my $r = { %$state, counts => \%counts, handled => \@handled, failed => \@failed };
    my $pr = $made ? $made->{number} : @tests ? open_pr($state, pr_body($r, \@tests, \@none), sort keys %used) : undef;
    $r->{pr} = $pr if $pr;

    my $issue = record_issue(1);
    write_record($issue, $_) for lost_records($state->{week}, records($issue)), $r;
    print STDERR "結果: " . join('、', map { "$_->[1] $counts{$_->[0]}" } @OUTCOMES) . ($pr ? "、PR #$pr" : '') . "\n";
    review($issue, records($issue));
}

sub review {
    my ($issue, @records) = @_;
    @records = sort { $a->{week} <=> $b->{week} } @records;
    return if $records[-1]{week} - $records[0]{week} < REVIEW_WEEKS || grep { $_->{review_issue} } @records;
    my ($done, $failed, $table) = (0, 0, '');
    for my $r (@records) {
        my $c = $r->{counts};
        $done += $c->{test} + $c->{same} + $c->{bug};
        $failed += $c->{failed};
        $table .= '| ' . join(' | ', week_date($r->{week}), (map { $c->{ $_->[0] } } @OUTCOMES), $r->{candidates}, $r->{pr} ? "#$r->{pr}" : 'なし') . " |\n";
    }
    my ($limit, $weeks, $all) = (LIMIT, scalar @records, $done + $failed);
    my $plan = $failed * 3 > $all ? '減らして ' . $limit / 2 . ' か所にする。テストを書けなかった箇所が、扱った箇所の3分の1を超えたためである'
        : $done >= $weeks * $limit * 0.8 ? '増やして ' . $limit * 1.5 . " か所にする。毎週、上限の $limit か所のほとんどを扱い終えたためである"
        : "変えずに $limit か所のままにする。上限の数まで扱い終えた週が少なく、増やしても扱う箇所が増えないためである";
    my $body = body_file('@' . owner() . "\n\n## きっかけ\n\n週1回のテスト足しが動き始めてから" . REVIEW_WEEKS . "週間たったので、ワークフローが数をまとめた\n\n"
        . "## 調べた事実\n\n1回に扱う箇所の上限は、今は $limit か所である。\n\n| 週の始め | " . join(' | ', map { $_->[1] } @OUTCOMES) . " | 残りの候補 | PR |\n"
        . '|---' x (@OUTCOMES + 3) . "|\n$table\n## 案\n\n上限を、$plan。\n\n変えるかは所有者が決める。変えるときは、Claude に、この Issue の番号と、変えたあとの数を伝える。\n");
    my $n = created('issue', '--title', '週1回のテスト足しで1回に扱う箇所の上限を見直す', '--body-file', $body->filename, '--label', 'kind/enhancement', '--label', 'area/dev-platform');
    write_record($issue, { %{ $records[-1] }, review_issue => $n });
}
