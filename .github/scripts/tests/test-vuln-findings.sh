#!/usr/bin/env bash
# =====================================================================
# vuln-findings.pl の自動テスト
#
# Issue の一覧は、同じフォルダの fake-findings-gh.pl で作り、GraphQL の答えの形で渡す。コードは一時のリポジトリに置く。
# 審査から起票までを通した動きは、test-vuln-review-ci.sh が確かめる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
# perl に渡す式と Markdown の ` を、単引用符の中にそのまま書く
# shellcheck disable=SC2016
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
FINDINGS="$(dirname "$TESTS_DIR")/vuln-findings.pl"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C STATE_KEY=test-key FAKE_DIR="$WORK"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

store() { perl "$TESTS_DIR/fake-findings-gh.pl" store "$1"; }
findings() { perl "$FINDINGS" "$@"; }
# 使い方: value <perl の式>   標準入力の JSON を $d に読み、式の値を出す
value() {
    perl -MJSON::PP -e '
        my $d = JSON::PP->new->utf8->decode(do { local $/; <STDIN> });
        my $v = eval $ARGV[0];
        die $@ if $@;
        $v //= "";
        utf8::encode($v) if utf8::is_utf8($v);
        print "$v\n";
    ' "$1"
}

cd "$WORK" || exit 1
echo DogisRiki-bot >accounts
git init -q -b main repo && cd repo || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
git config commit.gpgsign false
cat >a.go <<'GO'
package a

import "fmt"

// 最初の関数
func first(id string) string {
	return fmt.Sprintf("select %s", id)
}

func second(id string) string {
	return id
}

const query = `
func fake() {
}
`

func third() {
	run(query)
}
GO
cat >b.tsx <<'TS'
import { x } from './x';

export const A = ({ html }: Props) => {
    return <div dangerouslySetInnerHTML={{ __html: html }} />;
};

export const B = () => {
    return <p>{x}</p>;
};
TS
git add -A && git commit -q -m one
C1=$(git rev-parse HEAD)

commit() { git add -A && git commit -q --allow-empty -m next && HEAD_SHA=$(git rev-parse HEAD); }

# 使い方: finding <PR の番号> <origin> <種類> <場所> [<コミット>]   CI が作った指摘の Issue を足す
finding() {
    local anchor
    anchor=$(findings anchor --commit="${5:-$C1}" --place="$4" 2>/dev/null) || anchor=null
    BODY="<!-- vuln-finding v1 {\"anchor\":$anchor,\"kind\":\"$3\",\"origin\":\"$2\",\"place\":\"$4\",\"pr\":$1,\"tree\":\"${5:-$C1}\"} -->
<!-- vuln-description-start -->
指摘の説明
<!-- vuln-description-end -->" store "my \$n = @{ \$s->{issues} } + 1; utf8::decode(my \$body = \$ENV{BODY});
        push @{ \$s->{issues} }, { number => \$n, title => 't', state => 'OPEN', createdAt => tick(), author => actor('keirekipro-ci'),
            body => \$body, labels => { nodes => [ { name => 'origin/$2' } ] }, comments => { nodes => [] }, timelineItems => { nodes => [] } }"
}
start() {
    rm -f "$WORK/store.json"
    store '1'
    : >"$WORK/merged"
    echo 'owner-user' >"$WORK/people"
    echo '{}' >"$WORK/state"
}
issues_file() {
    store 'open my $o, ">", "$dir/issues" or die;
        print $o $J->encode({ data => { repository => { issues => { nodes => $s->{issues} } } } }); close $o'
}

# 使い方: decide <状態の JSON> <need> [<again>]   決めた動きと理由を出す。
decide() {
    echo "$1" >"$WORK/state"
    issues_file
    findings decide --state="$WORK/state" --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 \
        --head="$C1" --base="$C1" --tree="$C1" --change=c1 --need="$2" --again="${3:-false}" |
        value '"$d->{action}:$d->{halt}:$d->{remaining_count}:$d->{incomplete_count}"'
}

# 使い方: plan <指摘の JSON の配列> [<head>]   PR 7 の審査の結果から操作の一覧を作り、$WORK/plan に書く
plan() {
    local tree="${2:-$C1}"
    issues_file
    echo "{\"pr\":7,\"head\":\"$tree\",\"tree\":\"$tree\",\"base\":\"$C1\",\"halt\":\"\"}" >"$WORK/meta"
    echo "{\"status\":\"remaining\",\"findings\":$1}" >"$WORK/outcome"
    findings plan --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --issues="$WORK/issues" \
        --accounts="$WORK/accounts" --merged="$WORK/merged" --people="$WORK/people" --repo=o/r >"$WORK/plan"
}
found() { printf '{"kind":"%s","place":"%s","origin":"%s","same_as":"%s","description":"%s"}' "$1" "$2" "$3" "$4" "${5:-説明}"; }
# 新しく作るものの番号は 0 にする
planned() { value '"$d->{status} " . join ",", map { "$_->{number}:$_->{blocking}" } @{ $d->{issues} }' <"$WORK/plan"; }

