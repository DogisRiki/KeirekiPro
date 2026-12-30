# =====================================================================
# Claude が週に1回 PR を作る仕組みのプログラムが、共通に使う部品
#
# 使うプログラム: .claude/scripts/mutation/mutation-tests.pl(週1回のテスト足し)
#                 .github/scripts/ci-speed/ci-speed.pl(週1回の、遅い検査の直し)
#                 .claude/scripts/retro/retro.pl(週1回の振り返り)
# 読み込み方: BEGIN { my $lib = '<このファイルのパス>'; require $lib }   使う側のコードを読む前に、定数を決めるためである。
#   読み込むと、main パッケージに、下の定数と関数ができる。使う側は、同じ名前の関数を作らない。
# テスト: 使うプログラムのテスト(test-mutation-tests.sh と test-ci-speed.sh と test-retro.sh)
# =====================================================================
package main;
use strict;
use warnings;
use utf8;
use Cwd qw(abs_path);
use Encode qw(decode encode);
use File::Basename qw(dirname);
use File::Copy qw(copy);
use File::Temp ();
use JSON::PP ();
use POSIX qw(strftime);
use Time::Local qw(timegm);

use constant DAY => 86400;
# 記録の Issue は、ワークフローの GITHUB_TOKEN が書く。ほかの人が書いたものは信じない
use constant BOT => 'github-actions[bot]';

my $JSON = JSON::PP->new->utf8->canonical;
my $TEXT_JSON = JSON::PP->new->canonical;
my $READ_RETRY = dirname(abs_path(__FILE__)) . '/../../.claude/scripts/retro/read-retry.pl';

sub needed_env {
    my ($n) = @_;
    return length($ENV{$n} // '') ? decode('UTF-8', $ENV{$n}) : die "環境変数 $n が無い\n";
}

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
}

sub read_json {
    my ($f) = @_;
    my $d = eval { $JSON->decode(read_file($f)) };
    die "$f を JSON として読めない\n" unless ref $d eq 'HASH';
    return $d;
}

sub try_command {
    my ($dir, @cmd) = @_;
    my $pid = open(my $p, '-|') // die "コマンドを動かせない($!)\n";
    if (!$pid) {
        chdir $dir or POSIX::_exit(127);
        open(STDERR, '>&', \*STDOUT);
        no warnings 'exec';
        exec { $cmd[0] } map { encode('UTF-8', $_) } @cmd or POSIX::_exit(127);
    }
    binmode $p;
    local $/;
    my $out = <$p> // '';
    close $p;
    return ($?, decode('UTF-8', $out));
}

# コマンドを動かして標準出力を返す。失敗したら、標準エラー(空なら標準出力)の最後の行を添えて die する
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

