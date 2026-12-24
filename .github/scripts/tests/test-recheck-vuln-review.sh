#!/usr/bin/env bash
# =====================================================================
# recheck-vuln-review.sh とワークフロー vuln-review-recheck.yaml の自動テスト
#
# gh は偽物(同じフォルダの fake-findings-gh.pl)に替える。PR 7 の状態のファイルと Issue は、vuln-findings.pl で作る。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
# perl に渡す式と Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS_DIR="$(dirname "$TESTS_DIR")"
FINDINGS="$SCRIPTS_DIR/vuln-findings.pl"
WORKFLOW="$(cd "$TESTS_DIR/../.." && pwd)/workflows/vuln-review-recheck.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C STATE_KEY=test-key FAKE_DIR="$WORK" VULN_STATE_WAIT=0
H=1111111111111111111111111111111111111111
TREE=2222222222222222222222222222222222222222
OLD=2020-01-01T00:00:00Z

mkdir -p "$WORK/bin" "$WORK/root/.github/vuln-review"
printf '#!/usr/bin/env bash\nexec perl "%s" "$@"\n' "$TESTS_DIR/fake-findings-gh.pl" >"$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
echo DogisRiki-bot >"$WORK/root/.github/vuln-review/claude-accounts"

store() { perl "$TESTS_DIR/fake-findings-gh.pl" store "$1"; }

# 使い方: finding <PR の番号> <origin>   CI が作った指摘の Issue を足す
finding() {
    store "my \$n = @{ \$s->{issues} } + 1; my \$at = tick();
        push @{ \$s->{issues} }, { number => \$n, title => 't', state => 'OPEN', createdAt => \$at, author => actor('keirekipro-ci'),
            body => '<!-- vuln-finding v1 {\"anchor\":null,\"kind\":\"xss\",\"origin\":\"$2\",\"place\":\"a.ts:1\",\"pr\":$1,\"tree\":\"$TREE\"} -->',
            labels => { nodes => [ { name => 'origin/$2' } ] }, comments => { nodes => [] }, timelineItems => { nodes => [] } }"
}

# PR 7 が、指摘の Issue 1 で赤になっている状態を作る
start() {
    rm -f "$WORK/store.json" "$WORK/gh.log" "$WORK/fail"
    finding 7 pr
    store "\$s->{prs}{7} = { state => 'open', number => 7, head => { sha => '$H', ref => 'feat/a', repo => { full_name => 'o/r' } },
        base => { repo => { full_name => 'o/r' } }, user => { login => 'someone' }, labels => [] };
        \$s->{checks}{'$H'} = [ { id => 9, status => 'completed', conclusion => 'failure', started_at => '$OLD', check_suite => { id => 42 } } ]"
    echo "{\"id\":\"AAAAA\",\"pr\":7,\"head\":\"$H\",\"base\":\"$H\",\"tree\":\"$TREE\",\"change\":\"c\",\"halt\":\"\",\"remaining_count\":0,\"incomplete_count\":0,\"parts\":1}" >"$WORK/meta.json"
    echo '{"status":"remaining","findings":[],"reasons":[],"reports":[]}' >"$WORK/outcome.json"
    echo '{}' >"$WORK/state.json"
    echo '{"status":"remaining","ops":[],"created":[],"issues":[{"number":1,"kind":"xss","place":"a.ts:1","origin":"pr","blocking":1}]}' >"$WORK/plan.json"
    CONTENT=$(perl "$FINDINGS" finish --meta="$WORK/meta.json" --outcome="$WORK/outcome.json" --state="$WORK/state.json" \
        --plan="$WORK/plan.json" --dir="$WORK" --path=prs/7.md --checked-at="$(perl "$FINDINGS" now)" --failed=false)
    export CONTENT
    store '$s->{files}{7} = { content => $ENV{CONTENT}, sha => "sha1" }'
}

recheck() {
    : >"$WORK/out"
    RC=0
    OUT=$(cd "$WORK/root" && GH_TOKEN=main-token FINDINGS_TOKEN=findings-token FINDINGS_REPO=o/f GITHUB_REPOSITORY=o/r \
        RUNNER_TEMP="$WORK" GITHUB_OUTPUT="$WORK/out" bash "$SCRIPTS_DIR/recheck-vuln-review.sh" 2>&1) || RC=$?
}
count() { grep -c -- "$1" "$WORK/gh.log" || true; }
issue_state() { store "show(issue($1)->{state})"; }

if want operated; then
    start
    recheck
    expect_eq "操作が無ければ動かし直さず、次の実行を続ける" "$RC $(count /rerun) $(cat "$WORK/out")" "0 0 watch=true"
    QUIET="$OUT"
    store 'act(1, "comment", "owner-user", "x"); act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    recheck
    expect_eq "Claude のアカウントの操作では動かし直さない" "$RC $(count /rerun)" "0 0"
    store 'act(1, "reopen", "owner-user"); act(1, "close", "owner-user", "NOT_PLANNED")'
    recheck
    expect_eq "開発者が操作すれば、このリポジトリのトークンで検査を動かし直す" "$RC $(count '^main-token .*runs/5000/rerun$')" "0 1"
    expect_eq "ログの文は、動かし直しても同じ" "$OUT" "$QUIET"
    store "\$s->{checks}{'$H'}[0]{started_at} = '2099-01-01T00:00:00Z'"
    recheck
    expect_eq "操作のあとに始まった検査は動かし直さない" "$RC $(count /rerun)" "0 1"
