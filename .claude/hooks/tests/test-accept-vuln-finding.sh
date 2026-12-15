#!/usr/bin/env bash
# =====================================================================
# 所有者が誤りの指摘を外すフック(accept-vuln-finding.sh)の自動テスト
#
# 実行: bash .claude/hooks/tests/test-accept-vuln-finding.sh
# 前提: bash・git(2.45 以上)・ssh-keygen・perl(JSON::PP)
# /vuln-accept を打つ会話は動かさず、UserPromptExpansion のフックの入力の JSON をフックに直に渡す。
# 一時のリポジトリの origin の main に、判定の2つのスクリプトと、所有者の PC と開発者の PC を書いた一覧を入れておく。
# PC の審査のフォルダは KP_VULN_REVIEW_HOME で一時のフォルダにする。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
HOOK="$ROOT/.claude/hooks/accept-vuln-finding.sh"
SCRIPT="$ROOT/.claude/scripts/vuln-review/vuln-review.sh"
TRANSCRIPTS="$ROOT/.claude/scripts/vuln-review/tests/transcripts/auto"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$ROOT/.github/scripts/tests/lib-test.sh"
# 状態のファイルを読み書きする関数を使う。PC の審査のフォルダは、関数ごとに KP_VULN_REVIEW_HOME で渡す
# shellcheck source=.claude/scripts/vuln-review/lib.sh
. "$ROOT/.claude/scripts/vuln-review/lib.sh" || exit 1
CASE_HOOK=show_case
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

NAMESPACE=keirekipro-vuln-review
OWNER_HOME="$WORK/owner"
DEV_HOME="$WORK/developer"
for home in "$OWNER_HOME" "$DEV_HOME"; do
    mkdir -p "$home" && (cd "$home" && ssh-keygen -q -t ed25519 -N '' -C '' -f key </dev/null >/dev/null) || exit 1
done

# 使い方: git_test <git の引数…>   作業の clone で git を動かす
git_test() { (cd "$WORK/work" && git "$@"); }

# origin の main に、判定のスクリプトと、所有者の PC と開発者の PC を書いた一覧と、アプリのコードを入れる
(cd "$WORK" && git init -q --bare -b main origin.git && git clone -q origin.git work 2>/dev/null) || exit 1
(
    cd "$WORK/work" &&
        git config user.name test && git config user.email test@example.invalid &&
        git config commit.gpgsign false && git config core.autocrlf false &&
        mkdir -p .github/scripts .github/vuln-review backend &&
        cp "$ROOT/.github/scripts/vuln-review-app-tree.pl" "$ROOT/.github/scripts/vuln-review-match.sh" .github/scripts/ &&
        {
            echo "owner-main-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$OWNER_HOME/key.pub")"
            echo "developer-sub-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$DEV_HOME/key.pub")"
        } >.github/vuln-review/allowed_signers &&
        printf '.claude/.state/\n' >.gitignore &&
        printf 'package main\n\nfunc a() {}\n' >backend/a.go &&
        printf 'package main\n\nfunc b() {}\n' >backend/b.go &&
        git add . && git commit -q -m main && git push -q origin main 2>/dev/null
) || exit 1

# 使い方: branch <名前>   origin/main から新しいブランチを作って取り出す
branch() { git_test checkout -q -b "$1" origin/main; }
# 使い方: commit <パス> <中身>   ファイルを書いてコミットする
commit() {
    mkdir -p "$WORK/work/$(dirname "$1")" && printf '%s' "$2" >"$WORK/work/$1" &&
        git_test add -- "$1" && git_test commit -q -m change
}

# 使い方: make_review <PC の審査のフォルダ> <審査の番号> <対象の名前> <n:種類:場所 …>
#   今のコミットを審査して、指摘が残った審査の状態を作る(finish が remaining を返したあとの形)。対象の回数は1にする
make_review() {
    local home="$1" id="$2" target="$3" base head tree
    shift 3
    if ! base=$(git_test rev-parse origin/main) || ! head=$(git_test rev-parse HEAD) || ! tree=$(git_test rev-parse 'HEAD^{tree}'); then
        ng "テストの準備: コミットを読めません"
        return
    fi
    KP_VULN_REVIEW_HOME="$home" vr_state_put "$home/reviews/$id.json" status=remaining target="$target" base="$base" head="$head" tree="$tree" \
        request=依頼文 "findings:=$(perl -MJSON::PP -e '
            my $id = shift;
            print JSON::PP->new->canonical->encode([ map {
                my ($n, $kind, $place) = split /:/, $_, 3;
                +{ n => $n + 0, id => "$id-$n", kind => $kind, place => $place, same_as => "none",
                   description => "指摘 $n の説明", remaining => JSON::PP::true }
            } @ARGV ]);
        ' "$id" "$@")" || ng "テストの準備: 審査の状態を書けません"
    KP_VULN_REVIEW_HOME="$home" vr_state_put "$home/targets/$target.json" running= "remaining_count:=1" ||
        ng "テストの準備: 対象の状態を書けません"
}

