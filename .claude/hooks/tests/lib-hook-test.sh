# shellcheck shell=bash
# =====================================================================
# .claude/hooks/tests/ のテストと .claude/scripts/ship/tests/test-wait-run.sh が共通に使う、
# フックと待機のスクリプトの呼び出しと確認
#
# 各テストは、次の2行で読み込む。パスは、テストのあるフォルダからこのファイルへの相対のパスにする。
#   # shellcheck source=.claude/hooks/tests/lib-hook-test.sh
#   . "$(dirname "$0")/lib-hook-test.sh"
# 名前が test- で始まらないので、CI はこのファイルを1本のテストとして実行しない。
# 待機のスクリプトの確認(expect_ で始まる関数)は、lib-run-test.sh の die を使う。
# 同じ名前の関数をテストの中で定義し直すと、そのテストではテストの定義が使われる。
# =====================================================================

SETTINGS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/.claude/settings.json"

# settings.json の <イベント> に登録されている <スクリプト> の matcher を、登録ごとに1行で出力する。
# matcher の無い登録は (なし) と出力し、async の登録は行の終わりに「 async」を付ける。async の登録を省くと、二重の登録に気づけない。
# <timeout> を渡すと、timeout がその秒数の登録だけを出力する。
# settings.json を読めないときと登録が無いときは、標準出力に何も出力しない
hook_matchers() { # <イベント> <スクリプトのファイル名> [<timeout>]
    perl -MJSON::PP -e '
        my ($file, $event, $script, $timeout) = @ARGV;
        open my $fh, "<:raw", $file or die "settings.json を読めない: $file\n";
        local $/;
        my $s = JSON::PP->new->utf8->decode(<$fh>);
        my $command = ($script =~ /\.pl\z/ ? "perl" : "bash") . qq{ "\${CLAUDE_PROJECT_DIR}/.claude/hooks/$script"};
        for my $group (@{ $s->{hooks}{$event} || [] }) {
            for my $h (@{ $group->{hooks} }) {
                next unless $h->{type} eq "command" && $h->{command} eq $command;
                next if defined $timeout && ($h->{timeout} // 0) != $timeout;
                print exists $group->{matcher} ? $group->{matcher} : "(なし)", $h->{async} ? " async" : "", "\n";
            }
        }
    ' -- "$SETTINGS" "$@"
}

run_stop_hook() { # <最後の返事> [<セッションの記録のパス>]
    local json
    json=$(MSG="$1" FILE="${2-$LOG}" perl -MJSON::PP -e '
        my ($m, $f) = @ENV{qw(MSG FILE)};
        utf8::decode($m);
        print JSON::PP->new->utf8->canonical->encode({
            hook_event_name => "Stop", stop_hook_active => JSON::PP::false,
            last_assistant_message => $m, transcript_path => $f,
        });
    ')
    # shellcheck disable=SC2034 # 呼び出したテストが読む
    ERR=$(printf '%s' "$json" | bash "$HOOK" 2>&1 >/dev/null)
    # shellcheck disable=SC2034 # 呼び出したテストが読む
    CODE=$?
}

# 本物の gh を呼ばないように、スタブの gh を使えないときは終了する
use_stub_gh() {
    chmod +x "$TMP_ROOT/bin/"*
    # PATH は : で区切るので、ドライブ文字の形(C:/...)ではなく mktemp が返した形で追加する
    export PATH="$TMP_ROOT/bin:$PATH"
    [ "$(command -v gh)" = "$TMP_ROOT/bin/gh" ] || {
        printf 'スタブの gh が PATH の先頭にない: %s\n' "$(command -v gh)"
        exit 1
    }
}

# 承認か検査を待つスクリプトのテストで使う。export する環境変数は、スクリプトとスタブの gh が読む
setup_wait_repo() { # <心拍のファイルの名前>
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
    TMP_ROOT=$(mktemp -d)
    trap 'rm -rf "$TMP_ROOT"' EXIT
    WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })
    REPO="$WORK/repo"
    BIN="$WORK/bin"
    FIX="$WORK/fixture"
    BEAT="$REPO/.claude/.state/ship-watch/$1"
    mkdir -p "$BIN" "$FIX"
    git init -q "$REPO"
    export FAKE_GH_DIR="$FIX" FAKE_BEAT="$BEAT" SHIP_WAIT_INTERVAL=0
    stub_sleep
}

