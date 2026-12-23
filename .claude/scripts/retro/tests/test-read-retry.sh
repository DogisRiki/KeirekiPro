#!/bin/bash
# =====================================================================
# read-retry.pl(GitHub からの読み取りを、通信の失敗のときに読み直す部品)のテスト
#
# 実行: bash .claude/scripts/retro/tests/test-read-retry.sh
# 偽の gh を一時フォルダに作り、その一時フォルダを PATH の先頭に置く。
# 偽の gh は、flaky のファイルに書いた回数だけ、通信の失敗を返す。本物の GitHub は読まない。
# 前提: bash・perl(JSON::PP)。
# =====================================================================
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
RETRY="$(cd "$HERE/.." && pwd)/read-retry.pl"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT

mkdir -p "$TMP_ROOT/bin"
# 本物の gh と同じく、失敗する前に途中までの応答を標準出力に出すことがある形にする
cat >"$TMP_ROOT/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_GH_DIR/calls.log"
if [ -f "$FAKE_GH_DIR/flaky" ]; then
    IFS=$'\t' read -r left msg <"$FAKE_GH_DIR/flaky"
    if [ "$left" -gt 0 ]; then
        printf '%s\t%s\n' "$((left - 1))" "$msg" >"$FAKE_GH_DIR/flaky"
        printf '[{"partial":'
        printf '%s\n' "$msg" >&2
        exit 1
    fi
fi
[ "$*" = "issue view 5 --json number" ] || exit 2
printf '{"number":5}\n'
GH
chmod +x "$TMP_ROOT/bin/gh"
PATH="$TMP_ROOT/bin:$PATH"
export PATH
# 読み直す前に待つ秒数を 0 にする(既定の秒数は「待つ秒数」で確かめる)
KP_TEST_READ_WAIT=0
export KP_TEST_READ_WAIT

pass=0
failn=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
ng() { failn=$((failn + 1)); printf 'NG   %s\n' "$1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1 (want [$3] got [$2])"; fi; }

# 偽の gh の記録のフォルダを作り、FAKE_GH_DIR にする: newgh <名前>
newgh() {
    FAKE_GH_DIR="$TMP_ROOT/gh-$1"
    mkdir -p "$FAKE_GH_DIR"
    export FAKE_GH_DIR
}
# 偽の gh の、次の <回数> 回の呼び出しを、標準エラーに <文> を出す失敗にする: flaky <回数> <文>
flaky() { printf '%s\t%s\n' "$1" "$2" >"$FAKE_GH_DIR/flaky"; }
ncalls() { if [ -f "$FAKE_GH_DIR/calls.log" ]; then wc -l <"$FAKE_GH_DIR/calls.log" | tr -d ' '; else printf 0; fi; }
# コマンドを read-retry.pl で動かし、標準出力を $OUT、標準エラーを $ERR、終了コードを $RC に置く
run() {
    perl "$RETRY" "$@" >"$TMP_ROOT/out" 2>"$TMP_ROOT/err"
    RC=$?
    OUT=$(cat "$TMP_ROOT/out")
    ERR=$(cat "$TMP_ROOT/err")
}
WSARECV='error connecting: read tcp 192.0.2.1:50000->192.0.2.2:443: wsarecv: A connection attempt failed'

echo "== 通信の失敗"
newgh first
run gh issue view 5 --json number
check "1回で読めたら、応答をそのまま出して 0 で終わり、読み直さない" "$RC/$OUT/$ERR/$(ncalls)" '0/{"number":5}//1'
for n in 1 2 3; do
    newgh "flaky$n"
    flaky "$n" "$WSARECV"
    run gh issue view 5 --json number
    check "通信の失敗が${n}回続いたあとに読めたら、読めた応答だけを出して 0 で終わる" "$RC/$OUT/$ERR/$(ncalls)" "0/{\"number\":5}//$((n + 1))"
done
newgh flaky4
flaky 4 "$WSARECV"
run gh issue view 5 --json number
check "通信の失敗が4回続くと、応答を出さず、gh の標準エラーを出して、gh の終了コードで終わる" "$RC/$OUT/$ERR/$(ncalls)" "1//$WSARECV/4"

