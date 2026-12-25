#!/bin/bash
# =====================================================================
# check-waiting-section-before-stop.sh(所有者を待つセッションの移動漏れを検出するフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-waiting-section-before-stop.sh
# 会話の記録の形のファイルを一時フォルダに作り、Claude Code の Stop フックの入力(JSON)を渡して、
# 終了コード(0 は通す、2 はブロックする)と標準エラーを確認する。記録の行の形は、デスクトップアプリの
# Claude Code 2.1.358 の会話の記録からコピーした。
# 登録のテストは、リポジトリの .claude/settings.json を読む(書き換えない)。
# 前提: bash・perl(JSON::PP)。ホストの Git Bash からも Linux からも実行できる。
# =====================================================================
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-waiting-section-before-stop.sh"
SETTINGS="$(cd "$(dirname "$0")/../../.." && pwd)/.claude/settings.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
LOG="$TMP_ROOT/transcript.jsonl"
FENCE='```'
ANSWER=cg-aaaa
SCREEN=cg-bbbb
OTHER=cg-cccc

pass=0
fail=0

ok() {
    pass=$((pass + 1))
    printf 'ok: %s\n' "$1"
}

ng() { # <テスト名> <理由>
    fail=$((fail + 1))
    printf 'FAIL: %s(%s)\n' "$1" "$2"
}