if want anchor; then
    # 使い方: holds <名前> <期待> <場所>   C1 で取り下げた指摘が、今のコミットでも効いているかを確かめる
    holds() {
        local anchor got
        start
        finding 7 pr injection "$3"
        anchor=$(findings anchor --commit="$C1" --place="$3")
        BODY="<!-- vuln-evidence v1 {\"commit\":\"$C1\",\"anchors\":[$anchor]} -->" \
            store 'act(1, "comment", "DogisRiki-bot", $ENV{BODY}); act(1, "close", "owner-user", "NOT_PLANNED")'
        issues_file
        echo '{"status":"remaining","change":"x"}' >"$WORK/state"
        # 記録がある(need=false)PR では、止める指摘が無ければ none になる
        got=$(findings decide --state="$WORK/state" --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 \
            --head="$HEAD_SHA" --base="$C1" --tree="$HEAD_SHA" --change=c2 --need=false --again=false |
            value '$d->{action} eq "none" ? "yes" : "no"')
        expect_eq "$1" "$got" "$2"
    }
    expect_eq "関数のまとまりだけを控える" "$(findings anchor --commit="$C1" --place=a.go:7 | value '$d->{lines}')" "3"
    expect_eq "字下げの無い文字列の途中なら、ファイルの全体を控える" "$(findings anchor --commit="$C1" --place=a.go:15 | value '$d->{lines}')" "21"
    expect_eq "TypeScript のコンポーネントのまとまりを控える" "$(findings anchor --commit="$C1" --place=b.tsx:4 | value '$d->{lines}')" "3"
    rc=0
    findings anchor --commit="$C1" --place=a.go:99 >/dev/null 2>&1 || rc=$?
    expect_eq "無い行は失敗にする" "$rc" "2"
    rc=0
    findings anchor --commit="$C1" --place=../a.go:1 >/dev/null 2>&1 || rc=$?
    expect_eq "リポジトリの外を指す場所は失敗にする" "$rc" "2"

    sed -i 's/return id$/return id + "x"/; s/^package a$/package a\n\n\/\/ 足した行/' a.go
    commit
    holds "別の関数が変わり、行がずれても効く" yes a.go:7
    holds "指摘の関数が変われば効かない" no a.go:11
    git checkout -q "$C1" -- a.go
    { echo && git show "$C1:a.go" | sed -n '6,8p'; } >>a.go
    commit
    holds "同じまとまりが2つになれば効かない" no a.go:7
    git rm -q a.go
    commit
    holds "ファイルが無くなれば効かない" no a.go:7
fi

if want decide; then
    start
    same="\"change\":\"c1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"checked_at\":\"2020-01-01T00:00:00Z\""
    expect_eq "状態も記録も無ければ審査する" "$(decide '{}' true)" "review::0:0"
    expect_eq "状態が無く、記録があれば何もしない" "$(decide '{}' false)" "none::0:0"
    expect_eq "署名の合わない状態なら審査する" "$(decide '{"invalid":1}' false)" "review::0:0"
    expect_eq "審査が済んだ同じコードは判定し直す" "$(decide "{\"status\":\"remaining\",\"remaining_count\":1,$same}" true)" "settle::1:0"
    expect_eq "コードが変われば審査する" "$(decide '{"status":"remaining","remaining_count":1,"change":"c0"}' true)" "review::1:0"
    expect_eq "指摘の残りが3回で止まる" "$(decide '{"status":"remaining","remaining_count":3,"change":"c0"}' true)" "settle:limit:3:0"
    expect_eq "again なら回数で止めない" "$(decide '{"status":"remaining","remaining_count":3,"change":"c0"}' true true)" "review::0:0"
    for status in incomplete unavailable unfiled; do
        expect_eq "$status の同じ変更は審査し直す" "$(decide "{\"status\":\"$status\",\"incomplete_count\":2,$same}" true)" "review::0:2"
        expect_eq "$status でも、済まなかった回数が3回なら止まる" "$(decide "{\"status\":\"$status\",\"incomplete_count\":3,$same}" true)" "settle:stuck:0:3"
    done
    expect_eq "済まなかった回数は、変更が変われば0に戻す" "$(decide '{"status":"incomplete","incomplete_count":3,"change":"c0"}' true)" "review::0:0"

    finding 7 pr injection a.go:7
    expect_eq "記録があっても、止める指摘の Issue があれば判定し直す" "$(decide "{\"status\":\"recorded\",$same}" false)" "settle::0:0"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    expect_eq "開発者が操作すれば、残りの回数を0に戻す" \
        "$(decide "{\"status\":\"remaining\",\"remaining_count\":3,\"change\":\"c0\",\"checked_at\":\"2020-01-01T00:00:00Z\"}" true)" "review::0:0"
    start
    expect_eq "状態に書いた Issue が無くなっていれば審査し直す" \
        "$(decide "{\"status\":\"recorded\",\"issues\":[{\"number\":5,\"kind\":\"xss\",\"place\":\"b.tsx:4\",\"origin\":\"pr\"}],$same}" false)" "review::0:0"
fi

if want issue_owner; then
    listed="{\"status\":\"remaining\",\"change\":\"c0\",\"issues\":[{\"number\":1,\"kind\":\"injection\",\"place\":\"a.go:7\",\"origin\":\"pr\"}]}"
    # 使い方: verdict <名前> <期待する動き> <Issue を変える perl の文>   指摘の Issue を変えたときに、止める指摘でなくなるかを確かめる
    verdict() {
        start
        finding 7 pr injection a.go:7
        store "$3"
        expect_eq "$1" "$(decide "$listed" false)" "$2"
    }
    verdict "開発者がラベルを付ければ通る" "none::0:0" 'act(1, "label", "owner-user", "origin/existing")'
    verdict "開発者が not planned で閉じれば通る" "none::0:0" 'act(1, "close", "owner-user", "NOT_PLANNED")'
    verdict "開発者が duplicate で閉じても通らない" "review::0:0" 'act(1, "close", "owner-user", "DUPLICATE")'
    verdict "ほかの App が閉じても通らない" "review::0:0" 'act(1, "close", "other[bot]", "NOT_PLANNED")'
    verdict "Claude のアカウントの大文字と小文字を区別しない" "review::0:0" 'act(1, "close", "dogisriki-BOT", "NOT_PLANNED")'
    mark='<!-- vuln-evidence v1 {\"commit\":\"0\",\"anchors\":[]} -->'
    verdict "根拠のコメントのある取り下げは通る" "none::0:0" "act(1, 'comment', 'DogisRiki-bot', qq{$mark\n根拠}); act(1, 'close', 'owner-user', 'NOT_PLANNED')"
    verdict "取り下げのあとに、根拠のコメントの印が書き換えで消えれば通らない" "review::0:0" \
        "act(1, 'comment', 'DogisRiki-bot', qq{$mark\n根拠}); act(1, 'close', 'owner-user', 'NOT_PLANNED'); act(1, 'editcomment', 'DogisRiki-bot', 0, '別の根拠')"
    verdict "取り下げのあとに、コメントが消されれば通らない" "review::0:0" \
        "act(1, 'comment', 'DogisRiki-bot', qq{$mark\n根拠}); act(1, 'close', 'owner-user', 'NOT_PLANNED'); act(1, 'uncomment', 'DogisRiki-bot', 0)"
    verdict "消えたアカウントの操作は通らない" "review::0:0" \
        'act(1, "close", "x", "NOT_PLANNED"); issue(1)->{timelineItems}{nodes}[0]{actor} = undef'
    verdict "人が本文を直した Issue のラベルは通らない" "review::0:0" \
        'act(1, "edit", "owner-user", issue(1)->{body}); act(1, "label", "owner-user", "origin/existing")'
    verdict "開発者がラベルを付けたあとに、Claude が付け直しても通らない" "review::0:0" \
        'act(1, "label", "owner-user", "origin/existing"); act(1, "unlabel", "DogisRiki-bot", "origin/existing"); act(1, "label", "DogisRiki-bot", "origin/existing")'
    start
    finding 7 pr injection a.go:7
    store 'issue(1)->{author} = actor("owner-user")'
    expect_eq "CI のほかが作った Issue は、この PR の指摘に数えない" "$(decide '{"status":"recorded","change":"c0"}' false)" "none::0:0"