sub git_text { return decode('UTF-8', command('git', '-c', 'core.quotePath=false', @_)) }
sub git_line { my $s = git_text(@_); $s =~ s/\r?\n\z//; return $s }

# 使い方: patch_changes(<差分のファイル>)。差分が変えるファイルごとに [パス, 消すかどうか] を返す。空の差分なら何も返さない。
# git apply --numstat は名前の変更の先のパスしか出さないので、index の写しに差分を当て、当てる前と後の木を
# 名前の変更を見分けずに比べる。差分を当てられなければ die する。
# ファイルをシンボリックリンクに替える変更(状態 T)は、元の内容が無くなるので、消すものとして返す
sub patch_changes {
    my ($patch) = @_;
    return () unless -s $patch;
    my $dir = File::Temp->newdir;
    my $index = "$dir/index";
    copy(git_line('rev-parse', '--git-path', 'index'), $index) or die "index を写せない($!)\n";
    local $ENV{GIT_INDEX_FILE} = $index;
    my $before = git_line('write-tree');
    command('git', 'apply', '--cached', '--binary', $patch);
    my @fields = split /\0/, git_text('diff', '-z', '--name-status', '--no-renames', $before, git_line('write-tree'));
    my @changes;
    while (my ($status, $path) = splice @fields, 0, 2) { push @changes, [ $path, $status =~ m{\A[DT]\z} ] }
    return @changes;
}

sub gh_read { return command($^X, $READ_RETRY, 'gh', @_) }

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

sub body_file {
    my $f = File::Temp->new(SUFFIX => '.md');
    binmode $f, ':raw';
    print {$f} encode('UTF-8', $_[0]);
    close $f;
    return $f;
}

# gh issue create と gh pr create が出す URL から番号を読む
sub created {
    my ($what, @args) = @_;
    my ($n) = decode('UTF-8', command('gh', $what, 'create', @args)) =~ m{/(?:issues|pull)/(\d+)\s*\z} or die "作った $what の番号を読めない\n";
    return $n;
}

sub bot_issues {
    my ($select, $fields) = @_;
    return sort { $a->{number} <=> $b->{number} } gh_list('repos/{owner}/{repo}/issues?state=all&creator=github-actions%5Bbot%5D&per_page=100',
        '[.[] | select(.pull_request == null and .user.login == "' . BOT . '" and (' . $select . ')) | {' . $fields . '}]');
}

sub marked {
    my ($text, $mark) = @_;
    my ($json) = ($text // '') =~ /\Q$mark\E(\{.*?\}) -->/s or return undef;
    my $d = eval { $TEXT_JSON->decode($json) };
    return ref $d eq 'HASH' ? $d : undef;
}

sub run_url { return needed_env('GITHUB_SERVER_URL') . '/' . needed_env('GITHUB_REPOSITORY') . '/actions/runs/' . needed_env('GITHUB_RUN_ID') }

# Claude の文を GitHub に書くときに、人への呼びかけ、Issue を閉じる言葉、隠れたコメントとして働かないようにする
sub plain {
    my ($s) = @_;
    $s = substr($s // '', 0, 1000);
    $s =~ s/[\s\p{Cc}]+/ /g;
    $s =~ s/([@#]|GH-|:)(?=[\w\/])/$1\x{200B}/gi;
    $s =~ s/<!/<\x{200B}!/g;
    return $s;
}

sub cell { my $s = plain(@_); $s =~ s/\|/\\|/g; return $s }

sub tail { my ($s, $n) = @_; my @l = split /\n/, $s; return join "\n", @l > $n ? @l[ -$n .. -1 ] : @l }

# 記録の Issue の番号。無ければ、$create が真のときだけ作り、偽なら undef を返す
sub record_note {
    my ($title, $about, $create) = @_;
    my ($i) = bot_issues('.title == "' . $title . '"', 'number, state');
    return $i ? $i->{number} : undef unless $create;
    if (!$i) {
        my $body = body_file($about);
        $i = { number => created('issue', '--title', $title, '--body-file', $body->filename), state => 'open' };
    }
    # 前の回が作った直後に失敗していると、開いたままで残っている
    command('gh', 'issue', 'close', $i->{number}, '--reason', 'not planned') if $i->{state} eq 'open';
    return $i->{number};
}

# 記録の Issue のコメントに隠して書いた記録。古い順に並べ、comment にコメントの番号を入れて返す
sub marked_comments {
    my ($issue, $mark) = @_;
    return () unless defined $issue;
    return map { my $r = marked($_->{body}, $mark); $r ? { %$r, comment => $_->{id} } : () }
        sort { $a->{id} <=> $b->{id} }
        gh_list("repos/{owner}/{repo}/issues/$issue/comments?per_page=100", '[.[] | select(.user.login == "' . BOT . '") | {id, body}]');
}

# $comment が undef なら新しいコメントを作り、番号ならそのコメントを書き直す。コメントの番号を返す
sub write_comment {
    my ($issue, $comment, $text) = @_;
    my $body = body_file($text);
    my @to = $comment ? ('-X', 'PATCH', "repos/{owner}/{repo}/issues/comments/$comment") : "repos/{owner}/{repo}/issues/$issue/comments";
    my ($id) = command('gh', 'api', @to, '-F', 'body=@' . $body->filename, '--jq', '.id') =~ /\A(\d+)\s*\z/
        or die "書いた記録のコメントの番号を読めない\n";
    return $id;
}

# フォークには、だれでも同じ名前のブランチを作れるので、フォークの PR を除く
sub branch_pr {
    my ($branch) = @_;
    my ($pr) = grep { !$_->{isCrossRepository} }
        @{ gh_json('pr', 'list', '--state', 'all', '--head', $branch, '--json', 'number,body,isCrossRepository') };
    return $pr;
}

# 呼ぶ前に、PR に入れる変更を index に入れておく
sub open_index_pr {
    my ($bot, $branch, $title, $message, $body, @options) = @_;
    my $text = body_file("$title\n\n$message");
    my @who = ('-c', "user.name=$bot", '-c', "user.email=$bot\@users.noreply.github.com", '-c', 'commit.gpgsign=false');
    my $commit = git_line(@who, 'commit-tree', git_line('write-tree'), '-p', 'HEAD', '-F', $text->filename);
    # GITHUB_TOKEN で作った PR では、CI が動かない
    local $ENV{GH_TOKEN} = needed_env('APP_TOKEN');
    command('git', '-c', 'core.hooksPath=/dev/null', '-c', 'credential.helper=', '-c', 'credential.helper=!gh auth git-credential',
        'push', '--quiet', 'origin', "+$commit:refs/heads/$branch");
    my $file = body_file($body);
    return created('pr', '--base', 'main', '--head', $branch, '--title', $title, '--body-file', $file->filename, @options);
}

1;