# 待たずに秒数を sleeps.txt に、呼ばれた時刻を times.txt に残す、スタブの sleep を置く。use_stub_gh より先に呼ぶ。
# 待機のスクリプトが終了しない不具合を、かかった時間ではなく、待った回数で検出する。
# 時間で検出すると、PC の負荷が高いときに、正しく動作しているスクリプトも時間切れになるためである。
# 上限の50回は、テストの中で最も多く読み直す15回より十分に多い回数である。
# 心拍のファイルを書き換えるのは、次に読み直す前に時刻を書き直さない不具合を、expect_fresh_beats で検出するためである。
# STUB_SLEEP_WAIT に秒数があるときだけ、その秒数を実際に待つ
stub_sleep() {
    cat >"$TMP_ROOT/bin/sleep" <<'SLEEP'
#!/bin/bash
echo "$*" >>"$FAKE_GH_DIR/sleeps.txt"
[ -z "${STUB_SLEEP_WAIT:-}" ] || perl -e 'select undef, undef, undef, $ARGV[0]' "$STUB_SLEEP_WAIT"
perl -e 'print time, "\n"' >>"$FAKE_GH_DIR/times.txt"
[ ! -e "${FAKE_BEAT:-}" ] || echo stale >"$FAKE_BEAT"
if [ "$(wc -l <"$FAKE_GH_DIR/sleeps.txt")" -ge 50 ]; then
    echo "スタブの sleep: 50回待っても終了しないので、スクリプトを停止する" >&2
    kill -TERM "$PPID"
fi
SLEEP
}

# $SCRIPT を実行し、その終了コードを返す。次のどちらかのときは、理由を標準出力に書き、99 を返す。
#   - 読み直しの1回に30秒を超えてかかった。全体の時間で判定すると、読み直しの回数が多い場面だけが、負荷が高いときに失敗する
#   - SHIP_WAIT_INTERVAL と違う秒数を待った。スタブの sleep は待たないので、秒数の誤りはかかった時間に表れない
# 300秒の上限は、スクリプトが sleep を呼ばずに停止したときに、テストを終了させるためにある
run_wait_script() {
    local rc started
    rm -f "$FAKE_GH_DIR/sleeps.txt" "$FAKE_GH_DIR/times.txt"
    started=$(perl -e 'print time')
    timeout 300 bash "$SCRIPT" "$@"
    rc=$?
    perl -e '
        my ($dir, $started) = @ARGV;
        my $lines = sub { open my $fh, "<", "$dir/$_[0]" or return; chomp(my @l = <$fh>); @l };
        my @times = ($started, $lines->("times.txt"), time);
        for (1 .. $#times) {
            my $took = $times[$_] - $times[$_ - 1];
            if ($took > 30) { print "$_ 回目の読み直しに $took 秒かかった\n"; exit 1 }
        }
        my $want = $ENV{SHIP_WAIT_INTERVAL};
        for ($lines->("sleeps.txt")) {
            if (defined $want && $_ ne $want) { print "待った秒数が $_ で、SHIP_WAIT_INTERVAL の $want ではない\n"; exit 1 }
        }
    ' -- "$FAKE_GH_DIR" "$started" || return 99
    return "$rc"
}

run_script() {
    local errf="$WORK/err.txt"
    STARTED=$(date +%s)
    OUT=$(cd "$REPO" && run_wait_script "$@" 2>"$errf")
    RC=$?
    ERR=$(cat "$errf")
}

# 読み直しの間隔を指定せずに $SCRIPT を実行し、待った秒数を空白でつないで SLEEPS に入れる
run_script_default_interval() {
    unset SHIP_WAIT_INTERVAL
    run_script "$@"
    # shellcheck disable=SC2034 # 呼び出したテストが読む
    SLEEPS=$(paste -sd ' ' "$FIX/sleeps.txt")
}

expect_rc() { # <期待する終了コード> <説明>
    [ "$RC" = "$1" ] || die "$2: 終了コードが $RC で、$1 ではない。標準出力: $OUT 標準エラー: $ERR"
}

expect_out() { # <期待する標準出力>
    [ "$OUT" = "$1" ] || die "標準出力が「$OUT」で、「$1」ではない"
}

expect_beat_removed() {
    [ ! -e "$BEAT" ] || die "終了したあとに心拍のファイルが残っている"
}

# スタブの gh が呼ばれるたびに、run_script を呼んだあとの時刻が、心拍のファイルに書かれていたかを確認する。
# 開始の時刻を使い回す不具合も検出するために、run_script の前に STUB_SLEEP_WAIT を1秒より長くして呼ぶ
expect_fresh_beats() {
    local now beat waits
    now=$(date +%s)
    [ -s "$FIX/beats.txt" ] || die "スタブの gh が呼ばれていない"
    while IFS= read -r beat; do
        case "$beat" in
            '' | *[!0-9]*) die "読み直す前に、心拍のファイルに時刻を書いていない: 「$beat」" ;;
        esac
        { [ "$beat" -ge "$STARTED" ] && [ "$beat" -le "$now" ]; } ||
            die "心拍の時刻 $beat が、スクリプトの実行の開始 $STARTED から終了 $now までの間に無い"
    done <"$FIX/beats.txt"
    waits=$(wc -l <"$FIX/sleeps.txt")
    [ "$(sort -u "$FIX/beats.txt" | wc -l)" -eq $((waits + 1)) ] ||
        die "待つたびに心拍の時刻が進んでいない: $(paste -sd ' ' "$FIX/beats.txt")"
}