fi

if want matching; then
    start
    plan "[$(found injection a.go:7 pr none),$(found injection a.go:6-8 existing none 別の説明),$(found xss b.tsx:4 existing none)]"
    expect_eq "同じ場所の指摘を1つにまとめ、止めるほうを採る" "$(planned)" "remaining 0:1,0:0"
    start
    plan "[$(found injection a.go:7 existing none)]"
    expect_eq "前からあった指摘だけなら合格にする" "$(planned)" "recorded 0:0"

    start
    finding 7 pr injection a.go:7
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "一度止めた指摘は、審査役が「前からあった」に変えても止める" "$(planned)" "remaining 1:1"
    plan '[]'
    expect_eq "見つからなくなった指摘は閉じる" "$(planned) $(value '$d->{ops}[0]{payload}{state_reason}' <"$WORK/plan")" "recorded  completed"
    expect_eq "PR が作った脆弱性なら、本番に出す作業が要らないことを書く" \
        "$(value '$d->{ops}[1]{payload}{body}' <"$WORK/plan" | grep -c '本番に出す作業は要りません')" "1"
    start
    finding 7 unknown injection a.go:7
    plan '[]'
    expect_eq "前からあったかを決められない脆弱性なら、本番に出すまで残ることと、要る作業を書く" \
        "$(value '$d->{ops}[1]{payload}{body}' <"$WORK/plan" | grep -c '所有者が `Production Release` を動かすまで、本番に残ります')" "1"

    start
    finding 7 pr injection a.go:7
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "取り下げた指摘と同じものは通す" "$(planned)" "recorded 1:0"
    plan "[$(found injection a.go:11 pr vuln-1)]"
    expect_eq "取り下げた指摘の番号でも、別の関数なら新しい指摘にする" "$(planned)" "remaining 0:1"
    plan "[$(found xss a.go:7 pr vuln-1)]"
    expect_eq "取り下げた指摘の番号でも、種類が違えば新しい指摘にする" "$(planned)" "remaining 0:1"
    plan "[$(found injection a.go:7 pr none)]"
    expect_eq "番号が無ければ、取り下げた指摘として通さない" "$(planned)" "remaining 0:1"

    start
    finding 3 pr injection a.go:7
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "マージされていない別の PR の指摘とは結び付けない" "$(planned)" "recorded 0:0"
    echo 3 >"$WORK/merged"
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "マージ済みの PR が残した指摘は、前からあったものなら止めず、Issue を増やさない" "$(planned)" "recorded 1:0"
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "main にある指摘と同じ行でも、この PR が攻撃を届くようにしたなら止める" "$(planned)" "remaining 0:1"
    finding 7 pr injection a.go:7
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "そのあとの審査では、この PR の Issue に結び付ける" "$(planned)" "remaining 2:1"
    start
    finding 3 pr injection a.go:7
    store 'act(1, "label", "owner-user", "origin/existing")'
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "開発者がほかの PR で「前からあった」に直した指摘は、審査役の判定によらず通す" "$(planned)" "recorded 1:0"
    sed -i 's/return id/return id + "y"/' a.go
    commit
    plan "[$(found injection a.go:7 existing vuln-1)]" "$HEAD_SHA"
    expect_eq "ほかの PR で直した指摘のコードが変わっても、開いている Issue があれば増やさない" "$(planned)" "recorded 1:0"
    plan "[$(found injection a.go:7 pr vuln-1)]" "$HEAD_SHA"
    expect_eq "コードが変わったあとは、この PR が作ったと判定されれば止める" "$(planned)" "remaining 0:1"
    git checkout -q "$C1" -- a.go
    commit

    start
    finding 7 pr injection a.go:6
    plan "[$(found injection a.go:8 pr none),$(found injection a.go:6 pr vuln-1)]"
    expect_eq "同じ関数の、同じ種類の別の指摘を捨てない" "$(planned)" "remaining 1:1,0:1"
    plan "[$(found injection a.go:8 pr none)]"
    expect_eq "同じ関数の別の行の指摘は、番号が無ければ新しい指摘にする" "$(planned)" "remaining 0:1"
    plan "[$(found injection a.go:6-7 pr none)]"
    expect_eq "行が重なる指摘は、番号が無くても同じ指摘にする" "$(planned)" "remaining 1:1"
    plan "[$(found xss a.go:8 pr vuln-1),$(found injection a.go:6 pr vuln-1)]"
    expect_eq "種類の違う2つの指摘が同じ番号でも、どちらも残す" "$(planned)" "remaining 1:1,0:1"
fi

