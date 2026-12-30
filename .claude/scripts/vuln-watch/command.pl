# コマンドと curl を、決めた時刻で打ち切って動かすモジュール
#
# feeds.pl と inventory.pl と ranges.pl が require で読み込む。読み込む側は、どれも同じ書き方で場所を渡す。
# 場所の文字列が違うと、同じファイルが2回読み込まれ、関数の再定義の警告が標準エラーに出るためである。
#
# 呼び出し方:
#   command_run_limited($seconds, {dir => <フォルダ>, out => \$出力}, @cmd) は、コマンドを動かし、$seconds 秒で打ち切る。
#     終了コードを返す。シグナルで終わったときと、打ち切ったときと、動かせなかったときは -1 を返す。
#     dir があれば、そのフォルダでコマンドを動かす。out があれば、標準出力をそこに入れる。無ければ標準出力を捨てる。
#     標準入力と標準エラーは捨て、git と gh が認証を尋ねて止まらないようにする
#   command_curl($work_dir, \@reqs, {name, parallel, max_time, deadline}) は、curl を1回動かし、要求を並列に取る。
#     $reqs は [{url, out, headers}] で、応答の本文を $work_dir の out のファイルに書く。headers は無くてもよい。
#     name は、curl の設定ファイルと出力のファイルの名前の頭、max_time は URL ごとに打ち切る秒数、
#     parallel は並列の数で、渡さなければ curl の既定とする。
#     deadline の時刻を過ぎたら curl を止め、それまでに出た -w の行を読む。
#     {<URL> => {code}, _exit => 終了コード, _timed_out => 真偽} を返す。
#     curl を動かせなかったときと、打ち切ったときの _exit は -1 とする
# 前提: perl と curl 7.66 以上
use strict;
use warnings;
use utf8;
use File::Spec ();
use POSIX qw(WNOHANG);
use Time::HiRes ();

sub command_run_limited {
    my ($seconds, $opt, @cmd) = @_;
    my ($r, $w);
    if ($opt->{out}) {
        pipe($r, $w) or return -1;
    }
    my $pid = fork;
    if (!defined $pid) {
        close $r if $r;
        close $w if $w;
        return -1;
    }
    if (!$pid) {
        my $null = File::Spec->devnull;
        open STDIN, '<', $null;
        if ($w) {
            close $r;
            open STDOUT, '>&', $w;
        } else {
            open STDOUT, '>', $null;
        }
        open STDERR, '>', $null;
        $ENV{GIT_TERMINAL_PROMPT} = '0';
        $ENV{GH_PROMPT_DISABLED} = '1';
        POSIX::_exit(127) if defined $opt->{dir} && !chdir $opt->{dir};
        exec(@cmd) or POSIX::_exit(127);
    }
    close $w if $w;
    my $buf = '';
    my $deadline = Time::HiRes::time() + $seconds;
    while (Time::HiRes::time() < $deadline) {
        if ($r) {
            # 子が標準出力を閉じるまで読む。パイプが詰まって子が止まらないよう、終わりを待つ前に読み切る
            my $rin = '';
            vec($rin, fileno($r), 1) = 1;
            next unless select(my $rout = $rin, undef, undef, 0.1) > 0;
            my $n = sysread($r, $buf, 65536, length $buf);
            next if !defined $n && $! == POSIX::EINTR();
            if (!$n) {
                close $r;
                undef $r;
            }
            next;
        }
        if (waitpid($pid, WNOHANG) == $pid) {
            ${ $opt->{out} } = $buf if $opt->{out};
            return $? == 0 ? 0 : (($? >> 8) || -1);
        }
        select(undef, undef, undef, 0.1);
    }
    close $r if $r;
    _command_stop($pid);
    return -1;
}

sub command_curl {
    my ($work_dir, $reqs, $opt) = @_;
    my %res = (_exit => -1, _timed_out => 0);
    return \%res unless @$reqs;
    # 引数は設定ファイルで渡す(URL が数百あると、Windows のコマンドの行の長さの上限を超えるため)
    my @lines;
    for my $i (0 .. $#$reqs) {
        my $req = $reqs->[$i];
        unlink "$work_dir/$req->{out}";
        push @lines, '--next' if $i > 0;
        push @lines, "--max-time $opt->{max_time}", '-s', '--compressed', '-A KeirekiPro-vuln-watch';
        push @lines, map { '-H ' . _command_quote($_) } @{ $req->{headers} // [] };
        push @lines, '-o ' . _command_quote($req->{out}), '-w "%{url_effective} %{http_code}\n"', 'url = ' . _command_quote($req->{url});
    }
    my ($config, $out, $err) = map { "$opt->{name}-curl.$_" } qw(cfg out err);
    unlink "$work_dir/$out";
    open my $c, '>', "$work_dir/$config" or return \%res;
    print {$c} map { "$_\n" } @lines;
    close $c or return \%res;
    my @parallel = ('--parallel', defined $opt->{parallel} ? ('--parallel-max', $opt->{parallel}) : ());
    my $pid = fork;
    return \%res unless defined $pid;
    if ($pid == 0) {
        chdir $work_dir or POSIX::_exit(126);
        open STDIN, '<', File::Spec->devnull;
        open STDOUT, '>', $out or POSIX::_exit(126);
        open STDERR, '>', $err;
        exec('curl', '-s', @parallel, '-K', $config) or POSIX::_exit(127);
    }
    my $reaped = 0;
    while (!$reaped && Time::HiRes::time() < $opt->{deadline}) {
        $reaped = waitpid($pid, WNOHANG) == $pid;
        select(undef, undef, undef, 0.1) unless $reaped;
    }
    if ($reaped) {
        $res{_exit} = $? >> 8;
    } else {
        $res{_timed_out} = 1;
        _command_stop($pid);
    }
    if (open my $f, '<', "$work_dir/$out") {
        while (my $line = <$f>) {
            $line =~ s/\r?\n\z//;
            my ($url, $code) = $line =~ /\A(\S+) (\d{3})\z/ or next;
            $res{$url} = { code => $code };
        }
        close $f;
    }
    return \%res;
}

# curl の設定ファイルの値を " で囲む。URL は外の RSS から取った文字列なので、改行を \n と \r に直し、
# URL の続きが設定ファイルの次の行(別のオプションや URL)として読まれないようにする。NUL より後は、設定ファイルの行が壊れるので捨てる
sub _command_quote {
    my ($s) = @_;
    utf8::encode($s);
    $s =~ s/\0.*//s;
    $s =~ s/([\\"])/\\$1/g;
    $s =~ s/\n/\\n/g;
    $s =~ s/\r/\\r/g;
    return "\"$s\"";
}

# 子に TERM を送り、2秒待っても終わらなければ KILL で止める
sub _command_stop {
    my ($pid) = @_;
    kill 'TERM', $pid;
    for (1 .. 20) {
        return if waitpid($pid, WNOHANG) == $pid;
        select(undef, undef, undef, 0.1);
    }
    kill 'KILL', $pid;
    waitpid($pid, 0);
}

1;
