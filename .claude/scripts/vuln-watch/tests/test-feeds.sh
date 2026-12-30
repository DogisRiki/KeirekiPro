#!/bin/bash
# shellcheck disable=SC2016 # $d や $i などは pj と item_with に渡す perl の式の変数で、シェルの変数ではない
# =====================================================================
# 4つの出どころを取り、直近7日の項目に直すモジュール(feeds.pl)のテスト
#
# 実行: bash .claude/scripts/vuln-watch/tests/test-feeds.sh
# テストの場合ごとに、一時フォルダに、偽の curl と偽の gh を curl と gh の名前で写して PATH の先頭に置き、
# 出どころの見本(fixtures/test-feeds/)を偽の curl の見本の名前で置き、HOME を空の一時フォルダに替える。
# 今の時刻は KP_VULN_WATCH_TEST_NOW で 2026-11-04T12:00:00Z に決める。本物のネットワークには出ない。
# 前提: bash・perl(JSON::PP・Time::Local)
#
# 場合を選んで流す: KP_TEST_CASE='samples jpcert_503' bash .claude/scripts/vuln-watch/tests/test-feeds.sh
# 空白で区切った名前の場合だけを流す。どの場合にも合わない名前があれば、何も流さずに終了コード 2 で終わる
# =====================================================================
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
FEEDS="$(cd "$HERE/.." && pwd)/feeds.pl"
FIX="$HERE/fixtures"
# shellcheck source=.claude/scripts/tests/lib-check.sh
. "$(dirname "$0")/../../tests/lib-check.sh"
# shellcheck source=.claude/scripts/vuln-watch/tests/lib-vuln-watch.sh
. "$(dirname "$0")/lib-vuln-watch.sh"

export KP_VULN_WATCH_TEST_NOW=2026-11-04T12:00:00Z

KEV_URL=https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json
JPCERT_URL=https://www.jpcert.or.jp/rss/jpcert.rdf
IPA_URL=https://www.ipa.go.jp/security/alert-rss.rdf
CVEMON_URL=https://cvemon.intruder.io/rss/cvetrends/latest

