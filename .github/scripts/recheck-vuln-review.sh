#!/usr/bin/env bash
# =====================================================================
# 開発者が指摘の Issue を操作したあとに、検査 vuln-review を動かし直す
#
# 使い方: bash recheck-vuln-review.sh
#   main を取り出した作業フォルダの最上位で動かす。ワークフロー vuln-review-recheck.yaml が10分ごとに呼ぶ。
#   環境変数: GH_TOKEN(検査を動かし直すトークン) FINDINGS_TOKEN(非公開のリポジトリのトークン) FINDINGS_REPO
#     GITHUB_REPOSITORY STATE_KEY RUNNER_TEMP GITHUB_OUTPUT
#
# すること
#   1. 開いている PR ごとに、前の判定のあとに、人がその PR の指摘の Issue を閉じる、開き直す、ラベルを付ける、
#      外すのどれかをしたかを調べ、していれば検査を動かし直す。検査に秘密の値が渡らない PR(ほかのリポジトリの
#      ブランチの PR と、Dependabot の PR と、カナリアの PR)では、代わりに vuln-review-ci.yaml を動かす
#   2. マージされずに閉じた PR の指摘の Issue のうち、前からあったものでないものを閉じる。その脆弱性は main に無い
#   3. GITHUB_OUTPUT に watch=<true|false> を書く。審査の結果を持つ PR が開いている間は、true にする
#
# ログには、どの PR に指摘があるかも、どの Issue を閉じたかも出さない。
#
# 終了コード: 0 は成功。1 は失敗(読めなかったものか、動かし直せなかったものがある)
#
# テスト: .github/scripts/tests/test-recheck-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

DIR="$(cd "$(dirname "$0")" && pwd)"
FINDINGS="$DIR/vuln-findings.pl"
ACCOUNTS=.github/vuln-review/claude-accounts

fail() {
    echo "::error::recheck-vuln-review: $1"
    exit 1
}

for name in FINDINGS_TOKEN FINDINGS_REPO GITHUB_REPOSITORY STATE_KEY RUNNER_TEMP GITHUB_OUTPUT; do
    [ -n "${!name:-}" ] || fail "環境変数 $name がありません"
done
WORK=$(mktemp -d "$RUNNER_TEMP/vuln-recheck.XXXXXX") || fail "作業のフォルダを作れません"

findings_api() { GH_TOKEN="$FINDINGS_TOKEN" gh api "$@"; }

# 開いている PR を「<番号> <direct|dispatch>」の形で1行ずつ出す。direct は、検査をそのまま動かし直せる PR である
read -r -d '' PRS_PERL <<'PERL' || true
    my $json = JSON::PP->new->utf8;
    $json->incr_parse(do { local $/; <STDIN> });
    while (defined(my $page = $json->incr_parse)) {
        ref $page eq "ARRAY" or exit 2;
        for my $p (@$page) {
            my $head = ref $p->{head}{repo} eq "HASH" ? $p->{head}{repo}{full_name} // "" : "";
            my $canary = ($p->{head}{ref} // "") =~ m{\Acanary/} || grep { ($_->{name} // "") eq "canary" } @{ $p->{labels} || [] };
            my $direct = $head eq ($p->{base}{repo}{full_name} // "") && ($p->{user}{login} // "") ne "dependabot[bot]" && !$canary;
            print "$p->{number} ", $direct ? "direct" : "dispatch", "\n";
        }
    }
PERL

findings_api graphql --paginate -f owner="${FINDINGS_REPO%%/*}" -f name="${FINDINGS_REPO#*/}" \
    -f query="$(perl "$FINDINGS" query)" >"$WORK/issues.json" 2>/dev/null || fail "非公開のリポジトリの Issue を読めません"
gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=open&per_page=100" >"$WORK/prs.raw" 2>/dev/null || fail "PR の一覧を読めません"
perl -MJSON::PP -e "$PRS_PERL" <"$WORK/prs.raw" >"$WORK/prs" || fail "PR の一覧の形が違います"

failed=0
watch=false
while read -r pr way; do
    rc=0
    findings_api "repos/$FINDINGS_REPO/contents/prs/$pr.md" >"$WORK/state.raw" 2>"$WORK/state.err" || rc=$?
    if [ "$rc" -ne 0 ]; then
        grep -q 'HTTP 404' "$WORK/state.err" || failed=1
        continue
    fi
    watch=true
    if ! perl "$FINDINGS" state --path="prs/$pr.md" <"$WORK/state.raw" >"$WORK/state.json" 2>/dev/null ||
        ! operated_at=$(perl "$FINDINGS" operated --state="$WORK/state.json" --issues="$WORK/issues.json" \
            --accounts="$ACCOUNTS" --pr="$pr" 2>/dev/null); then
        failed=1
        continue
    fi
    [ -n "$operated_at" ] || continue
    if [ "$way" = direct ]; then
        bash "$DIR/rerun-vuln-review.sh" "$pr" "$operated_at" >/dev/null 2>&1 || failed=1
    else
        gh workflow run vuln-review-ci.yaml --repo "$GITHUB_REPOSITORY" --ref main -f pr="$pr" >/dev/null 2>&1 || failed=1
    fi
done <"$WORK/prs"

: >"$WORK/closed"
prs=$(perl "$FINDINGS" prs --issues="$WORK/issues.json" --accounts="$ACCOUNTS" 2>/dev/null) || fail "Issue の一覧を読めません"
for pr in $prs; do
    grep -q "^$pr " "$WORK/prs" && continue
    gh api "repos/$GITHUB_REPOSITORY/pulls/$pr" >"$WORK/pr.raw" 2>/dev/null || {
        failed=1
        continue
    }
    perl -MJSON::PP -e '
        my $p = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        exit(($p->{state} // "") eq "closed" && !defined $p->{merged_at} ? 0 : 1);
    ' <"$WORK/pr.raw" && echo "$pr" >>"$WORK/closed"
done
abandoned=$(perl "$FINDINGS" abandoned --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --closed="$WORK/closed" 2>/dev/null) ||
    fail "Issue の一覧を読めません"
for number in $abandoned; do
    if ! findings_api --method PATCH "repos/$FINDINGS_REPO/issues/$number" -f state=closed -f state_reason=completed >/dev/null 2>&1 ||
        ! findings_api --method POST "repos/$FINDINGS_REPO/issues/$number/comments" \
            -f body="PR がマージされずに閉じ、この脆弱性は main に入らなかったので閉じました。" >/dev/null 2>&1; then
        failed=1
    fi
done

echo "watch=$watch" >>"$GITHUB_OUTPUT"
[ "$failed" -eq 0 ] || fail "読めなかったものか、書けなかったものがあります。次の実行でもう一度調べます"
echo "脆弱性の審査の Issue の操作を調べました"