if want moved_file; then
    known_list() {
        issues_file
        findings known --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 --head="$HEAD_SHA" --tree="$HEAD_SHA"
    }
    git mv a.go moved.go
    commit
    renamed=$HEAD_SHA

    start
    finding 3 existing injection a.go:7
    expect_eq "名前を変えたファイルの指摘も、審査役に渡す" "$(known_list | grep -c -e '^## vuln-1$' -e '^- 今のコード: ')" "2"
    plan "[$(found injection moved.go:7 existing vuln-1)]" "$renamed"
    expect_eq "名前を変えただけの、前からの脆弱性の Issue を増やさない" "$(planned)" "recorded 1:0"
    plan "[$(found injection moved.go:7 existing none)]" "$renamed"
    expect_eq "審査役が番号を書き落としても、移したコードが同じなら Issue を増やさない" "$(planned)" "recorded 1:0"
    plan "[$(found injection moved.go:11 existing none)]" "$renamed"
    expect_eq "移した先の別の関数の指摘は、番号が無ければ新しい Issue にする" "$(planned)" "recorded 0:0"
    plan "[$(found xss moved.go:7 existing vuln-1)]" "$renamed"
    expect_eq "移した先でも、種類が違えば新しい Issue にする" "$(planned)" "recorded 0:0"
    plan "[$(found injection moved.go:7 pr vuln-1)]" "$renamed"
    expect_eq "移した先で、この PR が攻撃を届くようにしたなら止める" "$(planned)" "remaining 0:1"

    start
    finding 7 pr injection a.go:7
    plan "[$(found injection moved.go:7 pr vuln-1)]" "$renamed"
    expect_eq "この PR の指摘は、名前を変えても同じ Issue で止め続ける" "$(planned)" "remaining 1:1"
    expect_eq "移した先の場所を Issue に書く" \
        "$(value 'join ",", map { $_->{payload}{title} // "" } grep { $_->{method} eq "PATCH" } @{ $d->{ops} }' <"$WORK/plan" | grep -c 'moved.go:7')" "1"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    plan "[$(found injection moved.go:7 pr vuln-1)]" "$renamed"
    expect_eq "取り下げた指摘は、名前を変えれば通さない" "$(planned)" "remaining 0:1"

    git show "$C1:a.go" >a.go
    commit
    start
    finding 3 existing injection a.go:7
    plan "[$(found injection moved.go:7 existing vuln-1)]" "$HEAD_SHA"
    expect_eq "元の場所にコードが残っていれば、別のファイルの指摘は新しい Issue にする" "$(planned)" "recorded 0:0"
    sed -i '6,8d' a.go
    commit
    plan "[$(found injection moved.go:7 existing vuln-1)]" "$HEAD_SHA"
    expect_eq "関数だけを別のファイルに移したときも、Issue を増やさない" "$(planned)" "recorded 1:0"
    git rm -q moved.go
    git checkout -q "$C1" -- a.go
    commit
fi

if want main_issue; then
    entry='"number":1,"kind":"injection","place":"a.go:7","origin":"existing","blocking":0'
    # 使い方: settle <状態に書いた1件の中身>   PR 7 の判定し直しを行い、$WORK/plan に書く
    settle() {
        issues_file
        recorded="{\"status\":\"recorded\",\"change\":\"c1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"issues\":[{$1}]}"
        echo "$recorded" >"$WORK/state"
        echo "{\"pr\":7,\"head\":\"$C1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"halt\":\"\"}" >"$WORK/meta"
        echo '{"status":"settle"}' >"$WORK/outcome"
        findings plan --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --issues="$WORK/issues" \
            --accounts="$WORK/accounts" --merged="$WORK/merged" --people="$WORK/people" --repo=o/r >"$WORK/plan"
    }
    # 使い方: still_passes <名前> <Issue を作った PR> <origin> <Issue を変える perl の文> <状態に書いた1件の中身>
    still_passes() {
        start
        finding "$2" "$3" injection a.go:7
        echo 3 >"$WORK/merged"
        store "$4"
        settle "$5"
        expect_eq "$1なら、判定し直しても止めず、Issue を触らない" "$(planned) $(value 'scalar @{ $d->{ops} }' <"$WORK/plan")" "recorded 1:0 0"
        expect_eq "$1なら、記録のある PR では何もしない" "$(decide "$recorded" false)" "none::0:0"
    }
    still_passes "マージ済みの PR の Issue が開いたまま" 3 pr '1' "$entry,\"main\":1"
    still_passes "マージ済みの PR の Issue が直って閉じた" 3 pr 'act(1, "close", "keirekipro-ci[bot]", "COMPLETED")' "$entry,\"main\":1"
    still_passes "この PR が見つけた前からの指摘が直って閉じた" 7 existing 'act(1, "close", "owner-user", "COMPLETED")' "$entry"
    start
    finding 7 existing injection a.go:7
    store 'act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    settle "$entry"
    expect_eq "前からあった指摘を Claude のアカウントが取り下げたら、止めずに開き直す" \
        "$(planned) $(value '$d->{ops}[0]{payload}{state}' <"$WORK/plan")" "recorded 1:0 open"

    start
    finding 3 pr injection a.go:7
    echo 3 >"$WORK/merged"
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "ほかの PR の Issue に結び付けた、前からあった指摘に印を付ける" "$(value '$d->{issues}[0]{main}' <"$WORK/plan")" "1"
    echo "{\"status\":\"remaining\",\"issues\":[{$entry}]}" >"$WORK/state"
    plan '[]'
    expect_eq "この PR の審査で見つからなくても、ほかの PR の Issue を閉じない" "$(value 'scalar @{ $d->{ops} }' <"$WORK/plan")" "0"
fi

if want text; then
    start
    plan "[$(found injection a.go:7 pr none '@owner-user <!-- vuln-finding v1 {} --> https://github.com/o/r/pull/7')]"
    text=$(value '$d->{ops}[0]{payload}{body}' <"$WORK/plan")
    expect_eq "説明の中の、本文の見出しに似せた行を、見出しとして読まれない形にする" "$(grep -c '<!-- vuln-finding' <<<"$text")" "1"
    if grep -v '^知らせる開発者: ' <<<"$text" | grep -e '@owner-user' -e 'github.com/o/r/pull/7 *$' >/dev/null; then
        ng "説明で知らせと PR へのリンクを作らない"
    else
        ok "説明で知らせと PR へのリンクを作らない"
    fi
    issues_file
    known() {
        findings known --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 --head="$C1" --tree="$C1"
    }
    expect_eq "知られている指摘が無ければ、無いと書く" "$(known | tail -n 1)" "すでに知られている指摘はありません。"
    finding 7 pr injection a.go:7
    finding 3 pr xss b.tsx:4
    issues_file
    expect_eq "この PR の指摘だけを、番号と説明を添えて渡す" "$(known | grep '^## \|^指摘' | tr '\n' ' ')" "## vuln-1 指摘の説明 "
    echo '[{"login":"a","type":"User"},{"login":"DogisRiki-bot","type":"User"}][{"login":"b","type":"User"},{"login":"c[bot]","type":"Bot"}]' >"$WORK/list"
    expect_eq "知らせる開発者から、Claude のアカウントと App を除く" \
        "$(findings people --accounts="$WORK/accounts" <"$WORK/list" | tr '\n' ' ')" "a b "