# feeds_collect を呼び、返した値を JSON で $CASE/out.json に書く
run_feeds() {
    (cd "$CASE/work" && perl -MJSON::PP -MTime::Local=timegm -e '
        require $ARGV[0];
        my ($y, $mo, $d, $h, $mi, $s) = $ENV{KP_VULN_WATCH_TEST_NOW} =~ /\A(\d+)-(\d+)-(\d+)T(\d+):(\d+):(\d+)Z\z/ or die "bad now";
        my $now = timegm($s, $mi, $h, $d, $mo - 1, $y);
        my $r = feeds_collect($now, $ARGV[1]);
        print JSON::PP->new->utf8->canonical->encode($r);
    ' "$FEEDS" "$CASE/work" >"$CASE/out.json" 2>"$CASE/err.txt")
}

# 場合ごとの一時フォルダを作り、偽の curl と偽の gh と、4つの出どころの見本を置く
newcase() {
    stub_case curl gh
    put "$KEV_URL" 200 "$FIX/test-feeds/kev.json"
    put "$JPCERT_URL" 200 "$FIX/test-feeds/jpcert.rdf"
    put "$IPA_URL" 200 "$FIX/test-feeds/ipa.rdf"
    put "$CVEMON_URL" 200 "$FIX/test-feeds/cvemon.xml"
    # 記事のページ。at260034 は状態 503 で返し、記事のページを取れなかった項目にする
    put https://www.jpcert.or.jp/at/2026/at260033.html 200 "$FIX/test-feeds/article-jpcert-at260033.html"
    put https://www.jpcert.or.jp/at/2026/at260034.html 503 "$FIX/test-feeds/article-jpcert-at260034.html"
    put https://www.jpcert.or.jp/at/2026/at260035.html 200 "$FIX/test-feeds/article-jpcert-at260035.html"
    put https://www.ipa.go.jp/security/security-alert/2026/alert20261022.html 200 "$FIX/test-feeds/article-ipa-alert20261022.html"
    put https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html 200 "$FIX/test-feeds/article-ipa-1021-httpd.html"
}

# 出どころ <source> の id が <id> の出どころを持つ項目を $i に置いて、続く式を評価する式を作る: item_with <source> <id> '<式>'
item_with() {
    printf 'my ($i) = grep { grep { $_->{source} eq "%s" && $_->{id} eq "%s" } @{ $_->{sources} } } @{ $d->{items} }; defined $i ? do { %s } : "<no item>"' "$1" "$2" "$3"
}
# $i の key と、出どころの一覧を「<出どころ>=<id>」の形で並べ替えて出す式
KEY_SOURCES='join " ", $i->{key}, sort map { "$_->{source}=$_->{id}" } @{ $i->{sources} }'

# newcase が置くサンプルを変更しない確認。時間を短くするために、1回の実行の結果を続けて確認する
case_samples() {
    run_feeds
    check "JPCERT/CC の /wr/ の項目が集まらない" \
        "$(out 'scalar grep { $_->{url} =~ m{/wr/} } map { @{ $_->{sources} } } @{ $d->{items} }')" "0"
    check "cvemon の題名が CVE の番号でない項目が集まらない" \
        "$(out 'scalar grep { $_->{source} eq "cvemon" && $_->{title} !~ /\ACVE-\d{4}-\d{4,}\z/ } map { @{ $_->{sources} } } @{ $d->{items} }')" "0"
    check "4つの出どころの項目が集まる" \
        "$(out 'my %s = map { $_->{source} => 1 } map { @{ $_->{sources} } } @{ $d->{items} }; join " ", sort keys %s')" \
        "cvemon ipa jpcert kev"
    check "取れなかった出どころが無い" "$(out 'scalar @{ $d->{failed} }')" "0"
    check "KEV は7日前の日付の項目と6日前の項目が集まり、8日前の項目が集まらない" \
        "$(out 'join " ", sort map { $_->{id} } grep { $_->{source} eq "kev" } map { @{ $_->{sources} } } @{ $d->{items} }')" \
        "CVE-2026-111497 CVE-2026-119977 CVE-2026-120010 CVE-2026-76418"
    check "IPA は7日前の日付の項目と6日前の項目が集まり、8日前の項目が集まらない" \
        "$(out 'join " ", sort map { $_->{url} } grep { $_->{source} eq "ipa" } map { @{ $_->{sources} } } @{ $d->{items} }')" \
        "https://example.com/security/alert-20261101.html https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html https://www.ipa.go.jp/security/security-alert/2026/alert20261022.html"
    check "JPCERT/CC は7日前の時刻より1分新しい項目が集まり、1分古い項目が集まらない" \
        "$(out 'join " ", sort map { $_->{id} } grep { $_->{source} eq "jpcert" } map { @{ $_->{sources} } } @{ $d->{items} }')" \
        "at260033 at260034 at260035"
    check "cvemon は日付によらず全件が集まる" \
        "$(out 'join " ", map { "$_->{id}:$_->{rank}" } sort { $a->{rank} <=> $b->{rank} } grep { $_->{source} eq "cvemon" } map { @{ $_->{sources} } } @{ $d->{items} }')" \
        "CVE-2024-27834:1 CVE-2024-10441:3 CVE-2026-111497:4"
    check "JPCERT/CC の同じ URL の「(更新)」の付いた項目と元の項目が、新しい項目の1つになる" \
        "$(out 'join "\n", map { "$_->{published} $_->{title}" } grep { $_->{source} eq "jpcert" && $_->{id} eq "at260033" } map { @{ $_->{sources} } } @{ $d->{items} }')" \
        "2026-10-30T15:43+09:00 注意喚起: PHPにおける複数の脆弱性（CVE-2026-109618、CVE-2026-109619）に関する注意喚起  (更新)"
    check "feeds.pl が返す kev が、20日前に KEV に載った項目も持つ" \
        "$(out 'join " ", map { "$_->{cveID}=$_->{dateAdded}" } grep { $_->{cveID} eq "CVE-2016-0901" } @{ $d->{kev}{vulnerabilities} }')" \
        "CVE-2016-0901=2026-10-15"
    check "KEV と JPCERT/CC と cvemon に同じ CVE の番号が載ると、3つの出どころを持つ1つの項目になる" \
        "$(out "$(item_with kev CVE-2026-111497 "$KEY_SOURCES")")" \
        "CVE-2026-111497 cvemon=CVE-2026-111497 jpcert=at260034 kev=CVE-2026-111497"
    check "CVE-2026-111497 を持つ項目が1つだけある" \
        "$(out 'scalar grep { grep { $_ eq "CVE-2026-111497" } @{ $_->{cves} } } @{ $d->{items} }')" "1"
    check "A と B が番号を共有し、B と C が別の番号を共有すると、3つが1つの項目になる" \
        "$(out "$(item_with jpcert at260035 "$KEY_SOURCES")")" \
        "CVE-2026-120010 ipa=https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html jpcert=at260035 kev=CVE-2026-120010"
    check "まとめた項目が、3つの項目の CVE の番号を、番号の大きい順に持つ" \
        "$(out "$(item_with jpcert at260035 'join " ", @{ $i->{cves} }')")" \
        "CVE-2026-130003 CVE-2026-130002 CVE-2026-130001 CVE-2026-120010"
    check "KEV の説明が、まとめた項目に残る" \
        "$(out "$(item_with jpcert at260035 'join " ", sort keys %{ $i->{descriptions} }')")" "CVE-2026-120010"
    check "記事の HTML から、題名で「等」と省かれた番号も拾われる" \
        "$(out "$(item_with jpcert at260035 'join " ", grep { /CVE-2026-13000[23]/ } @{ $i->{cves} }')")" \
        "CVE-2026-130003 CVE-2026-130002"
    check "記事のページを取れなかった項目は、題名の番号だけを持ち、article_ok が偽になる" \
        "$(out "$(item_with jpcert at260034 'join(" ", @{ $i->{cves} }) . " " . ($i->{article_ok} ? "true" : "false")')")" \
        "CVE-2026-111497 false"
    check "記事のページを取れた項目は、article_ok が真になる" \
        "$(out "$(item_with jpcert at260035 '$i->{article_ok} ? "true" : "false"')")" "true"
    check "記事の本文は、HTML のタグを外して記事ごとに2,500文字まで持つ" \
        "$(out "$(item_with jpcert at260035 'my @t = split /\n\n/, $i->{article_text}; join "|", scalar @t, length $t[0], ($t[0] =~ /<p>|<li>|<h1>|var shown|color: red/ ? "tag" : "no-tag"), substr($t[0], 0, 49), ($t[0] =~ /(\S+ & \S+)/ ? $1 : "<none>"), $t[1]')")" \
        "2|2500|no-tag|Apache Tomcatにおける複数の脆弱性（CVE-2026-130001等）に関する注意喚起|<影響> & 対策|Apache HTTP Server の脆弱性対策について(2026年10月) Apache HTTP Server には、CVE-2026-120010 と CVE-2026-130003 の脆弱性があります。"
    check "ほかのサイトの URL を持つ項目は、記事のページを取らず、題名の番号だけを持つ" \
        "$(out "$(item_with ipa https://example.com/security/alert-20261101.html 'join(" ", @{ $i->{cves} }) . " " . ($i->{article_ok} ? "true" : "false")')")" \
        "CVE-2026-140001 false"
    # 記事のページの上のメニューと横の一覧は、本文の囲み(IPA は main、JPCERT/CC は article)の外にあり、ほかの記事の番号と文が載る
    check "記事のページの横の一覧に載った番号は拾われず、関係の無い記事とまとめられない" \
        "$(out "$(item_with ipa https://www.ipa.go.jp/security/security-alert/2026/alert20261022.html 'join " ", $i->{key}, (sort map { "$_->{source}=$_->{id}" } @{ $i->{sources} }), @{ $i->{cves} }')")" \
        "CVE-2026-109618 ipa=https://www.ipa.go.jp/security/security-alert/2026/alert20261022.html jpcert=at260033 CVE-2026-109619 CVE-2026-109618"
    check "コメントの中の要素は、本文の囲みに数えない" \
        "$(out 'scalar grep { grep { $_ eq "CVE-2026-199999" } @{ $_->{cves} } } @{ $d->{items} }')" "0"
    check "記事の本文に、ページの上のメニューと横の一覧の文が入らない" \
        "$(out 'scalar grep { ($_->{article_text} // "") =~ /グローバルナビゲーション|お問い合わせ|過去の注意情報|最新情報/ } @{ $d->{items} }')" "0"
    check "偽の curl の記録が、ほかのサイトの URL を持たない" \
        "$(grep '^ARG http' "$CASE/curl.log" | grep -cv '^ARG https://www\.\(cisa\.gov\|jpcert\.or\.jp\|ipa\.go\.jp\)/\|^ARG https://cvemon\.intruder\.io/')" "0"
    check "2回目の curl の呼び出しが、直近7日の JPCERT/CC と IPA の記事のページを取る" \
        "$(awk '/^CALL$/ { n++ } n == 2 && /^ARG https?:/ { print $2 }' "$CASE/curl.log" | sort | tr '\n' ' ')" \
        "https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html https://www.ipa.go.jp/security/security-alert/2026/alert20261022.html https://www.jpcert.or.jp/at/2026/at260033.html https://www.jpcert.or.jp/at/2026/at260034.html https://www.jpcert.or.jp/at/2026/at260035.html "
    check "2回目の curl の呼び出しが、記事のページごとに15秒で打ち切る" \
        "$(awk '/^CALL$/ { n++ } n == 2 && prev == "ARG --max-time" { print $2 } { prev = $0 }' "$CASE/curl.log" | sort -u | tr '\n' ' ')" "15 "
}
addcase samples

case_jpcert_503() {
    put "$JPCERT_URL" 503 "$FIX/test-feeds/jpcert.rdf"
    run_feeds
    check "JPCERT/CC の応答を 503 にすると、ほかの3つの出どころの項目が返る" \
        "$(out 'my %s = map { $_->{source} => 1 } map { @{ $_->{sources} } } @{ $d->{items} }; join " ", sort keys %s')" \
        "cvemon ipa kev"
    check "JPCERT/CC が failed に入る" \
        "$(out 'join " ", map { "$_->{source}|$_->{name}|$_->{error}" } @{ $d->{failed} }')" \
        "jpcert|JPCERT/CC の注意喚起|HTTP 503"
}
addcase jpcert_503

case_kev_timeout() {
    export KP_FAKE_CURL_DELAY="$KEV_URL=60"
    start=$(date +%s)
    run_feeds
    elapsed=$(($(date +%s) - start))
    check "KEV の応答を60秒遅らせると、feeds.pl が40秒で打ち切る" \
        "$([ "$elapsed" -ge 38 ] && [ "$elapsed" -le 50 ] && echo in-time || echo "elapsed=$elapsed")" "in-time"
    check "KEV が failed に入る" "$(out 'join " ", map { $_->{source} } @{ $d->{failed} }')" "kev"
    check "ほかの3つの出どころの項目が返る" \
        "$(out 'my %s = map { $_->{source} => 1 } map { @{ $_->{sources} } } @{ $d->{items} }; join " ", sort keys %s')" \
        "cvemon ipa jpcert"
}
addcase kev_timeout

case_article_no_body() {
    put https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html 200 "$FIX/test-feeds/article-ipa-no-main.html"
    run_feeds
    check "本文の囲みが無いページの項目は、題名の番号だけを持ち、article_ok が偽になり、記事の本文を持たない" \
        "$(out "$(item_with ipa https://www.ipa.go.jp/security/security-alert/2026/1021-httpd.html 'join "|", scalar @{ $i->{cves} }, ($i->{article_ok} ? "true" : "false"), (defined $i->{article_text} ? "text" : "none")')")" \
        "0|false|none"
}
addcase article_no_body

run_cases newcase
finish_tests
