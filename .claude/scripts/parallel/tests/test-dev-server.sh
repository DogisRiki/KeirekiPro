#!/bin/bash
# =====================================================================
# dev-server.sh(開発環境の backend を組み立て直して起動し直すスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-dev-server.sh
# go は偽物(PATH の先頭に置く)に差し替える。偽物の go build は、作業のフォルダの app.sh を実行ファイルとして写す。
#   app.sh に BUILD_ERROR があれば組み立てに失敗し、MIGRATE_ERROR があれば migrate に失敗し、EXIT_SOON があればすぐ終わる
# 終了コード: すべて通れば0、1つでも通らなければ1
# =====================================================================
set -u

SCRIPT="$(cd "$(dirname "$0")/../../../.." && pwd)/docker/backend/dev-server.sh"
WORK=$(mktemp -d)
SERVER_PID=
trap 'stop_server; rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"

cat >"$WORK/bin/go" <<'EOS'
#!/bin/bash
echo build >>"$FAKE_CALLS"
! grep -q BUILD_ERROR app.sh || exit 1
cp app.sh "$3" && chmod +x "$3"
EOS
chmod +x "$WORK/bin/go"
# dev-server.sh は Linux のコンテナの中で動くので、GNU の find と sha256sum を使う。
# macOS のように無い環境では、dev-server.sh の呼び方だけに応じる代わりのコマンドを置く
if ! find "$WORK" -maxdepth 0 -printf '' >/dev/null 2>&1; then
    cat >"$WORK/bin/find" <<'EOS'
#!/usr/bin/perl
use strict; use warnings; use File::Find (); use Time::HiRes ();
"@ARGV" eq q{. -type f ! -name *_test.go -printf %p %T@ %s\n} or die "find: 知らない呼び方: @ARGV\n";
File::Find::find({ no_chdir => 1, wanted => sub {
    return if !-f $_ || /_test\.go\z/;
    my @s = Time::HiRes::stat($_);
    print "$_ $s[9] $s[7]\n";
} }, ".");
EOS
    chmod +x "$WORK/bin/find"
fi
if ! command -v sha256sum >/dev/null 2>&1; then
    cat >"$WORK/bin/sha256sum" <<'EOS'
#!/usr/bin/perl
use Digest::SHA;
print Digest::SHA->new(256)->addfile(*STDIN)->hexdigest, "\n";
EOS
    chmod +x "$WORK/bin/sha256sum"
fi
PATH="$WORK/bin:$PATH"
export PATH FAKE_CALLS="$WORK/calls" DEV_SERVER_DIR="$WORK/state" DEV_SERVER_POLL_SECONDS=1

write_app() { # <版の名前> [<わざと起こす失敗>]
    cat >"$WORK/app/app.sh" <<EOS
#!/bin/bash
# ${2:-}
if [ "\${1:-}" = migrate ]; then
    echo "migrate $1" >>"\$FAKE_CALLS"
    [ "${2:-}" != MIGRATE_ERROR ]
    exit
fi
echo "start $1" >>"\$FAKE_CALLS"
[ "${2:-}" != EXIT_SOON ] || exit 1
trap 'echo "stop $1" >>"\$FAKE_CALLS"; exit 0' TERM
while :; do sleep 0.1; done
EOS
}

stop_server() {
    [ -n "$SERVER_PID" ] || return 0
    kill -TERM "$SERVER_PID" 2>/dev/null
    wait "$SERVER_PID"
    SERVER_RC=$?
    SERVER_PID=
}

start_server() {
    (cd "$WORK/app" && exec bash "$SCRIPT") >"$WORK/out" 2>&1 &
    SERVER_PID=$!
}

die() {
    printf '    %s\n    呼び出し: %s\n    出力: %s\n' "$1" "$(tr '\n' ',' <"$FAKE_CALLS")" "$(cat "$WORK/out")"
    exit 1
}

# 条件のコマンドが成功するまで、0.1秒おきに100回まで実行する。1回も成功しなければ、理由を出力して場面を失敗にする
wait_until() { # <成功しなかったときの理由> <条件のコマンド>...
    local reason="$1" i
    shift
    for i in $(seq 1 100); do
        "$@" && return 0
        sleep 0.1
    done
    die "${reason}($i 回見た)"
}

