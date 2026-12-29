#!/bin/bash
# =====================================================================
# 会話の Claude が、検査 vuln-review の審査の結果と脆弱性の Issue を、非公開のリポジトリで読み書きするスクリプト
#
# 使い方: 作業フォルダの最上位で動かす
#   bash .claude/scripts/ship/vuln-findings.sh show <PR番号>
#     審査の結果と、指摘の Issue の番号、題名、状態、本文を出す。
#   bash .claude/scripts/ship/vuln-findings.sh evidence <Issue番号> [--pr <PR番号>] --text <ファイル> [--place-file <ファイル>] [<パス>:<行>[-<行>]…]
#     指摘が誤りだという根拠を、指摘の Issue のコメントに書く。--text のファイルに根拠の文を、続けて根拠のコードの場所を渡す。
#     場所は、PR の指摘では PR の head の行で、--pr を付けないときは origin/main の行で書く。
#     取り下げは、指摘の場所と、渡した場所のコードが変わるまで効く。場所を省けるのは、--pr を付けないときだけである。
#   bash .claude/scripts/ship/vuln-findings.sh operated <PR番号>
#     「<判定した時刻> <そのあとの、開発者の最後の操作の時刻か ->」を1行出す。結果のファイルが無ければ「- -」を出す。
#     wait-approval.sh が、操作を待つときに使う。
#   bash .claude/scripts/ship/vuln-findings.sh report --kind <種類> --place <パス>:<行>[-<行>] --title <題名> --text <ファイル>
#   bash .claude/scripts/ship/vuln-findings.sh report --kind <種類> --place-file <ファイル> --title <題名> --text <ファイル>
#   bash .claude/scripts/ship/vuln-findings.sh report --kind <種類> --setting <設定の場所の文> --title <題名> --text <ファイル>
#     作業の途中で見つけた脆弱性を起票し、番号と題名と、着手のコマンドを出す。場所は、origin/main の行で書く。
#     リポジトリの外の設定(AWS か GitHub の画面で変える設定)は、--setting で書く。
#     同じ脆弱性の Issue があれば、起票せずにその番号を出す。種類は、vuln-findings.pl の KIND_NAME にある名前である。
#   bash .claude/scripts/ship/vuln-findings.sh issue <Issue番号>
#     脆弱性の Issue の題名、状態、本文、コメントを出す。
#   bash .claude/scripts/ship/vuln-findings.sh fix <Issue番号> --branch <ブランチ> --result <pass か fail> --text <ファイル>
#     直すブランチと、合格の条件ごとの合否を Issue に書く。push の前に書く。CI は、この記録を見て、直ったかを審査し、
#     PR のマージのあとに Issue を閉じる。何度も書いたときは、最後の記録が効く。
#   bash .claude/scripts/ship/vuln-findings.sh close <Issue番号> --text <ファイル>
#     リポジトリの外の設定を手で直したことを確かめた結果を書き、Issue を閉じる。ほかの場所の Issue は、CI が閉じる。
#
# --place-file のファイルには、場所(<パス>:<行>[-<行>])を1行に1つずつ書く。report のファイルには1つだけ書く。
# 会話の Claude は、場所をこのファイルで渡す。gate-guard は、Bash のコマンドの引数を書き込み先として読むので、
# 保護対象のファイル(.claude/hooks/ の下など)の場所を引数に書いたコマンドは、ファイルを読むだけでもブロックされるためである。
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
APP_TREE="$TOP/.github/scripts/vuln-review-app-tree.pl"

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
case "$command" in
    report) shift ;;
    *)
        is_number "$number" || usage
        shift 2
        ;;
