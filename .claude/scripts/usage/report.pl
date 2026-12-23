#!/usr/bin/env perl
# =====================================================================
# report.pl: 1つの Issue について、AI の作業時間とトークン数と使用料と回数を数え、集計の下書きを作る部品
#
# 呼び出し方:
#   perl report.pl --state <記録の置き場所> --config <データのファイル> --issue <N> --out <下書きのディレクトリ>
#                  [--list <一覧の行のファイル>]
#     手元の記録(extract/ marks.jsonl durations/)と、gh で読む PR と、git で読む、仕組みが main に入った時刻から
#     Issue N の集計を作り、<下書きのディレクトリ> に report.json と report.md と compare.json と unknown.json と
#     created_at を書く。
#     --list は、github.pl list-read の出力を過去の行として受ける。
#
# report.pl は、gh を読み取りだけに使い、GitHub に書かない。所見を書かない。
# gh と git は、いまの作業フォルダのリポジトリを読む。
#
# 終了コード: 0 集計を作った / 2 この PC に Issue N の記録が無い / 1 失敗した(理由を標準エラーに日本語の1文で残す)
# gh の読み取りが通信の失敗で失敗したら、read-retry.pl が待ってから読み直す。
# 読み直しても gh の読み取りに失敗したときは、中途半端な集計を出さないように、下書きを書かずに 1 で終わる。
# =====================================================================
use strict;
use warnings;
use Getopt::Long qw(GetOptionsFromArray);
use JSON::PP ();
use File::Basename ();
use File::Path ();
use File::Temp ();
use Time::Local ();
use POSIX ();
use Scalar::Util ();
use Encode ();

# 仕組みが main に入ったコミットを見分けるデータのファイルの、リポジトリの最上位からの場所
use constant CONFIG_PATH => '.claude/scripts/usage/usage-config.json';
# PR の一覧の本文を、行の頭の Closes #<N> と Refs: #<N> の行だけに絞る gh の --jq の式(usage.sh の PR_BODY_JQ と同じ)。
# 本文の全部を受けると約2.7MB になり、JSON::PP で読むのに2分を超えるためである。集計が本文から読むのはこの2つの行だけである
use constant PR_BODY_JQ => 'map(.body = ([(.body // "") | scan("(?m)^(?:Closes|Refs:) #[0-9]+")] | join("\n")))';
# 開始と終了の時刻が無いときの、果ての時刻
use constant FAR => 9e18;
# 段階と役割の名前。データのファイルから読んだ名前と比べるので、文字の列にしておく
use constant STAGES        => [ map { Encode::decode('UTF-8', $_) } qw(着手の判断 実装 出荷とレビュー対応) ];
use constant OTHER_STAGE   => Encode::decode('UTF-8', 'その他');
use constant IMPL_STAGE    => Encode::decode('UTF-8', '実装');
use constant SHIP_STAGE    => Encode::decode('UTF-8', '出荷とレビュー対応');
use constant ROLE_MAIN     => Encode::decode('UTF-8', '本体の会話');
use constant ROLE_SPAWNED  => Encode::decode('UTF-8', '別に起こしたセッション');
use constant ROLE_SUB      => Encode::decode('UTF-8', '補助役');
use constant UNKNOWN_MODEL => Encode::decode('UTF-8', '不明');
# 出荷の前の審査のスキルの名前
use constant REVIEW_SKILL  => 'code-review';
# 往復と手戻りで別に数える検査の名前
use constant SIZE_CHECK    => 'size-check';
# 検査の結果の conclusion のうち、失敗とするもの
use constant FAILED_RUN    => { map { ($_ => 1) } qw(failure timed_out) };

my $JSON = JSON::PP->new->utf8->canonical;

# テストが do で読み込んだときは、呼び出しを動かさない
exit main(@ARGV) unless caller;

