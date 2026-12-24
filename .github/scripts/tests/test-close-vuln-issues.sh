#!/usr/bin/env bash
# =====================================================================
# close-vuln-issues.sh とワークフロー close-vuln-issues.yaml の自動テスト
#
# gh は偽物(同じフォルダの fake-findings-gh.pl)に替える。PR の状態のファイルと、直すブランチの記録は、vuln-findings.pl で作る。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
# perl に渡す式と Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS_DIR="$(dirname "$TESTS_DIR")"
FINDINGS="$SCRIPTS_DIR/vuln-findings.pl"
WORKFLOW="$(cd "$TESTS_DIR/../.." && pwd)/workflows/close-vuln-issues.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C STATE_KEY=test-key FAKE_DIR="$WORK" VULN_STATE_WAIT=0
H=1111111111111111111111111111111111111111
TREE=2222222222222222222222222222222222222222
LATER=2099-01-01T00:00:00Z

mkdir -p "$WORK/bin" "$WORK/root/.github/vuln-review"
printf '#!/usr/bin/env bash\nexec perl "%s" "$@"\n' "$TESTS_DIR/fake-findings-gh.pl" >"$WORK/bin/gh"
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"
echo DogisRiki-bot >"$WORK/root/.github/vuln-review/claude-accounts"
echo '合否の中身' >"$WORK/verdict"

store() { perl "$TESTS_DIR/fake-findings-gh.pl" store "$1"; }

# 使い方: issue_of <場所の種類> <場所> <ブランチ> <合否>   Claude が起票し、直すブランチを書いた Issue を足す
issue_of() {
    COMMENT=$(perl "$FINDINGS" fix --branch="$3" --result="$4" --text="$WORK/verdict" | perl -MJSON::PP -0777 -ne 'print JSON::PP->new->decode($_)->{body}')
    export COMMENT
    store "my \$n = @{ \$s->{issues} } + 1; my \$at = tick();
        push @{ \$s->{issues} }, { number => \$n, title => 't', state => 'OPEN', createdAt => \$at, author => actor('DogisRiki-bot'),
            body => '<!-- vuln-report v1 {\"anchor\":null,\"area\":\"$1\",\"kind\":\"xss\",\"place\":\"$2\",\"tree\":\"$TREE\"} -->',
            labels => { nodes => [ { name => 'origin/existing' } ] }, comments => { nodes => [] }, timelineItems => { nodes => [] } };
        act(\$n, 'comment', 'DogisRiki-bot', \$ENV{COMMENT})"
}

# 使い方: merged <PR の番号> <ブランチ> <マージの時刻か空> <変えたファイル…>
merged() {
    local number="$1" branch="$2" at="$3" files
    shift 3
    files=$(printf "'%s'," "$@")
    store "\$s->{prs}{$number} = { state => 'closed', number => $number, merged_at => '$at' || undef, files => [ $files ],
        head => { sha => '$H', ref => '$branch', repo => { full_name => 'o/r' } }, base => { ref => 'main', repo => { full_name => 'o/r' } } }"
}

# 使い方: judged <PR の番号> <Issue番号> <gone|remains|unknown>   CI が PR に保存した審査の状態を作る
judged() {
    echo "{\"id\":\"AAAAA\",\"pr\":$1,\"head\":\"$H\",\"base\":\"$H\",\"tree\":\"$TREE\",\"change\":\"c\",\"halt\":\"\",\"remaining_count\":0,\"incomplete_count\":0,\"parts\":1,\"targets\":\"$2\"}" >"$WORK/meta.json"
    echo '{"status":"recorded","findings":[],"reasons":[],"reports":[]}' >"$WORK/outcome.json"
    echo '{}' >"$WORK/state.json"
    echo "{\"status\":\"recorded\",\"ops\":[],\"created\":[],\"issues\":[],\"targets\":[{\"number\":$2,\"result\":\"$3\",\"text\":\"残りの中身\"}]}" >"$WORK/plan.json"
    CONTENT=$(perl "$FINDINGS" finish --meta="$WORK/meta.json" --outcome="$WORK/outcome.json" --state="$WORK/state.json" \
        --plan="$WORK/plan.json" --dir="$WORK" --path="prs/$1.md" --checked-at="$(perl "$FINDINGS" now)" --failed=false)
    export CONTENT
    store "\$s->{files}{$1} = { content => \$ENV{CONTENT}, sha => 'sha1' }"
}

reset() { rm -f "$WORK/store.json" "$WORK/gh.log" "$WORK/fail"; }
close_issues() {
    RC=0
    OUT=$(cd "$WORK/root" && GH_TOKEN=main-token FINDINGS_TOKEN=findings-token FINDINGS_REPO=o/f GITHUB_REPOSITORY=o/r \
        RUNNER_TEMP="$WORK" bash "$SCRIPTS_DIR/close-vuln-issues.sh" 2>&1) || RC=$?
}
issue_state() { store "show(issue($1)->{state} . ' ' . (issue($1)->{stateReason} // ''))"; }
comments() { store "show(scalar @{ issue($1)->{comments}{nodes} })"; }
expect_contains() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else ng "$1(無い文: [$3] 実際: [$2])"; fi; }
last_comment() { store "show(issue($1)->{comments}{nodes}[-1]{body})"; }