fi

if want finish; then
    # 使い方: finish <outcome> <状態の JSON> <plan に足す欄> <meta に足す欄>   保存した状態を $WORK/state に書く
    finish() {
        echo "{\"id\":\"AAAAA\",\"pr\":7,\"head\":\"$C1\",\"base\":\"$C1\",\"tree\":\"$C1\",\"change\":\"c\",\"incomplete_count\":0,$4}" >"$WORK/meta"
        echo "$1" >"$WORK/outcome"
        echo "$2" >"$WORK/state"
        echo "{\"ops\":[],\"issues\":[],$3}" >"$WORK/plan"
        findings finish --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --plan="$WORK/plan" --dir="$WORK" \
            --path=prs/7.md --checked-at=2026-01-01T00:00:00Z --failed="${5:-false}" >"$WORK/content"
        printf '{"content":"%s","sha":"s1"}' "$(cat "$WORK/content")" | findings state --path=prs/7.md --pushed=ci >"$WORK/state"
    }
    start
    printf '{"number":4}' >"$WORK/0001.response"
    finish '{"status":"remaining"}' '{"created":[{"number":3,"title":"前"}]}' \
        '"status":"remaining","ops":[{"create":0}],"created":[{"title":"後"}]' '"halt":"","remaining_count":2'
    expect_eq "前の審査で起票した Issue も、起票したものに残す" "$(value 'join ",", map { $_->{number} } @{ $d->{created} }' <"$WORK/state")" "3,4"
    expect_eq "指摘が残った審査を数える" "$(value '$d->{remaining_count}' <"$WORK/state")" "3"
    finish '{"status":"remaining"}' '{}' '"status":"remaining","created":[],"operated":1' '"halt":"","remaining_count":2'
    expect_eq "審査の途中で開発者が操作すれば、数え直す" "$(value '$d->{remaining_count}' <"$WORK/state")" "1"
    finish '{"status":"settle"}' '{"reasons":["受け持ち 1 の 1 回目: 読めない"]}' '"status":"incomplete","created":[]' '"halt":"stuck","remaining_count":0' true
    finish '{"status":"settle"}' "$(cat "$WORK/state")" '"status":"incomplete","created":[]' '"halt":"stuck","remaining_count":0' true
    expect_eq "判定し直しても審査の理由を残し、起票の失敗の理由を重ねない" \
        "$(value 'join "|", map { utf8::encode($_); $_ } @{ $d->{reasons} }' <"$WORK/state")" \
        "受け持ち 1 の 1 回目: 読めない|非公開のリポジトリの Issue に書けませんでした"

    start
    finding 7 pr injection a.go:7
    finding 7 pr xss b.tsx:4
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    issues_file
    echo "{\"pr\":7,\"head\":\"$C1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"halt\":\"limit\"}" >"$WORK/meta"
    echo '{"status":"settle"}' >"$WORK/outcome"
    echo '{"status":"remaining","checked_at":"2020-01-01T00:00:00Z"}' >"$WORK/state"
    findings plan --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --issues="$WORK/issues" \
        --accounts="$WORK/accounts" --merged="$WORK/merged" --people="$WORK/people" --repo=o/r >"$WORK/plan"
    expect_eq "審査をやめると決めたあとに開発者が操作すれば、見張りが動かし直せるように、判定した時刻を進めない" \
        "$(value '"$d->{operated} $d->{keep_checked_at}"' <"$WORK/plan")" "1 1"
fi

if want pushed; then
    A=$(printf '%040d' 1)
    B=$(printf '%040d' 2)
    # 使い方: pushed <名前> <期待> <コミット> <記録の「<コミット> <種類> <人>」、新しい順…>
    pushed() {
        local name="$1" want_word="$2" commit="$3"
        shift 3
        expect_eq "$name" "$(printf '%s\n' "$@" | perl -MJSON::PP -lane '
            print JSON::PP->new->encode([ map { { after => $_->[0], activity_type => $_->[1], actor => { login => $_->[2] } } } [@F] ]);
        ' | findings pushed --commit="$commit")" "$want_word"
    }
    CI="keirekipro-ci[bot]"
    pushed "CI の push だけなら使う" ci "$A" "$B push $CI" "$A push $CI" "$B branch_creation owner-user"
    pushed "CI のほかが書いたコミットは使わない" other "$A" "$A push owner-user"
    pushed "CI が書いたあとに、CI のほかが push すれば使わない" other "$A" "$B push owner-user" "$A push $CI"
    pushed "CI が書いたあとに、強制 push があれば使わない" other "$A" "$B force_push $CI" "$A push $CI"
    pushed "CI のほかの push よりあとに CI が書けば使う" ci "$B" "$B push $CI" "$A push owner-user"
    pushed "コミットの記録がまだ無ければ、分からないと答える" unknown "$A" "$B push $CI" "$B branch_creation owner-user"
    pushed "コミットが無く、履歴が作り直されていなければ使う" ci "" "$B push $CI"
    pushed "コミットが無く、履歴が作り直されていれば使わない" other "" "$B push $CI" "$A force_push owner-user"
fi