sub main {
    my @argv = @_;
    my %o;
    my $parsed = GetOptionsFromArray(\@argv, \%o, 'state=s', 'config=s', 'issue=s', 'out=s', 'list=s')
        && !@argv && defined $o{state} && defined $o{config} && defined $o{out}
        && defined $o{issue} && $o{issue} =~ /\A[1-9][0-9]{0,9}\z/;
    return usage() unless $parsed;
    my $rc = eval { build(\%o) };
    return $rc if defined $rc;
    (my $why = $@ // '') =~ s/\s+/ /g;
    $why =~ s/ \z//;
    print STDERR "report.pl: $why\n";
    return 1;
}

sub usage {
    print STDERR "report.pl: 引数が違う。使い方: perl report.pl --state <記録の置き場所> --config <データのファイル>",
        " --issue <N> --out <下書きのディレクトリ> [--list <一覧の行のファイル>]\n";
    return 1;
}

# 集計を作り、下書きを書く。Issue に決めた行が1行も無ければ、下書きを書かずに 2 で終わる
sub build {
    my ($o) = @_;
    my $ctx = prepare($o);
    my $n = $ctx->{n};
    if (!$ctx->{row_count}) {
        print STDERR "report.pl: この PC に Issue #$n の記録が無い\n";
        return 2;
    }
    my $lines = stage_lines($ctx);
    my ($totals, $by_stage) = count_times($ctx, $lines);
    my $models = count_tokens($ctx, $lines, $totals, $by_stage);
    @$totals{qw(compacts rereads)} = count_rereads($ctx);
    my $rework = count_rework($ctx);
    my ($uncountable, $partial) = uncountable_rows($ctx, $rework);
    my $list = read_list($o->{list});
    my $report = {
        v          => 1,
        issue      => $n,
        prs        => [ map { $_->{number} } @{ $ctx->{prs} } ],
        start_date => local_date($ctx->{start_ts}),
        end_date   => local_date($ctx->{end_ts}),
        totals     => $totals,
        stages     => stage_rows($by_stage),
        models     => $models,
        rework     => $rework,
        uncountable     => $uncountable,
        partial_records => $partial ? JSON::PP::true : JSON::PP::false,
        unknown_turns => unknown_turns($ctx),
        prices     => { map { ($_ => ref $ctx->{cfg}{prices} eq 'HASH' ? $ctx->{cfg}{prices}{$_} : undef) } qw(source checked_on) },
    };
    write_file("$o->{out}/report.json", $JSON->encode($report) . "\n");
    write_file("$o->{out}/report.md", Encode::encode('UTF-8', report_md($report, $ctx)));
    write_file("$o->{out}/compare.json", $JSON->encode(compare($report, $list)) . "\n");
    write_file("$o->{out}/unknown.json", $JSON->encode(unknown_raws($ctx)) . "\n");
    # usage.sh の publish が下書きの新しさを確かめるための、下書きを作った時刻(秒)
    write_file("$o->{out}/created_at", time() . "\n");
    return 0;
}

# PR と手元の記録を読み、Issue に決めた行を $ctx->{irec} に集める
sub prepare {
    my ($o) = @_;
    my $ctx = { n => $o->{issue} + 0, state => $o->{state}, cfg => read_config($o->{config}) };
    collect_prs($ctx);
    $ctx->{system_ts} = system_time();
    load_records($ctx);
    assign_rows($ctx);
    return $ctx;
}

# コマンドを呼び、標準出力をそのまま返す。失敗したら、「<$what> に失敗した」に
# コマンドの標準エラーの最後の行を添えて die する。コマンドの標準エラーは、そのままは出さない
sub command {
    my ($what, @cmd) = @_;
    my $errf = File::Temp->new;
    open(my $saved, '>&', \*STDERR) or die "標準エラーを控えられなかった($!)\n";
    open(STDERR, '>', $errf->filename) or die "$cmd[0] の標準エラーの置き場所を開けなかった($!)\n";
    my $ph;
    my $started = open($ph, '-|', @cmd);
    my $why = $!;
    my $out;
    if ($started) {
        binmode $ph;
        local $/;
        $out = <$ph>;
        close $ph;
    }
    my $rc = $?;
    open(STDERR, '>&', $saved) or die "標準エラーを戻せなかった($!)\n";
    die "$cmd[0] を起動できなかった($why)\n" unless $started;
    if ($rc) {
        my $last = '';
        if (open my $ef, '<', $errf->filename) {
            while (my $l = <$ef>) { $last = $l if $l =~ /\S/ }
            close $ef;
        }
        $last =~ s/\s+/ /g;
        $last =~ s/\A | \z//g;
        die "$what に失敗した" . (length $last ? "($last)" : '') . "\n";
    }
    return $out // '';
}

# gh を読むだけに呼ぶ。通信の失敗のときは、read-retry.pl が待ってから読み直す
sub gh {
    my (@args) = @_;
    my @what = grep { !/\A-/ } @args;
    splice @what, 3 if @what > 3;
    return command("gh @what", $^X, File::Basename::dirname(__FILE__) . '/read-retry.pl', 'gh', @args);
}

sub git {
    my ($what, @args) = @_;
    return command($what, 'git', @args);
}

sub read_config {
    my ($f) = @_;
    open(my $fh, '<:raw', $f) or die "データのファイル $f を読めなかった($!)\n";
    local $/;
    my $s = <$fh>;
    close $fh;
    my $d = eval { $JSON->decode($s // '') };
    die "データのファイル $f を JSON として読めなかった\n" unless ref $d eq 'HASH';
    return $d;
}

# 本文の行頭に Closes #N か Refs: #N がある、main に向けた、マージ済みかマージせずに閉じた PR を集める。
# Closes の PR のうちマージ済みで最も遅くマージされたものの時刻を、終了の時刻とする。
# gh の呼び出しは、usage.sh の draft が集計の対象かを確かめる呼び出しと同じ形にする
sub collect_prs {
    my ($ctx) = @_;
    my $n = $ctx->{n};
    my $out = gh('pr', 'list', '--state', 'all', '--base', 'main', '--limit', '100000',
        '--json', 'number,state,body,headRefName,mergedAt,mergeCommit', '--jq', PR_BODY_JQ);
    my $list = eval { $JSON->decode($out) };
    die "gh pr list の出力を JSON として読めなかった\n" unless ref $list eq 'ARRAY';
    # ほかの Issue のブランチと終了の時刻を決めるために、PR の一覧の全部を残す
    $ctx->{pr_list} = $list;
    my (@prs, $last);
    for my $p (sort { $a->{number} <=> $b->{number} } grep { ref $_ eq 'HASH' && defined $_->{number} } @$list) {
        my $st = $p->{state} // '';
        next unless $st eq 'MERGED' || $st eq 'CLOSED';
        my $body = defined $p->{body} && !ref $p->{body} ? $p->{body} : '';
        my $closes = $body =~ /^Closes #$n(?![0-9])/m ? 1 : 0;
        next unless $closes || $body =~ /^Refs: #$n(?![0-9])/m;
        my $pr = { number => $p->{number} + 0, state => $st, closes => $closes, branch => $p->{headRefName} };
        if ($st eq 'MERGED') {
            $pr->{merged_ts} = iso_epoch($p->{mergedAt});
            die "PR #$pr->{number} のマージの時刻を読めなかった\n" unless defined $pr->{merged_ts};
            $last = $pr if $closes && (!$last || $pr->{merged_ts} > $last->{merged_ts});
        }
        push @prs, $pr;
    }
    die "Issue #$n を閉じる PR(本文の行頭に Closes #$n があるマージ済みの PR)が無い\n" unless $last;
    $ctx->{prs} = \@prs;
    $ctx->{end_ts} = $last->{merged_ts};
    return 1;
}

# 仕組みが main に入った時刻(データのファイルを足した main のコミットの時刻)。そのコミットが無ければ undef
sub system_time {
    my $out = git('仕組みが main に入ったコミットを探すこと', 'log', 'origin/main', '--first-parent', '--diff-filter=A',
        '--format=%cI', '-1', '--', ':/' . CONFIG_PATH);
    $out =~ s/\s+\z//;
    return undef unless length $out;
    my $t = iso_epoch($out);
    die "仕組みが main に入ったコミットの時刻を読めなかった\n" unless defined $t;
    return $t;
}

# extract/<記録の鍵>.jsonl の行を記録の鍵ごとに、marks.jsonl と extract/desktop.jsonl の行を1つの並びに読む。
# 読めない行は飛ばす。裏で動かした仕事が終わった時刻の行(job_end)は、会話が動いていた区間の端にならないので、
# ほかの行と分けて、記録の鍵と仕事の識別子ごとに、最初の時刻だけを $ctx->{job_ends} に置く。
# 外の作業フォルダの行(gate)と、どちらの作業フォルダで作業したかの行(place)も、会話が動いた時点ではないので、
# 分けて $ctx->{gates} と $ctx->{places} に置く。
# $ctx->{gate_from} は、外の作業フォルダを開く直前に、会話の作業フォルダが取り出していたブランチである
sub load_records {
    my ($ctx) = @_;
    my $dir = "$ctx->{state}/extract";
    my (%rec, %job_ends, %gates, %gate_from, %places);
    if (opendir(my $dh, $dir)) {
        my @keys = sort map { /\A([A-Za-z0-9_.-]+)\.jsonl\z/ && $1 ne 'desktop' ? $1 : () } readdir $dh;
        closedir $dh;
        for my $key (@keys) {
            my (@rows, $branch, $last);
            for my $r (@{ read_jsonl("$dir/$key.jsonl") }) {
                my $k = $r->{k} // '';
                if ($k eq 'gate') {
                    my ($name, $at, $t) = (@$r{qw(name at)}, row_ts($r));
                    next unless defined $t;
                    my $id = defined $name && !ref $name && is_num($at) ? "$at $name" : undef;
                    push @{ $gates{$key} }, { ts => $t, name => $name, id => $id };
                    # 開いたあとに別の作業フォルダへ移った会話では、直前の行のブランチが、開いた作業フォルダのものでない
                    $gate_from{$id}{$branch} = 1 if defined $id && defined $branch && defined $last && $last < $at;
                    next;
                }
                if ($k eq 'place') {
                    push @{ $places{$key} }, { ts => row_ts($r), at => $r->{at} } if defined row_ts($r) && defined $r->{at} && !ref $r->{at};
                    next;
                }
                if ($k ne 'job_end') {
                    push @rows, $r;
                    $branch = $r->{name} if $k eq 'branch' && defined $r->{name} && !ref $r->{name};
                    $last = row_ts($r) // $last;
                    next;
                }
                my ($job, $t) = ($r->{job}, row_ts($r));
                next unless defined $job && !ref $job && defined $t;
                $job_ends{$key}{$job} = $t if !defined $job_ends{$key}{$job} || $t < $job_ends{$key}{$job};
            }
            $rec{$key} = \@rows;
        }
    }
    relabel_host_resumes($_) for values %rec;
    $ctx->{rec} = \%rec;
    $ctx->{job_ends} = \%job_ends;
    @$ctx{qw(gates gate_from places)} = (\%gates, \%gate_from, \%places);
    $ctx->{marks} = read_jsonl("$ctx->{state}/marks.jsonl");
    $ctx->{desktop} = read_jsonl("$dir/desktop.jsonl");
    # 道具の呼び出しの識別子ごとの、道具の実行時間(ミリ秒)。同じ識別子が2行あれば後の行を使う。
    # あわせて、読める行が1つ以上あるファイルのセッションの ID ごとに、ファイルを最後に書いた時刻を置く
    my (%dur, %dur_s);
    my $ddir = "$ctx->{state}/durations";
    if (opendir(my $dh, $ddir)) {
        for my $f (sort grep { /\.tsv\z/ } readdir $dh) {
            open(my $fh, '<:raw', "$ddir/$f") or next;
            my $lines = 0;
            while (my $l = <$fh>) {
                next unless $l =~ /\A([A-Za-z0-9_-]{1,128})\t([0-9]+(?:\.[0-9]+)?)\r?\n?\z/;
                $dur{$1} = $2 + 0;
                $lines++;
            }
            $dur_s{ substr($f, 0, -4) } = (stat $fh)[9] // 0 if $lines;
            close $fh;
        }
        closedir $dh;
    }
    $ctx->{durations} = \%dur;
    $ctx->{dur_sessions} = \%dur_s;
    return 1;
}

sub read_jsonl {
    my ($f) = @_;
    my @rows;
    open(my $fh, '<:raw', $f) or return \@rows;
    while (my $l = <$fh>) {
        my $d = eval { $JSON->decode($l) };
        push @rows, $d if ref $d eq 'HASH';
    }
    close $fh;
    return \@rows;
}

# 使う量の上限が戻ったあとに、デスクトップアプリが会話を再開させた行を、turn の from が limit の行に書き換える。
# デスクトップアプリか Claude Code が自分で入れた行は、extract.pl が、turn の from が host の行として残す。
# デスクトップアプリは、同じ種類の行を、上限のあとの再開のほかに、worktree の場所を知らせる文にも使う。
# そのため、上限の印のあとで、まだ応答が無いうちに来た行だけを、上限のあとの再開とみなす。
# 上限の印と再開の行の間に、裏で動かした仕事の知らせの行が来ることがあるので、応答の行だけで見分けをやめる。
# 上限のあとの再開とみなさなかった host の行は、from を host のまま残し、idle_label がその前の時間を除く。
# 抜き出し済みの記録の行も、読むたびにこの見分け方で扱うので、手元の記録のファイルは書き換えない
sub relabel_host_resumes {
    my ($rows) = @_;
    my $after_limit;
    for my $r (timed_rows($rows)) {
        my $k = $r->{k} // '';
        if ($k eq 'limit') {
            $after_limit = 1;
        } elsif ($k eq 'msg') {
            undef $after_limit;
        } elsif ($k eq 'turn' && $after_limit && ($r->{from} // '') eq 'host') {
            $r->{from} = 'limit';
            undef $after_limit;
        }
    }
    return 1;
}

# 1行ごとに Issue を決め、Issue N に決めた行を記録の鍵ごとに $ctx->{irec} に置く。meta の行は、
# Issue N に決めた行がある記録の鍵にだけ添える。あわせて、Issue N のブランチ($ctx->{branches})、
# 開始の時刻($ctx->{start_ts})、Issue に決めた時刻のある行の数($ctx->{row_count})、
# 分けた Issue かどうか($ctx->{split})を決める
sub assign_rows {
    my ($ctx) = @_;
    my $n = $ctx->{n};
    build_segments($ctx);
    relabel_splits($ctx);
    issue_model($ctx);
    link_spawned($ctx);
    my (%irec, %in, $count, $first, $first_branch);
    for my $key (sort keys %{ $ctx->{rec} }) {
        my ($branch, @rows, @meta);
        for my $r (@{ $ctx->{rec}{$key} }) {
            my $k = $r->{k} // '';
            $branch = $r->{name} if $k eq 'branch' && defined $r->{name} && !ref $r->{name};
            if ($k eq 'meta') {
                push @meta, $r;
                next;
            }
            my $t = row_ts($r);
            next unless defined $t;
            my $i = issue_at($ctx, $key, $t, $branch, 0);
            next unless defined $i && $i == $n;
            push @rows, $r;
            $in{ Scalar::Util::refaddr($r) } = 1;
            $first = $t if !defined $first || $t < $first;
            my $by_branch = branch_issue($ctx, $key, $t, $branch);
            $first_branch = $t if defined $by_branch && $by_branch == $n && (!defined $first_branch || $t < $first_branch);
        }
        next unless @rows;
        $irec{$key} = [ @meta, @rows ];
        $count += @rows;
    }
    $ctx->{irec} = \%irec;
    $ctx->{in_n} = \%in;
    $ctx->{row_count} = $count // 0;
    # 開始の時刻は、受け持ちの出来事のうち最も早い時刻。受け持ちの出来事が無ければ、Issue のブランチで最初に動いた行の時刻
    $ctx->{start_ts} = $ctx->{starts}{$n} // $first_branch // $first;
    return 1;
}

# 会話ごとに、受け持ちの出来事を時刻の順に並べ、次の受け持ちまでを、その Issue の区切りとする。
# /request の段階の印は、次の受け持ちまでを、どの Issue にも入れない区切り(issue が undef)にする。
# 補助役の会話は、親の会話の区切りを使うので、区切りを作らない
sub build_segments {
    my ($ctx) = @_;
    my %segs;
    for my $key (keys %{ $ctx->{rec} }) {
        next if defined parent_key($key);
        my (@ev, $i);
        for my $r (@{ $ctx->{rec}{$key} }) {
            $i++;
            my $t = row_ts($r);
            next unless defined $t;
            my $n = recv_issue($r);
            push @ev, [ $t, $i, $n, $r ] if defined $n || is_request($r);
        }
        my @s;
        for my $e (sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } @ev) {
            my ($t, undef, $n, $r) = @$e;
            my $prev = @s ? $s[-1]{issue} : -1;
            if (@s && (defined $n ? defined $prev && $prev == $n : !defined $prev)) {
                push @{ $s[-1]{events} }, $r;
                next;
            }
            my $claim = ($r->{k} // '') eq 'recv' && ($r->{how} // '') eq 'claim' ? 1 : 0;
            push @s, { start => $t, issue => $n, orig => $n, events => [$r], claim => $claim };
        }
        $segs{$key} = \@s if @s;
    }
    $ctx->{segs} = \%segs;
    return 1;
}

# 分けた: Issue O の区切りのすぐあとに、O と違う Issue P の claim で始まる区切りがあり、GitHub の P の親が O で、
# P が O の子のうち最初に claim された Issue のとき、O の区切りを P の区切りにする。
# gh で親を読むのは、Issue N に関わる O の候補だけである
sub relabel_splits {
    my ($ctx) = @_;
    my $n = $ctx->{n};
    my @cand;
    for my $key (sort keys %{ $ctx->{segs} }) {
        my $s = $ctx->{segs}{$key};
        for my $i (1 .. $#$s) {
            my ($o, $p) = ($s->[ $i - 1 ]{issue}, $s->[$i]{issue});
            next unless $s->[$i]{claim} && defined $o && defined $p && $o != $p;
            push @cand, { key => $key, at => $i - 1, o => $o, p => $p, ts => $s->[$i]{start} };
        }
    }
    my %os = ($n => 1);
    $os{ $_->{o} } = 1 for grep { $_->{p} == $n } @cand;
    my %first;
    for my $c (sort { $a->{ts} <=> $b->{ts} || $a->{key} cmp $b->{key} } grep { $os{ $_->{o} } } @cand) {
        next if $first{ $c->{o} };
        my $parent = parent_of($ctx, $c->{p});
        $first{ $c->{o} } = $c if defined $parent && $parent == $c->{o};
    }
    for my $c (values %first) {
        $ctx->{segs}{ $c->{key} }[ $c->{at} ]{issue} = $c->{p};
        $ctx->{split} = 1 if $c->{p} == $n;
    }
    return 1;
}

# GitHub の Issue の親の番号。親が無ければ undef
sub parent_of {
    my ($ctx, $p) = @_;
    return $ctx->{parent}{$p} if exists $ctx->{parent}{$p};
    my $d = eval { $JSON->decode(gh('issue', 'view', $p, '--json', 'parent')) };
    die "gh issue view $p の出力を JSON として読めなかった\n" unless ref $d eq 'HASH';
    my $parent = ref $d->{parent} eq 'HASH' ? issue_no($d->{parent}{number}) : undef;
    return $ctx->{parent}{$p} = $parent;
}

# Issue ごとのブランチと、開始と終了の時刻。ブランチは、Issue の PR(本文の行頭に Closes #X か Refs: #X がある、
# マージ済みかマージせずに閉じた PR)のブランチと、Issue の区切りの受け持ちの出来事の --branch の値である
sub issue_model {
    my ($ctx) = @_;
    my (%br, %start, %end);
    for my $p (@{ $ctx->{pr_list} }) {
        next unless ref $p eq 'HASH';
        my $st = $p->{state} // '';
        next unless $st eq 'MERGED' || $st eq 'CLOSED';
        my $body = defined $p->{body} && !ref $p->{body} ? $p->{body} : '';
        my $head = defined $p->{headRefName} && !ref $p->{headRefName} ? $p->{headRefName} : '';
        my $merged = $st eq 'MERGED' ? iso_epoch($p->{mergedAt}) : undef;
        while ($body =~ /^(Closes|Refs:) #([1-9][0-9]{0,9})(?![0-9])/mg) {
            my ($how, $x) = ($1, $2 + 0);
            $br{$x}{$head} = 1 if length $head;
            $end{$x} = $merged if $how eq 'Closes' && defined $merged && (!defined $end{$x} || $merged > $end{$x});
        }
    }
    $end{ $ctx->{n} } = $ctx->{end_ts};
    for my $s (map { @$_ } values %{ $ctx->{segs} }) {
        my $x = $s->{issue};
        next unless defined $x;
        $start{$x} = $s->{start} if !defined $start{$x} || $s->{start} < $start{$x};
        for my $e (@{ $s->{events} }) {
            my $b = $e->{branch};
            $br{$x}{$b} = 1 if ($e->{k} // '') eq 'recv' && defined $b && !ref $b && length $b;
        }
    }
    my %by;
    for my $x (sort { $a <=> $b } keys %br) {
        push @{ $by{$_} }, [ $x, $start{$x} // -FAR, $end{$x} // FAR ] for sort keys %{ $br{$x} };
    }
    @$ctx{qw(by_branch starts ends)} = (\%by, \%start, \%end);
    $ctx->{branches} = $br{ $ctx->{n} } || {};
    return 1;
}

# 別に起こしたセッションの会話の記録の鍵ごとに、そのセッションを起こした親の会話の出来事
# (親の記録の鍵、時刻、そのときのブランチ)を、extract/desktop.jsonl の対応で決める。最も早い出来事を使う
sub link_spawned {
    my ($ctx) = @_;
    my %session;
    for my $d (@{ $ctx->{desktop} }) {
        my ($l, $s) = @$d{qw(local session)};
        $session{$l} = $s if defined $l && !ref $l && defined $s && !ref $s;
    }
    my %spawned;
    for my $key (sort keys %{ $ctx->{rec} }) {
        my $branch;
        for my $r (@{ $ctx->{rec}{$key} }) {
            my $k = $r->{k} // '';
            $branch = $r->{name} if $k eq 'branch' && defined $r->{name} && !ref $r->{name};
            next unless $k eq 'spawn' && defined $r->{child} && !ref $r->{child};
            my ($s, $t) = ($session{ $r->{child} }, row_ts($r));
            next unless defined $s && defined $t && $s ne $key;
            $spawned{$s} = { key => $key, ts => $t, branch => $branch } if !$spawned{$s} || $t < $spawned{$s}{ts};
        }
    }
    $ctx->{spawned} = \%spawned;
    return 1;
}

# 会話 $key の時刻 $t の行(そのときのブランチ $b)の Issue。どの Issue にも入れない行は undef。
# 次の順で決める。補助役の会話は、親の会話の区切りと、別に起こしたセッションの出来事を使う
# - /request の段階の印のあとから次の受け持ちまでの行は、Issue に入れない。ただし、/request のあとに会話が
#   ブランチを移ったか外の作業フォルダを開いたときは、受け持ちの出来事が無い Issue のブランチの行だけを、その Issue に入れる
# - 行のブランチが Issue のブランチで、行の時刻が開始の時刻から終了の時刻までにあるとき、その Issue。
#   外の作業フォルダを開いている間は、先に外の作業フォルダのブランチで見る。
#   2つ以上の Issue に当たれば、開始の時刻が最も遅い Issue
# - 行の会話が、その時刻にある Issue の区切りの中にあり、行の時刻が終了の時刻より前のとき、その Issue
# - 別に起こしたセッションの会話は、親の会話の、セッションを起こした出来事と同じ Issue
sub issue_at {
    my ($ctx, $key, $t, $b, $depth) = @_;
    my $host = parent_key($key) // $key;
    my $seg = seg_at($ctx, $host, $t);
    my $by_branch = branch_issue($ctx, $key, $t, $b);
    if ($seg && !defined $seg->{issue}) {
        return undef if !defined $by_branch || defined $ctx->{starts}{$by_branch};
        return moved_between($ctx, $host, $seg->{start}, $t) ? $by_branch : undef;
    }
    return $by_branch if defined $by_branch;
    return $t < end_of($ctx, $seg->{issue}) ? $seg->{issue} : undef if $seg;
    my $sp = $ctx->{spawned}{$host};
    return undef unless $sp && $depth < 3;
    my $i = issue_at($ctx, $sp->{key}, $sp->{ts}, $sp->{branch}, $depth + 1);
    return defined $i && $t < end_of($ctx, $i) ? $i : undef;
}

# 会話 $key が、時刻 $from のあと $t までに、ブランチを移ったか外の作業フォルダを開いたか
sub moved_between {
    my ($ctx, $key, $from, $t) = @_;
    my $moves = $ctx->{moves}{$key} ||= [
        map({ row_ts($_) // () } grep { ($_->{k} // '') eq 'branch' } @{ $ctx->{rec}{$key} || [] }),
        map({ $_->{ts} } grep { defined $_->{id} } @{ $ctx->{gates}{$key} || [] }),
    ];
    return scalar grep { $_ > $from && $_ <= $t } @$moves;
}

# 会話 $key の時刻 $t の行(そのときのブランチ $b)の、ブランチで決まる Issue。無ければ undef。
# 外の作業フォルダを開いている間は、外の作業フォルダのブランチを、会話の作業フォルダのブランチより先に見る
sub branch_issue {
    my ($ctx, $key, $t, $b) = @_;
    return undef unless defined $b;
    for my $name (grep { defined } gate_branch($ctx, $key, $t, $b), $b) {
        my $best;
        for my $c (@{ $ctx->{by_branch}{$name} || [] }) {
            next unless $c->[1] <= $t && $t <= $c->[2];
            $best = $c if !$best || $c->[1] > $best->[1];
        }
        return $best->[0] if $best;
    }
    return undef;
}

# 会話 $key の時刻 $t の行で、作業をしている外の作業フォルダのブランチ。無ければ undef。
# 会話の作業フォルダのブランチ $b が、開く直前のブランチから変わっていれば、外の作業フォルダでの作業は終わったとみなす。
# 変わっていなくても、会話の作業フォルダでの作業に戻っている間は undef にする
sub gate_branch {
    my ($ctx, $key, $t, $b) = @_;
    my ($g) = grep { $_->{ts} <= $t } reverse @{ $ctx->{gates}{$key} || [] };
    return undef unless $g && defined $g->{id} && $ctx->{gate_from}{ $g->{id} }{$b};
    # 補助役は、自分の作業の印が出るまで、親の会話と同じ作業フォルダで作業しているとみなす
    for my $k (grep { defined } $key, parent_key($key)) {
        my ($s) = grep { $_->[0] <= $t } reverse @{ $ctx->{switches}{$k} ||= work_switches($ctx, $k) };
        return $s->[1] eq 'session' ? undef : $g->{name} if $s;
    }
    return $g->{name};
}

# 会話 $key の作業の場所が移った時刻と、移った先(gate は外の作業フォルダ、session は会話の作業フォルダ)の組を、時刻の順に返す。
# 移った先で最初に書く前にも、読んで考える時間がある。そのため、移った時刻は、前の場所での最後の作業のあとに
# 会話の番が始まっていれば、その番の始まりにする
sub work_switches {
    my ($ctx, $key) = @_;
    my @gates = @{ $ctx->{gates}{$key} || [] };
    # 補助役の最初の gate の行は、起動する前から開いていたことを表す
    shift @gates if defined parent_key($key);
    my @ev = sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } (
        map({ [ row_ts($_), 0 ] } grep { ($_->{k} // '') eq 'turn' && defined row_ts($_) } @{ $ctx->{rec}{$key} || [] }),
        map({ [ $_->{ts}, 1, 'gate' ] } @gates),
        map({ [ $_->{ts}, 2, $_->{at} ] } @{ $ctx->{places}{$key} || [] }),
    );
    my (@out, $turn);
    my ($at, $seen) = ('', -FAR);
    for my $e (@ev) {
        my ($t, $kind, $to) = @$e;
        if (!$kind) {
            $turn = $t;
            next;
        }
        push @out, [ $kind == 2 && defined $turn && $turn > $seen ? $turn : $t, $to ] if $to ne $at || $kind == 1;
        ($at, $seen) = ($to, $t);
    }
    return \@out;
}

# 会話 $key の、時刻 $t を含む区切り。無ければ undef
sub seg_at {
    my ($ctx, $key, $t) = @_;
    my $found;
    for my $s (@{ $ctx->{segs}{$key} || [] }) {
        last if $s->{start} > $t;
        $found = $s;
    }
    return $found;
}

sub end_of {
    my ($ctx, $x) = @_;
    return $ctx->{ends}{$x} // FAR;
}

# 受け持ちの出来事(Issue の番号がある start の段階の印と、recv の行)の Issue の番号。受け持ちの出来事でなければ undef
sub recv_issue {
    my ($r) = @_;
    my $k = $r->{k} // '';
    return undef unless $k eq 'recv' || ($k eq 'stage' && ($r->{name} // '') eq 'start');
    return issue_no($r->{issue});
}

sub is_request {
    my ($r) = @_;
    # 手順の本文を読んだだけの印は、/request を始めたことに数えない
    return ($r->{k} // '') eq 'stage' && ($r->{name} // '') eq 'request' && !defined $r->{via} ? 1 : 0;
}

# 補助役の会話の記録の鍵(<親の記録の鍵>.agent-<id>)の、親の記録の鍵。補助役の会話でなければ undef
sub parent_key {
    my ($key) = @_;
    return $key =~ /\A(.+?)\.agent-[A-Za-z0-9_-]+\z/ ? $1 : undef;
}

sub row_ts {
    my ($r) = @_;
    my $t = $r->{ts};
    return defined $t && !ref $t && $t =~ /\A[0-9]+(?:\.[0-9]+)?\z/ ? $t + 0 : undef;
}

sub issue_no {
    my ($v) = @_;
    return defined $v && !ref $v && $v =~ /\A[1-9][0-9]{0,9}\z/ ? $v + 0 : undef;
}

# Issue N の作業時間、待ち時間、同時に動いた時間、上限で止まった回数と時間(秒)を数える。
# 会話ごとの動いていた区間を重ね、1つ以上の会話が動いていた時間を作業時間、2つ以上の会話が動いていた時間を
# 同時に動いた時間、動いている会話がすべて待ちの区間にあった時間を待ち時間とする。
# 上限で止まった区間は、すべての会話の区間を重ね、重なる区間と接する区間を1つにまとめて数える。
# 段階ごとの時間は、その時刻に動いている会話のうち、本体の会話か、本体の会話が無ければ最も早く始まった会話の段階に入れる。
# 全体の時間と、段階の名前ごとの時間を返す
sub count_times {
    my ($ctx, $lines) = @_;
    my (@ev, @limits, %main, %start);
    my $cats = ref $ctx->{cfg}{wait_categories} eq 'ARRAY' ? $ctx->{cfg}{wait_categories} : [];
    # 待ちの分類のうち、所有者を待つもの(データのファイルで owner が真の分類)の名前
    my %owner_cats = map { ($_->{name} => 1) } grep { ref $_ eq 'HASH' && $_->{owner} && defined $_->{name} } @$cats;
    for my $key (sort keys %{ $ctx->{irec} }) {
        $main{$key} = !defined parent_key($key) && !$ctx->{spawned}{$key} ? 1 : 0;
        ($start{$key}) = sort { $a <=> $b } grep { defined } map { row_ts($_) } @{ $ctx->{irec}{$key} };
        # 段階が変わる時刻で、区間を切る
        push @ev, map { [ $_->[0], 0, '', $key ] } grep { $_->[0] > -FAR } @{ $lines->{$key} || [] };
        my @all = timed_rows($ctx->{rec}{$key});
        # 知らせの元の仕事の種類。道具の結果の行の job と job_kind で決める
        my %jobs = map { ($_->{job}, $_->{job_kind} // '') }
            grep { ($_->{k} // '') eq 'result' && defined $_->{job} && !ref $_->{job} } @all;
        my $owner_waits = owner_waits(\@all, \%owner_cats, $ctx->{job_ends}{$key} || {});
        # Issue N に決めた行が続く間ごとに区間を作る。間にほかの Issue の行があれば、そこで切る
        my @run;
        for my $r (@all, undef) {
            if (defined $r && $ctx->{in_n}{ Scalar::Util::refaddr($r) }) {
                push @run, $r;
                next;
            }
            if (@run) {
                my ($spans, $lim) = run_spans($ctx, \@run, \%jobs, $owner_waits, \%owner_cats);
                push @ev, map { [ $_->[0], 1, $_->[2], $key ], [ $_->[1], -1, $_->[2], $key ] } @$spans;
                push @limits, @$lim;
            }
            @run = ();
        }
    }
    my %tot = (work_sec => 0, wait_sec => 0, concurrent_sec => 0, limit_count => 0, limit_sec => 0);
    my %by;
    # 同じ時刻の出入りをすべて済ませてから、次の時刻までの長さを足す
    my (%on, $prev);
    for my $e (sort { $a->[0] <=> $b->[0] } @ev) {
        my ($t, $d, $label, $key) = @$e;
        if (defined $prev && $t > $prev) {
            my @act = grep { $on{$_}{think} || $on{$_}{wait} } sort keys %on;
            if (@act) {
                my $len = $t - $prev;
                my ($rep) = sort { $main{$b} <=> $main{$a} || $start{$a} <=> $start{$b} || $a cmp $b } @act;
                my $stage = stage_at($lines->{$rep}, $prev) // OTHER_STAGE;
                my $think = grep { $on{$_}{think} } @act;
                for my $h (\%tot, $by{$stage} //= {}) {
                    $h->{work_sec} += $len;
                    $h->{concurrent_sec} += $len if @act >= 2;
                    $h->{wait_sec} += $len unless $think;
                }
            }
        }
        $on{$key}{$label} += $d if $d;
        $prev = $t;
    }
    my $cur;
    for my $s (sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } @limits) {
        if ($cur && $s->[0] <= $cur->[1]) {
            $cur->[1] = $s->[1] if $s->[1] > $cur->[1];
            next;
        }
        push_limit(\%tot, $cur) if $cur;
        $cur = [@$s];
    }
    push_limit(\%tot, $cur) if $cur;
    $tot{$_} = int($tot{$_} + 0.5) for keys %tot;
    return (\%tot, \%by);
}

# 1つの会話で、所有者の承認を待つコマンドが裏で動いていた区間 [始まり, 終わり] の配列。
# 始まりは、コマンドを裏で動かした道具の結果の時刻、終わりは、コマンドが終わった時刻(job_end の行)である。
# 終わった時刻が記録に無いときは、そのコマンドの知らせか、裏の仕事の知らせのほかの理由で会話が再開した時刻を終わりとする。
# 承認のあとの CI の待ちまで除かないためである。再開した行も無ければ、まだ待っているので、終わりを果ての時刻にする
sub owner_waits {
    my ($rows, $owner_cats, $job_ends) = @_;
    my (%mine, @waits);
    for my $i (0 .. $#$rows) {
        my $r = $rows->[$i];
        my ($k, $id, $job) = ($r->{k} // '', @$r{qw(id job)});
        next unless defined $id && !ref $id;
        $mine{$id} = 1 if $k eq 'tool' && defined $r->{cat} && !ref $r->{cat} && $owner_cats->{ $r->{cat} };
        next unless $k eq 'result' && $mine{$id} && defined $job && !ref $job;
        my $end = $job_ends->{$job};
        if (!defined $end) {
            my ($turn) = grep { ($_->{k} // '') eq 'turn' && (($_->{from} // '') ne 'notice' || ($_->{job} // '') eq $job) }
                @$rows[ $i + 1 .. $#$rows ];
            $end = $turn ? row_ts($turn) : FAR;
        }
        push @waits, [ row_ts($r), $end ];
    }
    return \@waits;
}

sub push_limit {
    my ($tot, $s) = @_;
    $tot->{limit_count}++;
    $tot->{limit_sec} += $s->[1] - $s->[0];
    return 1;
}

# Issue N の、turn の from が unknown の行の数
sub unknown_turns {
    my ($ctx) = @_;
    return scalar grep { ($_->{k} // '') eq 'turn' && ($_->{from} // '') eq 'unknown' } map { @$_ } values %{ $ctx->{irec} };
}

# 会話の要約の回数と、要約のあとに、その要約より前に読んだファイルを読み直した回数を、会話の記録の鍵ごとに数えて足す。
# 読み直しは、要約と次の要約の間で、ファイルごとに1回と数える
sub count_rereads {
    my ($ctx) = @_;
    my ($compacts, $rereads) = (0, 0);
    for my $key (sort keys %{ $ctx->{irec} }) {
        my (%before, %now);
        for my $r (timed_rows($ctx->{irec}{$key})) {
            my $k = $r->{k} // '';
            if ($k eq 'compact') {
                $compacts++;
                %before = (%before, %now);
                %now = ();
            } elsif ($k eq 'read' && defined $r->{f} && !ref $r->{f}) {
                $rereads++ if $before{ $r->{f} } && !$now{ $r->{f} };
                $now{ $r->{f} } = 1;
            }
        }
    }
    return ($compacts, $rereads);
}

# 時刻のある行を、時刻の順に並べる。同じ時刻の行は、記録の順のままにする
sub timed_rows {
    my ($rows) = @_;
    my $i = 0;
    my @t = map { my $t = row_ts($_); defined $t ? [ $t, $i++, $_ ] : () } @$rows;
    return map { $_->[2] } sort { $a->[0] <=> $b->[0] || $a->[1] <=> $b->[1] } @t;
}

# 1つの会話の、Issue N に決めた行が続く間の行から、動いていた区間と、上限で止まった区間を作る。
# 動いていた区間は [始まり, 終わり, think か wait] の配列で、上限で止まった区間は [始まり, 終わり] の配列である。
# 隣り合う時点の間を、考える(think)、待ち(wait)、除く(skip)に分ける。
# 上限で止まった区間の中の時間と、応答の終わりのあとで所有者の承認を待つコマンドが動いていた時間($owner_waits)は、除く
sub run_spans {
    my ($ctx, $rows, $jobs, $owner_waits, $owner_cats) = @_;
    my @t = map { row_ts($_) } @$rows;
    my $limits = limit_spans($rows, \@t);
    my %res;
    for my $i (0 .. $#$rows) {
        my $r = $rows->[$i];
        $res{ $r->{id} } = $t[$i] if ($r->{k} // '') eq 'result' && defined $r->{id} && !ref $r->{id};
    }
    # 応答の終わりのあとの区間を、次の行を始めた者で分けるために、行ごとに、あとで最初に来る turn か msg か tool の行を求める
    my @ender;
    my $next;
    for (my $i = $#$rows; $i >= 0; $i--) {
        $ender[$i] = $next;
        my $k = $rows->[$i]{k} // '';
        $next = $rows->[$i] if $k eq 'turn' || $k eq 'msg' || $k eq 'tool';
    }
    my (@spans, %open, $idle, $retry_until);
    for my $i (0 .. $#$rows - 1) {
        my $r = $rows->[$i];
        my $k = $r->{k} // '';
        if ($k eq 'msg') {
            $idle = $r->{end} ? 1 : 0;
            undef $retry_until;
        } elsif ($k eq 'turn') {
            $idle = 0;
            undef $retry_until;
        } elsif ($k eq 'tool' && defined $r->{id} && !ref $r->{id}) {
            $idle = 0;
            my $end = $res{ $r->{id} } // FAR;
            my $dur = $ctx->{durations}{ $r->{id} };
            # 権限の確認の分は、呼び出しから結果までの時間から、道具の実行時間を引いた残りで、呼び出しの直後に置く。
            # 実行時間の記録が無ければ、呼び出しから結果までの全部とする
            my $perm_end = ($r->{perm} // '') ne 'user' ? $t[$i] : defined $dur ? $end - $dur / 1000 : $end;
            $perm_end = $t[$i] if $perm_end < $t[$i];
            $open{ $r->{id} } = { %$r, perm_end => $perm_end };
        } elsif ($k eq 'result' && defined $r->{id} && !ref $r->{id}) {
            delete $open{ $r->{id} };
        } elsif ($k eq 'retry' && defined $r->{ms} && !ref $r->{ms} && $r->{ms} =~ /\A[0-9]+(?:\.[0-9]+)?\z/) {
            $retry_until = $t[$i] + $r->{ms} / 1000;
        }
        my ($from, $to) = ($t[$i], $t[ $i + 1 ]);
        next unless $to > $from;
        # 区間の中で分け方が変わる時刻: 権限の確認の終わり、再試行の終わり、上限で止まった区間の端、
        # 所有者の承認を待つコマンドが動いていた区間の端
        my %cut = ($from => 1, $to => 1);
        $cut{$_} = 1 for grep { $_ > $from && $_ < $to }
            (map { $_->{perm_end} } values %open), (defined $retry_until ? $retry_until : ()), map { @$_ } @$limits, @$owner_waits;
        my @c = sort { $a <=> $b } keys %cut;
        for my $j (0 .. $#c - 1) {
            my ($p, $q) = ($c[$j], $c[ $j + 1 ]);
            my $m = ($p + $q) / 2;
            next if grep { $_->[0] <= $m && $m < $_->[1] } @$limits;
            next if $idle && grep { $_->[0] <= $m && $m < $_->[1] } @$owner_waits;
            my $label = $idle ? idle_label($ender[$i], $jobs)
                : %open ? call_label(\%open, $m, $owner_cats)
                : defined $retry_until && $m < $retry_until ? 'wait' : 'think';
            next if $label eq 'skip';
            if (@spans && $spans[-1][1] == $p && $spans[-1][2] eq $label) {
                $spans[-1][1] = $q;
            } else {
                push @spans, [ $p, $q, $label ];
            }
        }
    }
    return (\@spans, $limits);
}

# 応答の終わりのあとの区間の分け方。次の行を始めた者が、所有者、ほかのセッションの知らせ、補助役の知らせ、
# 上限が戻ったあとの再開の知らせ、デスクトップアプリか Claude Code が自分で入れた行なら除き、それ以外なら待ちにする。
# デスクトップアプリか Claude Code が自分で入れた行の前は、AI が外の仕組みを待っていた時間ではないので除く。あとに行が無ければ除く
sub idle_label {
    my ($r, $jobs) = @_;
    return 'skip' unless $r;
    return 'wait' unless ($r->{k} // '') eq 'turn';
    my $from = $r->{from} // '';
    return 'skip' if $from eq 'owner' || $from eq 'peer' || $from eq 'limit' || $from eq 'host';
    return 'skip' if $from eq 'notice' && defined $r->{job} && !ref $r->{job} && ($jobs->{ $r->{job} } // '') eq 'agent';
    return 'wait';
}

# 道具の呼び出しの途中の分け方。所有者に尋ねる道具、所有者を待つ分類の道具、同期の補助役、権限の確認の分は除く。
# 同時に呼んだ道具のうち、1つでも考える道具があれば考える、待ちの分類に当たる道具だけなら待ちにする
sub call_label {
    my ($open, $m, $owner_cats) = @_;
    my ($think, $wait);
    for my $c (values %$open) {
        my $kind = $c->{kind} // '';
        next if $kind eq 'ask' || $kind eq 'agent' || $m < $c->{perm_end};
        if (defined $c->{cat} && !ref $c->{cat} && length $c->{cat}) {
            next if $owner_cats->{ $c->{cat} };
            $wait = 1;
        } else {
            $think = 1;
        }
    }
    return $think ? 'think' : $wait ? 'wait' : 'skip';
}

# 1つの会話の上限で止まった区間を、次の決まりで作る
# - 上限の印の区間は、印の時刻から次の行の時刻まで。印のあとに行が無ければ作らない。
#   印の直前の行が turn の from が limit の行なら、区間の始まりをその行の時刻にする
# - turn の from が limit の行の区間は、その行の直前の時点から、その行の時刻まで
sub limit_spans {
    my ($rows, $t) = @_;
    my @s;
    for my $i (0 .. $#$rows) {
        my $k = $rows->[$i]{k} // '';
        if ($k eq 'limit') {
            my $j = $i + 1;
            $j++ while $j <= $#$rows && $t->[$j] <= $t->[$i];
            next if $j > $#$rows;
            my $p = prev_point($t, $i);
            my $start = defined $p && is_limit_turn($rows->[$p]) ? $t->[$p] : $t->[$i];
            push @s, [ $start, $t->[$j] ];
        } elsif (is_limit_turn($rows->[$i])) {
            my $p = prev_point($t, $i);
            push @s, [ $t->[$p], $t->[$i] ] if defined $p;
        }
    }
    return \@s;
}

# $i の行より前で、時刻が $i の行より早い行のうち、最も後の行の番号。無ければ undef
sub prev_point {
    my ($t, $i) = @_;
    for (my $p = $i - 1; $p >= 0; $p--) {
        return $p if $t->[$p] < $t->[$i];
    }
    return undef;
}

sub is_limit_turn {
    my ($r) = @_;
    return ($r->{k} // '') eq 'turn' && ($r->{from} // '') eq 'limit' ? 1 : 0;
}

# 会話ごとに、段階が変わる時刻と段階の名前の組 [時刻, 名前] を、時刻の順に並べる。
# 本体の会話と別に起こしたセッションは、段階の印と、受け持ちの claim で段階を変える。
# 出荷の前の審査(code-review の印)か PR を作った行(pr_create)の、早いほうの時刻からあとは、どの会話でも出荷の段階のままにする。
# 審査のあとにやり直す品質チェックも、別の会話で進めた出荷の続きも、出荷の作業だからである。
# 補助役は、起動した時刻の親の会話の段階を使い、出荷が始まったあとは、ほかの会話と同じく出荷の段階にする
sub stage_lines {
    my ($ctx) = @_;
    my $irec = $ctx->{irec};
    my %lines;
    my ($ship) = sort { $a <=> $b } grep { defined } map { row_ts($_) } grep { starts_shipping($ctx, $_) } map { @$_ } values %$irec;
    for my $key (sort grep { !defined parent_key($_) } keys %$irec) {
        my @l;
        my @rows = timed_rows($irec->{$key});
        my %edited = map { ($_->{name} // '') => 1 } grep { ($_->{k} // '') eq 'skill_edit' } @rows;
        # %seen は会話で印が現れたスキル、$before は要約の区切りの時点の %seen の写し(区切りのあと所有者が話すまで持つ)
        my (%seen, $before);
        for my $r (@rows) {
            my ($k, $t) = ($r->{k} // '', row_ts($r));
            if ($k eq 'compact') {
                $before = { %seen };
            } elsif ($k eq 'turn' && ($r->{from} // '') eq 'owner') {
                undef $before;
            } elsif ($k eq 'stage') {
                my $mark = read_mark($r, \%edited, $before);
                $seen{ $r->{name} // '' } = 1;
                my $name = $mark ? stage_of_mark($ctx, $mark) : undef;
                push @l, [ $t, $name ] if defined $name;
            } elsif ($k eq 'recv' && ($r->{how} // '') eq 'claim') {
                push @l, [ $t, IMPL_STAGE ];
            }
        }
        @l = ((grep { $_->[0] < $ship } @l), [ $ship, SHIP_STAGE ]) if defined $ship;
        $lines{$key} = \@l;
    }
    for my $key (sort grep { defined parent_key($_) } keys %$irec) {
        my ($first) = sort { $a <=> $b } grep { defined } map { row_ts($_) } @{ $irec->{$key} };
        next unless defined $first;
        $lines{$key} = [ [ -FAR, stage_at($lines{ parent_key($key) }, $first) // OTHER_STAGE ], defined $ship ? [ $ship, SHIP_STAGE ] : () ];
    }
    return \%lines;
}

# 出荷が始まったことを表す行か。出荷の前の審査を始めた印と、PR を作った行が当たる
sub starts_shipping {
    my ($ctx, $r) = @_;
    my $k = $r->{k} // '';
    return $k eq 'pr_create' || ($k eq 'stage' && ($r->{name} // '') eq REVIEW_SKILL && defined stage_of_mark($ctx, $r));
}

# 段階を決めるのに使う段階の印。使わない印なら undef を返す。
# 手順の本文を読んだ印(via が read)は、同じ会話でその本文を書き換えたとき(%$edited)と、
# 要約の区切りのあと所有者が話すまでに、区切りより前に印が現れたスキルの本文を読み直したとき(%$before)は使わない
sub read_mark {
    my ($r, $edited, $before) = @_;
    my $name = $r->{name} // '';
    return undef if ($r->{via} // '') eq 'read' && ($edited->{$name} || ($before && $before->{$name}));
    return $r;
}

# 段階の印の段階の名前。stage_marks の名前と同じ名前か、* で終わる名前の頭に当たる名前を使う。
# stage_marks に段階の名前が無い(null の)名前は、その他にする。
# stage_marks に無い名前は undef にする。手元の記録に残る、前の版の stage_marks にあったスキルの印を無視するためである
sub stage_of_mark {
    my ($ctx, $r) = @_;
    my $marks = $ctx->{cfg}{stage_marks} || {};
    my $name = $r->{name} // '';
    my ($m) = exists $marks->{$name} ? $name
        : grep { /\A(.+)\*\z/ && index($name, $1) == 0 && length $name > length $1 } sort keys %$marks;
    return defined $m ? $marks->{$m} // OTHER_STAGE : undef;
}

# 段階が変わる時刻の並び $l のうち、時刻 $t 以前で最も後の段階の名前。無ければ undef
sub stage_at {
    my ($l, $t) = @_;
    return undef unless $l && @$l;
    my ($lo, $hi) = (0, $#$l);
    return undef if $l->[0][0] > $t;
    while ($lo < $hi) {
        my $mid = int(($lo + $hi + 1) / 2);
        if ($l->[$mid][0] <= $t) {
            $lo = $mid;
        } else {
            $hi = $mid - 1;
        }
    }
    return $l->[$lo][1];
}

# Issue N の応答のトークン数と使用料を、すべての会話をまたいで message.id で重なりを除いてから足す。
# 全体の合計($tot)と段階ごとの合計($by)に足し、モデルと役割の組ごとの行を、使用料の大きい順に返す
sub count_tokens {
    my ($ctx, $lines, $tot, $by) = @_;
    my @msgs;
    for my $key (sort keys %{ $ctx->{irec} }) {
        push @msgs, map { [ row_ts($_), $key, $_ ] } grep { ($_->{k} // '') eq 'msg' && defined row_ts($_) } @{ $ctx->{irec}{$key} };
    }
    my (%seen, %mod, %unknown, $usd);
    $tot->{tokens} = 0;
    for my $m (sort { $a->[0] <=> $b->[0] || $a->[1] cmp $b->[1] } @msgs) {
        my ($t, $key, $r) = @$m;
        my $id = $r->{id};
        if (defined $id && !ref $id) {
            next if $seen{$id}++;
        }
        my %c = map { ($_ => num($r->{$_})) } qw(in cw5 cw1h cr out ws);
        my $model = $r->{model};
        $model = meta_of($ctx, $key)->{model} unless defined $model && !ref $model && length $model;
        $model = UNKNOWN_MODEL unless defined $model && !ref $model && length $model;
        my $u = row_usd($ctx, $model, $r, \%c);
        my $row = $mod{$model}{ role_of($ctx, $key) } //= { in => 0, cw => 0, cr => 0, out => 0, usd => 0 };
        $row->{in} += $c{in};
        $row->{cw} += $c{cw5} + $c{cw1h};
        $row->{cr} += $c{cr};
        $row->{out} += $c{out};
        if (defined $u) {
            $row->{usd} += $u;
            $usd += $u;
        } else {
            $row->{unknown} = 1;
            $unknown{$model} = 1;
        }
        my $n = $c{in} + $c{cw5} + $c{cw1h} + $c{cr} + $c{out};
        my $stage = $by->{ stage_at($lines->{$key}, $t) // OTHER_STAGE } //= {};
        $stage->{tokens} += $n;
        $stage->{usd} += $u // 0;
        $tot->{tokens} += $n;
    }
    $tot->{usd} = usd_round($usd // 0);
    $tot->{usd_unknown_models} = [ sort keys %unknown ];
    my @rows;
    for my $model (keys %mod) {
        for my $role (keys %{ $mod{$model} }) {
            my $x = $mod{$model}{$role};
            push @rows, { model => $model, role => $role, (map { ($_ => $x->{$_}) } qw(in cw cr out)),
                usd => $x->{unknown} ? undef : $x->{usd} };
        }
    }
    @rows = sort { ($b->{usd} // -1) <=> ($a->{usd} // -1) || $a->{model} cmp $b->{model} || $a->{role} cmp $b->{role} } @rows;
    $_->{usd} = usd_round($_->{usd}) for grep { defined $_->{usd} } @rows;
    return \@rows;
}

# 1つの応答の使用料(米ドル)。価格がデータのファイルに無いモデルは undef。
# fast の行は fast の価格、入力・書き込み・読み込みの合計が long_input の over_tokens を超える行は long_input の価格を使い、
# us の行は geo_us_multiplier を掛け、Web 検索の分を足す
sub row_usd {
    my ($ctx, $model, $r, $c) = @_;
    my $prices = $ctx->{cfg}{prices} || {};
    my $p = price_of($prices->{models}, $model);
    return undef unless $p;
    if ($r->{fast}) {
        $p = $p->{fast};
    } elsif (ref $p->{long_input} eq 'HASH' && is_num($p->{long_input}{over_tokens})
        && $c->{in} + $c->{cw5} + $c->{cw1h} + $c->{cr} > $p->{long_input}{over_tokens}) {
        $p = $p->{long_input};
    }
    return undef unless ref $p eq 'HASH';
    my $u = 0;
    for my $f (qw(in cw5 cw1h cr out)) {
        return undef unless is_num($p->{$f});
        $u += $c->{$f} * $p->{$f} / 1e6;
    }
    if ($r->{us}) {
        return undef unless is_num($prices->{geo_us_multiplier});
        $u *= $prices->{geo_us_multiplier};
    }
    if ($c->{ws}) {
        return undef unless is_num($prices->{web_search_per_1000});
        $u += $c->{ws} * $prices->{web_search_per_1000} / 1000;
    }
    return $u;
}

# モデルの ID の価格。ID と同じ名前か、ID の末尾の -<8桁の日付> を除いた名前の価格を使う。無ければ undef
sub price_of {
    my ($models, $id) = @_;
    return undef unless ref $models eq 'HASH';
    return $models->{$id} if ref $models->{$id} eq 'HASH';
    return $id =~ /\A(.+)-[0-9]{8}\z/ && ref $models->{$1} eq 'HASH' ? $models->{$1} : undef;
}

# 会話の役割の名前。補助役は、roles の agent_types、agent_type の値の順で決める
sub role_of {
    my ($ctx, $key) = @_;
    return $ctx->{role}{$key} //= do {
        my $roles = $ctx->{cfg}{roles} || {};
        my $type = meta_of($ctx, $key)->{agent_type};
        $type = undef if ref $type;
        !defined parent_key($key) ? ($ctx->{spawned}{$key} ? ROLE_SPAWNED : ROLE_MAIN)
            : defined $type && defined $roles->{agent_types}{$type} ? $roles->{agent_types}{$type}
            : $type // ROLE_SUB;
    };
}

# 会話の meta の行。無ければ空の HASH
sub meta_of {
    my ($ctx, $key) = @_;
    my ($m) = grep { ($_->{k} // '') eq 'meta' } @{ $ctx->{irec}{$key} || [] };
    return $m || {};
}

# 段階ごとの行を、段階の並びで作る。並びに無い段階の名前の時間とトークン数は、その他に入れる
sub stage_rows {
    my ($by) = @_;
    my @names = (@{ +STAGES }, OTHER_STAGE);
    my %row = map { ($_ => { work_sec => 0, wait_sec => 0, concurrent_sec => 0, tokens => 0, usd => 0 }) } @names;
    for my $name (sort keys %$by) {
        my $dst = $row{$name} || $row{ OTHER_STAGE() };
        $dst->{$_} += $by->{$name}{$_} // 0 for keys %$dst;
    }
    return [ map {
        my $x = $row{$_};
        { name => $_, (map { ($_ => int($x->{$_} + 0.5)) } qw(work_sec wait_sec concurrent_sec tokens)), usd => usd_round($x->{usd}) }
    } @names ];
}

sub usd_round {
    my ($u) = @_;
    return 0 + sprintf('%.6f', $u);
}

sub num {
    my ($v) = @_;
    return is_num($v) ? $v + 0 : 0;
}

sub is_num {
    my ($v) = @_;
    return defined $v && !ref $v && $v =~ /\A[0-9]+(?:\.[0-9]+)?\z/ ? 1 : 0;
}

# 印と、PR のコミットと検査の結果と、Issue の分割から、往復と手戻りの行を数える。
# marks.jsonl に残る前の版の種類の印は、same-failure でないので数えない
sub count_rework {
    my ($ctx) = @_;
    my %w = (
        same_failure => scalar(grep { ($_->{kind} // '') eq 'same-failure' && mark_in_issue($ctx, $_) } @{ $ctx->{marks} }),
        ci_fix => 0, size_check_stops => 0,
        split => $ctx->{split} ? JSON::PP::true : JSON::PP::false,
    );
    count_pr_rework($ctx, \%w);
    return \%w;
}

# 印が Issue N のものか。印に Issue の番号があればその番号で、無ければ、印の会話と時刻とブランチから行と同じ決まりで決める
sub mark_in_issue {
    my ($ctx, $m) = @_;
    my $t = row_ts($m);
    return 0 unless defined $t;
    my $i = issue_no($m->{issue});
    return $i == $ctx->{n} ? 1 : 0 if defined $i;
    my $s = defined $m->{session} && !ref $m->{session} ? $m->{session} : '';
    my $b = defined $m->{branch} && !ref $m->{branch} ? $m->{branch} : undef;
    my $x = issue_at($ctx, $s, $t, $b, 0);
    return defined $x && $x == $ctx->{n} ? 1 : 0;
}

# Issue の PR のコミットと検査の結果から、CI の失敗のあとの直しと、200行の検査で PR が止まった回数を数える。
# CI の失敗のあとの直しは、検査が失敗したあとに、コードを直すコミットがあったときだけ1回とする。
# 直すまでに検査が続けて失敗しても、直した1回につき1回とする
sub count_pr_rework {
    my ($ctx, $w) = @_;
    my $ex = $ctx->{cfg}{ci_exclude_checks};
    my %skip = map { ($_ => 1) } SIZE_CHECK, grep { defined && !ref } @{ ref $ex eq 'ARRAY' ? $ex : [] };
    my %runs;
    for my $pr (@{ $ctx->{prs} }) {
        my ($size_before, $ci_failed) = (0, 0);
        for my $c (@{ pr_commits($pr->{number}) }) {
            if ($ci_failed && !$c->{merge}) {
                $w->{ci_fix}++;
                $ci_failed = 0;
            }
            my $r = $runs{ $c->{sha} } //= check_runs($c->{sha});
            $ci_failed = 1 if grep { $_->{failed} && !$skip{ $_->{name} } } @$r;
            # 200行の検査は、同じ PR の直前のコミットで失敗していなかったときだけ、止まった1回とする
            my $size = grep { $_->{failed} && $_->{name} eq SIZE_CHECK } @$r;
            $w->{size_check_stops}++ if $size && !$size_before;
            $size_before = $size;
        }
    }
    return 1;
}

# PR のコミットを古い順に読み、コミットごとの ID と、ほかのブランチを取り込むコミットかを返す。
# main を取り込むコミットは、親のコミットを2つ以上持つ。題名は取り込み方で変わるので、見分けるのに使わない
sub pr_commits {
    my ($n) = @_;
    my @r;
    for my $p (api_pages("repos/{owner}/{repo}/pulls/$n/commits?per_page=100", "PR #$n のコミット")) {
        die "PR #$n のコミットの形が違った\n" unless ref $p eq 'ARRAY';
        for my $c (@$p) {
            die "PR #$n のコミットの形が違った\n" unless ref $c eq 'HASH' && ref $c->{parents} eq 'ARRAY';
            my $sha = $c->{sha};
            die "PR #$n のコミットの ID を読めなかった\n" unless defined $sha && !ref $sha && $sha =~ /\A[0-9a-f]{7,64}\z/;
            push @r, { sha => $sha, merge => @{ $c->{parents} } > 1 ? 1 : 0 };
        }
    }
    return \@r;
}

# gh api でページに分かれた応答を読み、ページごとの中身を返す。$what は、読めなかったときの文に書く名前である
sub api_pages {
    my ($path, $what) = @_;
    my $out = gh('api', '--paginate', $path);
    # --paginate の出力は、ページごとの JSON が区切らずに続く
    my $json = JSON::PP->new->utf8;
    my @pages = eval { $json->incr_parse($out) };
    die "$what を JSON として読めなかった\n" if $@;
    my $rest = $json->incr_text;
    die "$what を JSON として読めなかった\n" if defined $rest && $rest =~ /\S/;
    return @pages;
}

# コミットの検査の結果を読み、検査ごとの名前と失敗したかを返す。取り消された検査は失敗としない
sub check_runs {
    my ($sha) = @_;
    my @r;
    for my $p (api_pages("repos/{owner}/{repo}/commits/$sha/check-runs?per_page=100", "コミット $sha の検査の結果")) {
        die "コミット $sha の検査の結果の形が違った\n" unless ref $p eq 'HASH' && ref $p->{check_runs} eq 'ARRAY';
        for my $c (@{ $p->{check_runs} }) {
            next unless ref $c eq 'HASH' && defined $c->{name} && !ref $c->{name};
            my $k = $c->{conclusion};
            push @r, { name => $c->{name}, failed => defined $k && !ref $k && FAILED_RUN->{$k} ? 1 : 0 };
        }
    }
    return \@r;
}

# 往復と手戻りの行のうち、数えられない行の値を null にし、null にした行の名前を返す。
# あわせて、会話の記録の一部を読めなかったかを返す。
# 仕組みが main に入る前に受け持った Issue か、印の残らない本体の会話がある Issue か、読めない会話がある Issue では、
# 印から数える same_failure を数えられない
sub uncountable_rows {
    my ($ctx, $w) = @_;
    my $sys = $ctx->{system_ts};
    # 注記に使うので、はじめの2つのときのどちらに当たるかを置いておく
    $ctx->{before_system} = !defined $sys || $ctx->{start_ts} < $sys ? 1 : 0;
    $ctx->{unmarked} = unmarked($ctx);
    my $partial = partial_records($ctx);
    my @names = $ctx->{before_system} || $ctx->{unmarked} || $partial ? ('same_failure') : ();
    $w->{$_} = undef for @names;
    return (\@names, $partial);
}

# Issue に決めた本体の会話に、道具を使ったのに、durations/ にその会話のセッションの ID の行が1つも無い会話があるか
sub unmarked {
    my ($ctx) = @_;
    for my $key (sort keys %{ $ctx->{irec} }) {
        next if defined parent_key($key) || $ctx->{spawned}{$key} || $ctx->{dur_sessions}{$key};
        return 1 if grep { ($_->{k} // '') eq 'tool' } @{ $ctx->{irec}{$key} };
    }
    return 0;
}

# 会話の記録の一部を読めなかったか。次の4つの条件のどれかに当たれば真
# - 道具の実行時間の記録か印に出てくるセッションの、会話の記録が無い
# - 会話の記録に、読めずに飛ばした行がある
# - 補助役の起動があるのに、その補助役の会話の記録が無い
# - 別に起こしたセッションの出来事があるのに、その会話を結び付けられない
sub partial_records {
    my ($ctx) = @_;
    my ($rec, $irec) = @$ctx{qw(rec irec)};
    # durations/ のファイルは、Issue の開始の時刻より後に書かれたものだけを見る
    for my $s (sort keys %{ $ctx->{dur_sessions} }) {
        return 1 if !$rec->{$s} && $ctx->{dur_sessions}{$s} >= $ctx->{start_ts};
    }
    for my $m (@{ $ctx->{marks} }) {
        my $s = $m->{session};
        return 1 if defined $s && !ref $s && $s ne '' && !$rec->{$s} && mark_in_issue($ctx, $m);
    }
    for my $key (sort keys %$irec) {
        my ($pos) = @{ read_jsonl("$ctx->{state}/extract/$key.pos") };
        return 1 if $pos && is_num($pos->{skipped}) && $pos->{skipped} > 0;
        # 結果の無い呼び出しと、失敗した呼び出しは見ない
        my %res = map { ($_->{id} => $_) } grep { ($_->{k} // '') eq 'result' && defined $_->{id} && !ref $_->{id} } @{ $rec->{$key} };
        my $root = parent_key($key) // $key;
        for my $t (grep { ($_->{k} // '') eq 'tool' && ($_->{kind} // '') eq 'agent' } @{ $irec->{$key} }) {
            my $r = defined $t->{id} && !ref $t->{id} ? $res{ $t->{id} } : undef;
            next if !$r || $r->{err};
            my $job = $r->{job};
            return 1 unless defined $job && !ref $job && $rec->{"$root.agent-$job"};
        }
    }
    return unlinked_spawn($ctx);
}

# Issue に決めた行に、別に起こしたセッションの出来事があり、その会話を結び付けられないものがあるか。
# extract/desktop.jsonl で、記録のあるセッションに結び付けば結び付いたとする。結び付かない出来事は、時刻の順に、
# 出来事のあとに始まり、Issue のブランチで動いた、まだ結び付けていない本体の会話の記録に、始まりの早い順に結び付ける
sub unlinked_spawn {
    my ($ctx) = @_;
    my ($rec, $irec) = @$ctx{qw(rec irec)};
    my %session;
    for my $d (@{ $ctx->{desktop} }) {
        my ($l, $s) = @$d{qw(local session)};
        $session{$l} = $s if defined $l && !ref $l && defined $s && !ref $s;
    }
    my %mapped = map { ($_ => 1) } values %session;
    my (@spawns, %first);
    for my $key (sort keys %$irec) {
        for my $r (timed_rows($irec->{$key})) {
            next unless ($r->{k} // '') eq 'spawn' && defined $r->{child} && !ref $r->{child};
            my $s = $session{ $r->{child} };
            next if defined $s && $rec->{$s} && @{ $rec->{$s} };
            push @spawns, [ row_ts($r), $key ];
        }
        next if defined parent_key($key) || $mapped{$key};
        next unless grep { ($_->{k} // '') eq 'branch' && defined $_->{name} && !ref $_->{name} && $ctx->{branches}{ $_->{name} } } @{ $irec->{$key} };
        my ($f) = timed_rows($rec->{$key});
        $first{$key} = row_ts($f);
    }
    my @cand = sort { $first{$a} <=> $first{$b} || $a cmp $b } keys %first;
    for my $sp (sort { $a->[0] <=> $b->[0] || $a->[1] cmp $b->[1] } @spawns) {
        my ($i) = grep { defined $cand[$_] && $cand[$_] ne $sp->[1] && $first{ $cand[$_] } >= $sp->[0] } 0 .. $#cand;
        return 1 unless defined $i;
        $cand[$i] = undef;
    }
    return 0;
}

# --list のファイル(github.pl list-read の出力の形)を読み、一覧の行の配列を返す。--list が無ければ空の配列を返す
sub read_list {
    my ($f) = @_;
    return [] unless defined $f;
    open(my $fh, '<:raw', $f) or die "一覧の行のファイル $f を読めなかった($!)\n";
    local $/;
    my $s = <$fh>;
    close $fh;
    my $rows = eval { $JSON->decode($s // '') };
    die "一覧の行のファイル $f が、行の JSON の配列でない\n" unless ref $rows eq 'ARRAY';
    for my $r (@$rows) {
        die "一覧の行のファイル $f に、番号と終了日を持たない行がある\n"
            unless ref $r eq 'HASH' && defined $r->{issue} && !ref $r->{issue} && $r->{issue} =~ /\A[1-9][0-9]*\z/
            && defined $r->{end_date} && !ref $r->{end_date} && $r->{end_date} =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;
        for my $k (qw(work_sec tokens usd)) {
            my $v = $r->{$k};
            die "一覧の行のファイル $f の Issue $r->{issue} の行の $k が数でない\n"
                if defined $v && (ref $v || !Scalar::Util::looks_like_number($v) || $v < 0);
        }
    }
    return $rows;
}

# 一覧の行のうち、この Issue より前に終わった行と比べた compare.json の中身を作る。
# 前に終わった行は、終了日がこの Issue より前の行と、終了日が同じで番号がこの Issue より小さい行である
sub compare {
    my ($r, $list) = @_;
    my ($n, $end) = ($r->{issue}, $r->{end_date});
    my @past = grep { $_->{end_date} lt $end || ($_->{end_date} eq $end && $_->{issue} < $n) } @$list;
    my $t = $r->{totals};
    my @values = (
        [ 'AIの作業時間', 'work_sec', $t->{work_sec}, \&hm ],
        [ 'トークン数',   'tokens',   $t->{tokens},   sub { commas(int($_[0] + 0.5)) } ],
        [ '使用料',       'usd',      $t->{usd},      \&usd_text ],
    );
    my $none = ja('数えられない');
    return {
        past_rows => scalar @past,
        values    => [ map {
            my ($name, $key, $value, $fmt) = @$_;
            my @v = sort { $a <=> $b } map { $_->{$key} + 0 } grep { defined $_->{$key} } @past;
            my $median = !@v ? undef : @v % 2 ? $v[$#v / 2] : ($v[@v / 2 - 1] + $v[@v / 2]) / 2;
            +{  name        => ja($name),
                value       => $value,
                value_text  => defined $value ? $fmt->($value) : $none,
                median      => $median,
                median_text => defined $median ? $fmt->($median) : undef,
                ratio       => defined $value && defined $median && $median != 0 ? 0 + sprintf('%.4f', $value / $median) : undef,
                rows        => scalar @v }
        } @values ],
    };
}

# Issue N の、turn の from が unknown の行の、raw の値ごとの回数。raw が無い行は空の値として数える
sub unknown_raws {
    my ($ctx) = @_;
    my %c;
    $c{ $_->{raw} // '' }++
        for grep { ($_->{k} // '') eq 'turn' && ($_->{from} // '') eq 'unknown' } map { @$_ } values %{ $ctx->{irec} };
    return \%c;
}

# 集計のコメントの本文(見出し「## AIの作業の集計」から「### 注記」まで)を作り、文字の列で返す。
# github.pl は、この形のとおりの本文だけを受けるので、形を変えるときは github.pl の検査も直す。注記のうち、仕組みが入る前に受け持ったときと、印の残らない会話があったときは、$ctx の印で決める
sub report_md {
    my ($r, $ctx) = @_;
    my $t = $r->{totals};
    my @unknown = @{ $t->{usd_unknown_models} || [] };
    my $sum_usd = usd_text($t->{usd}) . (@unknown ? ja('(価格が分からないモデルを除く)') : '');
    my $sep = ja('、');
    my @out = (
        ja('## AIの作業の集計'), '',
        table([ ja('開始日'), ja('終了日'), 'PR' ],
            [ $r->{start_date} // '', $r->{end_date} // '', join($sep, map {"#$_"} sort { $a <=> $b } @{ $r->{prs} }) ]),
        '', ja('### 全体の合計'), '',
        table([ ja('項目'), ja('値') ],
            [ ja('AIの作業時間'), hm($t->{work_sec}) ],
            [ ja('トークン数'), commas($t->{tokens}) ],
            [ ja('使用料'), $sum_usd ],
            [ ja('使う量の上限で止まった回数'), $t->{limit_count} // 0 ],
            [ ja('使う量の上限で止まっていた時間'), hm($t->{limit_sec}) ],
            [ ja('会話の要約の回数'), $t->{compacts} // 0 ],
            [ ja('要約のあとに同じ資料を読み直した回数'), $t->{rereads} // 0 ]),
        '', ja('### 段階ごと'), '',
        table([ map { ja($_) } qw(段階 AIの作業時間 そのうち待ち時間 審査役などが同時に動いた時間 トークン数 使用料) ],
            (map { [ $_->{name}, hm($_->{work_sec}), hm($_->{wait_sec}), hm($_->{concurrent_sec}), commas($_->{tokens}), usd_text($_->{usd}) ] }
                @{ $r->{stages} }),
            [ ja('合計'), hm($t->{work_sec}), hm($t->{wait_sec}), hm($t->{concurrent_sec}), commas($t->{tokens}), $sum_usd ]),
        '', ja('### モデルごと'), '',
        table([ map { ja($_) } qw(モデル 役割 入力 キャッシュの書き込み キャッシュの読み込み 出力 使用料) ],
            map { [ $_->{model}, $_->{role}, (map { commas($_) } @$_{qw(in cw cr out)}),
                    defined $_->{usd} ? usd_text($_->{usd}) : ja('価格が分からない') ] } @{ $r->{models} }),
        '', ja('### 往復と手戻り'), '',
        table([ ja('項目'), ja('回数') ], rework_md($r)),
        '', ja('### 価格'), '',
        ja('使用料は、') . ($r->{prices}{source} // '') . ja(' の公表価格で換算した。価格を確かめた日は ')
            . ($r->{prices}{checked_on} // '') . ja(' である。'),
    );
    my @notes;
    push @notes, ja('この Issue は、仕組みが入る前に着手した。「数えられない」と書いた項目は、数えるための印を作業の途中で残す'
            . '仕組みが、着手のときにまだ無かった項目である。') if $ctx->{before_system};
    push @notes, ja('会話の記録の一部を読めなかった。Claude は、この Issue の作業の一部を、仕組みが入る前の設定で始めた会話で行った。'
            . '「数えられない」と書いた項目は、その会話では、数えるための印が残らなかった項目である。') if $ctx->{unmarked};
    push @notes, ja('会話の記録の一部を読めなかった。仕組みは、この集計を、読めた分だけで数えた。そのため、作業時間とトークン数と'
            . '使用料は、実際より少ないことがある。往復と手戻りの表の「数えられない」の項目は、読めなかった会話から数える項目である。')
        if $r->{partial_records};
    push @notes, join($sep, @unknown) . ja('の公表価格が分からないため、仕組みは、このモデルの使用料を数えていない。'
            . '全体の合計と段階ごとの表の使用料は、このモデルの分を除いた額である。') if @unknown;
    push @notes, ja('会話が再開したきっかけのうち、仕組みが種類を見分けられなかったものが ') . $r->{unknown_turns}
        . ja('回あった。仕組みは、見分けられなかったきっかけの前の時間を、外の仕組みを待っていた時間として、作業時間と待ち時間に'
            . '数えた。そのため、作業時間と待ち時間は、実際より長いことがある。') if $r->{unknown_turns};
    push @out, '', ja('### 注記'), '', map {"- $_"} @notes if @notes;
    return join("\n", @out) . "\n";
}

# 往復と手戻りの表の行
sub rework_md {
    my ($r) = @_;
    my $w = $r->{rework};
    my $count = sub { return $_[0] };
    my @lines = (
        [ 'PR を出したあと、CI の自動チェックが失敗し、コードを直した',   'ci_fix',           $count ],
        [ '同じ失敗を3回続けて直せず、AI が作業を止めて所有者に報告した', 'same_failure',     $count ],
        [ '実装の途中で、Issue を分けた',                                 'split',            sub { ja($_[0] ? '有' : '無し') } ],
        [ '200行の検査で PR が止まった',                                  'size_check_stops', $count ],
    );
    return map {
        my ($label, $key, $fmt) = @$_;
        [ ja($label), defined $w->{$key} ? $fmt->($w->{$key}) : ja('数えられない') ];
    } @lines;
}

# Markdown の表の行。見出しの行と、区切りの行と、値の行を返す
sub table {
    my ($head, @rows) = @_;
    return ('| ' . join(' | ', @$head) . ' |', '|' . join('|', map {'---'} @$head) . '|', map { '| ' . join(' | ', @$_) . ' |' } @rows);
}

# 時間(秒)を、四捨五入した分で「<時>時間<分>分」か「<分>分」と書く
sub hm {
    my ($sec) = @_;
    my $m = int(($sec // 0) / 60 + 0.5);
    return $m >= 60 ? int($m / 60) . ja('時間') . ($m % 60) . ja('分') : $m . ja('分');
}

# 数を、整数に四捨五入して3桁ごとに「,」で区切って書く
sub commas {
    my ($n) = @_;
    my $s = sprintf('%.0f', $n // 0);
    1 while $s =~ s/\A(-?[0-9]+)([0-9]{3})/$1,$2/;
    return $s;
}

# 使用料(米ドル)を、小数2桁に四捨五入して「$」に続けて書く
sub usd_text {
    my ($u) = @_;
    # github.pl の fmt_usd と同じ四捨五入にして、一覧の行と1セントも食い違わないようにする
    my $c = int(($u // 0) * 100 + 0.5 + 1e-6);
    return '$' . commas(int($c / 100)) . sprintf('.%02d', $c % 100);
}

sub ja {
    my ($s) = @_;
    return Encode::decode('UTF-8', $s);
}

# ISO 8601 の時刻(Z か +09:00 の形の時差を持つもの)を UNIX 秒にする。読めなければ undef
sub iso_epoch {
    my ($s) = @_;
    return undef unless defined $s && !ref $s
        && $s =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?(Z|([+-])(\d\d):?(\d\d))\z/;
    my @f = ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10);
    my $t = eval { Time::Local::timegm(@f[5, 4, 3, 2], $f[1] - 1, $f[0]) };
    return undef unless defined $t;
    $t -= ($f[7] eq '+' ? 1 : -1) * ($f[8] * 3600 + $f[9] * 60) if $f[6] ne 'Z';
    return $t;
}

# UNIX 秒を、所有者の PC の時間帯の日付「年-月-日」にする
sub local_date {
    my ($t) = @_;
    return undef unless defined $t;
    return POSIX::strftime('%Y-%m-%d', localtime(int $t));
}

# 一時ファイルに書いてから名前を替えて置き換える。ディレクトリが無ければ作る
sub write_file {
    my ($f, $content) = @_;
    (my $dir = $f) =~ s{/[^/]*\z}{};
    eval { File::Path::mkpath($dir) } unless -d $dir;
    my $tmp = "$f.tmp.$$";
    open(my $fh, '>:raw', $tmp) or die "$tmp に書けなかった($!)\n";
    my $ok = print $fh $content;
    $ok = close($fh) && $ok;
    if (!$ok || !rename($tmp, $f)) {
        my $why = $!;
        unlink $tmp;
        die "$f に書けなかった($why)\n";
    }
    return 1;
}
