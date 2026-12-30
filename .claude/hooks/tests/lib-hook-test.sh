# shellcheck shell=bash
# =====================================================================
# .claude/hooks/tests/ のテストが共通に使う、フックと待機のスクリプトの呼び出しと確認
#
# 各テストは、次の2行で読み込む。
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

# Stop フックの $HOOK を実行し、終了コードを CODE に、標準エラーを ERR に入れる。
# セッションの記録のパスを省くと、$LOG を渡す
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

# $TMP_ROOT/bin に置いたスタブの gh を、PATH の先頭に置く。先頭にならなければ、本物の gh を呼ばないように終了する
use_stub_gh() {
    chmod +x "$TMP_ROOT/bin/"*
    # PATH は : で区切るので、ドライブ文字の形(C:/...)ではなく mktemp が返した形で追加する
    export PATH="$TMP_ROOT/bin:$PATH"
    [ "$(command -v gh)" = "$TMP_ROOT/bin/gh" ] || {
        printf 'スタブの gh が PATH の先頭にない: %s\n' "$(command -v gh)"
        exit 1
    }
}

# 承認か検査を待つスクリプトのテストの、一時フォルダと git のリポジトリを作る。
# 設定する変数: TMP_ROOT WORK REPO BIN FIX BEAT と、スクリプトとスタブの gh が読む環境変数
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
}

# 待機のスクリプトの $SCRIPT を実行し、終了コードを RC に、標準出力を OUT に、標準エラーを ERR に入れる
run_script() { # [<引数>...]
    local errf="$WORK/err.txt"
    OUT=$(cd "$REPO" && timeout 30 bash "$SCRIPT" "$@" 2>"$errf")
    RC=$?
    ERR=$(cat "$errf")
}

# 読み直しの間隔を指定せずに $SCRIPT を実行し、待った秒数を空白でつないで SLEEPS に入れる。実際には待たない
run_script_default_interval() { # [<引数>...]
    mkdir -p "$TMP_ROOT/sleep-bin"
    cat >"$TMP_ROOT/sleep-bin/sleep" <<'SLEEP'
#!/bin/bash
echo "$1" >>"$FAKE_GH_DIR/sleeps.txt"
SLEEP
    chmod +x "$TMP_ROOT/sleep-bin/sleep"
    local PATH="$TMP_ROOT/sleep-bin:$PATH"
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

# スタブの gh が1回目に呼ばれたときに、心拍のファイルに現在の時刻が書かれていたかを確認する
expect_first_beat() {
    local now first
    now=$(date +%s)
    first=$(head -n 1 "$FIX/beats.txt")
    case "$first" in
        '' | *[!0-9]*) die "1回目に読む前に心拍のファイルに時刻が無い: 「$first」" ;;
    esac
    [ $((now - first)) -le 30 ] || die "心拍の時刻が古い: $first"
}
