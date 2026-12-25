#!/bin/bash
# =====================================================================
# check-repeated-request-before-stop.sh(所有者への同じ依頼の繰り返しを見つけるフック)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-repeated-request-before-stop.sh
# 会話の記録の形のファイルを一時のフォルダに作り、Claude Code の Stop フックの入力(JSON)を渡して、
# 終了コード(0 は通す、2 は止める)と標準エラーを確かめる。記録の行の形は、Claude Code 2.1.345 の
# 会話の記録から写した。
# 登録のテストは、リポジトリの .claude/settings.json を読む(書き換えない)。
# 前提: bash・perl(JSON::PP)。ホストの Git Bash からも Linux からも流せる。
# =====================================================================
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-repeated-request-before-stop.sh"
SETTINGS="$(cd "$(dirname "$0")/../../.." && pwd)/.claude/settings.json"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
LOG="$TMP_ROOT/transcript.jsonl"
FENCE='```'
TAG='[repeated-request]'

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

# 会話の記録に1行足す
row() { # <種類> <文>
    KIND="$1" TEXT="$2" perl -MJSON::PP -e '
        my ($k, $t) = @ENV{qw(KIND TEXT)};
        utf8::decode($t);
        my $human = { kind => "human" };
        my $notice = { kind => "task-notification", producer => "session-task" };
        my %base = (isSidechain => JSON::PP::false);
        my $user = sub { (%base, type => "user", message => { role => "user", content => $t }, @_) };
        my $said = sub { (%base, type => "assistant", message => { role => "assistant", content => [{ type => "text", text => $t }] }, @_) };
        my $queued = sub { (%base, type => "attachment", attachment => { type => "queued_command", prompt => $t, @_ }) };
        my %make = (
            owner => sub { $user->(origin => $human) },
            owner_old => sub { $user->() },
            notice => sub { $user->(origin => $notice) },
            notice_old => sub { $user->() },
            handback => sub { $user->(isMeta => JSON::PP::true, origin => { kind => "peer" }) },
            summary => sub { $user->(isCompactSummary => JSON::PP::true) },
            stop_hook => sub { $user->(isMeta => JSON::PP::true, rowSource => "hook") },
            claude => sub { $said->() },
            helper => sub { $said->(isSidechain => JSON::PP::true) },
            queued_owner => sub { $queued->(commandMode => "prompt", origin => $human) },
            queued_notice => sub { $queued->(commandMode => "task-notification", origin => $notice) },
            tool => sub { (%base, type => "user", message => { role => "user", content => [{ type => "tool_result", tool_use_id => "t1", content => $t }] }) },
        );
        print JSON::PP->new->utf8->canonical->encode({ $make{$k}->() }), "\n";
    ' >>"$LOG"
}

NOTICE='<task-notification>
<task-id>a1</task-id>
<status>completed</status>
</task-notification>'

new_log() { : >"$LOG"; }

# フックを動かす。CODE と ERR に結果を入れる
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

expect() { # <テスト名> <期待する終了コード> <最後の返事>
    run_hook "$3"
    if [ "$CODE" != "$2" ]; then
        ng "$1" "終了コード $CODE、期待 $2: $ERR"
    elif [ "$2" = 0 ] && [ -n "$ERR" ]; then
        ng "$1" "通したのに文を出した: $ERR"
    elif [ "$2" = 2 ] && ! printf '%s' "$ERR" | grep -qF -- "$TAG"; then
        ng "$1" "止めた理由の文が無い: $ERR"
    else
        ok "$1"
    fi
}

STEPS="**お願い**: 適用をもう一度始めてください。本番への適用は所有者だけが行う決まりなので、私からは始められません。

