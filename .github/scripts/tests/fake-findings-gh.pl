#!/usr/bin/env perl
# =====================================================================
# 脆弱性の審査のテストが使う、偽の gh
#
# 非公開のリポジトリ(o/f)の Issue、ラベル、状態のファイルと、公開のリポジトリ(o/r)の PR、コメント、検査を、
# $FAKE_DIR/store.json に持ち、gh と同じ引数で読み書きする。
#
# 使い方: perl fake-findings-gh.pl <gh の引数…>
#   環境変数 FAKE_ACTOR に、非公開のリポジトリに書く人の名前を入れる。空なら keirekipro-ci にする。
#   知らない問い合わせは、終了コード1で失敗する。呼び出しは $FAKE_DIR/gh.log に「<トークン> <引数>」の形で1行ずつ残す。
#   $FAKE_DIR/fail に正規表現を書くと、「<メソッド> <パス>」がそれに合う呼び出しが失敗する。
#
# テストが状態を変えるための使い方: perl fake-findings-gh.pl store <perl の文>
#   $s に状態のハッシュが入る。文の中で、次の関数を使える。
#   act(<番号>, <操作>, <人>, …) : close(理由) reopen label(名前) unlabel(名前) comment(本文) edit(本文)
#                                  uncomment(コメントの順番) editcomment(コメントの順番、本文) のどれかを行う
#   pushed(<PR>, <人>, <種類>, <base64 の中身>) : 状態のファイルを、人が push で書き換えたことにする
#   issue(<番号>)                : Issue のハッシュを返す
#   age(<秒>)                    : すべての時刻を、秒の分だけ昔にする
#   show(<値>)                   : 値を出す
# 人は、login が keirekipro-ci か、[bot] で終わる名前なら Bot、そのほかは User として記録する。
# =====================================================================
use strict;
use warnings;
use JSON::PP ();
use MIME::Base64 qw(decode_base64 encode_base64);
use POSIX qw(strftime);
use Time::Local qw(timegm);

my $dir  = $ENV{FAKE_DIR} // die "FAKE_DIR がありません\n";
my $file = "$dir/store.json";
my $J    = JSON::PP->new->utf8->canonical;
our $s = { tick => 0, issues => [], labels => [], files => {}, activity => [], comments => [], prs => {}, checks => {}, next_comment => 900 };

sub slurp { open my $in, '<:raw', $_[0] or return undef; local $/; return scalar <$in> }
my $saved = slurp($file);
$s = $J->decode($saved) if defined $saved && length $saved;

sub save {
    open my $out, '>:raw', $file or die "store を書けません\n";
    print {$out} $J->encode($s);
    close $out;
}

sub stamp { return strftime('%Y-%m-%dT%H:%M:%SZ', gmtime $_[0]) }
sub tick {
    $s->{tick} = $s->{tick} + 1 > time ? $s->{tick} + 1 : time;
    return stamp($s->{tick});
}
sub actor {
    my ($name) = @_;
    return { login => $name, __typename => $name eq 'keirekipro-ci' || $name =~ /\[bot\]\z/ ? 'Bot' : 'User' };
}
sub issue { my ($n) = @_; my ($i) = grep { $_->{number} == $n } @{ $s->{issues} }; return $i }