called() { grep -qxF "$1" "$FAKE_CALLS"; }
status_is() { [ "$(cat "$DEV_SERVER_DIR/status" 2>/dev/null)" = "$1" ]; }
built_twice() { [ "$(grep -c build "$FAKE_CALLS")" -ge 2 ]; }
wait_call() { wait_until "10秒待っても「$1」が起きない" called "$1"; }
wait_status() { wait_until "10秒待っても状態が $1 にならない" status_is "$1"; }

reject_call() {
    ! called "$1" || die "「$1」が起きた"
}

t_start_and_change() {
    write_app v1
    start_server
    wait_call "start v1"
    wait_status running
    write_app v2
    wait_call "start v2"
    [ "$(grep -v build "$FAKE_CALLS" | tr '\n' ',')" = "migrate v1,start v1,stop v1,migrate v2,start v2," ] \
        || die "止める、マイグレーション、起動の順でない"
    stop_server
    [ "$SERVER_RC" -eq 0 ] || die "TERM で止めたときの終了コードが $SERVER_RC"
    grep -qxF "stop v2" "$FAKE_CALLS" || die "TERM で、起動した backend を止めていない"
}

t_new_file() {
    write_app v1
    start_server
    wait_call "start v1"
    mkdir -p "$WORK/app/db/migrations"
    echo "SELECT 1;" >"$WORK/app/db/migrations/V2__x.sql"
    wait_until "増えたファイルに気づいて組み立てていない" built_twice
    [ "$(grep -c build "$FAKE_CALLS")" -eq 2 ] || die "増えたファイルに気づいたあと、2回以上組み立てた"
    sleep 1
    reject_call "stop v1"
}

t_test_code_only() {
    write_app v1
    start_server
    wait_call "start v1"
    echo x >"$WORK/app/x_test.go"
    sleep 4
    [ "$(grep -c build "$FAKE_CALLS")" -eq 1 ] || die "テストのコードだけの変更で組み立てた"
}

t_failure() { # <わざと起こす失敗>
    write_app v1
    start_server
    wait_call "start v1"
    write_app v2 "$1"
    wait_call "stop v1"
    wait_status failed
    write_app v3
    wait_call "start v3"
    wait_status running
}

t_build_error() {
    t_failure BUILD_ERROR
    reject_call "migrate v2"
    grep -q "コードを組み立てられない" "$WORK/out" || die "理由が出ていない"
}

t_migrate_error() {
    t_failure MIGRATE_ERROR
    reject_call "start v2"
    grep -q "マイグレーションを適用できない" "$WORK/out" || die "理由が出ていない"
}

t_app_exits() {
    t_failure EXIT_SOON
    grep -q "backend のプロセスが終わった" "$WORK/out" || die "理由が出ていない"
}

t_first_start_fails() {
    write_app v1 BUILD_ERROR
    start_server
    wait_status failed
    write_app v2
    wait_call "start v2"
}

FAILED=0
run_test() {
    local name="$1" fn="$2"
    rm -rf "$WORK/app" "$WORK/state"
    mkdir -p "$WORK/app"
    : >"$FAKE_CALLS"
    if (trap stop_server EXIT; "$fn"); then
        printf 'ok   %s\n' "$name"
    else
        printf 'NG   %s\n' "$name"
        FAILED=1
    fi
}

run_test "コードが変わると、今の backend を止め、マイグレーションを適用してから、新しい backend を起動する" t_start_and_change
run_test "ファイルが増えると組み立て、実行ファイルが同じなら backend を止めない" t_new_file
run_test "テストのコードだけが変わったときは、組み立てない" t_test_code_only
run_test "組み立てに失敗すると古い backend を止め、直すと起動する" t_build_error
run_test "マイグレーションに失敗すると古い backend を止め、直すと起動する" t_migrate_error
run_test "起動した backend がすぐ終わると失敗として記録し、直すと起動する" t_app_exits
run_test "初めの組み立てに失敗しても終わらず、直すと起動する" t_first_start_fails
[ "$FAILED" -eq 0 ]