if want signature; then
    start
    echo "{\"id\":\"AAAAA\",\"pr\":7,\"head\":\"$C1\",\"base\":\"$C1\",\"tree\":\"$C1\",\"change\":\"c\",\"halt\":\"\",\"remaining_count\":0,\"incomplete_count\":0}" >"$WORK/meta"
    echo '{"status":"recorded","findings":[],"reasons":[],"reports":[{"part":1,"try":1,"report":"報告 -->"}]}' >"$WORK/outcome"
    echo '{"status":"recorded","ops":[],"created":[],"issues":[]}' >"$WORK/plan"
    content=$(findings finish --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --plan="$WORK/plan" --dir="$WORK" \
        --path=prs/7.md --checked-at=2026-01-01T00:00:00Z --failed=false)
    # 使い方: read_back <パス> <base64 の中身> <式>
    read_back() { printf '{"content":"%s","sha":"s1"}' "$2" | findings state --path="$1" --pushed="${4:-ci}" | value "$3"; }
    expect_eq "書いた状態を読み戻せる" "$(read_back prs/7.md "$content" '"$d->{status} $d->{file_sha} $d->{invalid}"')" "recorded s1 "
    expect_eq "報告も読み戻せる" "$(read_back prs/7.md "$content" '$d->{reports}' | grep -c '^報告 -->$')" "1"
    expect_eq "ほかの PR のファイルに写した状態は認めない" "$(read_back prs/8.md "$content" '"$d->{status}$d->{invalid}"')" "1"
    changed=$(printf '%s' "$content" | base64 -d | sed 's/"recorded"/"remaining"/' | base64 | tr -d '\n')
    expect_eq "書き換えた状態は認めない" "$(read_back prs/7.md "$changed" '"$d->{status}$d->{invalid}"')" "1"
    expect_eq "署名が合っても、CI が最後に書いた中身でなければ認めない" "$(read_back prs/7.md "$content" '"$d->{status}$d->{invalid} $d->{file_sha}"' other)" "1 s1"
    expect_eq "鍵が違えば認めない" "$(STATE_KEY=other read_back prs/7.md "$content" '"$d->{status}$d->{invalid}"')" "1"
    rc=0
    printf '{"content":"%s","sha":"s1"}' "$content" | STATE_KEY='' findings state --path=prs/7.md --pushed=ci >/dev/null 2>&1 || rc=1
    expect_eq "鍵が無ければ失敗で終わる" "$rc" "1"
fi

# 使い方: report <報告の引数…>   Claude が見つけた脆弱性の起票の JSON を $WORK/report に書く
report() {
    issues_file
    findings report --issues="$WORK/issues" --accounts="$WORK/accounts" --tree="$APP_TREE" --commit="$HEAD_SHA" \
        --title='題名' --text="$WORK/text" "$@" >"$WORK/report"
}
# 使い方: filed <報告の引数…>   起票の JSON のとおりに、Claude のアカウントが Issue を作ったことにする
filed() {
    report "$@"
    store 'open my $in, "<:raw", "$dir/report" or die; my $d = $J->decode(do { local $/; <$in> });
        push @{ $s->{issues} }, { number => @{ $s->{issues} } + 1, title => $d->{title}, state => "OPEN", createdAt => tick(),
            author => actor("DogisRiki-bot"), body => $d->{body}, labels => { nodes => [ map { { name => $_ } } @{ $d->{labels} } ] },
            comments => { nodes => [] }, timelineItems => { nodes => [] } }'
}
# 使い方: fixing <番号> <ブランチ> <合否>   出荷の前に Claude が書くコメントを足す
fixing() {
    BODY=$(findings fix --branch="$2" --result="$3" --text="$WORK/text" | value '$d->{body}') \
        store "utf8::decode(my \$b = \$ENV{BODY}); act($1, 'comment', 'DogisRiki-bot', \$b)"
}
HEAD_SHA=$C1
APP_TREE=$C1
echo '攻撃者が @owner-user の一覧を読める' >"$WORK/text"

if want report; then
    mkdir -p terraform .github
    echo 'resource "x" "y" {}' >terraform/main.tf
    echo 'on: push' >.github/w.yaml
    commit
    start
    # 使い方: area_of <場所の引数>   起票の印に書いた場所の種類を出す
    area_of() {
        report --kind=authorization "$1"
        value '$d->{body} =~ /"area":"(\w+)"/ ? $1 : "none"' <"$WORK/report"
    }
    expect_eq "アプリの木にある場所は、アプリのコードとする" "$(area_of --place=a.go:7)" "app"
    expect_eq "terraform/ の場所は、AWS の設定とする" "$(area_of --place=terraform/main.tf:1)" "aws"
    expect_eq "そのほかのファイルは、開発の仕組みとする" "$(area_of --place=.github/w.yaml:1)" "dev"
    expect_eq "リポジトリの外の設定は、文で場所を書ける" "$(area_of --setting='AWS のコンソール')" "setting"
    expect_eq "起票の文で、人への知らせを作らない" "$(value '$d->{body}' <"$WORK/report" | grep -c '@owner-user')" "0"
    printf 'owner-user\nother-user\n' >"$WORK/names"
    report --kind=authorization --place=a.go:7 --people="$WORK/names"
    expect_eq "渡した開発者に知らせる" "$(value '$d->{body}' <"$WORK/report" | grep "^知らせる開発者: ")" "知らせる開発者: @owner-user @other-user"
    for bad in --place=a.go:99 --place=../x:1 --place=a.go "--setting=\`x\`"; do
        rc=0
        report --kind=authorization "$bad" 2>/dev/null || rc=$?
        expect_eq "読めない場所は起票しない: $bad" "$rc" "2"
    done
    rc=0
    report --kind=nothing --place=a.go:7 2>/dev/null || rc=$?
    expect_eq "知らない種類は起票しない" "$rc" "2"

    start
    filed --kind=injection --place=a.go:7
    # 使い方: same_as <報告の引数…>   同じ脆弱性として返した番号を出す。起票するときは new と出す
    same_as() { report "$@" && value '$d->{same} // "new"' <"$WORK/report"; }
    expect_eq "同じ行の、同じ種類の Issue が開いていれば起票しない" "$(same_as --kind=injection --place=a.go:7)" "1"
    expect_eq "同じ関数の別の行なら起票する" "$(same_as --kind=injection --place=a.go:8)" "new"
    expect_eq "種類が違えば起票する" "$(same_as --kind=authorization --place=a.go:7)" "new"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    expect_eq "開発者が誤りとして閉じたものは、コードが変わるまで起票しない" "$(same_as --kind=injection --place=a.go:7)" "1"
    APP_TREE=$HEAD_SHA
    expect_eq "コードが変われば、また起票する" "$(same_as --kind=injection --place=a.go:7)" "new"
    APP_TREE=$C1
    store 'act(1, "reopen", "owner-user"); act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    expect_eq "Claude のアカウントが誤りとして閉じても、起票を止めない" "$(same_as --kind=injection --place=a.go:7)" "new"
    store 'act(1, "reopen", "owner-user"); act(1, "close", "keirekipro-ci[bot]", "COMPLETED")'
    expect_eq "直して閉じた脆弱性がまた現れれば、新しく起票する" "$(same_as --kind=injection --place=a.go:7)" "new"

    start
    filed --kind=authorization --setting='AWS のコンソール'
    expect_eq "同じ設定の Issue が開いていれば起票しない" "$(same_as --kind=authorization --setting='AWS のコンソール')" "1"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    APP_TREE=$HEAD_SHA
    expect_eq "誤りとして閉じた設定の Issue は、コードが変わっても起票しない" "$(same_as --kind=authorization --setting='AWS のコンソール')" "1"
    start
    filed --kind=authorization --place=terraform/main.tf:1
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    sed -i 's/func second/func third2/' a.go
    commit
    expect_eq "AWS の設定の誤りの判断は、別のファイルが変わっても効く" "$(same_as --kind=authorization --place=terraform/main.tf:1)" "1"
    echo '# 足した行' >>terraform/main.tf
    commit
    expect_eq "AWS の設定のファイルが変われば、また起票する" "$(same_as --kind=authorization --place=terraform/main.tf:1)" "new"
    git checkout -q "$C1" -- a.go
    git rm -rq terraform .github
    commit
    HEAD_SHA=$C1
    APP_TREE=$C1
