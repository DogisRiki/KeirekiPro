#!/usr/bin/env bash
# =====================================================================
# 脆弱性を直した PR がマージされたあとに、非公開のリポジトリの Issue を閉じる
#
# 使い方: bash close-vuln-issues.sh
#   main を取り出した作業フォルダの最上位で動かす。ワークフロー close-vuln-issues.yaml が呼ぶ。
#   環境変数: GH_TOKEN(このリポジトリの PR を読むトークン) FINDINGS_TOKEN(非公開のリポジトリのトークン) FINDINGS_REPO
#     GITHUB_REPOSITORY STATE_KEY RUNNER_TEMP
#
# 直すブランチの名前は、Claude が push の前に、Issue のコメントに書いてある(.claude/scripts/ship/vuln-findings.sh の fix)。
# そのブランチの PR がマージされていれば、CI の審査か、出荷の前の審査の結果を読み、直っていれば Issue を閉じる。
# 直っていなければ、残っている中身を Issue に書き、開いたままにする。閉じるかどうかの決まりは、vuln-findings.pl の closing が持つ。
#
# 公開のログから、どの PR が脆弱性を直したかと、直していない脆弱性の数が分からないように、ログの文をいつも同じにする。
#
# 終了コード: 0 は成功。1 は失敗(読めなかったものか、書けなかったものがある)
#
# テスト: .github/scripts/tests/test-close-vuln-issues.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

DIR="$(cd "$(dirname "$0")" && pwd)"
FINDINGS="$DIR/vuln-findings.pl"
ACCOUNTS=.github/vuln-review/claude-accounts

fail() {
    echo "::error::close-vuln-issues: $1"
    exit 1
}

for name in FINDINGS_TOKEN FINDINGS_REPO GITHUB_REPOSITORY STATE_KEY RUNNER_TEMP; do
    [ -n "${!name:-}" ] || fail "環境変数 $name がありません"
done
WORK=$(mktemp -d "$RUNNER_TEMP/close-vuln.XXXXXX") || fail "作業のフォルダを作れません"

findings_api() { GH_TOKEN="$FINDINGS_TOKEN" gh api "$@"; }

# --paginate は、ページごとの配列を続けて出す
read -r -d '' PAGES_PERL <<'PERL' || true
    sub items {
        my $json = JSON::PP->new->utf8;
        $json->incr_parse(do { local $/; <STDIN> });
        my @all;
        while (defined(my $page = $json->incr_parse)) {
            ref $page eq "ARRAY" or exit 2;
            push @all, @$page;
        }
        return @all;
    }
PERL

# 使い方: merged_pr <ブランチ> <記録の時刻>   そのブランチから作り、記録のあとにマージされた PR のうち、最後の番号を出す
# 同じ名前のブランチを前にも使っていると、直す前の PR も見つかるので、時刻で分ける
merged_pr() {
    gh api --paginate "repos/$GITHUB_REPOSITORY/pulls?state=closed&base=main&head=${GITHUB_REPOSITORY%%/*}:$1&per_page=100" \
        >"$WORK/prs.raw" 2>/dev/null || return 1
    perl -MJSON::PP -e "$PAGES_PERL"'
        my ($branch, $at) = @ARGV;
        my @merged = sort { $a->{merged_at} cmp $b->{merged_at} }
            grep { ($_->{head}{ref} // "") eq $branch && ($_->{merged_at} // "") gt $at } items();
        print $merged[-1]{number} if @merged;
    ' "$1" "$2" <"$WORK/prs.raw"
}

# 使い方: close_issue <Issue番号> <場所の種類> <PR の番号>
close_issue() {
    local number="$1" area="$2" pr="$3" action
    echo '{}' >"$WORK/state.json"
    if [ "$area" = app ]; then
        bash "$DIR/read-vuln-state.sh" "$pr" "$WORK/state.json" 2>/dev/null || return 1
    fi
    gh api --paginate "repos/$GITHUB_REPOSITORY/pulls/$pr/files?per_page=100" >"$WORK/files.raw" 2>/dev/null || return 1
    perl -MJSON::PP -e "$PAGES_PERL"'
        for my $name (map { $_->{filename} } items()) { utf8::encode($name); print "$name\n" }
    ' <"$WORK/files.raw" >"$WORK/files" || return 1
    perl "$FINDINGS" closing --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --number="$number" --pr="$pr" \
        --state="$WORK/state.json" --files="$WORK/files" --repo="$GITHUB_REPOSITORY" >"$WORK/closing.json" 2>/dev/null || return 1
    action=$(perl -MJSON::PP -e '
        my $c = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        if (defined $c->{body}) {
            open my $out, ">:raw", $ARGV[0] or exit 1;
            print $out JSON::PP->new->utf8->encode({ body => $c->{body} });
            close $out or exit 1;
        }
        print $c->{action};
    ' "$WORK/comment.json" <"$WORK/closing.json") || return 1
    if [ -f "$WORK/comment.json" ]; then
        findings_api --method POST "repos/$FINDINGS_REPO/issues/$number/comments" --input "$WORK/comment.json" >/dev/null 2>&1 || return 1
    fi
    [ "$action" = close ] || return 0
    findings_api --method PATCH "repos/$FINDINGS_REPO/issues/$number" -f state=closed -f state_reason=completed >/dev/null 2>&1
}

findings_api graphql --paginate -f owner="${FINDINGS_REPO%%/*}" -f name="${FINDINGS_REPO#*/}" \
    -f query="$(perl "$FINDINGS" query)" >"$WORK/issues.json" 2>/dev/null || fail "非公開のリポジトリの Issue を読めません"
perl "$FINDINGS" fixes --issues="$WORK/issues.json" --accounts="$ACCOUNTS" >"$WORK/fixes" 2>/dev/null || fail "Issue の一覧を読めません"

failed=0
while read -r number area at branch; do
    rm -f "$WORK/comment.json"
    if ! pr=$(merged_pr "$branch" "$at"); then
        failed=1
        continue
    fi
    [ -n "$pr" ] || continue
    close_issue "$number" "$area" "$pr" </dev/null || failed=1
done <"$WORK/fixes"

[ "$failed" -eq 0 ] || fail "読めなかったものか、書けなかったものがあります。次の実行でもう一度調べます"
echo "マージされた PR と、脆弱性の Issue を照らしました"