if want app; then
    reset
    issue_of app backend/a.go:1 fix/a pass
    close_issues
    expect_eq "直す PR がまだ無ければ、何も書かない" "$RC $(issue_state 1)$(comments 1)" "0 OPEN 1"
    QUIET="$OUT"
    merged 7 fix/a "" backend/a.go
    judged 7 1 gone
    close_issues
    expect_eq "マージされずに閉じた PR では閉じない" "$RC $(issue_state 1)$(comments 1)" "0 OPEN 1"
    merged 7 fix/a "$LATER" backend/a.go frontend/b.ts terraform/c.tf doc/日本語.md
    close_issues
    expect_eq "残っていないと審査された PR がマージされれば、直ったものとして閉じる" "$RC $(issue_state 1)" "0 CLOSED COMPLETED"
    expect_contains "本番に脆弱性が残ることと、要る作業を書く" "$(last_comment 1)" '`Terraform Apply` と `Production Release` を動かすまで、本番にはこの脆弱性が残ります。'
    expect_eq "ログの文は、閉じても同じ" "$OUT" "$QUIET"
    close_issues
    expect_eq "閉じたあとは、何も書かない" "$RC $(comments 1)" "0 2"

    reset
    issue_of app backend/a.go:1 fix/a pass
    merged 7 fix/a "$LATER" backend/a.go
    judged 7 1 remains
    close_issues
    close_issues
    expect_eq "残っていると審査されれば、開いたままにし、1回だけ書く" "$RC $(issue_state 1)$(comments 1)" "0 OPEN 2"
    expect_contains "残っている中身を書く" "$(last_comment 1)" "残りの中身"
    expect_eq "ログの文は、閉じないときも同じ" "$OUT" "$QUIET"

    reset
    issue_of app backend/a.go:1 fix/a pass
    merged 7 fix/a "$LATER" backend/a.go
    close_issues
    expect_eq "審査の記録が無ければ、出荷の前の合否が合格でも閉じない" "$RC $(issue_state 1)" "0 OPEN "

    reset
    issue_of app backend/a.go:1 fix/a pass
    merged 7 fix/a "$LATER" backend/a.go
    judged 7 1 gone
    store '$s->{unseen}{ sprintf "%040d", 7 } = 1'
    close_issues
    expect_eq "push の記録がまだ見えなければ、何も書かずに失敗で終わる" "$RC $(issue_state 1)$(comments 1)" "1 OPEN 1"
    store 'delete $s->{unseen}'
    close_issues
    expect_eq "push の記録が見えれば、次の実行で閉じる" "$RC $(issue_state 1)" "0 CLOSED COMPLETED"
fi

if want outside_app; then
    reset
    issue_of aws terraform/a.tf:1 fix/a pass
    issue_of dev .github/a.sh:1 fix/b fail
    issue_of dev .github/a.sh:2 fix/c pass
    merged 7 fix/a "$LATER" terraform/a.tf
    merged 8 fix/b "$LATER" .github/a.sh
    merged 9 fix/c "$LATER" .github/a.sh
    close_issues
    expect_eq "アプリのコードでない脆弱性は、出荷の前の審査が合格のときだけ閉じる" \
        "$RC $(issue_state 1),$(issue_state 2),$(issue_state 3)" "0 CLOSED COMPLETED,OPEN ,CLOSED COMPLETED"
    expect_contains "本番に出す作業が要らなければ、そう書く" "$(last_comment 3)" "本番に出す作業は要りません。"
fi

if want same_branch; then
    reset
    issue_of dev .github/a.sh:1 fix/a pass
    merged 7 fix/a 2000-01-01T00:00:00Z .github/a.sh
    close_issues
    expect_eq "記録の前にマージされた、同じ名前のブランチの PR では閉じない" "$RC $(issue_state 1)" "0 OPEN "
    merged 8 fix/a "$LATER" .github/a.sh
    store '$s->{prs}{8}{base}{ref} = "feat/x"'
    close_issues
    expect_eq "main のほかへマージされた PR では閉じない" "$RC $(issue_state 1)" "0 OPEN "
    store '$s->{prs}{8}{base}{ref} = "main"'
    close_issues
    expect_eq "記録のあとの PR で閉じる" "$RC $(issue_state 1)" "0 CLOSED COMPLETED"
    expect_contains "閉じた PR の番号を書く" "$(last_comment 1)" "https://github.com/o/r/pull/8"
fi

if want failures; then
    for broken in graphql 'r/pulls$' 'pulls/7/files' 'o/f/commits' 'o/f/activity' 'contents/prs' 'POST repos/o/f/issues' 'PATCH repos/o/f'; do
        reset
        issue_of app backend/a.go:1 fix/a pass
        issue_of dev .github/a.sh:1 fix/a pass
        merged 7 fix/a "$LATER" backend/a.go
        judged 7 1 gone
        echo "$broken" >"$WORK/fail"
        close_issues
        expect_eq "$broken に失敗すれば、失敗で終わり、閉じない" "$RC $(issue_state 1)" "1 OPEN "
        rm "$WORK/fail"
        close_issues
        expect_eq "$broken の失敗のあと、次の実行で閉じ、コメントは1回だけ書く" \
            "$RC $(issue_state 1),$(issue_state 2) $(comments 1)" "0 CLOSED COMPLETED,CLOSED COMPLETED 2"
    done
fi

if want workflow; then
    if perl -0777 -ne '
        my @want = (
            qr/^on:\n  push:\n    branches: \[main\]\n  schedule:\n    - cron: .*\n  workflow_dispatch:\n\n/m,
            qr/^permissions: \{\}$/m,
            qr/^  group: close-vuln-issues\n  cancel-in-progress: false$/m,
            qr/^    permissions:\n      contents: read\n      pull-requests: read\n    timeout-minutes: 15\n/m,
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