fi

if want report_in_review; then
    echo >>b.tsx
    commit
    HEAD_NEXT=$HEAD_SHA
    HEAD_SHA=$C1
    start
    filed --kind=injection --place=a.go:7
    plan "[$(found injection a.go:7 existing none)]"
    expect_eq "Claude が起票した脆弱性を審査役が見つけても、止めず、Issue を増やさない" "$(planned)" "recorded 1:0"
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "この PR が作った穴は、Claude の起票した Issue があっても止める" "$(planned)" "remaining 0:1"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "開発者が誤りとした脆弱性は、この PR が作ったと判定しても、コードが変わるまで起票し直さない" "$(planned)" "recorded 1:0"
    entry=$(value 'JSON::PP->new->encode($d->{issues}[0])' <"$WORK/plan")
    # 使い方: settled   取り下げた Issue に結び付けた記録のある PR で、審査せずに判定し直し、判定と操作の数を出す
    settled() {
        issues_file
        echo "{\"status\":\"recorded\",\"tree\":\"$C1\",\"base\":\"$C1\",\"issues\":[$entry]}" >"$WORK/state"
        echo "{\"pr\":7,\"head\":\"$C1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"halt\":\"\"}" >"$WORK/meta"
        echo '{"status":"settle"}' >"$WORK/outcome"
        findings plan --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --issues="$WORK/issues" \
            --accounts="$WORK/accounts" --merged="$WORK/merged" --people="$WORK/people" --repo=o/r >"$WORK/plan"
        echo "$(planned) $(value 'scalar @{ $d->{ops} }' <"$WORK/plan")"
    }
    expect_eq "取り下げが効いている間は、判定し直しても止めない" "$(settled)" "recorded 1:0 0"
    store 'act(1, "reopen", "owner-user")'
    expect_eq "取り下げを取り消せば、この PR をまた止める" "$(settled)" "remaining 1:1 0"
    entry=$(value 'JSON::PP->new->encode($d->{issues}[0])' <"$WORK/plan")
    store 'act(1, "close", "DogisRiki-bot", "NOT_PLANNED")'
    expect_eq "Claude のアカウントが閉じ直しても、止めたまま開き直す" "$(settled)" "remaining 1:1 2"
    store 'act(1, "close", "owner-user", "NOT_PLANNED")'
    expect_eq "開発者がもう一度取り下げれば、また通す" "$(settled)" "recorded 1:0 0"
    echo '{}' >"$WORK/state"
    plan "[$(found xss a.go:7 pr vuln-1)]"
    expect_eq "開発者が誤りとしていても、種類が違う穴は止める" "$(planned)" "remaining 0:1"
    plan "[$(found injection a.go:11 pr vuln-1)]"
    expect_eq "開発者が誤りとしていても、別の関数の穴は止める" "$(planned)" "remaining 0:1"
    plan "[$(found injection a.go:7 pr vuln-1)]" "$HEAD_NEXT"
    expect_eq "コードが変われば、開発者が誤りとしたものも止める" "$(planned)" "remaining 0:1"
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "開発者が誤りとした脆弱性を、前からあったものとして見つけても、起票し直さない" "$(planned)" "recorded 1:0"
    start
    filed --kind=injection --place=a.go:7
    store 'issue(1)->{body} =~ s/^- 場所: .*$/- 場所: `b.tsx:4`/m; act(1, "close", "owner-user", "NOT_PLANNED")'
    plan "[$(found injection a.go:7 pr vuln-1)]"
    expect_eq "本文に書いた場所と印の場所が違う Issue の取り下げは効かせない" "$(planned)" "remaining 0:1"
    start
    filed --kind=injection --setting='a.go:7'
    plan "[$(found injection a.go:7 existing vuln-1)]"
    expect_eq "アプリのコードでない Issue には結び付けない" "$(planned)" "recorded 0:0"
fi