esac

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
    local issue="$1" pr="" text="" place_file="" head place places=() from="PR の head"
    shift
    while [ $# -gt 0 ]; do
        case "$1" in
            --pr) pr="${2:-}"; shift ;;
            --text) text="${2:-}"; shift ;;
            --place-file)
                [ -n "${2:-}" ] || usage
                place_file="$2"
                shift
                ;;
            -*) usage ;;
            *) places+=("$1") ;;
        esac
        shift
    done
    if [ -n "$place_file" ]; then
        read_places "$place_file"
        places+=("${FILE_PLACES[@]}")
    fi
    if [ -n "$pr" ]; then
        is_number "$pr" && [ "${#places[@]}" -gt 0 ] || usage
    fi
    [ -s "$text" ] || fail "根拠の文のファイルが無いか、空です: $text"
    if [ -n "$pr" ]; then
        head=$(gh pr view "$pr" --json headRefOid --jq .headRefOid 2>/dev/null) || fail "PR を読めません(gh)"
        git cat-file -e "$head^{commit}" 2>/dev/null || fail "PR の head のコミットが手元にありません。git fetch origin のあとに、もう一度実行してください"
    else
        head=$(main_commit) || exit 1
        from=origin/main
    fi
    gh api "repos/$REPO/issues/$issue" >"$WORK/issue.raw" 2>/dev/null || fail "指摘の Issue を読めません(gh)"
    perl -MJSON::PP -e '
        my $i = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        ($i->{body} // "") =~ /\A<!-- vuln-(?:finding|report) v1 (\{[^\n]*\}) -->/ or exit 1;
        exit(!length $ARGV[0] || (JSON::PP->new->decode($1)->{pr} // 0) == $ARGV[0] ? 0 : 1);
    ' "$pr" <"$WORK/issue.raw" 2>/dev/null || fail "Issue $issue は、${pr:+PR $pr の}指摘ではありません"
    : >"$WORK/anchors"
    for place in ${places[@]+"${places[@]}"}; do
        perl "$FINDINGS" anchor --commit="$head" --place="$place" >>"$WORK/anchors" 2>/dev/null ||
            fail "根拠の場所を、$from から読めません: $place"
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

main_commit() {
    git rev-parse --verify --quiet "origin/main^{commit}" || fail "origin/main のコミットが手元にありません。git fetch origin のあとに、もう一度実行してください"
}

read_issues() {
    gh api graphql --paginate -f owner="${REPO%%/*}" -f name="${REPO#*/}" -f query="$(perl "$FINDINGS" query)" \
        >"$WORK/issues.json" 2>/dev/null || fail "脆弱性の Issue を読めません(gh)"
}

value() {
    perl -MJSON::PP -e '
        open my $in, "<:raw", $ARGV[0] or die;
        my $v = JSON::PP->new->utf8->decode(do { local $/; <$in> })->{ $ARGV[1] } // "";
        utf8::encode($v);
        print $v;
    ' "$1" "$2"
}

# 使い方: read_issue <Issue番号>   Issue の場所の種類、開いているか、読む文を $WORK/issue.json に書く
read_issue() {
    local commit tree
    commit=$(main_commit) || exit 1
    tree=$(perl "$APP_TREE" "$commit") || fail "origin/main のアプリのコードを読めません"
    read_issues
    perl "$FINDINGS" issue --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --number="$1" --commit="$commit" --tree="$tree" \
        --repo="$REPO" >"$WORK/issue.json" 2>"$WORK/err" || fail "vuln-$1 は、脆弱性の Issue として読めません: $(cat "$WORK/err")"
}

post_comment() {
    gh api --method POST "repos/$REPO/issues/$1/comments" --input - <"$WORK/comment.json" >/dev/null 2>&1 ||
        fail "Issue にコメントを書けません(gh)"
}

# 使い方: options <使える名前を空白で区切った文> <引数…>   「--名前 値」の引数を OPT_<名前> に入れる(名前の - は _ にする)
options() {
    local allowed="$1" name
    shift
    while [ $# -gt 0 ]; do
        name="${1#--}"
        [ "$1" != "$name" ] && [ $# -ge 2 ] && [[ " $allowed " == *" $name "* ]] || usage
        printf -v "OPT_${name//-/_}" '%s' "$2"
        shift 2
    done
    [ -s "$OPT_text" ] || fail "文のファイルが無いか、空です: $OPT_text"
}

# 使い方: read_places <ファイル>   場所を1行に1つずつ書いたファイルを読み、配列 FILE_PLACES に入れる
read_places() {
    local line
    FILE_PLACES=()
    [ -f "$1" ] || fail "場所のファイルがありません: $1"
    while IFS= read -r line || [ -n "$line" ]; do
        # 前後の空白を除く。Windows で書いたファイルの行末の CR も、ここで除かれる
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        [ -z "$line" ] || FILE_PLACES+=("$line")
    done <"$1"
    [ "${#FILE_PLACES[@]}" -gt 0 ] || fail "場所のファイルに、場所が書かれていません: $1"
}

report() {
    local commit tree place same number title
    options "kind place place-file setting title text" "$@"
    [ -n "$OPT_kind" ] && [ -n "$OPT_title" ] || usage
    if [ -n "$OPT_setting" ]; then
        [ -z "$OPT_place" ] && [ -z "$OPT_place_file" ] || usage
        place="--setting=$OPT_setting"
    elif [ -n "$OPT_place_file" ]; then
        [ -z "$OPT_place" ] || usage
        read_places "$OPT_place_file"
        [ "${#FILE_PLACES[@]}" -eq 1 ] || fail "起票の場所のファイルには、場所を1つだけ書いてください: $OPT_place_file"
        place="--place=${FILE_PLACES[0]}"
    else
        [ -n "$OPT_place" ] || usage
        place="--place=$OPT_place"
    fi
    commit=$(main_commit) || exit 1
    tree=$(perl "$APP_TREE" "$commit") || fail "origin/main のアプリのコードを読めません"
    read_issues
    perl "$FINDINGS" report --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --commit="$commit" --tree="$tree" \
        --kind="$OPT_kind" "$place" --title="$OPT_title" --text="$OPT_text" >"$WORK/report.json" 2>"$WORK/err" ||
        fail "起票の本文を作れません: $(cat "$WORK/err")"
    same=$(value "$WORK/report.json" same)
    if [ -n "$same" ]; then
        if [ "$(value "$WORK/report.json" verdict)" = dismissed ]; then
            echo "起票しませんでした。開発者が、同じものを脆弱性ではないとして閉じています: vuln-$same"
        else
            echo "起票しませんでした。同じ脆弱性の Issue があります: vuln-$same"
        fi
        return 0
    fi
    gh api "repos/$REPO/labels/origin%2Fexisting" >/dev/null 2>&1 ||
        gh api --method POST "repos/$REPO/labels" -f name=origin/existing >/dev/null 2>&1 ||
        fail "非公開のリポジトリ $REPO にラベルを作れません(gh)"
    gh api --method POST "repos/$REPO/issues" --input - <"$WORK/report.json" >"$WORK/created.json" 2>/dev/null ||
        fail "非公開のリポジトリ $REPO に起票できません(gh)。リポジトリへの招待と、gh のトークンの権限を確かめてください"
    number=$(value "$WORK/created.json" number)
    title=$(value "$WORK/report.json" title)
    printf '起票しました: vuln-%s「%s」\nhttps://github.com/%s/issues/%s\n着手のコマンド: /start vuln-%s\n' \
        "$number" "$title" "$REPO" "$number" "$number"
}

issue() {
    read_issue "$1"
    value "$WORK/issue.json" text
}

fix() {
    local issue="$1"
    shift
    options "branch result text" "$@"
    [ -n "$OPT_branch" ] && [ -n "$OPT_result" ] || usage
    read_issue "$issue"
    [ "$(value "$WORK/issue.json" open)" = 1 ] || fail "vuln-$issue は閉じています"
    perl "$FINDINGS" fix --branch="$OPT_branch" --result="$OPT_result" --text="$OPT_text" >"$WORK/comment.json" 2>"$WORK/err" ||
        fail "コメントを作れません: $(cat "$WORK/err")"
    post_comment "$issue"
    echo "vuln-$issue に、直すブランチと合否を書きました"
}

close() {
    local issue="$1"
    shift
    options "text" "$@"
    read_issue "$issue"
    [ "$(value "$WORK/issue.json" open)" = 1 ] || fail "vuln-$issue は閉じています"
    [ "$(value "$WORK/issue.json" area)" = setting ] ||
        fail "vuln-$issue は、リポジトリのファイルの脆弱性です。直した PR がマージされると、CI が閉じます"
    perl "$FINDINGS" text --text="$OPT_text" >"$WORK/comment.json" 2>"$WORK/err" || fail "コメントを作れません: $(cat "$WORK/err")"
    post_comment "$issue"
    gh api --method PATCH "repos/$REPO/issues/$issue" -f state=closed -f state_reason=completed >/dev/null 2>&1 ||
        fail "結果は書けましたが、vuln-$issue を閉じられません(gh)"
    echo "vuln-$issue を閉じました"
}

operated() {
    read_state "$1"
    if [ $? -eq 2 ]; then
        echo "- -"
        return 0
    fi
    read_issues
    local at
    at=$(perl "$FINDINGS" operated --state="$WORK/state.json" --issues="$WORK/issues.json" --accounts="$ACCOUNTS" --pr="$1") ||
        fail "指摘の Issue の形が違います"
    perl -MJSON::PP -e 'print JSON::PP->new->utf8->decode(do { local $/; <STDIN> })->{checked_at} || "-", " ", $ARGV[0] || "-", "\n"' \
        "$at" <"$WORK/state.json" || fail "審査の結果の形が違います"
}

FILE_PLACES=()
OPT_kind='' OPT_place='' OPT_place_file='' OPT_setting='' OPT_title='' OPT_text='' OPT_branch='' OPT_result=''
case "$command" in
    show | operated | issue)
        [ $# -eq 0 ] || usage
        find_repo
        "$command" "$number"
        ;;
    report)
        [ $# -gt 0 ] || usage
        find_repo
        report "$@"
        ;;
    evidence | fix | close)
        find_repo
        "$command" "$number" "$@"
        ;;
    *) usage ;;
esac
