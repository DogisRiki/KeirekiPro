#!/usr/bin/env perl
# =====================================================================
# read-retry.pl: GitHub から読むコマンドを動かし、通信の失敗で失敗したときだけ、待ってから読み直す部品
#
# 呼び出し方:
#   perl read-retry.pl <コマンド> [引数...]
#     コマンドを動かす。コマンドの標準エラーから通信の失敗と分かったら、5秒、10秒、20秒と待って3回まで読み直す。
#     読めたら、最後に動かしたコマンドの標準出力と標準エラーをそのまま出して 0 で終わる。
#     読めなかったら、標準出力には何も出さず、最後に動かしたコマンドの標準エラーを出し、そのコマンドの終了コードで終わる。
#
# 呼び出し元は、読むだけのコマンドにこの部品を使う。書き込むコマンドには使わない。GitHub が書き込みを受けたあとに
# 通信が切れたとき、書き込みをやり直すと、同じコメントが2つ付くためである。
#
# 会話の始めのフックが呼ぶ session-context の中(KP_USAGE_CONTEXT_BODY がある)では、読み直さない。session-context は
# 25秒で止められるので、読み直すと、読めないまま会話の始まりを遅らせるだけになるためである。
#
# ログインの失敗や、Issue が見つからない失敗は、待っても直らないので、読み直さない。
# テストだけが、KP_USAGE_TEST_READ_WAIT で、読み直す前に待つ秒数を替える。
# =====================================================================
use strict;
use warnings;
use File::Temp ();

# 読み直す前に待つ秒数。並べた数だけ読み直す
use constant WAITS => (5, 10, 20);

# 標準エラーにあれば通信の失敗とみなす文
my $NETWORK = join '|', (
    # gh(Go の通信の部品)が出す文
    'error connecting to', 'check your internet connection',
    '\b(?:dial|read|write) (?:tcp|udp)\b', '\bwsa(?:recv|send)\b', 'i/o timeout', 'TLS handshake timeout',
    'context deadline exceeded', 'Client\.Timeout', 'no such host', '\bEOF\b', 'stream error:', 'GOAWAY',
    'connection (?:reset|refused|timed out)', 'broken pipe',
    # GitHub が一時的に応答できないときの、gh と git が出す状態の番号
    '\bHTTP 50[234]\b', 'status code: 50[234]\b', 'returned error: 50[234]\b',
    # GitHub の GraphQL が、状態の番号を付けずに一時的な失敗を返すときの文
    'Something went wrong while executing your query',
    # git(curl)が出す文
    'Could not resolve host', 'Failed to connect to', 'Could(?:n\'t| not) connect to server', 'Empty reply from server',
    '(?:Recv|Send) failure', 'Operation timed out', 'Connection (?:was )?(?:reset|timed out)', 'SSL_ERROR_SYSCALL',
    'failed to receive handshake', 'unexpected disconnect', 'hung up unexpectedly', 'closed by remote host',
);

exit main(@ARGV) unless caller;

sub main {
    my (@cmd) = @_;
    if (!@cmd) {
        print STDERR "usage: perl read-retry.pl <コマンド> [引数...]\n";
        return 64;
    }
    my @waits = $ENV{KP_USAGE_CONTEXT_BODY} ? () : WAITS;
    my $test = $ENV{KP_USAGE_TEST_READ_WAIT};
    @waits = map { $test } @waits if defined $test && $test =~ /\A[0-9]+\z/;
    my ($rc, $out, $err);
    while (1) {
        ($rc, $out, $err) = run_once(@cmd);
        last if !$rc || !@waits || !is_network_failure($err);
        sleep shift @waits;
    }
    binmode STDOUT;
    binmode STDERR;
    print STDERR $err;
    return $rc if $rc;
    # 出し切れなかった応答を、呼び出し元が全部だと思って読まないように、書けなければ失敗にする
    return 0 if print(STDOUT $out) && close(STDOUT);
    print STDERR "read-retry.pl: 読んだ応答を出せなかった($!)\n";
    return 1;
}

sub is_network_failure {
    my ($err) = @_;
    return $err =~ /$NETWORK/i ? 1 : 0;
}

# コマンドを1回動かし、終了コードと標準出力と標準エラーを返す。シグナルで止まったときと、起動できなかったときも、0 でない終了コードを返す
sub run_once {
    my (@cmd) = @_;
    my $errf = File::Temp->new;
    open(my $saved, '>&', \*STDERR) or die "read-retry.pl: 標準エラーを控えられなかった($!)\n";
    open(STDERR, '>', $errf->filename) or die "read-retry.pl: 標準エラーの置き場所を開けなかった($!)\n";
    my $out = '';
    my $started = open(my $ph, '-|', @cmd);
    my $why = $!;
    if ($started) {
        binmode $ph;
        local $/;
        $out = <$ph> // '';
        close $ph;
    }
    my $st = $?;
    open(STDERR, '>&', $saved) or die "read-retry.pl: 標準エラーを戻せなかった($!)\n";
    return (127, '', "$cmd[0] を起動できなかった($why)\n") unless $started;
    open(my $ef, '<:raw', $errf->filename) or die "read-retry.pl: 標準エラーの置き場所を読めなかった($!)\n";
    my $err = do { local $/; <$ef> } // '';
    close $ef;
    return ($st >> 8 || ($st ? 1 : 0), $out, $err);
}
