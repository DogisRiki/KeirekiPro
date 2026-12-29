#!/bin/bash
# =====================================================================
# .claude/scripts/ship/vuln-findings.sh(脆弱性の審査の結果を読み、誤りの根拠を書くスクリプト)のテスト
#
# 実行: bash .claude/scripts/ship/tests/test-vuln-findings.sh
# gh は .github/scripts/tests/fake-findings-gh.pl に替え、コードは一時のリポジトリに置く。本物の GitHub には触れない。
# 前提: bash・perl(JSON::PP)・git。ホストの Git Bash から流す。
# =====================================================================
# perl に渡す式と Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

TOP="$(cd "$(dirname "$0")/../../../.." && pwd)"
SCRIPT="$TOP/.claude/scripts/ship/vuln-findings.sh"
FINDINGS="$TOP/.github/scripts/vuln-findings.pl"
FAKE="$TOP/.github/scripts/tests/fake-findings-gh.pl"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
export FAKE_DIR="$TMP_ROOT/fake" STATE_KEY=test-key VULN_FINDINGS_REPO=o/f LC_ALL=C
mkdir -p "$TMP_ROOT/bin" "$FAKE_DIR"
printf '#!/bin/bash\nexec perl "%s" "$@"\n' "$FAKE" >"$TMP_ROOT/bin/gh"
chmod +x "$TMP_ROOT/bin/gh"
export PATH="$TMP_ROOT/bin:$PATH"
[ "$(command -v gh)" = "$TMP_ROOT/bin/gh" ] || { echo "偽の gh が PATH の先頭に来ていない"; exit 1; }

mkdir "$TMP_ROOT/repo" && cd "$TMP_ROOT/repo" || exit 1
git init -q -b main . || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
git config commit.gpgsign false
printf 'package a\n\nfunc first() {\n\trun()\n}\n\nfunc second() {\n\trun()\n}\n' >a.go
git add -A && git commit -q -m one || exit 1
HEAD_SHA=$(git rev-parse HEAD)
OLD_SHA=1111111111111111111111111111111111111111

pass=0
fail=0
die() { printf '%s\n' "$*"; exit 1; }
run_test() { # <テスト名> <関数>
    local out
    if out=$(start && "$2" 2>&1); then
        pass=$((pass + 1)); printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; printf '%s\n' "$out" | sed 's/^/    /'
    fi
}
store() { perl "$FAKE" store "$1"; }

# 使い方: save_state <判定したコミット> <plan の判定> <outcome の JSON> [<審査をやめた理由>]   PR 7 の結果のファイルを、CI と同じ形で置く
save_state() {
    local d="$FAKE_DIR/save"
    mkdir -p "$d"
    echo "{\"id\":\"AAAAA\",\"pr\":7,\"head\":\"$1\",\"base\":\"$1\",\"tree\":\"$1\",\"change\":\"c\",\"halt\":\"${4:-}\",\"remaining_count\":0,\"incomplete_count\":0}" >"$d/meta"
    echo "$3" >"$d/outcome"
    echo '{}' >"$d/state"
    echo "{\"status\":\"$2\",\"ops\":[{\"create\":0}],\"created\":[{\"title\":\"題名です\",\"origin\":\"pr\"}],\"issues\":[{\"create\":0,\"kind\":\"xss\",\"place\":\"a.go:4\",\"origin\":\"pr\",\"blocking\":1}]}" >"$d/plan"
    echo '{"number":1}' >"$d/0001.response"
    CONTENT=$(perl "$FINDINGS" finish --meta="$d/meta" --outcome="$d/outcome" --state="$d/state" --plan="$d/plan" --dir="$d" \
        --path=prs/7.md --checked-at="$(perl "$FINDINGS" now)" --failed=false) || die "結果のファイルを作れない"
    export CONTENT
    store '$s->{files}{7} = { content => $ENV{CONTENT}, sha => "sha1" }'
}