# 使い方: run_hook <PC の審査のフォルダ> <コマンドの引数> [コマンドの名前]
#   UserPromptExpansion の入力をフックに渡す。標準出力を $WORK/out、標準エラーを $WORK/err に書き、終了コードを返す
run_hook() {
    perl -MJSON::PP -e '
        print JSON::PP->new->canonical->encode({
            session_id => "session-1", hook_event_name => "UserPromptExpansion", expansion_type => "slash_command",
            command_name => $ARGV[2], command_args => $ARGV[1], command_source => "projectSettings",
            prompt => "/$ARGV[2] $ARGV[1]", cwd => $ARGV[0] });
    ' "$WORK/work" "$2" "${3:-vuln-accept}" |
        KP_VULN_REVIEW_HOME="$1" bash "$HOOK" >"$WORK/out" 2>"$WORK/err"
}
# 使い方: expect_hook <名前> <期待する終了コード> <PC の審査のフォルダ> <コマンドの引数>
expect_hook() {
    local label="$1" want_rc="$2" rc=0
    run_hook "$3" "$4" || rc=$?
    expect_eq "$label" "$rc" "$want_rc"
    if [ "$rc" != "$want_rc" ]; then echo "    標準出力: $(cat "$WORK/out")"$'\n'"    標準エラー: $(cat "$WORK/err")" >&2; fi
}
# 使い方: expect_in <名前> <ファイル> <文字>   ファイルにその文字があるかを確かめる
expect_in() {
    if grep -qF -- "$3" "$2"; then ok "$1"; else ng "$1: [$3] がありません: [$(cat "$2")]"; fi
}
# Claude に渡す文(hookSpecificOutput の additionalContext)を出す
context() {
    perl -MJSON::PP -e '
        my $d = eval { JSON::PP->new->decode(do { local $/; <STDIN> }) } or exit 1;
        exit 1 unless ($d->{hookSpecificOutput}{hookEventName} // "") eq "UserPromptExpansion";
        print $d->{hookSpecificOutput}{additionalContext} // "";
    ' <"$WORK/out"
}
# 使い方: findings_of <PC の審査のフォルダ> <審査の番号>   指摘ごとに「番号:残りなら1」をつないで出す
findings_of() {
    KP_VULN_REVIEW_HOME="$1" vr_state_get "$1/reviews/$2.json" findings |
        perl -MJSON::PP -e 'print join ",", map { "$_->{id}:" . ($_->{remaining} ? 1 : 0) } @{ decode_json(<STDIN>) }'
}
# 使い方: snapshot <PC の審査のフォルダ>   PC の審査のフォルダのファイルの名前と中身の要約を出す(ロックのフォルダは除く)
snapshot() {
    (cd "$1" && find . -type f ! -path './locks/*' | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$f" "$(git hash-object "$f")"; done)
}
RECORD_SHAPE='^<!-- keirekipro-vuln-review v1 owner-main-pc [0-9a-f]{40} [0-9a-f]{40} [A-Za-z0-9+/=]+ -->$'

if want "所有者の PC で番号を2つ渡すと2つを外し、残りが0件なら記録を作る"; then
    branch acc-two
    commit backend/a.go $'package main\n\nfunc a() { danger() }\n'
    make_review "$OWNER_HOME" AAAAA branch-acc-two 1:authorization:backend/a.go:3 2:injection:backend/b.go:3
    expect_hook "終了コード" 0 "$OWNER_HOME" "AAAAA-1 AAAAA-2"
    expect_eq "2つとも残りでなくなる" "$(findings_of "$OWNER_HOME" AAAAA)" "AAAAA-1:0,AAAAA-2:0"
    expect_eq "審査の状態" "$(vr_state_get "$OWNER_HOME/reviews/AAAAA.json" status)" recorded
    expect_eq "対象の続けて残った回数を0に戻す" "$(vr_state_get "$OWNER_HOME/targets/branch-acc-two.json" remaining_count)" 0
    accepted="$OWNER_HOME/accepted/AAAAA-1.json"
    expect_eq "認めた指摘の種類を控える" "$(vr_state_get "$accepted" kind)" authorization
    expect_eq "認めた指摘の場所を控える" "$(vr_state_get "$accepted" place)" backend/a.go:3
    expect_eq "認めた指摘の説明を控える" "$(vr_state_get "$accepted" description)" "指摘 1 の説明"
    expect_eq "指摘の場所のコードの文字を控える" "$(vr_state_get "$accepted" code)" "func a() { danger() }"
    if [[ "$(vr_state_get "$accepted" accepted_at)" =~ ^[1-9][0-9]+$ ]]; then ok "認めた日時を控える"; else ng "認めた日時がありません"; fi
    expect_eq "2つ目も控える" "$(vr_state_get "$OWNER_HOME/accepted/AAAAA-2.json" code)" "func b() {}"
    record="$OWNER_HOME/records/AAAAA"
    if grep -Eq "$RECORD_SHAPE" "$record" 2>/dev/null; then ok "所有者の PC の鍵で署名した記録を作る"; else ng "記録の形が違います: [$(cat "$record" 2>/dev/null)]"; fi
    expect_eq "記録は審査した B0 と D に合う" "$(cut -d' ' -f5,6 "$record" 2>/dev/null)" \
        "$(vr_state_get "$OWNER_HOME/reviews/AAAAA.json" base) $(vr_state_get "$OWNER_HOME/reviews/AAAAA.json" tree)"
    context >"$WORK/context" || ng "Claude に渡す文の JSON の形が違います: [$(cat "$WORK/out")]"
    expect_in "外した番号を Claude に渡す" "$WORK/context" "外した指摘: AAAAA-1 AAAAA-2"
    expect_in "残りが無いことを Claude に渡す" "$WORK/context" "残った指摘: なし"
    expect_in "記録ができたことを Claude に渡す" "$WORK/context" "審査の記録を作りました"
    expect_eq "リポジトリの git の管理の中のファイルに何も書かない" "$(git_test status --porcelain)" ""
fi

if want "残りがあれば記録を作らず、残った番号を渡す"; then
    branch acc-left
    commit backend/a.go $'package main\n\nfunc a() { left() }\n'
    make_review "$OWNER_HOME" BBBBB branch-acc-left 1:authorization:backend/a.go:3 2:injection:backend/a.go:3 3:xss:backend/b.go:3
    expect_hook "終了コード" 0 "$OWNER_HOME" "BBBBB-2"
    expect_eq "渡した番号だけを外す" "$(findings_of "$OWNER_HOME" BBBBB)" "BBBBB-1:1,BBBBB-2:0,BBBBB-3:1"
    expect_eq "審査の状態は残りのまま" "$(vr_state_get "$OWNER_HOME/reviews/BBBBB.json" status)" remaining
    expect_eq "記録を作らない" "$(ls "$OWNER_HOME/records/BBBBB" 2>/dev/null)" ""
    expect_eq "外さない指摘は控えない" "$(ls "$OWNER_HOME/accepted/BBBBB-1.json" "$OWNER_HOME/accepted/BBBBB-3.json" 2>/dev/null)" ""
    expect_eq "対象の回数を変えない" "$(vr_state_get "$OWNER_HOME/targets/branch-acc-left.json" remaining_count)" 1
    context >"$WORK/context" || ng "Claude に渡す文の JSON の形が違います: [$(cat "$WORK/out")]"
    expect_in "外した番号を Claude に渡す" "$WORK/context" "外した指摘: BBBBB-2"
    expect_in "残った番号を Claude に渡す" "$WORK/context" "残った指摘: BBBBB-1 BBBBB-3"
    expect_in "記録を作っていないことを Claude に渡す" "$WORK/context" "審査の記録は作っていません"
    expect_hook "残りを全部外すと記録を作る" 0 "$OWNER_HOME" "BBBBB-1 BBBBB-3"
    expect_eq "残りを全部外したあとの状態" "$(vr_state_get "$OWNER_HOME/reviews/BBBBB.json" status)" recorded
    if grep -Eq "$RECORD_SHAPE" "$OWNER_HOME/records/BBBBB" 2>/dev/null; then ok "残りを全部外すと記録ができる"; else ng "記録がありません"; fi
fi

if want "番号を渡さないときと、知らない番号が1つでもあるときは、何も外さない"; then
    branch acc-unknown
    commit backend/a.go $'package main\n\nfunc a() { unknown() }\n'
    make_review "$OWNER_HOME" CCCCC branch-acc-unknown 1:authorization:backend/a.go:3 2:injection:backend/a.go:3
    make_review "$OWNER_HOME" DDDDD branch-acc-unknown 1:authorization:backend/a.go:3
    before=$(snapshot "$OWNER_HOME")
    expect_hook "番号を渡さないときは止める" 2 "$OWNER_HOME" ""
    expect_in "番号が要ることを出す" "$WORK/err" "外す指摘の番号を"
    expect_hook "審査に無い番号が1つでもあれば止める" 2 "$OWNER_HOME" "CCCCC-1 CCCCC-9"
    expect_in "知らない番号を出す" "$WORK/err" "CCCCC-9"
    expect_hook "この PC に無い審査の番号なら止める" 2 "$OWNER_HOME" "ZZZZZ-1"
    expect_hook "番号の形が違えば止める" 2 "$OWNER_HOME" "CCCCC-1 all"
    expect_hook "2つの審査の番号を混ぜると止める" 2 "$OWNER_HOME" "CCCCC-1 DDDDD-1"
    expect_eq "止めたときは、PC の審査のフォルダを何も変えない" "$(snapshot "$OWNER_HOME")" "$before"
    expect_hook "1つ外す" 0 "$OWNER_HOME" "CCCCC-2"
    expect_hook "外した番号をもう一度渡すと止める" 2 "$OWNER_HOME" "CCCCC-2"
    expect_in "残っていない番号を出す" "$WORK/err" "CCCCC-2"
    rc=0
    run_hook "$OWNER_HOME" "CCCCC-1" other-command || rc=$?
    expect_eq "ほかのコマンドの展開では何もしない" "$rc $(cat "$WORK/out")" "0 "
    expect_eq "ほかのコマンドの展開では外さない" "$(findings_of "$OWNER_HOME" CCCCC)" "CCCCC-1:1,CCCCC-2:0"
    rc=0
    printf '{"command_name":"vuln-accept","command_args":' | KP_VULN_REVIEW_HOME="$OWNER_HOME" bash "$HOOK" >/dev/null 2>"$WORK/err" || rc=$?
    expect_eq "入力の JSON を読めなければ止める" "$rc" 2
fi

if want "途中で失敗したら、何も外さずに終了コード2で止める"; then
    branch acc-fail
    commit backend/a.go $'package main\n\nfunc a() { fail() }\n'
    make_review "$OWNER_HOME" EEEEE branch-acc-fail 1:authorization:backend/a.go:3
    # 記録のフォルダの場所にファイルを置き、記録を書けなくする
    mv "$OWNER_HOME/records" "$WORK/records-kept" 2>/dev/null
    : >"$OWNER_HOME/records"
    before=$(snapshot "$OWNER_HOME")
    expect_hook "記録を書けなければ止める" 2 "$OWNER_HOME" "EEEEE-1"
    expect_eq "認めた指摘の控えも審査の状態も残さない" "$(snapshot "$OWNER_HOME")" "$before"
    rm -f "$OWNER_HOME/records"
    if [ -d "$WORK/records-kept" ]; then mv "$WORK/records-kept" "$OWNER_HOME/records"; fi
fi

if want "developer の PC では止め、所有者の PC で審査を頼む順番を出す"; then
    branch acc-dev
    commit backend/a.go $'package main\n\nfunc a() { dev() }\n'
    make_review "$DEV_HOME" FFFFF branch-acc-dev 1:authorization:backend/a.go:3
    before=$(snapshot "$DEV_HOME")
    expect_hook "開発者の PC では止める" 2 "$DEV_HOME" "FFFFF-1"
    expect_in "所有者の判断が要ることを出す" "$WORK/err" "所有者の判断が要ります"
    expect_in "開発者が自分で push して PR を作る順番を出す" "$WORK/err" "開発者が、自分で push して PR を作ります"
    expect_in "所有者が自分の PC の会話で審査を頼む順番を出す" "$WORK/err" "所有者が、自分の PC の会話で、その PR の審査を Claude に頼みます"
    expect_eq "開発者の PC では何も変えない" "$(snapshot "$DEV_HOME")" "$before"
    mkdir -p "$WORK/nosetup"
    expect_hook "準備の無い PC でも止める" 2 "$WORK/nosetup" "FFFFF-1"
    expect_in "準備の無い PC でも所有者の判断が要ることを出す" "$WORK/err" "所有者の判断が要ります"
fi

# --- finish が控えを使うことを確かめる -----------------------------------------------
# 審査役の会話の記録は、タスク2.5で本物の審査役を動かして作った見本(transcripts/auto)の、依頼文と、材料のフォルダの場所と、
# 報告を書き換えて作る。$CLAUDE_HOME を HOME にして finish を動かすので、本物の会話の記録(~/.claude/projects)には触れない
CLAUDE_HOME="$WORK/claude"
cat >"$WORK/agent.pl" <<'EOF'
use strict;
use warnings;
use utf8;
use JSON::PP;
my ($sample, $review_file, $out) = @ARGV;
my $json = JSON::PP->new->utf8->canonical;
open my $r, '<:raw', $review_file or die "読めない: $review_file\n";
my $review = $json->decode(do { local $/; <$r> });
close $r;
my $report = $ENV{REPORT} // '';
utf8::decode($report);
my $old = '<作業フォルダ>/.claude/.state/vuln-review/S4YPJ';
open my $in, '<:raw', $sample or die "読めない: $sample\n";
my @rows = map { $json->decode($_) } grep { /\S/ } <$in>;
close $in;
$rows[0]{message}{content} = $review->{request};
for my $d (@rows) {
    next unless ref $d->{message} eq 'HASH' && ref $d->{message}{content} eq 'ARRAY';
    for my $e (grep { ref $_ eq 'HASH' && ($_->{type} // '') eq 'tool_use' } @{ $d->{message}{content} }) {
        $e->{input}{file_path} =~ s/\A\Q$old\E/$review->{materials}/ if $e->{name} eq 'Read';
        $e->{input}{message} = $report if $e->{name} eq 'SubagentHandback';
    }
}
open my $o, '>:raw', $out or die "書けない: $out\n";
print {$o} $json->encode($_), "\n" for @rows;
close $o;
EOF
# 使い方: review_once <名前> <期待する finish の語> <種類> <場所> <SAME_AS>
#   start で審査を始め、指摘が1件の審査役の会話の記録を置いて finish を動かし、finish の語を確かめる。ID に審査の番号を入れる
review_once() {
    local dir rc=0
    (cd "$WORK/work" && KP_VULN_REVIEW_HOME="$OWNER_HOME" CLAUDE_CODE_SESSION_ID=session-1 bash "$SCRIPT" start) >"$WORK/out" 2>"$WORK/err" || rc=$?
    expect_eq "$1: start の答え" "$rc $(head -n1 "$WORK/out")" "0 RESULT: ready"
    ID=$(sed -n 's/^審査の番号: //p' "$WORK/out")
    dir="$CLAUDE_HOME/.claude/projects/proj-test/session-1/subagents"
    if ! mkdir -p "$dir" ||
        ! REPORT=$(printf -- '- REVIEW_ID: %s\n- READ_ALL: yes\n- FINDINGS: 1\n\n## 読んだ道筋\n- 試しの関数: 呼び出し元から戻り値まで\n\n### FINDING 1\n- KIND: %s\n- PLACE: %s\n- SAME_AS: %s\n攻撃する人が、ほかの利用者の名前を書き換えられる。\n' "$ID" "$3" "$4" "$5") \
            perl "$WORK/agent.pl" "$TRANSCRIPTS/agent-sample.jsonl" "$OWNER_HOME/reviews/$ID.json" "$dir/agent-$ID.jsonl" ||
        ! cp "$TRANSCRIPTS/agent-sample.meta.json" "$dir/agent-$ID.meta.json"; then
        ng "テストの準備: 審査役の会話の記録を作れません"
    fi
    rc=0
    (cd "$WORK/work" && HOME="$CLAUDE_HOME" USERPROFILE="$CLAUDE_HOME" CLAUDE_CONFIG_DIR='' KP_VULN_REVIEW_HOME="$OWNER_HOME" \
        CLAUDE_CODE_SESSION_ID=session-1 bash "$SCRIPT" finish "$ID") >"$WORK/out" 2>"$WORK/err" || rc=$?
    expect_eq "$1: finish の答え" "$rc $(head -n1 "$WORK/out")" "0 RESULT: $2"
    if [ "$rc" -ne 0 ]; then echo "    標準エラー: $(cat "$WORK/err")" >&2; fi
}

if want "フックが書いた控えを使うと、finish が同じ指摘を残りに数えず、指すコードが変わると残りに数える"; then
    branch acc-memo
    commit backend/a.go $'package main\n\nfunc a() { memo() }\n'
    review_once "1回目の審査" remaining authorization backend/a.go:3 none
    first=$ID
    expect_hook "1回目の審査の指摘を外す" 0 "$OWNER_HOME" "$first-1"
    expect_eq "1回目の審査は記録ができる" "$(vr_state_get "$OWNER_HOME/reviews/$first.json" status)" recorded
    commit backend/b.go $'package main\n\nfunc b() { other() }\n'
    review_once "指す場所のコードが変わらない審査" recorded authorization backend/a.go:3 "$first-1"
    commit backend/a.go $'package main\n\nfunc a() { memo(2) }\n'
    review_once "指す場所のコードが変わった審査" remaining authorization backend/a.go:3 "$first-1"
fi

finish_tests
