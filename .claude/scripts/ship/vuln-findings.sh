#!/bin/bash
# =====================================================================
# 検査 vuln-review の審査の結果を、会話の Claude が非公開のリポジトリから読み、誤りの根拠を書くスクリプト
#
# 使い方: 作業フォルダの最上位で動かす
#   bash .claude/scripts/ship/vuln-findings.sh show <PR番号>
#     審査の結果と、指摘の Issue の番号、題名、状態、本文を出す。
#   bash .claude/scripts/ship/vuln-findings.sh evidence <Issue番号> --pr <PR番号> --text <ファイル> <パス>:<行>[-<行>]…
#     指摘が誤りだという根拠を、指摘の Issue のコメントに書く。--text のファイルに根拠の文を、続けて根拠のコードの場所を渡す。
#     場所は、PR の head の行で書く。取り下げは、指摘の場所と、渡した場所のコードが変わるまで効く。
#   bash .claude/scripts/ship/vuln-findings.sh operated <PR番号>
#     「<判定した時刻> <そのあとの、開発者の最後の操作の時刻か ->」を1行出す。結果のファイルが無ければ「- -」を出す。
#     wait-approval.sh が、操作を待つときに使う。
#
# 終了コード: 0 は成功。1 は、読めなかったか、書けなかった。64 は、使い方の誤り
#
# 出す文には、まだ直していない脆弱性が入る。公開のリポジトリの PR、コメント、コミット、Issue に書き写さない。
#
# 前提: bash と perl(JSON::PP)と gh。jqには依存しない。
# =====================================================================
set -u
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

DIR="$(cd "$(dirname "$0")" && pwd)"
TOP="$(cd "$DIR/../../.." && pwd)"
FINDINGS="$TOP/.github/scripts/vuln-findings.pl"
ACCOUNTS="$TOP/.github/vuln-review/claude-accounts"

usage() {
    sed -n 's/^#   bash /使い方: bash /p' "$0" >&2
    exit 64
}
fail() {
    echo "$1" >&2
    exit 1
}
is_number() { [[ "$1" =~ ^[1-9][0-9]*$ ]]; }

command="${1:-}"
number="${2:-}"
is_number "$number" || usage
shift 2

WORK=$(mktemp -d) || fail "一時フォルダを作れません"
trap 'rm -rf "$WORK"' EXIT

find_repo() {
    local slug
    slug=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null) || fail "リポジトリの名前を読めません(gh)"
    REPO="${VULN_FINDINGS_REPO:-${slug%%/*}/KeirekiPro-vuln-findings}"
}

# 使い方: read_state <PR番号>   保存された結果を $WORK/state.md に書く。まだ無ければ 2 で終わる
read_state() {
    gh api "repos/$REPO/contents/prs/$1.md" >"$WORK/state.raw" 2>"$WORK/err" || {
        grep -q 'HTTP 404' "$WORK/err" || fail "審査の結果を読めません(gh)"
        # 404 は、リポジトリを読む権限が無いときにも返る
        gh api "repos/$REPO" >/dev/null 2>&1 ||
            fail "非公開のリポジトリ $REPO を読めません。リポジトリへの招待と、gh のトークンの権限を確かめてください"
        return 2
    }
    perl -MJSON::PP -MMIME::Base64 -e '
        my $d = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        binmode STDOUT;
        print decode_base64($d->{content});
    ' <"$WORK/state.raw" >"$WORK/state.md" 2>/dev/null || fail "審査の結果の形が違います"
    # 署名を確かめる鍵は CI だけが持つので、ここでは確かめない。合否は CI が署名を確かめて決める
    perl -ne 'print $1 if $. == 1 && /^<!-- vuln-review-ci-state (\{.*\}) -->$/' "$WORK/state.md" >"$WORK/state.json"
    [ -s "$WORK/state.json" ] || fail "審査の結果の形が違います"
}