1. [Terraform Apply のワークフロー](https://example.com/actions/terraform-apply.yaml)を開きます。
2. 右側の「Run workflow」を押し、ブランチが \`main\` になっていることを見て、緑の「Run workflow」を押します。
3. 一覧に新しい実行が出たら、この会話に「動かした」と書いてください。"
FIRST="却下できています。直しの PR もマージされました。

$STEPS"
AGAIN="作業の集計は、出し直しが要りませんでした。

$STEPS"

# 所有者の入力、依頼の返事、通知の順に並べた記録を作る
after_request() { # [<依頼の返事>]
    new_log
    row owner 'しました'
    row claude "${1-$FIRST}"
    row notice "$NOTICE"
}

echo "--- 同じ依頼を見つける"
after_request
expect "通知への返事に、前の返事と同じ依頼と手順があれば止める" 2 "$AGAIN"

row claude '検査が終わりました。お願いは上のままです。'
row notice "$NOTICE"
expect "間に1行の返事があっても、その前の返事と同じ依頼を止める" 2 "$AGAIN"

after_request
row tool '道具の結果'
row claude '結果を確かめます。'
row queued_notice "$NOTICE"
expect "返答の途中で道具を使い、別の通知が届いても止める" 2 "$AGAIN"

after_request
expect "言い回しを少し変えた同じ依頼を止める" 2 '集計が終わりました。

**お願い**: 適用をもう一度始めてください。本番への適用は所有者だけが行う決まりなので、私には始められません。

1. [Terraform Apply のワークフロー](https://example.com/actions/terraform-apply.yaml)を開いてください。
2. 右側の「Run workflow」を押して、ブランチが main になっていることを見て、緑の「Run workflow」を押します。
3. 一覧に新しい実行が出たら、この会話に「動かした」と書いてください。'

after_request
expect "3つの手順を1つの文に縮めた同じ依頼を止める" 2 '集計が終わりました。

**お願い(まだ残っています)**: Terraform Apply のワークフローの画面で、右側の「Run workflow」を押してください。一覧に新しい実行が出たら、この会話に「動かした」と書いてください。'

after_request '検査が通りました。PR #12 を承認してください。'
expect "手順の無い短い依頼も止める" 2 '集計を出しました。PR #12 を承認してください。'

for polite in '本番への適用が完了したら、「完了しました」とご返信ください。' '承認の画面で PR #12 の差分をご確認ください。' \
    'PR #12 の承認の画面を開いて、内容の確認をお願いいたします。' '本番のメールの文面を、所有者にご確認いただきたいです。'; do
    after_request "検査に成功しました。$polite"
    expect "丁寧な言い方の同じ依頼も止める($polite)" 2 "集計が完了しました。$polite"
done

after_request "次のコマンドを打ってください。

${FENCE}powershell
aws ecs update-service --cluster c1 --service s1 --force-new-deployment
${FENCE}"
expect "コマンドを打つ依頼も止める" 2 "見届けが終わりました。次のコマンドを打ってください。

${FENCE}powershell
aws ecs update-service --cluster c1 --service s1 --force-new-deployment
${FENCE}"

after_request
row summary 'This session is being continued from a previous conversation.'
expect "途中で会話が要約されても止める" 2 "$AGAIN"

new_log
row owner_old 'しました'
row claude "$FIRST"
row notice_old "$NOTICE"
expect "記録に入力の出どころの欄が無くても、通知の文で見分けて止める" 2 "$AGAIN"

new_log
row owner 'しました'
row claude "$FIRST"
row notice_old '<agent-message from="a1">
報告
</agent-message>'
expect "補助役の報告への返事でも止める" 2 "$AGAIN"

HANDBACK='Another Claude session sent a message:
<agent-message from="a1">
[Subagent hand-back] 報告
</agent-message>'
new_log
row owner 'しました'
row claude "$FIRST"
row handback "$HANDBACK"
expect "補助役が仕事を返した報告(isMeta の行)への返事でも止める" 2 "$AGAIN"

echo "--- 通す返事"
after_request
expect "終わったことだけの1行の返事を通す" 0 '作業の集計が終わりました。お願いは上のままです。'
row claude '作業の集計が終わりました。お願いは上のままです。'
row notice "$NOTICE"
expect "1行の返事が前の1行の返事と同じでも通す" 0 '作業の集計が終わりました。お願いは上のままです。'

after_request
expect "変わったあとの別の依頼を通す" 0 '適用の前に、直しが1つ増えました。

**お願い**: PR の画面を開き、「Approve」を押してください。'

after_request '検査が通りました。PR #12 を承認してください。'
expect "番号だけが違う別の依頼を通す" 0 '検査が通りました。PR #13 を承認してください。'

after_request '作業が終わりました。してほしいことはありません。'
expect "「してほしいことはありません」の繰り返しを通す" 0 '集計を出しました。してほしいことはありません。'

after_request '作業が完了しました。ご対応いただくことはありません。'
expect "「ご対応いただくことはありません」の繰り返しを通す" 0 '集計を出力しました。ご対応いただくことはありません。'

after_request '検査に成功しました。

## ご対応いただきたい事項
PR #12 を承認してください。'
expect "「ご対応いただきたい事項」の見出しだけが同じで、番号の違う別の依頼を通す" 0 '検査に成功しました。

## ご対応いただきたい事項
PR #13 を承認してください。'

after_request
row stop_hook "Stop hook feedback:
[command hook 6]: $TAG この返事に、同じ依頼がある。"
expect "同じ返答で1回止めたあとは通す" 0 "$AGAIN"

after_request
row stop_hook 'Stop hook feedback:
[command hook 4]: PR の検査を待つコマンドが動いていません。'
expect "ほかのフックだけが止めたあとは、まだ止める" 2 "$AGAIN"

echo "--- 所有者の入力のあと"
new_log
row owner 'しました'
row claude "$FIRST"
row owner '手順をもう一度教えて'
expect "所有者が聞き直したときは、同じ手順を通す" 0 "$AGAIN"

new_log
row owner 'しました'
row claude "$FIRST"
row owner 'なんで?'
row claude '前の適用が途中で失敗したためです。'
row notice "$NOTICE"
expect "所有者の入力より前の返事とは比べない" 0 "$AGAIN"

after_request
row queued_owner '手順をもう一度教えて'
expect "返答の途中で所有者の入力が届いたときは通す" 0 "$AGAIN"

new_log
row owner 'しました'
row claude "$FIRST"
row claude '集計を裏で動かしています。'
row notice "$NOTICE"
expect "前の返答の途中の文にだけ書いた依頼を、最後の返事に書き直すのを通す" 0 "$AGAIN"

new_log
row owner 'しました'
row claude '適用の準備をしています。'
row helper "$FIRST"
row notice "$NOTICE"
expect "補助役の会話の文とは比べない" 0 "$AGAIN"

echo "--- 答えを待っている問い"
QUESTION='## 決めてほしいこと

design を直してよいかを決めてください。直すと、審査をもう一度行います。'
after_request "$QUESTION"
expect "通知への返事に、「決めて」の見出しの同じ問いがあれば止める" 2 "品質チェックが終わりました。

$QUESTION"

PLAN='## 判断: 実装する

## してほしいこと

上の判断を読み、よければ「進めて」と返事をしてください。返事を受けるまで、実装を始めません。'
after_request "$PLAN"
expect "通知への返事に、着手の判断への同じ返事の求めがあれば止める" 2 "$PLAN"

# 着手の会話で、同じ2つの問いが3回出たときの返事を縮めたもの
QUESTIONS='## 判断: 実装する

AIは、作業ブランチを最新の main から作りました。

## 問い
1. Claude が起票したあとに、所有者の画面に何を出すか
   - 決まること: 起票のたびに、所有者の画面に出る中身
   - 推奨: Issueの番号と題名のほかに、着手のときに打つ 「/start #<番号>」 のコマンドを1つだけ出します。
2. 作業の途中で、まだ直していないセキュリティの穴を Claude が見つけたときに起票するか
   - 決まること: 穴を見つけたときに、Claude が起票するのか、チャットにだけ書くのか
   - 推奨: Claude は起票せず、今と同じくチャットにだけ書きます。

「全部推奨で」のように、まとめて答えてもかまいません。

## してほしいこと
上の2つの問いに答えてください。AIは、答えをIssue 1281 の本文の「決めた方式」に書き足してから実装を始めます。'
REPEAT='Issue 696 の項目に1つチェックを付けました。PR #1271 の実行の記録で確かめました。

## 問い
1. Claude が起票したあとに、所有者の画面に何を出すか
   - 決まること: 起票のたびに、所有者の画面に出る中身
   - 推奨: Issueの番号と題名のほかに、着手のときに打つ 「/start #<番号>」 のコマンドを1つだけ出します。
2. 作業の途中で、まだ直していないセキュリティの穴を Claude が見つけたときに起票するか
   - 決まること: 穴を見つけたときに、Claude が起票するのか、チャットにだけ書くのか
   - 推奨: Claude は起票せず、今と同じくチャットにだけ書きます。

上の2つの問いに答えてください。AIは、答えをIssue 1281 の本文の「決めた方式」に書き足してから実装を始めます。'
POINTER='Issue 696 の項目に1つチェックを付けました。PR #1271 の実行の記録で確かめました。

Issue 1281 の2つの問いへの答えを、上の返事で待っています。1つは起票のあとに画面に出す中身、もう1つはセキュリティの穴を起票するかです。'

new_log
row owner '/start #1281'
row claude "$QUESTIONS"
row notice "$NOTICE"
expect "補助役の終わりの通知への返事に、同じ2つの問いがあれば止める" 2 "$REPEAT"
expect "通知への返事で、問いが何についての問いかを1行で書いたものは通す" 0 "$POINTER"
expect "問いの1つだけを全文でもう一度書いても止める" 2 'Issue 696 の点検が終わりました。

## 問い
1. Claude が起票したあとに、所有者の画面に何を出すか
   - 決まること: 起票のたびに、所有者の画面に出る中身
   - 推奨: Issueの番号と題名のほかに、着手のときに打つ 「/start #<番号>」 のコマンドを1つだけ出します。'
expect "前の問いと違う新しい問いは通す" 0 'Issue 696 の点検で、別のことを決める必要が出ました。

## 問い
1. Claude が Issue 696 の項目を消してよいか
   - 決まること: 確かめる機会が来ない項目を、一覧に残すかどうか
   - 推奨: 消さずに残します。

「全部推奨で」のように、まとめて答えてもかまいません。

## してほしいこと
上の問いに答えてください。AIは、答えをIssue 1281 の本文の「決めた方式」に書き足してから実装を始めます。'

new_log
row owner '/start #1281'
row claude "$QUESTIONS"
row handback "$HANDBACK"
expect "補助役が仕事を返した報告への返事に、同じ2つの問いがあれば止める" 2 "$REPEAT"

new_log
row owner '/start #1281'
row claude "$QUESTIONS"
row owner 'kihyou'
expect "所有者が別のことを頼んだあとの返事に、同じ2つの問いがあれば止める" 2 "Issue を1件起票しました。

$REPEAT"
expect "所有者が別のことを頼んだあとの返事で、問いが何についての問いかを1行で書いたものは通す" 0 "Issue を1件起票しました。

$POINTER"

new_log
row owner '/start #1281'
row claude "$QUESTIONS"
row owner 'kihyou'
row stop_hook "Stop hook feedback:
[command hook 6]: $TAG この返事に、前の返事で所有者に出した問いと同じ問いがある。"
expect "同じ返答で1回止めたあとは、問いを全文で書いても通す" 0 "$REPEAT"

new_log
row owner '/start #1281'
row claude '調べています。'
row claude "$QUESTIONS"
row owner '全部推奨'
row claude 'Issue の本文に書き足しました。'
row owner 'まだ?'
expect "所有者の入力の直前の返事より前の問いとは比べない" 0 "$REPEAT"

new_log
row owner '/start #1281'
row claude "$QUESTIONS"
row owner 'kihyou'
row queued_owner '問いをもう一度見せて'
expect "返答の途中で所有者の入力が届いたときは、問いを全文で書いても通す" 0 "$REPEAT"

echo "--- /start と方針の HTML の書式の質問"
NEW_QUESTIONS='## 判断: 実装する

AIは、作業ブランチを最新の main から作成しました。

## 質問
1. Claude が起票したあとに、所有者の画面に何を表示するか
   - 決まること: 起票のたびに、所有者の画面に表示される内容
   - 推奨: Issueの番号とタイトルのほかに、着手のときに実行するコマンドを1つだけ表示します。

「全部推奨で」のように、まとめてご回答いただいても問題ありません。

## ご対応いただきたい事項
- 上の質問にご回答ください。AIは、回答をIssueの本文に追記してから実装を開始します'
NEW_POINTER='集計が完了しました。

Issue 1281 の質問へのご回答を、上の返事でお待ちしています。起票後に画面に表示する内容についての質問です。'
new_log
row owner '/start #1281'
row claude "$NEW_QUESTIONS"
row notice "$NOTICE"
expect "「## 質問」の見出しの同じ質問があれば止める" 2 "集計が完了しました。

${NEW_QUESTIONS#*作成しました。}"
expect "質問が何についての質問かを1行で書いたものは通す" 0 "$NEW_POINTER"

DECISION='## ご判断いただきたい事項

design を修正してもよろしいでしょうか。修正すると、レビューを再度実行します。レビューには20分ほどかかります。'
after_request "$DECISION"
expect "「ご判断いただきたい事項」の見出しの同じ質問があれば止める" 2 "品質チェックが完了しました。

$DECISION"

SPLIT='## 判断: 分ける

## ご対応いただきたい事項

上の分け方をご確認のうえ、問題がなければご了承ください。ご了承いただくまで、実装を開始しません。'
after_request "$SPLIT"
expect "同じ了承の依頼があれば止める" 2 "$SPLIT"

echo "--- 全角の疑問符、コロン、感嘆符"
# 全角の記号をそのまま書くと、編集のツールが半角に変えることがあるので、UTF-8 のバイト列で書く
WIDE_QUESTION=$'\xef\xbc\x9f'
WIDE_COLON=$'\xef\xbc\x9a'
WIDE_BANG=$'\xef\xbc\x81'
PLAIN='design を修正したあとに、レビュー担当の AI によるレビューを再度実行して、結果を PR の本文に書いてもよいですか'
for mark in '?' "$WIDE_QUESTION"; do
    after_request "品質チェックが完了しました。

$PLAIN$mark"
    expect "見出しの無い、「$mark」で終わる同じ質問があれば止める" 2 "集計が完了しました。

$PLAIN$mark"
    expect "「$mark」で終わる別の質問は通す" 0 "集計が完了しました。

古いブランチの一覧を作り、マージ済みのものを来週の月曜日にまとめて削除しても問題ありませんか$mark"
    expect "「$mark」で終わる質問が何についての質問かを1行で書いたものは通す" 0 '集計が完了しました。

design の修正後のレビューについてのご回答を、上の返事でお待ちしています。'
done
after_request "$PLAIN$WIDE_QUESTION"
expect "前の質問が全角の疑問符、同じ質問が半角の疑問符で終わっていても止める" 2 "$PLAIN?"

after_request 'PR #12 を承認してください。'
expect "見出しの全角のコロンのあとに同じ依頼があれば止める" 2 "**お願い**${WIDE_COLON}PR #12 を承認してください。"
expect "全角の感嘆符を挟んだ同じ依頼があれば止める" 2 "完了${WIDE_BANG}${WIDE_BANG}${WIDE_BANG}${WIDE_BANG}PR #12 を承認してください。"
after_request
expect "全角の疑問符で終わる文を添えても、同じ依頼は止める" 2 "$AGAIN

ほかに気になる箇所はありますか$WIDE_QUESTION"
after_request 'PR #12 を承認してください。'
expect "全角のコロンの見出しと全角の疑問符の文が両方あっても、同じ依頼は止める" 2 "**お願い**${WIDE_COLON}PR #12 を承認してください。

ほかに気になる箇所はありますか$WIDE_QUESTION"

SHORT="この PR をマージしてもよいですか$WIDE_QUESTION"
after_request "$SHORT"
expect "40字に満たない同じ質問も止める" 2 "$SHORT"
expect "40字に満たない同じ質問の前に、別の文があっても止める" 2 "集計が完了しました。$SHORT"
expect "40字に満たない別の質問は通す" 0 "この Issue を起票してもよいですか$WIDE_QUESTION"
after_request "PR #12 をマージしてもよいですか$WIDE_QUESTION"
expect "40字に満たない、番号だけが違う質問は通す" 0 "PR #13 をマージしてもよいですか$WIDE_QUESTION"
after_request 'Issue 12 の質問へのご回答をお待ちしています。'
expect "質問が何についての質問かを書いた短い1行は、続けて書いても通す" 0 'Issue 12 の質問へのご回答をお待ちしています。'

echo "--- 記録を読めないとき"
run_hook "$AGAIN" "$TMP_ROOT/none.jsonl"
if [ "$CODE" = 0 ]; then ok "記録が無ければ通す"; else ng "記録が無ければ通す" "終了コード $CODE"; fi
after_request
printf '{"type":"user", 壊れた行\n' >>"$LOG"
expect "壊れた行を飛ばして調べる" 2 "$AGAIN"
new_log
expect "記録が空なら通す" 0 "$AGAIN"

echo "--- 登録"
count=$(perl -MJSON::PP -e '
    open my $fh, "<:raw", $ARGV[0] or die; local $/;
    my $s = JSON::PP->new->utf8->decode(<$fh>);
    my $want = q{bash "${CLAUDE_PROJECT_DIR}/.claude/hooks/check-repeated-request-before-stop.sh"};
    print scalar grep { $_->{command} eq $want && $_->{timeout} == 20 } map { @{ $_->{hooks} } } @{ $s->{hooks}{Stop} };
' "$SETTINGS")
if [ "$count" = 1 ]; then ok "settings.json の Stop に登録されている"; else ng "settings.json の Stop に登録されている" "$count 個"; fi

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