sub act {
    my ($n, $what, $who, $arg, $text) = @_;
    my $i = issue($n) or die "Issue $n がありません\n";
    my $at = tick();
    my $event = sub { push @{ $i->{timelineItems}{nodes} }, { __typename => $_[0], createdAt => $at, actor => actor($who), @_[ 1 .. $#_ ] } };
    if ($what eq 'close') { @$i{qw(state stateReason)} = ('CLOSED', $arg); $event->('ClosedEvent', stateReason => $arg) }
    elsif ($what eq 'reopen') { @$i{qw(state stateReason)} = ('OPEN', 'REOPENED'); $event->('ReopenedEvent') }
    elsif ($what eq 'label') { push @{ $i->{labels}{nodes} }, { name => $arg }; $event->('LabeledEvent', label => { name => $arg }) }
    elsif ($what eq 'unlabel') {
        $i->{labels}{nodes} = [ grep { $_->{name} ne $arg } @{ $i->{labels}{nodes} } ];
        $event->('UnlabeledEvent', label => { name => $arg });
    }
    elsif ($what eq 'comment') { push @{ $i->{comments}{nodes} }, { body => $arg, createdAt => $at, lastEditedAt => undef } }
    elsif ($what eq 'uncomment') { splice @{ $i->{comments}{nodes} }, $arg, 1; $event->('CommentDeletedEvent') }
    elsif ($what eq 'editcomment') { @{ $i->{comments}{nodes}[$arg] }{qw(body lastEditedAt)} = ($text, $at) }
    elsif ($what eq 'edit') { @$i{qw(body lastEditedAt editor)} = ($arg, $at, actor($who)) }
    else { die "操作の名前が違います: $what\n" }
}

sub pushed {
    my ($pr, $who, $type, $content) = @_;
    my $commit = sprintf '%040x', 0xc000 + ++$s->{puts};
    $s->{files}{$pr} = { content => $content, sha => "sha$s->{puts}", commit => $commit } if defined $content;
    unshift @{ $s->{activity} }, { after => $commit, activity_type => $type, actor => { login => $who } };
}
# テストが直に置いた状態のファイルは、CI が始めに書いたものとして扱う。$s->{unseen} に入れたコミットは、push の記録に出さない
sub commit_of { my ($pr) = @_; my $f = $s->{files}{$pr}; return !$f ? $s->{removed}{$pr} : $f->{commit} // sprintf '%040d', $pr }

sub age {
    my ($seconds) = @_;
    my $walk;
    $walk = sub {
        my ($v) = @_;
        if (ref $v eq 'HASH') {
            for my $k (keys %$v) {
                if (ref $v->{$k}) { $walk->($v->{$k}) }
                elsif (($v->{$k} // '') =~ /\A(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)Z\z/) { $v->{$k} = stamp(timegm($6, $5, $4, $3, $2 - 1, $1) - $seconds) }
            }
        }
        elsif (ref $v eq 'ARRAY') { $walk->($_) for @$v }
    };
    $walk->($s);
    $s->{tick} -= $seconds;
}

sub show { my ($v) = @_; $v //= ''; utf8::encode($v) if utf8::is_utf8($v); print "$v\n" }

sub find_prs {
    my ($query) = @_;
    my %want = map { my ($k, $v) = split /=/, $_, 2; $v =~ s/%([0-9A-F]{2})/chr hex $1/gie; ($k, $v) } split /&/, $query;
    my $state = $want{state} // 'open';
    return [
        grep {
            my $label = ($_->{head}{repo}{owner}{login} // 'o') . ':' . ($_->{head}{ref} // '');
            ($state eq 'all' || $_->{state} eq $state) && (!defined $want{head} || $want{head} eq $label)
                && (!defined $want{base} || $want{base} eq ($_->{base}{ref} // 'main'))
        } map { $s->{prs}{$_} } sort keys %{ $s->{prs} }
    ];
}

if (($ARGV[0] // '') eq 'store') {
    no strict 'vars';
    eval "use utf8; no strict 'vars'; $ARGV[1]; 1" or die $@;
    save();
    exit 0;
}

open my $log, '>>', "$dir/gh.log" or die;
print {$log} join(' ', $ENV{GH_TOKEN} // '', @ARGV), "\n";
close $log;

if ("@ARGV[0, 1]" eq 'repo view') { print "o/r\n"; exit 0 }
if ("@ARGV[0, 1]" eq 'pr view') { my $pr = $s->{prs}{ $ARGV[2] } or exit 1; print "$pr->{head}{sha}\n"; exit 0 }
if ("@ARGV[0, 1]" eq 'workflow run') {
    exit 1 if defined slurp("$dir/fail") && "RUN $ARGV[2]" =~ slurp("$dir/fail");
    exit 0;
}
shift @ARGV eq 'api' or exit 1;
my ($method, $path, $input, $jq, %field);
while (@ARGV) {
    my $a = shift @ARGV;
    if ($a eq '--method' || $a eq '-X') { $method = shift @ARGV }
    elsif ($a eq '--jq') { $jq = shift @ARGV }
    elsif ($a eq '--input') { my $from = shift @ARGV; $input = $J->decode($from eq "-" ? do { local $/; <STDIN> } : slurp($from)) }
    elsif ($a eq '-f' || $a eq '-F') { my ($k, $v) = split /=/, shift @ARGV, 2; utf8::decode($v); $field{$k} = $v }
    elsif ($a eq '--paginate') { }
    elsif (!defined $path) { $path = $a }
    else { exit 1 }
}
$input //= \%field;
$method //= %field ? 'POST' : 'GET';
my $query = $path =~ s/\?(.*)// ? $1 : '';
$path =~ s/%2F/\//gi;
$path =~ s/\{owner\}\/\{repo\}/o\/r/;

# 本物の gh と同じに、--jq があれば、返す JSON にその式を当てる。式が error で終われば、0 でない終了コードで終わる
sub answer {
    if (defined $jq) { save(); open my $to, '|-', 'jq', '-r', $jq or exit 1; print {$to} $J->encode($_[0]); close $to; exit($? ? 1 : 0) }
    print $J->encode($_[0]); save(); exit 0;
}
sub refuse { print STDERR "gh: $_[1] (HTTP $_[0])\n"; exit 1 }
my $broken = slurp("$dir/fail");
if (defined $broken) { chomp $broken; refuse(500, 'Server Error') if "$method $path" =~ /$broken/ }

if ($path eq 'graphql') {
    exit 1 unless $field{owner} eq 'o' && $field{name} eq 'f' && $field{query} =~ /timelineItems.*COMMENT_DELETED_EVENT/s;
    # 本物の --paginate と同じく、ページごとの JSON を続けて出す
    my @all = @{ $s->{issues} };
    do { print $J->encode({ data => { repository => { issues => { nodes => [ splice @all, 0, 2 ] } } } }) } while @all;
    exit 0;
}
my $ci = $ENV{FAKE_ACTOR} // 'keirekipro-ci';
if ($path eq 'repos/o/f/commits') {
    my ($pr) = $query =~ m{\Asha=main&path=prs/(\d+)\.md&per_page=1\z} or exit 1;
    answer([ map { { sha => $_ } } grep { defined } commit_of($pr) ]);
}
if ($path eq 'repos/o/f/activity') {
    $query =~ m{\Aref=refs/heads/main&} or exit 1;
    my %known = map { $_->{after} => 1 } @{ $s->{activity} };
    my @first = map { { after => $_, activity_type => 'push', actor => { login => "$ci\[bot]" } } } grep { !$known{$_} && !$s->{unseen}{$_} } map { commit_of($_) } sort keys %{ $s->{files} };
    # 本物の --paginate と同じく、ページごとの配列を続けて出す
    print $J->encode($s->{activity});
    answer([ @first, { after => '0' x 40, activity_type => 'branch_creation', actor => { login => 'DogisRiki-bot' } } ]);
}
if ($path =~ m{\Arepos/o/f/contents/prs/(\d+)\.md\z}) {
    my $pr = $1;
    my $f = $s->{files}{$pr};
    exit 1 if $method eq 'GET' && $query ne '' && $query ne 'ref=' . (commit_of($pr) // '');
    if ($method eq 'GET') { answer({ content => $f->{content}, sha => $f->{sha} }) if $f; refuse(404, 'Not Found') }
    exit 1 unless ($input->{branch} // '') eq 'main';
    refuse(409, 'Conflict') if ($f ? $f->{sha} : '') ne ($input->{sha} // '');
    pushed($pr, "$ci\[bot]", 'push', encode_base64(decode_base64($input->{content})));
    answer({});
}
if ($path eq 'repos/o/f/labels' && $method eq 'POST') { push @{ $s->{labels} }, $input->{name}; answer({}) }
if ($path =~ m{\Arepos/o/f/labels/(.+)\z}) { answer({}) if grep { $_ eq $1 } @{ $s->{labels} }; refuse(404, 'Not Found') }
if ($path eq 'repos/o/f/issues' && $method eq 'POST') {
    my $n = @{ $s->{issues} } + 1;
    my $at = tick();
    push @{ $s->{issues} }, { number => $n, title => $input->{title}, state => 'OPEN', stateReason => undef, body => $input->{body},
        createdAt => $at, lastEditedAt => undef, editor => undef, author => actor($ci), labels => { nodes => [] },
        comments => { nodes => [] }, timelineItems => { nodes => [] } };
    act($n, 'label', $ci, $_) for @{ $input->{labels} };
    answer({ number => $n });
}
if ($path eq 'repos/o/f') { answer({}) }
if ($method eq 'GET' && $path =~ m{\Arepos/o/f/issues/(\d+)\z} && issue($1)) {
    my $i = issue($1);
    answer({ number => $i->{number}, title => $i->{title}, html_url => "https://example.test/$1", state => lc $i->{state},
        state_reason => $i->{stateReason} ? lc $i->{stateReason} : undef, labels => $i->{labels}{nodes}, body => $i->{body} });
}
if ($path =~ m{\Arepos/o/f/issues/(\d+)(?:/(comments|labels)(?:/(.+))?)?\z} && issue($1)) {
    my ($n, $kind, $name) = ($1, $2 // '', $3);
    if ($kind eq 'comments') { act($n, 'comment', $ci, $input->{body}) }
    elsif ($kind eq 'labels' && $method eq 'DELETE') {
        refuse(404, 'Not Found') unless grep { $_->{name} eq $name } @{ issue($n)->{labels}{nodes} };
        act($n, 'unlabel', $ci, $name);
    }
    elsif ($kind eq 'labels') { act($n, 'label', $ci, $_) for @{ $input->{labels} } }
    else {
        act($n, 'close', $ci, uc $input->{state_reason}) if ($input->{state} // '') eq 'closed';
        act($n, 'reopen', $ci) if ($input->{state} // '') eq 'open';
        act($n, 'edit', $ci, $input->{body}) if defined $input->{body};
        issue($n)->{title} = $input->{title} if defined $input->{title};
    }
    answer({ number => $n });
}
if ($path =~ m{\Arepos/o/f/(collaborators|assignees)\z}) {
    answer([ map { { login => $_, type => /\[bot\]\z/ ? 'Bot' : 'User' } } qw(owner-user DogisRiki-bot some[bot]) ]);
}
if ($path =~ m{\Arepos/o/r/issues/(\d+)/comments\z}) {
    answer($s->{comments}) if $method eq 'GET';
    my $at = tick();
    push @{ $s->{comments} }, { id => $s->{next_comment}++, user => { login => "$ci\[bot]", type => 'Bot' }, body => $input->{body}, created_at => $at, updated_at => $at };
    answer({});
}
if ($path =~ m{\Arepos/o/r/issues/comments/(\d+)\z}) {
    my ($c) = grep { $_->{id} == $1 } @{ $s->{comments} } or refuse(404, 'Not Found');
    if ($method eq 'DELETE') { $s->{comments} = [ grep { $_->{id} != $1 } @{ $s->{comments} } ] }
    else { @$c{qw(body updated_at)} = ($input->{body}, tick()) }
    answer({});
}
if ($path eq 'repos/o/r/pulls') { answer(find_prs($query)) }
# 本物の --paginate と同じく、ページごとの配列を続けて出す
if ($path =~ m{\Arepos/o/r/pulls/(\d+)/files\z}) {
    my @files = map { { filename => $_ } } @{ $s->{prs}{$1}{files} // [] };
    print $J->encode([ splice @files, 0, 2 ]) while @files > 2;
    answer(\@files);
}
if ($path =~ m{\Arepos/o/r/pulls/(\d+)\z}) { answer($s->{prs}{$1}) if $s->{prs}{$1}; refuse(404, 'Not Found') }
if ($path =~ m{\Arepos/o/r/commits/([0-9a-f]+)/check-runs\z}) { answer({ check_runs => $s->{checks}{$1} // [] }) }
if ($path eq 'repos/o/r/actions/runs') { answer({ workflow_runs => [ { id => 5000 } ] }) }
if ($path =~ m{\Arepos/o/r/actions/runs/\d+/rerun\z}) { answer({}) }
exit 1;