fi

if want dispatch; then
    for change in '{user}{login} = "dependabot[bot]"' '{head}{repo}{full_name} = "x/r"' '{head}{ref} = "canary/a"' '{labels} = [ { name => "canary" } ]'; do
        start
        store "\$s->{prs}{7}$change; act(1, 'close', 'owner-user', 'NOT_PLANNED')"
        recheck
        expect_eq "検査に秘密の値が渡らない PR では、審査のワークフローを動かす: $change" \
            "$RC $(count /rerun) $(count 'workflow run vuln-review-ci.yaml --repo o/r --ref main -f pr=7')" "0 0 1"
    done
fi

if want abandoned; then
    start
    finding 8 pr
    finding 8 existing
    finding 8 unknown
    finding 9 pr
    finding 8 unknown
    store 'act(4, "label", "owner-user", "origin/existing");
        $s->{prs}{8} = { state => "closed", number => 8, merged_at => undef };
        $s->{prs}{9} = { state => "closed", number => 9, merged_at => "2026-01-01T00:00:00Z" }'
    recheck
    expect_eq "成功で終わる" "$RC" "0"
    expect_eq "開いている PR の指摘は閉じない" "$(issue_state 1)" "OPEN"
    expect_eq "マージされずに閉じた PR が作った指摘を閉じる" "$(issue_state 2) $(store 'show(issue(2)->{stateReason})')" "CLOSED COMPLETED"
    expect_eq "前からあった指摘は閉じない" "$(issue_state 3)" "OPEN"
    expect_eq "開発者が「前からあった」に直した指摘は閉じない" "$(issue_state 4)" "OPEN"
    expect_eq "マージされた PR の指摘は閉じない" "$(issue_state 5)" "OPEN"
    expect_eq "前からあったかを決められない指摘は閉じない" "$(issue_state 6)" "OPEN"
fi

if want no_state; then
    start
    store '$s->{files} = {}'
    recheck
    expect_eq "審査の結果を持つ PR が開いていなければ、次の実行を続けない" "$RC $(cat "$WORK/out")" "0 watch=false"
    start
    store '$s->{prs}{7}{state} = "closed"; $s->{prs}{7}{merged_at} = "2026-01-01T00:00:00Z"'
    recheck
    expect_eq "PR が閉じれば、次の実行を続けない" "$RC $(cat "$WORK/out")" "0 watch=false"
fi

if want failures; then
    for broken in graphql 'pulls$' 'pulls/8' 'o/f/commits' 'o/f/activity' 'contents/prs' '/rerun$' 'PATCH repos/o/f'; do
        start
        finding 8 pr
        store 'act(1, "close", "owner-user", "NOT_PLANNED"); $s->{prs}{8} = { state => "closed", number => 8 }'
        echo "$broken" >"$WORK/fail"
        recheck
        expect_eq "$broken に失敗すれば、失敗で終わる" "$RC" "1"
    done
    start
    store 'use MIME::Base64; $s->{files}{7}{content} = encode_base64("<!-- vuln-review-ci-state {\"checked_at\":\"2000-01-01T00:00:00Z\"} -->\n"); act(1, "close", "owner-user", "NOT_PLANNED")'
    recheck
    expect_eq "署名の合わない状態のファイルの時刻は使わない" "$RC $(count /rerun)" "0 0"
    start
    store 'act(1, "close", "owner-user", "NOT_PLANNED"); pushed(7, "someone", "push", $s->{files}{7}{content})'
    recheck
    expect_eq "CI のほかが push した状態のファイルの時刻は使わない" "$RC $(count /rerun)" "0 0"
    : >"$WORK/root/.github/vuln-review/claude-accounts"
    recheck
    expect_eq "Claude のアカウントの一覧が空なら、失敗で終わる" "$RC" "1"
fi

if want workflow; then
    if perl -0777 -ne '
        my @want = (
            qr/^on:\n  workflow_run:.*\n    workflows: \[Vulnerability Review, Vulnerability Review CI\]\n    types: \[completed\]\n  schedule:\n    - cron: .*\n  workflow_dispatch:\n\n/m,
            qr/^permissions: \{\}$/m,
            qr/^  group: vuln-review-recheck\n  cancel-in-progress: false$/m,
            qr/^    permissions:\n      actions: write\n      checks: read\n      contents: read\n      pull-requests: read\n    timeout-minutes: 30\n/m,
        );
        my $text = $_;
        my @missing = map { "$_" } grep { $text !~ $_ } @want;
        my @refs = $text =~ /^\s+ref: (.*)$/mg;
        push @missing, "main のほかを取り出している: @refs" unless "@refs" eq "main";
        if (@missing) { print "$_\n" for @missing; exit 1 }
    ' "$WORKFLOW" >"$WORK/workflow.out" 2>&1; then
        ok "ワークフローは、main のファイルだけを動かし、要る権限だけを持つ"
    else
        ng "ワークフローは、main のファイルだけを動かし、要る権限だけを持つ: $(cat "$WORK/workflow.out")"
    fi
fi

finish_tests
