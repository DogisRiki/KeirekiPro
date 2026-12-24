#!/usr/bin/env bash
# =====================================================================
# PR のアプリのコードに合う脆弱性の審査の記録が、PR のコメントにあるかを確かめる(検査 vuln-review)
#
# 使い方: bash check-vuln-review.sh <PR の番号> <head のコミット>
#   main を取り出した作業フォルダの中で動かす。ワークフロー vuln-review.yaml が、審査を終えたあとの判定に呼ぶ。
#   PR の head は refs/pull/<番号>/head を fetch して取り、git の中身として読むだけで、実行しない。
#   判定は、同じフォルダの vuln-review-match.sh に、PR のコメントにある記録の形の行をすべてと、
#   origin の main の .github/vuln-review/allowed_signers と、CI の GitHub App(keirekipro-ci[bot])が
#   コメントに書いた CI の記録を渡して行う。CI の記録は、一度も書き換えられていないコメントのものだけを認める。記録は、
#   PR を止める指摘が無いと CI(vuln-review.yaml と、所有者が動かす vuln-review-ci.yaml)が決めたときに付く。
#   誰が出した PR かは見ない。PR の本文、コミットのメッセージ、ファイルは、審査が済んだかの判断に使わない。
#
# 終了コード
#   0 : アプリのコードが変わっていないか、合う記録がある
#   1 : 記録が無いか、合わない
#   2 : 調べられなかった(引数の形の違い、git fetch・gh api の失敗、判定の失敗)
#   失敗のときに出す文は、決まった2つの文のどちらかと、審査の始め方の文だけである。
#   検証できない記録の中身、合わない記録があるか、直していない指摘があるかは出さない。
#
# 環境変数 VULN_REVIEW_RESULT_FILE があれば、判定の語(not-needed match missing mismatch)を、そのファイルに書く
#
# テスト: .github/scripts/tests/test-check-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

NAMESPACE=keirekipro-vuln-review
MATCH="$(cd "$(dirname "$0")" && pwd)/vuln-review-match.sh"
SIGNERS_PATH=.github/vuln-review/allowed_signers

PR="${1:-}"

# 使い方: guide   審査の始め方の文を出す
guide() {
    echo "::error::この変更には脆弱性の審査が要ります。審査が済んでいないか、審査で指摘がありました。指摘は、非公開のリポジトリ KeirekiPro-vuln-findings の prs/${PR}.md にあります。この検査で審査できなかったときは、所有者がワークフロー Vulnerability Review CI を PR の番号で動かすと審査します"
}

# 使い方: unable <失敗したコマンドの名前>   調べられなかったと出して、終了コード2で終わる
unable() {
    echo "::error::審査の記録を調べられませんでした: $1"
    guide
    exit 2
}

[[ "$PR" =~ ^[1-9][0-9]*$ ]] || unable "check-vuln-review.sh の引数"
HEAD_SHA="${2:-}"
[[ "$HEAD_SHA" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || unable "check-vuln-review.sh の引数"
[ "$#" -eq 2 ] || unable "check-vuln-review.sh の引数"

WORK=$(mktemp -d) || unable mktemp
trap 'rm -rf "$WORK"' EXIT

# gh api --paginate のコメントの一覧を標準入力から読み、本文の中の記録の形の行をすべて出す perl の文。
# --paginate はページごとの JSON の配列を続けて出すので、配列を順に読む。一覧の形が違えば終了コード2で終わる。
# 署名のある記録は、誰が書いたかを見ない。記録を認めるかは、vuln-review-match.sh が署名で決める。
# CI の記録(<!-- keirekipro-vuln-review v1 ci <B0> <D> -->)は署名が無いので、CI の GitHub App が書いたコメントの行だけを、
# 2つ目の引数のファイルに「<B0> <D>」の形で書く。ほかの人が書いた CI の記録の形の行は捨てる。
# リポジトリに書ける人は App のコメントを書き換えられるが、書き換えると updated_at が変わる
read -r -d '' RECORDS_PERL <<'EOF' || true
    my ($namespace, $ci_file) = @ARGV;
    open my $ci, ">", $ci_file or exit 2;
    my $json = JSON::PP->new->utf8;
    my @comments;
    my $ok = eval {
        $json->incr_parse(do { local $/; <STDIN> });
        while (defined(my $page = $json->incr_parse)) {
            die "not an array\n" unless ref $page eq "ARRAY";
            push @comments, @$page;
        }
        die "trailing text\n" if $json->incr_text =~ /\S/;
        1;
    };
    exit 2 unless $ok;
    binmode STDOUT, ":encoding(UTF-8)";
    for my $c (@comments) {
        exit 2 unless ref $c eq "HASH";
        my $body = $c->{body} // "";
        exit 2 if ref $body;
        my $user = ref $c->{user} eq "HASH" ? $c->{user} : {};
        my $by_ci = ($user->{login} // "") eq "keirekipro-ci[bot]" && ($user->{type} // "") eq "Bot"
            && defined $c->{created_at} && $c->{created_at} eq ($c->{updated_at} // "");
        for my $line (split /\r?\n/, $body) {
            if ($line =~ /\A<!-- \Q$namespace\E v1 ci ([0-9a-f]{40,64}) ([0-9a-f]{40,64}) -->\z/) {
                print {$ci} "$1 $2\n" or exit 2 if $by_ci;
                next;
            }
            print "$line\n" if $line =~ /\A<!-- \Q$namespace\E v1 /;
        }
    }
    close $ci or exit 2;
EOF

# main の記録の一覧は、取ってきた main のものを使う
git fetch --no-tags --quiet origin \
    "+refs/pull/${PR}/head:refs/vuln-review/head" "+refs/heads/main:refs/vuln-review/main" \
    >/dev/null 2>&1 || unable "git fetch"
git cat-file -e "${HEAD_SHA}^{commit}" 2>/dev/null || unable "git fetch"
MAIN=$(git rev-parse --verify --quiet "refs/vuln-review/main^{commit}") || unable "git fetch"
# 一覧が無いときは、無いファイルの名前を渡す。アプリのコードを変えていない PR は通り、変えた PR は判定ができずに止まる
git show "${MAIN}:${SIGNERS_PATH}" >"$WORK/signers" 2>/dev/null || rm -f "$WORK/signers"

# PR のコメントから記録の形の行を集めて判定し、答えを RESULT に入れる
judge() {
    local pages rc=0
    pages=$(gh api --paginate "repos/{owner}/{repo}/issues/${PR}/comments?per_page=100" 2>/dev/null) || unable "gh api"
    printf '%s' "$pages" | perl -MJSON::PP -e "$RECORDS_PERL" "$NAMESPACE" "$WORK/ci-records" >"$WORK/records" || unable "gh api"
    RESULT=$(bash "$MATCH" "$HEAD_SHA" "$MAIN" "$WORK/signers" "$WORK/ci-records" <"$WORK/records" 2>/dev/null) || rc=$?
    [ "$rc" -eq 0 ] || unable "vuln-review-match.sh"
}

judge
[ -z "${VULN_REVIEW_RESULT_FILE:-}" ] || printf '%s' "$RESULT" >"$VULN_REVIEW_RESULT_FILE" || unable "結果のファイルへの書き込み"

case "$RESULT" in
    not-needed) echo "アプリのコードが変わっていないので、審査は要りません" ;;
    match) echo "審査の記録が、この PR の今のアプリのコードと合います" ;;
    missing | mismatch)
        echo "::error::この PR の今のアプリのコードに合う、審査の記録がありません"
        guide
        exit 1
        ;;
    *) unable "vuln-review-match.sh" ;;
esac