# 会話の記録に1行追加する。ENTRY はセッションの起動元で、SIDE が1ならサブエージェントの行にする
row() { # <種類> [<引数1>] [<引数2>]
    KIND="$1" A="${2:-}" B="${3:-}" ENTRY="${ENTRY:-claude-desktop}" SIDE="${SIDE:-0}" perl -MJSON::PP -e '
        my ($k, $x, $y) = @ENV{qw(KIND A B)};
        utf8::decode($_) for $x, $y;
        my %base = (entrypoint => $ENV{ENTRY}, isSidechain => $ENV{SIDE} ? JSON::PP::true : JSON::PP::false);
        my $user = sub { (%base, type => "user", message => { role => "user", content => $_[0] }, @_[1 .. $#_]) };
        my $use = sub { (%base, type => "assistant", message => { role => "assistant", content => [{ type => "tool_use", id => $_[0], name => $_[1], input => $_[2] }] }) };
        my $result = sub { $user->([{ type => "tool_result", tool_use_id => $_[0], content => [{ type => "text", text => $_[1] }], $_[2] ? (is_error => JSON::PP::true) : () }]) };
        my %make = (
            owner => sub { $user->($x) },
            feedback => sub { $user->("Stop hook feedback:\n$x", isMeta => JSON::PP::true) },
            summary => sub { $user->($x, isCompactSummary => JSON::PP::true) },
            create => sub { $use->("c-$y", "mcp__ccd_sidebar__create_section", { name => $x }) },
            created => sub { $result->("c-$y", JSON::PP->new->canonical->encode({ id => $y, kind => "manual", name => $x })) },
            move => sub { $use->("m-1", "mcp__ccd_sidebar__move_sessions", { session_ids => ["self"], section_id => $x }) },
            move_null => sub { $use->("m-1", "mcp__ccd_sidebar__move_sessions", { session_ids => ["self"], group_id => undef }) },
            move_other => sub { $use->("m-1", "mcp__ccd_sidebar__move_sessions", { session_ids => ["local_1"], section_id => $x }) },
            moved => sub { $result->("m-1", "done", 0) },
            move_failed => sub { $result->("m-1", "error", 1) },
            wrap_up => sub { $use->("w-1", "mcp__ccd_turn__wrap_up", { recap => "r", ask => $x, actions => [{ $y ? (action => $y) : (label => "yes") }] }) },
        );
        print JSON::PP->new->utf8->canonical->encode({ $make{$k}->() }), "\n";
    ' >>"$LOG"
}

new_log() {
    : >"$LOG"
    row owner '/start #10'
}

# セッションを、作成したセクションに移動した記録を書く
enter() { # <セクションの名前> <id>
    row create "$1" "$2"
    row created "$1" "$2"
    row move "$2"
    row moved
}

run_hook() { # <最後の返事> [<会話の記録のパス>]
    local json
    json=$(MSG="$1" FILE="${2-$LOG}" perl -MJSON::PP -e '
        my ($m, $f) = @ENV{qw(MSG FILE)};
        utf8::decode($m);
        print JSON::PP->new->utf8->canonical->encode({
            hook_event_name => "Stop", stop_hook_active => JSON::PP::false,
            last_assistant_message => $m, transcript_path => $f,
        });
    ')
    ERR=$(printf '%s' "$json" | bash "$HOOK" 2>&1 >/dev/null)
    CODE=$?
}

expect() { # <テスト名> <pass|enter|leave> <最後の返事>
    local want=2 text=
    case "$2" in
        pass) want=0 ;;
        enter) text='待つ前に移動する' ;;
        leave) text='元の一覧に移動する' ;;
    esac
    run_hook "$3"
    if [ "$CODE" != "$want" ]; then
        ng "$1" "終了コード $CODE、期待 $want: $ERR"
    elif [ "$want" = 0 ] && [ -n "$ERR" ]; then
        ng "$1" "通したのに文を出力した: $ERR"
    elif [ "$want" = 2 ] && ! grep -qF -- "$text" <<<"$ERR"; then
        ng "$1" "ブロックした理由の文が違う: $ERR"
    else
        ok "$1"
    fi
}

QUESTION='調査が完了しました。

## 質問
1. 通知を毎日送りますか。
   - 推奨: 毎日送る'
DONE='PR を作成しました。検査の結果を待っています。'

# --- セクションに入っていないとき ---
new_log
expect '質問の見出しがある返事は、移動していなければブロックする' enter "$QUESTION"
expect '「よいですか?」で終わる返事はブロックする' enter 'Issue を1件起票します。起票してよいですか?'
expect '全角の疑問符で終わる返事はブロックする' enter "$(printf 'この手順を追加してよいですか\xef\xbc\x9f')"
expect '「お待ちしています」で終わる返事はブロックする' enter '検査に成功しました。通知の質問へのご回答をお待ちしています。'
expect '「できた」と書くよう依頼する返事はブロックする' enter '保存を押してください。終わったら「できた」と書いてください。'
expect '結果をチャットに書くよう依頼する返事はブロックする' enter 'コマンドを実行し、最後に表示された数をここに書いてください。'
expect '「答えてください」で終わる返事はブロックする' enter '上の2つに答えてください。回答を Issue に追記してから実装を開始します。'
expect '「教えてください」で終わる返事はブロックする' enter '着手する Issue の番号を教えてください。'
expect '「選んでください」で終わる返事はブロックする' enter '2つの案のどちらかを選んでください。'
expect '決定を依頼する返事はブロックする' enter '通知の時刻を決めてください。'
expect 'していることだけを書いた返事は通す' pass "$DONE"
expect '途中の説明に「か。」がある返事は通す' pass '**原因**: どちらが先かは決まっていないのか。記録には残っていません。

**結果**: 修正しました。'
expect 'PR の承認の依頼は通す' pass '**お願い**: PR を開き、「Approve」で承認してください。'
expect '承認の画面の操作の依頼は通す' pass 'PR を開き、「Approve」を選んでください。'
expect '次に着手するコマンドの案内は通す' pass "Issue を起票しました。着手するときは、次のコマンドを実行してください。

$FENCE
/start #10
$FENCE"
expect 'コードブロックの中の疑問符は通す' pass "次の文を追加しました。

$FENCE
続けますか?
$FENCE"

new_log
row wrap_up 'どちらを先に修正しますか?'
expect 'wrap_up の質問を表示したときはブロックする' enter "$DONE"
new_log
row wrap_up 'アーカイブしますか?' archive
expect 'アーカイブするかの wrap_up の質問は通す' pass "$DONE"
new_log
row wrap_up 'どちらを先に修正しますか?'
row owner '1つ目'
expect '前の返答の wrap_up の質問は数えない' pass "$DONE"

new_log
row move_other "$ANSWER"
row moved
expect 'ほかのセッションの移動は、移動したことに数えない' enter "$QUESTION"

new_log
row create '回答待ち' "$ANSWER"
row created '回答待ち' "$ANSWER"
row move "$ANSWER"
row move_failed
expect '移動に失敗したときは、移動したことに数えない' enter "$QUESTION"

new_log
SIDE=1 enter '回答待ち' "$ANSWER"
expect 'サブエージェントの移動は数えない' enter "$QUESTION"

# --- セクションに入っているとき ---
new_log
enter '回答待ち' "$ANSWER"
expect '「回答待ち」に入っていれば、質問の返事を通す' pass "$QUESTION"
expect '待つことが無いのに「回答待ち」に入ったままなら、ブロックする' leave "$DONE"
expect '「回答待ち」に入ったまま作業を依頼する返事は通す' pass '次のコマンドを実行してください。'
expect '「回答待ち」に入ったまま承認を待つ返事は通す' pass 'PR の承認を待っています。'
row owner '1つ目は毎日'
expect '所有者が回答したあとも入ったままなら、ブロックする' leave "$DONE"
row move sessions
row moved
expect '元の一覧に移動したあとは、待つことが無い返事を通す' pass "$DONE"
expect '元の一覧に移動したあとの質問は、ブロックする' enter "$QUESTION"

new_log
enter '画面の確認待ち' "$SCREEN"
expect '「画面の確認待ち」に入っていれば、確認の依頼を通す' pass '画面を開き、どう表示されたかを返事してください。返事をお待ちしています。'
expect '待つことが無いのに「画面の確認待ち」に入ったままなら、ブロックする' leave "$DONE"
expect '承認されたことの報告は、待っていることに数えない' leave 'PR が承認されたので、マージしました。'
expect '画面の文言の説明は、待っていることに数えない' leave '画面の文を「もう一度入力してください。」に変更しました。'
row move_null
row moved
expect 'group_id を null にした移動も、元の一覧への移動に数える' pass "$DONE"

new_log
enter 'デザインの作業' "$OTHER"
expect '所有者が作った別のセクションに入ったままの返事は通す' pass "$DONE"
expect '別のセクションに入ったままの質問は、ブロックする' enter "$QUESTION"

# --- ブロックする回数 ---
new_log
row feedback '[waiting-section] この返事は所有者の回答か確認を待っている'
expect '同じ返答では2回目をブロックしない' pass "$QUESTION"
row summary '会話の要約'
expect '会話が要約されても、同じ返答では2回目をブロックしない' pass "$QUESTION"
row owner '続けて'
expect '次の返答では、またブロックする' enter "$QUESTION"
new_log
row feedback '[repeated-request] ほかのフックの文'
expect 'ほかのフックがブロックしたことは数えない' enter "$QUESTION"

# --- 対象にしないとき ---
: >"$LOG"
ENTRY=cli row owner '/start #10'
expect 'ターミナルのセッションは通す' pass "$QUESTION"
new_log
printf '{"broken\n' >>"$LOG"
expect '読めない行があっても、ほかの行で判定する' enter "$QUESTION"
run_hook "$QUESTION" "$TMP_ROOT/none.jsonl"
if [ "$CODE" = 0 ]; then ok '会話の記録が無いときは通す'; else ng '会話の記録が無いときは通す' "終了コード $CODE"; fi

# --- 登録 ---
if perl -MJSON::PP -e '
    local $/;
    open my $fh, "<", $ARGV[0] or exit 1;
    my $d = JSON::PP::decode_json(<$fh>);
    exit !grep { $_->{command} =~ /check-waiting-section-before-stop\.sh/ } map { @{ $_->{hooks} } } @{ $d->{hooks}{Stop} };
' "$SETTINGS"; then
    ok 'settings.json の Stop に登録されている'
else
    ng 'settings.json の Stop に登録されている' '登録が無い'
fi

printf '合計: ok=%d FAIL=%d\n' "$pass" "$fail"
[ "$fail" = 0 ]
