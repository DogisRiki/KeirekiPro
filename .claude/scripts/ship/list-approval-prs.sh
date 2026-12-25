#!/bin/bash
# =====================================================================
# 所有者の承認を待っている PR を出力する。/waiting のスキルが呼ぶ。GitHub からは読むだけで、何も書かない
#
# 使い方: bash .claude/scripts/ship/list-approval-prs.sh
# 出力: PR 1つにつき1行。項目はタブで区切る
#   <PR番号> <URL> <screen か -> <タイトル>
#   screen は、必須の検査 pre-merge-check が失敗していて、所有者が画面を確認してから承認する PR を表す
#
# 承認を待っている PR とは、必須の検査の結果がすべて出ていて、所有者が承認すればマージに進む PR である。
#   - 承認待ちのゲートの検査(.github/audit/required-checks.json で approval_gated が true の検査)のほかに、
#     失敗した必須の検査が無い
#   - reviewDecision が REVIEW_REQUIRED か、承認待ちのゲートの検査が失敗している
#   - main と競合していない。下書きでない
#   - dependency-cooldown の失敗は、承認すれば成功することを表す記録のコメントがあるときだけ数える。
#     コメントが無い失敗は、公開から72時間経つまで承認しても成功しない
#   - codeql-complete のように、ほかのジョブが完了するまで gh pr checks の一覧に表示されない必須の検査がある。
#     GitHub の ruleset から必須の検査の名前を読み、一覧に無い検査がある PR は、結果が出ていない PR と同じに扱う
# ブランチの名前が canary/ で始まる PR は、検査が動作しているかを確認するために GitHub Actions が作成し、
# 自分で閉じるので出力しない。
#
# 終了コード: 0 = すべての PR を確認した(0件のときは何も出力しない)
#             1 = GitHub か期待一覧を読めず、確認できない PR がある。理由を標準エラーに出力する。
#                 確認できた PR は標準出力に出力する
# 前提: bash と perl(JSON::PP)と gh。jqには依存しない。
# =====================================================================
set -u

root="$(cd "$(dirname "$0")/../../.." && pwd)" || exit 1

if ! gated=$(perl -MJSON::PP -e '
    local $/;
    my $d = eval { JSON::PP::decode_json(<STDIN>) };
    exit 1 unless ref $d eq "HASH" && ref $d->{checks} eq "ARRAY";
    print join(",", map { $_->{context} } grep { ref $_ eq "HASH" && $_->{approval_gated} } @{ $d->{checks} });
' <"$root/.github/audit/required-checks.json") || [ -z "$gated" ]; then
    echo "[waiting] .github/audit/required-checks.json を読めない" >&2
    exit 1
fi

# 項目は US(0x1F)で区切る。タブで区切ると、bash の read が、空の reviewDecision の項目を読み飛ばす
if ! list=$(gh pr list --state open --limit 200 --json number,title,url,headRefName,baseRefName,isDraft,reviewDecision,mergeStateStatus) ||
    ! prs=$(printf '%s' "$list" | perl -MJSON::PP -e '
    local $/;
    my $d = eval { JSON::PP::decode_json(<STDIN>) };
    exit 1 unless ref $d eq "ARRAY";
    binmode STDOUT, ":encoding(UTF-8)";
    for my $p (@$d) {
        next if $p->{isDraft} || ($p->{headRefName} // "") =~ m{\Acanary/} || ($p->{mergeStateStatus} // "") eq "DIRTY";
        (my $title = $p->{title} // "") =~ s/[\x00-\x1f]+/ /g;
        utf8::encode(my $base = $p->{baseRefName} // "");
        $base =~ s/([^A-Za-z0-9._~-])/sprintf "%%%02X", ord $1/ge;
        print join("\x1f", $p->{number}, $p->{reviewDecision} // "", $p->{url} // "", $base, $title), "\n";
    }
'); then
    echo "[waiting] 開いている PR の一覧を GitHub から読めない" >&2
    exit 1
fi

errors=$(mktemp) || exit 1
trap 'rm -f "$errors"' EXIT
code=0
required=
required_base=

while IFS=$'\x1f' read -r number decision url base title; do
    [ -n "$number" ] || continue
    # 結果が出ていない検査か失敗した検査があると gh は0以外で終了するので、終了コードではなく出力で判定する
    checks=$(gh pr checks "$number" --required --json name,bucket 2>"$errors" </dev/null)
    if [ -z "$checks" ]; then
        # 検査がまだ一覧に表示されていない PR は、結果が出ていない PR と同じに扱う
        grep -qE 'no (required )?checks reported' "$errors" && continue
        echo "[waiting] PR $number の必須の検査を GitHub から読めない" >&2
        code=1
        continue
    fi
    verdict=$(printf '%s' "$checks" | GATED="$gated" DECISION="$decision" perl -MJSON::PP -e '
        local $/;
        my $d = eval { JSON::PP::decode_json(<STDIN>) };
        unless (ref $d eq "ARRAY") { print "unreadable"; exit }
        my %gated = map { $_ => 1 } split /,/, $ENV{GATED};
        my %red = map { $_->{name} => 1 } grep { ($_->{bucket} // "") !~ /\A(?:pass|skipping|pending)\z/ } @$d;
        exit if !@$d || grep { ($_->{bucket} // "") eq "pending" } @$d;
        exit if grep { !$gated{$_} } keys %red;
        exit unless %red || $ENV{DECISION} eq "REVIEW_REQUIRED";
        print join " ", "waiting", sort keys %red;
    ')
    case "$verdict" in
        '') continue ;;
        unreadable)
            echo "[waiting] PR $number の必須の検査の結果を読み取れない" >&2
            code=1
            continue
            ;;
        *dependency-cooldown*)
            if ! record=$(gh api --paginate "repos/{owner}/{repo}/issues/$number/comments" \
                --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | contains("<!-- cooldown-exception-record kind=exception"))) | .id' </dev/null 2>/dev/null); then
                echo "[waiting] PR $number のコメントを GitHub から読めない" >&2
                code=1
                continue
            fi
            [ -n "$record" ] || continue
            ;;
    esac
    if [ "$base" != "$required_base" ]; then
        if ! required=$(gh api "repos/{owner}/{repo}/rules/branches/$base?per_page=100" </dev/null 2>/dev/null | perl -MJSON::PP -e '
            local $/;
            my $d = eval { JSON::PP::decode_json(<STDIN>) };
            exit 1 unless ref $d eq "ARRAY";
            print join ",", map { $_->{context} } map { @{ $_->{parameters}{required_status_checks} } }
                grep { $_->{type} eq "required_status_checks" } @$d;
        '); then
            echo "[waiting] PR $number のマージ先のブランチの必須の検査を GitHub から読めない" >&2
            code=1
            continue
        fi
        required_base=$base
    fi
    missing=$(printf '%s' "$checks" | REQUIRED="$required" perl -MJSON::PP -e '
        local $/;
        my %listed = map { $_->{name} => 1 } @{ JSON::PP::decode_json(<STDIN>) };
        print grep { !$listed{$_} } split /,/, $ENV{REQUIRED};
    ')
    [ -z "$missing" ] || continue
    screen=-
    case "$verdict" in *pre-merge-check*) screen=screen ;; esac
    printf '%s\t%s\t%s\t%s\n' "$number" "$url" "$screen" "$title"
done <<<"$prs"

exit "$code"