show() {
    local head
    head=$(gh pr view "$1" --json headRefOid --jq .headRefOid 2>/dev/null) || fail "PR を読めません(gh)"
    read_state "$1"
    if [ $? -eq 2 ]; then
        echo "PR $1 の審査の結果は、まだありません。"
        return 0
    fi
    perl -MJSON::PP -e '
        my ($head, $path) = @ARGV;
        open my $in, "<", $path or die;
        my $state = JSON::PP->new->utf8->decode(do { local $/; <$in> });
        print "PR の今の head: $head\n判定したコミット: $state->{head}\n";
        print length($state->{halt} // "") ? "この結果は、前に審査したコードのものです。CI は審査をやめていて、PR の今の head を審査していません。\n\n"
            : $state->{head} eq $head ? "この結果は、PR の今の head を判定したものです。\n\n" : "この結果は、古い head を判定したものです。\n\n";
        print "結果: $state->{status}", length($state->{halt} // "") ? "($state->{halt})" : "", "\n\n";
        my %created = map { $_->{number} => 1 } @{ $state->{created} || [] };
        my %blocking = map { $_->{number} => $_->{blocking} } @{ $state->{issues} || [] };
        open my $out, ">", "$path.issues" or die;
        for my $n (sort { $a <=> $b } keys %{ { %created, %blocking } }) {
            print {$out} join(" ", $n, ($blocking{$n} ? "PR を止めている" : "PR を止めない")), "\n";
        }
    ' "$head" "$WORK/state.json" || fail "審査の結果の形が違います"
    perl -ne 'next if $. == 1; last if /^<!-- vuln-review-ci-reports -->$/; print' "$WORK/state.md"
    # 済まなかった審査の指摘は Issue にならないので、報告の前に置かれた節を出す
    perl -ne '$on = 1 if /^## 済まなかった審査の指摘/; last if /^## 審査役の報告/; print if $on' "$WORK/state.md"
    local issue note
    while read -r issue note; do
        gh api "repos/$REPO/issues/$issue" >"$WORK/issue.raw" 2>/dev/null || fail "指摘の Issue を読めません(gh)"
        perl -Mutf8 -MJSON::PP -e '
            my $i = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
            binmode STDOUT, ":encoding(UTF-8)";
            my ($note, $pr) = @ARGV;
            utf8::decode($note);
            my $labels = join ", ", map { $_->{name} } @{ $i->{labels} || [] };
            my $body = $i->{body} // "";
            my $own = $body =~ s/\A<!-- vuln-finding v1 (\{[^\n]*\}) -->\n// && (eval { JSON::PP->new->decode($1)->{pr} } // 0) == $pr;
            $note .= $own ? "。この PR の審査で起票した" : "。ほかの PR の審査で起票した";
            print "---\n\n# vuln-$i->{number}: $i->{title}\n\n- $i->{html_url}\n- 状態: $i->{state}",
                $i->{state_reason} ? "($i->{state_reason})" : "", "\n- ラベル: $labels\n- $note\n\n$body\n";
        ' "$note" "$1" <"$WORK/issue.raw" || fail "指摘の Issue の形が違います"
    done <"$WORK/state.json.issues"
}

evidence() {
    local issue="$1" pr="" text="" head place places=()
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --pr) pr="${2:-}"; shift ;;
            --text) text="${2:-}"; shift ;;
            -*) usage ;;
            *) places+=("$1") ;;
        esac
        shift
    done
    is_number "$pr" && [ "${#places[@]}" -gt 0 ] || usage
    [ -s "$text" ] || fail "根拠の文のファイルが無いか、空です: $text"
    head=$(gh pr view "$pr" --json headRefOid --jq .headRefOid 2>/dev/null) || fail "PR を読めません(gh)"
    git cat-file -e "$head^{commit}" 2>/dev/null || fail "PR の head のコミットが手元にありません。git fetch origin のあとに、もう一度実行してください"
    gh api "repos/$REPO/issues/$issue" >"$WORK/issue.raw" 2>/dev/null || fail "指摘の Issue を読めません(gh)"
    perl -MJSON::PP -e '
        my $i = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        exit(($i->{body} // "") =~ /\A<!-- vuln-finding v1 (\{[^\n]*\}) -->/ && JSON::PP->new->decode($1)->{pr} == $ARGV[0] ? 0 : 1);
    ' "$pr" <"$WORK/issue.raw" 2>/dev/null || fail "Issue $issue は、PR $pr の指摘ではありません"
    for place in "${places[@]}"; do
        perl "$FINDINGS" anchor --commit="$head" --place="$place" >>"$WORK/anchors" 2>/dev/null ||
            fail "根拠の場所を、PR の head から読めません: $place"
    done
    perl -MJSON::PP -e '
        my ($head, $anchors, $text) = @ARGV;
        my $json = JSON::PP->new->utf8->canonical;
        my $slurp = sub { open my $in, "<:raw", $_[0] or die; local $/; <$in> };
        my @anchors = map { $json->decode($_) } split /\n/, $slurp->($anchors);
        my $mark = $json->encode({ commit => $head, anchors => \@anchors });
        # 本文の中のコメントの終わりと取り違えられない形にする
        $mark =~ s/([<>])/sprintf "\\u%04x", ord $1/ge;
        my $body = "<!-- vuln-evidence v1 $mark -->\n" . $slurp->($text);
        utf8::decode($body);
        print $json->encode({ body => $body });
    ' "$head" "$WORK/anchors" "$text" >"$WORK/comment.json" || fail "根拠のコメントを作れません"
    gh api --method POST "repos/$REPO/issues/$issue/comments" --input - <"$WORK/comment.json" >/dev/null 2>&1 ||
        fail "根拠のコメントを書けません(gh)"
    echo "根拠を書きました: https://github.com/$REPO/issues/$issue"
}

operated() {
    read_state "$1"
    if [ $? -eq 2 ]; then
        echo "- -"
        return 0
    fi
    gh api graphql --paginate -f owner="${REPO%%/*}" -f name="${REPO#*/}" -f query="$(perl "$FINDINGS" query)" \
        >"$WORK/issues.json" 2>/dev/null || fail "指摘の Issue を読めません(gh)"
    local at
    at=$(perl "$FINDINGS" operated --state="$WORK/state.json" --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --pr="$1") ||
        fail "指摘の Issue の形が違います"
    perl -MJSON::PP -e 'print JSON::PP->new->utf8->decode(do { local $/; <STDIN> })->{checked_at} || "-", " ", $ARGV[0] || "-", "\n"' \
        "$at" <"$WORK/state.json" || fail "審査の結果の形が違います"
}

case "$command" in
    show | operated)
        [ $# -eq 0 ] || usage
        find_repo
        "$command" "$number"
        ;;
    evidence)
        find_repo
        evidence "$number" "$@"
        ;;
    *) usage ;;
esac
