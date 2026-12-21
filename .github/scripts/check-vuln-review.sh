#!/usr/bin/env bash
# =====================================================================
# PR のアプリのコードに合う脆弱性の審査の記録が、PR のコメントにあるかを確かめる(検査 vuln-review)
#
# 使い方: bash check-vuln-review.sh <PR の番号> <head のコミット> [--wait <秒>]
#   main を取り出した作業フォルダの中で動かす。ワークフロー vuln-review.yaml が呼ぶ。
#   PR の head は refs/pull/<番号>/head を fetch して取り、git の中身として読むだけで、実行しない。
#   判定は、同じフォルダの vuln-review-match.sh に、PR のコメントにある記録の形の行をすべてと、
#   origin の main の .github/vuln-review/allowed_signers と、CI の GitHub App(keirekipro-ci[bot])が
#   コメントに書いた CI の記録を渡して行う。CI の記録は、vuln-review-ci.yaml の審査が指摘無しで終わったときに付く。
#   誰が出した PR かは見ない。PR の本文、コミットのメッセージ、ファイルは、審査が済んだかの判断に使わない。
#   --wait を付けると、記録が無いか合わないときに、10秒おきに、その秒数までコメントを読み直す。
#   PR を作った直後に、Claude が記録のコメントを付けるためである。
#
# 終了コード
#   0 : アプリのコードが変わっていないか、合う記録がある
#   1 : 記録が無いか、合わない
#   2 : 調べられなかった(引数の形の違い、git fetch・gh api の失敗、判定の失敗)
#   失敗のときに出す文は、決まった3つの文のどれかと、審査の始め方の文だけである。
#   検証できない記録の中身や、直していない指摘があるかは出さない。
#
# テスト: .github/scripts/tests/test-check-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

NAMESPACE=keirekipro-vuln-review
MATCH="$(cd "$(dirname "$0")" && pwd)/vuln-review-match.sh"
SIGNERS_PATH=.github/vuln-review/allowed_signers
INTERVAL=10

PR="${1:-}"

# 使い方: guide   審査の始め方の文を出す
guide() {
    echo "::error::この変更には脆弱性の審査が要ります。この検査が終わると、ワークフロー Vulnerability Review CI が審査します。指摘があったときは、非公開のリポジトリ KeirekiPro-vuln-findings の prs/${PR}.md に書きます"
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
WAIT=0
if [ "$#" -gt 2 ]; then
    if ! { [ "$#" -eq 4 ] && [ "$3" = "--wait" ] && [[ "$4" =~ ^[0-9]+$ ]]; }; then
        unable "check-vuln-review.sh の引数"
    fi
    WAIT=$((10#$4))
fi

WORK=$(mktemp -d) || unable mktemp
trap 'rm -rf "$WORK"' EXIT

# gh api --paginate のコメントの一覧を標準入力から読み、本文の中の記録の形の行をすべて出す perl の文。
# --paginate はページごとの JSON の配列を続けて出すので、配列を順に読む。一覧の形が違えば終了コード2で終わる。
# 署名のある記録は、誰が書いたかを見ない。記録を認めるかは、vuln-review-match.sh が署名で決める。
# CI の記録(<!-- keirekipro-vuln-review v1 ci <B0> <D> -->)は署名が無いので、CI の GitHub App が書いたコメントの行だけを、
# 2つ目の引数のファイルに「<B0> <D>」の形で書く。ほかの人が書いた CI の記録の形の行は捨てる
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
        my $by_ci = ($user->{login} // "") eq "keirekipro-ci[bot]" && ($user->{type} // "") eq "Bot";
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

# PR の head と main を取ってくる。main の記録の一覧は、取ってきた main のものを使う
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
waited=0
while [ "$waited" -lt "$WAIT" ] && { [ "$RESULT" = missing ] || [ "$RESULT" = mismatch ]; }; do
    sleep "$INTERVAL"
    waited=$((waited + INTERVAL))
    judge
done

case "$RESULT" in
    not-needed) echo "アプリのコードが変わっていないので、審査は要りません" ;;
    match) echo "審査の記録が、この PR の今のアプリのコードと合います" ;;
    missing)
        echo "::error::審査の記録がありません"
        guide
        exit 1
        ;;
    mismatch)
        echo "::error::審査の記録が、この PR の今のアプリのコードと合いません"
        guide
        exit 1
        ;;
    *) unable "vuln-review-match.sh" ;;
esac