echo "== 読み直す失敗と、読み直さない失敗"
i=0
while IFS= read -r msg; do
    i=$((i + 1))
    newgh "net$i"
    flaky 1 "$msg"
    run gh issue view 5 --json number
    check "読み直す: $msg" "$RC/$(ncalls)" "0/2"
done <<'EOF'
error connecting to api.github.com
Post "https://api.github.com/graphql": dial tcp: lookup api.github.com: no such host
Post "https://api.github.com/graphql": net/http: TLS handshake timeout
Get "https://api.github.com/repos/o/r": EOF
Post "https://api.github.com/graphql": context deadline exceeded (Client.Timeout exceeded while awaiting headers)
stream error: stream ID 1; CANCEL; received from peer
gh: Bad Gateway (HTTP 502)
HTTP 503: Service Unavailable (https://api.github.com/graphql)
non-200 OK status code: 504 Gateway Timeout body: ""
GraphQL: Something went wrong while executing your query. Please include `ABCD:1234` when reporting this issue.
fatal: unable to access 'https://github.com/o/r.git/': Could not resolve host: github.com
fatal: unable to access 'https://github.com/o/r.git/': Failed to connect to github.com port 443 after 21055 ms: Could not connect to server
fatal: unable to access 'https://github.com/o/r.git/': Recv failure: Connection was reset
fatal: unable to access 'https://github.com/o/r.git/': The requested URL returned error: 503
EOF
i=0
while IFS= read -r msg; do
    i=$((i + 1))
    newgh "other$i"
    flaky 1 "$msg"
    run gh issue view 5 --json number
    check "読み直さない: $msg" "$RC/$OUT/$ERR/$(ncalls)" "1//$msg/1"
done <<'EOF'
GraphQL: Could not resolve to an issue or pull request with the number of 502. (repository.issue)
gh: Not Found (HTTP 404)
gh: Bad credentials (HTTP 401)
gh: Resource not accessible by personal access token (HTTP 403)
To get started with GitHub CLI, please run:  gh auth login
fatal: couldn't find remote ref main
fatal: Authentication failed for 'https://github.com/o/r.git/'
EOF

echo "== 待つ秒数"
# sleep を、秒数を控えるだけのものに替えて main を呼び、控えた秒数を標準エラーの最後の行に出す
waits() {
    perl -e '
        my @s;
        BEGIN { *CORE::GLOBAL::sleep = sub { push @s, $_[0]; return $_[0] } }
        my $f = shift @ARGV;
        do $f;
        die $@ if $@;
        main(@ARGV);
        print STDERR join(",", @s), "\n";
    ' "$RETRY" gh issue view 5 --json number 2>&1 >/dev/null | tail -n 1
}
newgh wait
flaky 9 "$WSARECV"
check "読み直す前に、5秒、10秒、20秒と待つ" "$(unset KP_TEST_READ_WAIT; waits)/$(ncalls)" "5,10,20/4"
newgh wait-bad
flaky 9 "$WSARECV"
check "テストのための上書きが数でなければ、既定の秒数を待つ" "$(KP_TEST_READ_WAIT=x waits)/$(ncalls)" "5,10,20/4"

echo "== コマンドの動かし方"
run
check "コマンドが無いと、使い方を出して 64 で終わる" "$RC/$OUT/$(printf '%s\n' "$ERR" | grep -c '^usage: ')" "64//1"
run "$TMP_ROOT/no-such-command"
check "起動できないコマンドは、理由を出して 127 で終わる" "$RC/$OUT/$(printf '%s\n' "$ERR" | grep -c 'を起動できなかった')" "127//1"
run perl -e 'print STDERR "why\n"; exit 3'
check "コマンドの終了コードと標準エラーをそのまま返す" "$RC/$OUT/$ERR" "3//why"
run perl -e 'binmode STDOUT; print "\xe3\x81\x82\r\n\xff|" . join("|", @ARGV)' 'a b' '"q"' '' '\n'
check "引数と、標準出力のバイトを変えない" "$RC/$(perl -e 'open my $f, "<:raw", $ARGV[0] or die; local $/; print unpack("H*", <$f>)' "$TMP_ROOT/out")" \
    "0/e381820d0aff7c6120627c2271227c7c5c6e"

echo
echo "$pass ok, $failn NG"
[ "$failn" -eq 0 ]