# PR 7 に、a.go の first についての指摘の Issue 1 がある状態にする
start() {
    rm -rf "${FAKE_DIR:?}"/*
    ANCHOR=$(perl "$FINDINGS" anchor --commit="$HEAD_SHA" --place=a.go:4) || die "コードの控えを作れない"
    BODY="<!-- vuln-finding v1 {\"anchor\":$ANCHOR,\"kind\":\"xss\",\"origin\":\"pr\",\"place\":\"a.go:4\",\"pr\":7,\"tree\":\"$HEAD_SHA\"} -->
指摘の本文" store "\$s->{prs}{7} = { state => 'open', head => { sha => '$HEAD_SHA' } }; utf8::decode(my \$b = \$ENV{BODY});
        push @{ \$s->{issues} }, { number => 1, title => '題名です', state => 'OPEN', createdAt => tick(), author => actor('keirekipro-ci'),
            body => \$b, labels => { nodes => [ { name => 'origin/pr' } ] }, comments => { nodes => [] }, timelineItems => { nodes => [] } }"
    save_state "$HEAD_SHA" remaining '{"status":"remaining","findings":[],"reasons":[],"reports":[{"part":1,"try":1,"report":"長い報告"}]}'
}

run_script() {
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
expect() { # <期待する終了コード> <出力に含まれるはずの文…>
    [ "$RC" = "$1" ] || die "終了コードが $RC で、$1 ではない: $OUT"
    shift
    local text
    for text in "$@"; do [[ "$OUT" == *"$text"* ]] || die "「$text」が出力に無い: $OUT"; done
}
expect_not() { [[ "$OUT" != *"$1"* ]] || die "「$1」が出力にある: $OUT"; }

t_show() {
    run_script show 7
    expect 0 "PR の今の head を判定したものです" "結果: remaining" "# vuln-1: 題名です" "状態: open" "ラベル: origin/pr" "指摘の本文" \
        "PR を止めている。この PR の審査で起票した" "https://example.test/1"
    expect_not "長い報告"
    expect_not "vuln-review-ci-state"
}
t_show_old_head() {
    save_state "$OLD_SHA" remaining '{"status":"remaining","findings":[],"reasons":[],"reports":[]}'
    run_script show 7
    expect 0 "古い head を判定したものです" "PR の今の head: $HEAD_SHA"
}
t_show_halt() {
    save_state "$HEAD_SHA" remaining '{"status":"settle"}' limit
    run_script show 7
    expect 0 "結果: remaining(limit)" "CI は審査をやめていて、PR の今の head を審査していません"
    expect_not "判定したものです"
}
t_show_other_pr() {
    store 'issue(1)->{body} =~ s/"pr":7/"pr":6/'
    run_script show 7
    expect 0 "PR を止めている。ほかの PR の審査で起票した"
}
t_show_incomplete() {
    save_state "$HEAD_SHA" incomplete '{"status":"incomplete","findings":[{"kind":"xss","place":"a.go:4","description":"済まない指摘"}],"reasons":["報告の形が違います"],"reports":[{"part":1,"try":1,"report":"長い報告"}]}'
    run_script show 7
    expect 0 "結果: incomplete" "報告の形が違います" "済まない指摘"
    expect_not "長い報告"
}
t_show_none() {
    store '$s->{files} = {}'
    run_script show 7
    expect 0 "審査の結果は、まだありません"
}
t_show_no_access() {
    store '$s->{files} = {}'
    echo 'GET repos/o/f$' >"$FAKE_DIR/fail"
    run_script show 7
    expect 1 "非公開のリポジトリ o/f を読めません"
}
t_show_unreadable() {
    echo 'contents/prs/7' >"$FAKE_DIR/fail"
    run_script show 7
    expect 1 "審査の結果を読めません"
}

t_evidence() {
    printf '根拠の文 --> です\n' >"$FAKE_DIR/text"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/text" a.go:8
    expect 0 "https://github.com/o/f/issues/1"
    store 'show(issue(1)->{comments}{nodes}[0]{body})' >"$FAKE_DIR/comment"
    grep -q '^根拠の文 --> です$' "$FAKE_DIR/comment" || die "根拠の文が無い: $(cat "$FAKE_DIR/comment")"
    # 根拠のコメントが、CI の判定で読める形であることを、取り下げが効くかで確かめる
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    dismissed "$HEAD_SHA" || die "取り下げが効かない"
    printf 'package a\n\n// 足した行\nfunc first() {\n\trun()\n}\n\nfunc second() {\n\trun()\n}\n' >a.go
    git add -A && git commit -q -m '行を足す'
    dismissed "$(git rev-parse HEAD)" || die "行がずれただけで、取り下げが効かなくなる"
    sed -i 's/^func second() {$/&\n\tstop()/' a.go
    git add -A && git commit -q -m '根拠のコードを変える'
    ! dismissed "$(git rev-parse HEAD)" || die "根拠のコードが変わっても、取り下げが効いている"
}
# 使い方: dismissed <コミット>   Issue 1 が、そのコミットで取り下げ済みと判定されるか
dismissed() {
    store 'open my $o, ">", "$dir/issues" or die; print $o $J->encode({ data => { repository => { issues => { nodes => $s->{issues} } } } }); close $o'
    echo '{"status":"recorded","change":"c"}' >"$FAKE_DIR/old"
    : >"$FAKE_DIR/merged"
    perl "$FINDINGS" decide --state="$FAKE_DIR/old" --issues="$FAKE_DIR/issues" --accounts="$TOP/.github/vuln-review/claude-accounts" \
        --merged="$FAKE_DIR/merged" --pr=7 --head="$1" --base="$1" --tree="$1" --change=x --need=false --again=false |
        grep '"action":"none"' >/dev/null
}
t_evidence_refused() {
    echo '根拠' >"$FAKE_DIR/text"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/text" a.go:99
    expect 1 "根拠の場所を、PR の head から読めません: a.go:99"
    run_script evidence 1 --pr 8 --text "$FAKE_DIR/text" a.go:8
    expect 1 "PR を読めません"
    store '$s->{prs}{8} = $s->{prs}{7}'
    run_script evidence 1 --pr 8 --text "$FAKE_DIR/text" a.go:8
    expect 1 "Issue 1 は、PR 8 の指摘ではありません"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/none" a.go:8
    expect 1 "根拠の文のファイルが無いか、空です"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/text"
    expect 64
    echo 'POST' >"$FAKE_DIR/fail"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/text" a.go:8
    expect 1 "根拠のコメントを書けません"
    rm "$FAKE_DIR/fail"
    [ -z "$(store 'show(issue(1)->{comments}{nodes}[0]{body})')" ] || die "断ったのにコメントを書いた"
}

claude_side() {
    git update-ref refs/remotes/origin/main HEAD
    export FAKE_ACTOR=DogisRiki-bot
    printf '攻撃の説明\n' >"$FAKE_DIR/text"
}
t_evidence_main() {
    claude_side
    run_script evidence 1 --text "$FAKE_DIR/text" a.go:4
    expect 0 "https://github.com/o/f/issues/1"
    run_script evidence 1 --text "$FAKE_DIR/text" a.go:99
    expect 1 "根拠の場所を、origin/main から読めません: a.go:99"
    run_script evidence 1 --text "$FAKE_DIR/text"
    expect 0 "根拠を書きました"
    store 'issue(1)->{body} = "印の無い本文"'
    run_script evidence 1 --text "$FAKE_DIR/text"
    expect 1 "Issue 1 は、指摘ではありません"
}
t_report() {
    claude_side
    run_script report --kind authorization --place a.go:4 --title '権限の確認が無い' --text "$FAKE_DIR/text"
    expect 0 "起票しました: vuln-2「権限の確認が無い」" "https://github.com/o/f/issues/2" "着手のコマンド: /start vuln-2"
    [ "$(store 'show(join ",", map { $_->{name} } @{ issue(2)->{labels}{nodes} })')" = origin/existing ] || die "ラベルが違う"
    run_script report --kind authorization --place a.go:4 --title '別の題名' --text "$FAKE_DIR/text"
    expect 0 "同じ脆弱性の Issue があります: vuln-2"
    store 'act(2, "close", "owner-user", "NOT_PLANNED")'
    run_script report --kind authorization --place a.go:4 --title '別の題名' --text "$FAKE_DIR/text"
    expect 0 "開発者が、同じものを脆弱性ではないとして閉じています: vuln-2"
    run_script report --kind authorization --setting 'AWS のコンソールの設定' --title '設定' --text "$FAKE_DIR/text"
    expect 0 "起票しました: vuln-3"
    [ "$(store 'show(scalar @{ $s->{issues} })')" = 3 ] || die "Issue の数が違う"
}
t_report_refused() {
    claude_side
    run_script report --kind authorization --place a.go:99 --title '題名' --text "$FAKE_DIR/text"
    expect 1 "場所のコードを読めません"
    run_script report --kind authorization --place a.go:4 --title '題名' --text "$FAKE_DIR/none"
    expect 1 "文のファイルが無いか、空です"
    echo 'POST repos/o/f/issues$' >"$FAKE_DIR/fail"
    run_script report --kind authorization --place a.go:4 --title '題名' --text "$FAKE_DIR/text"
    expect 1 "起票できません"
    expect_not "攻撃の説明"
}
t_report_place_file() {
    local body
    claude_side
    # Windows で書いたファイルの形(行末が CRLF)に、空の行と前後の空白を加える
    printf '\r\n  a.go:4 \r\n\r\n' >"$FAKE_DIR/places"
    run_script report --kind authorization --place-file "$FAKE_DIR/places" --title '権限の確認が無い' --text "$FAKE_DIR/text"
    expect 0 "起票しました: vuln-2「権限の確認が無い」" "https://github.com/o/f/issues/2" "着手のコマンド: /start vuln-2"
    body=$(store 'show(issue(2)->{body})')
    [[ "$body" == *'- 場所: `a.go:4`'* ]] || die "本文の場所が違う: $body"
    run_script report --kind authorization --place a.go:4 --title '別の題名' --text "$FAKE_DIR/text"
    expect 0 "同じ脆弱性の Issue があります: vuln-2"
    start && claude_side
    run_script report --kind authorization --place a.go:4 --title '権限の確認が無い' --text "$FAKE_DIR/text"
    expect 0 "起票しました: vuln-2"
    [ "$(store 'show(issue(2)->{body})')" = "$body" ] || die "--place で起票した本文と違う: $body"
    # gate-guard が引数に書くとブロックする、保護対象のパスのファイルの場所
    mkdir -p .claude/hooks && printf '#!/bin/bash\nexit 0\n' >.claude/hooks/sample.sh
    git add -A && git commit -q -m 'フックを置く'
    claude_side
    printf '.claude/hooks/sample.sh:2\n' >"$FAKE_DIR/places"
    run_script report --kind other --place-file "$FAKE_DIR/places" --title 'フックの確認が無い' --text "$FAKE_DIR/text"
    expect 0 "起票しました: vuln-3「フックの確認が無い」"
    body=$(store 'show(issue(3)->{body})')
    [[ "$body" == *'- 場所: `.claude/hooks/sample.sh:2`'* ]] || die "本文の場所が違う: $body"
}
t_evidence_place_file() {
    local both
    claude_side
    run_script evidence 1 --text "$FAKE_DIR/text" a.go:4 a.go:8
    expect 0 "根拠を書きました"
    both=$(store 'show(issue(1)->{comments}{nodes}[0]{body})')
    printf 'a.go:4\na.go:8\n' >"$FAKE_DIR/places"
    run_script evidence 1 --text "$FAKE_DIR/text" --place-file "$FAKE_DIR/places"
    expect 0 "根拠を書きました"
    [ "$(store 'show(issue(1)->{comments}{nodes}[1]{body})')" = "$both" ] || die "ファイルの2つの場所が、引数の2つの場所と同じに記録されない"
    printf 'a.go:8\n' >"$FAKE_DIR/places"
    run_script evidence 1 --text "$FAKE_DIR/text" --place-file "$FAKE_DIR/places" a.go:4
    expect 0 "根拠を書きました"
    [ "$(store 'show(issue(1)->{comments}{nodes}[2]{body})')" = "$both" ] || die "引数の場所とファイルの場所を合わせて記録しない"
    run_script evidence 1 --text "$FAKE_DIR/text" a.go:4
    [ "$(store 'show(issue(1)->{comments}{nodes}[3]{body})')" != "$both" ] || die "場所が1つでも2つでも、同じコメントになる"
}
t_place_file_refused() {
    claude_side
    run_script report --kind authorization --place-file "$FAKE_DIR/none" --title '題名' --text "$FAKE_DIR/text"
    expect 1 "場所のファイルがありません"
    printf '\n \r\n' >"$FAKE_DIR/places"
    run_script report --kind authorization --place-file "$FAKE_DIR/places" --title '題名' --text "$FAKE_DIR/text"
    expect 1 "場所のファイルに、場所が書かれていません"
    run_script evidence 1 --pr 7 --text "$FAKE_DIR/text" --place-file "$FAKE_DIR/places"
    expect 1 "場所のファイルに、場所が書かれていません"
    printf 'a.go:4\na.go:8\n' >"$FAKE_DIR/places"
    run_script report --kind authorization --place-file "$FAKE_DIR/places" --title '題名' --text "$FAKE_DIR/text"
    expect 1 "場所を1つだけ書いてください"
    run_script report --kind authorization --place a.go:4 --place-file "$FAKE_DIR/places" --title '題名' --text "$FAKE_DIR/text"
    expect 64 "使い方"
    run_script report --kind authorization --setting '設定の場所' --place-file "$FAKE_DIR/places" --title '題名' --text "$FAKE_DIR/text"
    expect 64 "使い方"
    run_script evidence 1 --text "$FAKE_DIR/text" --place-file "$FAKE_DIR/none"
    expect 1 "場所のファイルがありません"
    run_script evidence 1 --text "$FAKE_DIR/text" --place-file
    expect 64 "使い方"
    printf 'a.go:99\n' >"$FAKE_DIR/places"
    run_script evidence 1 --text "$FAKE_DIR/text" --place-file "$FAKE_DIR/places"
    expect 1 "根拠の場所を、origin/main から読めません: a.go:99"
    [ "$(store 'show(scalar @{ $s->{issues} })')" = 1 ] || die "断ったのに起票した"
    [ -z "$(store 'show(issue(1)->{comments}{nodes}[0]{body})')" ] || die "断ったのにコメントを書いた"
}
t_fix_and_issue() {
    claude_side
    run_script fix 1 --branch fix/a --result pass --text "$FAKE_DIR/text"
    expect 0 "vuln-1 に、直すブランチと合否を書きました"
    run_script issue 1
    expect 0 "# vuln-1: 題名です" "状態: 開いている" "場所の種類: アプリのコード" "ブランチ \`fix/a\` で直します" "攻撃の説明"
    expect_not "<!-- vuln-"
    store 'act(1, "close", "keirekipro-ci", "COMPLETED")'
    run_script fix 1 --branch fix/a --result pass --text "$FAKE_DIR/text"
    expect 1 "vuln-1 は閉じています"
    run_script issue 1
    expect 0 "状態: 直ったものとして閉じた"
    run_script issue 9
    expect 1 "vuln-9 は、脆弱性の Issue として読めません"
}
t_close() {
    claude_side
    run_script close 1 --text "$FAKE_DIR/text"
    expect 1 "直した PR がマージされると、CI が閉じます"
    run_script report --kind authorization --setting 'AWS のコンソールの設定' --title '設定' --text "$FAKE_DIR/text"
    run_script close 2 --text "$FAKE_DIR/text"
    expect 0 "vuln-2 を閉じました"
    [ "$(store 'show(issue(1)->{state} . " " . issue(2)->{state} . " " . issue(2)->{stateReason} . " " . issue(2)->{comments}{nodes}[0]{body})')" = "OPEN CLOSED COMPLETED 攻撃の説明" ] ||
        die "閉じ方が違う"
}

t_operated() {
    run_script operated 7
    [[ "$RC $OUT" =~ ^0\ 20[0-9TZ:-]+\ -$ ]] || die "操作の前の行が違う: $RC $OUT"
    store 'act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    run_script operated 7
    [[ "$OUT" == *" -" ]] || die "Claude のアカウントの操作を数えた: $OUT"
    store 'act(1, "reopen", "owner-user")'
    run_script operated 7
    [[ "$RC $OUT" =~ ^0\ 20[0-9TZ:-]+\ 20[0-9TZ:-]+$ ]] || die "開発者の操作の行が違う: $RC $OUT"
    store '$s->{files} = {}'
    run_script operated 7
    [ "$RC $OUT" = "0 - -" ] || die "結果が無いときの行が違う: $RC $OUT"
    echo graphql >"$FAKE_DIR/fail"
    store '$s->{files}{7} = { content => $ENV{CONTENT}, sha => "sha1" }'
    run_script operated 7
    expect 1 "脆弱性の Issue を読めません"
}

t_usage() {
    for args in "" "show" "show x" "show 7 8" "other 7" "report" "issue vuln-1"; do
        # shellcheck disable=SC2086
        run_script $args
        expect 64 "使い方"
    done
    [ ! -e "$FAKE_DIR/gh.log" ] || die "使い方の誤りなのに gh を呼んだ"
}

run_test "結果と、指摘の Issue の番号、題名、状態、本文を出す" t_show
run_test "古い head を判定した結果であることを示す" t_show_old_head
run_test "CI が審査をやめたときは、今の head を審査していないことを示す" t_show_halt
run_test "ほかの PR の審査で起票した Issue を見分ける" t_show_other_pr
run_test "審査が済まなかったときは、理由と、起票されない指摘を出す" t_show_incomplete
run_test "結果がまだ無いことを示す" t_show_none
run_test "非公開のリポジトリを読めないことと、結果が無いことを区別する" t_show_no_access
run_test "GitHub を読めなければ 1 で終わる" t_show_unreadable
run_test "根拠のコメントを書き、根拠のコードが変わるまで取り下げが効く" t_evidence
run_test "場所か PR か根拠の文が違えば、コメントを書かない" t_evidence_refused
run_test "PR の番号が無ければ、origin/main のコードで根拠を書く" t_evidence_main
run_test "見つけた脆弱性を起票し、同じものは起票しない" t_report
run_test "場所を読めないか、書けなければ、起票の失敗を伝える" t_report_refused
run_test "ファイルに書いた場所で、--place と同じ Issue を起票する" t_report_place_file
run_test "ファイルに書いた場所を、引数の場所と同じに根拠のコメントに書く" t_evidence_place_file
run_test "場所のファイルが無いか、場所の数が違えば、起票もコメントもしない" t_place_file_refused
run_test "直すブランチと合否を書き、Issue の中身を読む" t_fix_and_issue
run_test "手で直した設定の Issue だけを閉じる" t_close
run_test "開発者の操作だけを、時刻で出す" t_operated
run_test "使い方の誤りは 64 で終わる" t_usage

printf '\n%d 件成功、%d 件失敗\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