if want targets; then
    targets_of() {
        issues_file
        findings targets --issues="$WORK/issues" --accounts="$WORK/accounts" --branch="$1"
    }
    # 使い方: judged <指摘の配列> <審査役の答えの配列>   直すはずの Issue の判定を出す
    judged() {
        issues_file
        echo "{\"pr\":7,\"head\":\"$C1\",\"tree\":\"$C1\",\"base\":\"$C1\",\"halt\":\"\",\"targets\":\"1\"}" >"$WORK/meta"
        echo "{\"status\":\"recorded\",\"findings\":$1,\"targets\":$2}" >"$WORK/outcome"
        findings plan --meta="$WORK/meta" --outcome="$WORK/outcome" --state="$WORK/state" --issues="$WORK/issues" \
            --accounts="$WORK/accounts" --merged="$WORK/merged" --people="$WORK/people" --repo=o/r >"$WORK/plan"
        value '"$d->{status} " . join ",", map { "$_->{number}:$_->{result}" } @{ $d->{targets} }' <"$WORK/plan"
    }
    start
    filed --kind=injection --place=a.go:7
    filed --kind=authorization --setting='AWS のコンソール'
    fixing 1 fix/a pass
    fixing 2 fix/a pass
    expect_eq "直すと記録した、アプリのコードの Issue だけを出す" "$(targets_of fix/a)" "1"
    expect_eq "ほかのブランチと、分からないブランチには出さない" "$(targets_of fix/b)$(targets_of '')" ""
    fixing 1 fix/b pass
    expect_eq "あとから書いた記録のブランチを使う" "$(targets_of fix/a),$(targets_of fix/b)" ",1"

    gone='[{"number":1,"result":"gone","text":"届かない"}]'
    expect_eq "審査役が残っていないと書けば、残っていないとする" "$(judged '[]' "$gone")" "recorded 1:gone"
    expect_eq "答えが無ければ、判定できないとする" "$(judged '[]' '[]')" "recorded 1:unknown"
    expect_eq "同じ脆弱性を指摘していれば、残っているとする" "$(judged "[$(found injection a.go:7 existing none)]" "$gone")" "recorded 1:remains"
    expect_eq "場所が変わっていても、番号を書いた指摘があれば、残っているとする" "$(judged "[$(found injection a.go:11 existing vuln-1)]" "$gone")" "recorded 1:remains"
    # 使い方: decide_on <状態の JSON>   ブランチ fix/b の PR で決めた動きを出す
    decide_on() {
        echo "$1" >"$WORK/state"
        findings decide --state="$WORK/state" --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 \
            --head="$C1" --base="$C1" --tree="$C1" --change=c1 --need="${2:-false}" --again=false --branch=fix/b | value '$d->{action}'
    }
    same="\"status\":\"recorded\",\"change\":\"c1\",\"tree\":\"$C1\",\"base\":\"$C1\""
    expect_eq "直すはずの Issue をまだ判定していなければ、審査が済んでいても審査する" "$(decide_on "{$same}")" "review"
    expect_eq "判定していれば、審査し直さない" "$(decide_on "{$same,\"targets\":[{\"number\":1,\"result\":\"remains\"}]}")" "none"
    expect_eq "直すはずの Issue を、審査役に渡す一覧に印を付けて出す" \
        "$(findings known --issues="$WORK/issues" --accounts="$WORK/accounts" --merged="$WORK/merged" --pr=7 --head="$C1" --tree="$C1" --branch=fix/b |
            grep -c -e '^## vuln-' -e 'この PR が直すはずの脆弱性: はい')" "2"
fi

if want closing; then
    # 使い方: closing <番号> <状態の JSON> <PR が変えたファイル…>   PR 7 のマージのあとの操作を $WORK/closing に書き、操作の名前を出す
    closing() {
        local number="$1"
        echo "$2" >"$WORK/state"
        shift 2
        printf '%s\n' "$@" >"$WORK/files"
        issues_file
        findings closing --issues="$WORK/issues" --accounts="$WORK/accounts" --number="$number" --pr=7 --state="$WORK/state" \
            --files="$WORK/files" --repo=o/r >"$WORK/closing"
        value '$d->{action}' <"$WORK/closing"
    }
    body() { value '$d->{body}' <"$WORK/closing"; }
    # 使い方: judged_state <判定> [<status>]
    judged_state() { printf '{"status":"%s","targets":[{"number":1,"result":"%s","text":"残りの中身"}]}' "${2:-recorded}" "$1"; }
    start
    filed --kind=injection --place=a.go:7
    filed --kind=authorization --setting='AWS のコンソール'
    issues_file
    expect_eq "直すブランチを記録していない Issue は、閉じる候補に出さない" "$(findings fixes --issues="$WORK/issues" --accounts="$WORK/accounts")" ""
    fixing 1 fix/a pass
    fixing 2 fix/a fail
    issues_file
    expect_eq "直すブランチを記録した Issue を出す" \
        "$(findings fixes --issues="$WORK/issues" --accounts="$WORK/accounts" | cut -d' ' -f1,2,4 | tr '\n' ',')" "1 app fix/a,2 setting fix/a,"
    expect_eq "審査が残っていないと判定すれば閉じる" "$(closing 1 "$(judged_state gone)" backend/x.go)" "close"
    expect_eq "backend を変えたら Production Release が要ると書く" "$(body | grep -c '`Production Release` を動かすまで、本番にはこの脆弱性が残ります')" "1"
    closing 1 "$(judged_state gone)" terraform/x.tf frontend/x.ts >/dev/null
    expect_eq "terraform と frontend を変えたら両方が要ると書く" "$(body | grep -c '`Terraform Apply` と `Production Release` を')" "1"
    closing 1 "$(judged_state gone)" .github/w.yaml backend/CLAUDE.md docker/backend/Dockerfile.dev >/dev/null
    expect_eq "本番に出ないファイルだけなら、作業は要らないと書く" "$(body | grep -c '本番に出す作業は要りません')" "1"
    expect_eq "残っていると判定すれば、閉じずに中身を書く" "$(closing 1 "$(judged_state remains)" backend/x.go) $(body | grep -c '^残りの中身$')" "keep 1"
    expect_eq "判定が無ければ閉じない" "$(closing 1 '{}' backend/x.go)" "keep"
    expect_eq "審査が済んでいない状態の判定では閉じない" "$(closing 1 "$(judged_state gone remaining)" backend/x.go)" "keep"
    expect_eq "アプリのコードでない Issue は、出荷の前の審査が不合格なら閉じない" "$(closing 2 "$(judged_state gone)" terraform/x.tf)" "keep"
    fixing 2 fix/a pass
    expect_eq "アプリのコードでない Issue は、出荷の前の審査が合格なら閉じる" "$(closing 2 '{}' terraform/x.tf)" "close"
    BODY=$(body) store 'utf8::decode(my $b = $ENV{BODY}); act(2, "comment", "keirekipro-ci", $b)'
    expect_eq "コメントのあとに閉じられていなければ、閉じる操作だけをやり直す" "$(closing 2 '{}' terraform/x.tf) $(body)" "close "
    store 'act(2, "close", "keirekipro-ci", "COMPLETED"); act(2, "reopen", "owner-user")'
    expect_eq "閉じたあとに開発者が開き直せば、同じ PR では閉じない" "$(closing 2 '{}' terraform/x.tf)" "none"
    for branch in main '-x' 'a b'; do
        rc=0
        findings fix --branch="$branch" --result=pass --text="$WORK/text" >/dev/null 2>&1 || rc=$?
        expect_eq "使えないブランチの名前は記録しない: $branch" "$rc" "2"
    done
fi

finish_tests
