#!/usr/bin/env bash
# =====================================================================
# check-vuln-review.sh の自動テスト
#
# 一時の origin に main と PR の head(refs/pull/<番号>/head)を作り、main を取り出した作業フォルダでスクリプトを動かす。
# gh と sleep は偽物に替える。偽の gh は、$WORK/pages の中身を PR のコメントの一覧として出す。
# 偽の sleep は待たずに回数を数え、$WORK/later があれば、決まった回数目にその中身を $WORK/pages に写す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/check-vuln-review.sh"
APP_TREE="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
WORKFLOW="$(cd "$TESTS_DIR/../.." && pwd)/workflows/vuln-review.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
FORCE_HEAD=

NAMESPACE=keirekipro-vuln-review
PR=7
GUIDE="::error::この変更には脆弱性の審査が要ります。この検査が終わると、ワークフロー Vulnerability Review CI が審査します。指摘があったときは、非公開のリポジトリ KeirekiPro-vuln-findings の prs/${PR}.md に書きます"

# --- 偽の gh と sleep -------------------------------------------------------------

mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_DIR/gh.log"
[ -e "$FAKE_DIR/gh_fail" ] && exit 1
case "$*" in
    *issues/*/comments*) cat "$FAKE_DIR/pages" ;;
    # PR の本文を読まれたときに備え、審査を済ませたと書いた本文を返す
    *pulls/*) cat "$FAKE_DIR/pr.json" ;;
    *) exit 1 ;;
esac
EOF
cat >"$WORK/bin/sleep" <<'EOF'
#!/usr/bin/env bash
n=$(($(cat "$FAKE_DIR/sleeps" 2>/dev/null || echo 0) + 1))
echo "$n" >"$FAKE_DIR/sleeps"
printf '%s\n' "$*" >>"$FAKE_DIR/sleep.log"
if [ -e "$FAKE_DIR/later" ] && [ "$n" -eq "$(cat "$FAKE_DIR/later_at")" ]; then
    cp "$FAKE_DIR/later" "$FAKE_DIR/pages"
fi
EOF
chmod +x "$WORK/bin/gh" "$WORK/bin/sleep"
export FAKE_DIR="$WORK"
export PATH="$WORK/bin:$PATH"

# --- 鍵と一覧 ---------------------------------------------------------------------

# Windows の git と ssh-keygen は /tmp で始まるパスを読めないので、一時フォルダに移って相対のパスで渡す
cd "$WORK" || exit 1
for key in owner stranger; do
    ssh-keygen -q -t ed25519 -N '' -C '' -f "$key" || exit 1
done

# 使い方: record <行の名前> <鍵> <B0> <D>   署名した記録の行を出す
record() {
    local signature
    signature=$(printf '%s v1\nbase %s\ntree %s\n' "$NAMESPACE" "$3" "$4" |
        (cd "$WORK" && ssh-keygen -Y sign -f "$2" -n "$NAMESPACE") 2>/dev/null | grep -v -- '-----' | tr -d '\n')
    echo "<!-- $NAMESPACE v1 $1 $3 $4 $signature -->"
}

# 使い方: review <行の名前> <鍵>   開発のリポジトリの今の HEAD を審査した記録の行を出す
review() {
    (cd "$WORK/dev" && record "$1" "$2" "$(git merge-base HEAD main)" "$(perl "$APP_TREE" HEAD)")
}

# 使い方: comments <本文>…   本文ごとに1ページの配列を作り、gh api --paginate の出力の形で $WORK/pages に書く
comments() {
    perl -MJSON::PP -e '
        my $id = 100;
        for my $body (@ARGV) {
            print JSON::PP->new->canonical->encode([{ id => $id++, user => { login => "someone" }, body => $body }]);
        }
    ' "$@" >"$WORK/pages"
}

# 使い方: comments_by <login> <type> <本文>…   comments と同じく、書いた人の名前と種類を指定して書く
comments_by() {
    local login="$1" type="$2"
    shift 2
    perl -MJSON::PP -e '
        my ($login, $type, @bodies) = @ARGV;
        my $id = 200;
        for my $body (@bodies) {
            print JSON::PP->new->canonical->encode([{ id => $id++, user => { login => $login, type => $type }, body => $body }]);
        }
    ' "$login" "$type" "$@" >"$WORK/pages"
}

# --- リポジトリ -------------------------------------------------------------------

git init -q --bare -b main origin.git || exit 1
git init -q -b main dev || exit 1
cd "$WORK/dev" || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
git config commit.gpgsign false
git remote add origin ../origin.git

mkdir -p backend/internal docs .github/vuln-review
cat >backend/internal/user.go <<'EOF'
package internal

func showUser(id string) error {
	user := find(id)
	return render(user)
}
EOF
echo '手順' >docs/guide.md
echo "owner-pc namespaces=\"$NAMESPACE\" $(cut -d' ' -f1,2 "$WORK/owner.pub")" >.github/vuln-review/allowed_signers
git add -A && git commit -q -m '最初のコミット' || exit 1
git push -q origin main || exit 1
ROOT=$(git rev-parse HEAD)

# 使い方: save <メッセージ>   開発のリポジトリの変更をすべてコミットし、PR の head として origin に送る
save() {
    git add -A && git commit -q -m "$1" && git push -q -f origin "HEAD:refs/pull/$PR/head"
}

# main を最初のコミットに戻し、そこから PR のブランチを作る。コメントと偽物の記録を消す
start_pr() {
    git checkout -q -B main "$ROOT"
    git push -q -f origin main
    git checkout -q -B pr
    rm -f "$WORK/gh.log" "$WORK/gh_fail" "$WORK/sleeps" "$WORK/sleep.log" "$WORK/later" "$WORK/later_at"
    comments
    echo '{"body":""}' >"$WORK/pr.json"
}

# PR の変更: 権限の確認を showUser に足す
add_check() {
    perl -0777 -i -pe 's/func showUser.*\n\K/\tcheck(id)\n/' backend/internal/user.go
    save 'アプリのコードの変更'
}

# 使い方: run_check [引数…]   main を取り出した新しい作業フォルダで、PR の今の head を判定させる。
#   FORCE_HEAD に値があれば、PR の head の代わりに渡す。CI の環境変数 HEAD_SHA と名前が重ならないようにした
#   終了コードを RC に、標準出力と標準エラーを合わせて OUT に入れる
run_check() {
    local head
    head=$(cd "$WORK/origin.git" && git rev-parse "refs/pull/$PR/head")
    rm -rf "$WORK/checkout"
    (cd "$WORK" && git clone -q origin.git checkout) || ng "テストの準備: origin を取り出せない"
    RC=0
    OUT=$(cd "$WORK/checkout" && bash "$SCRIPT" "$PR" "${FORCE_HEAD:-$head}" "$@" 2>&1) || RC=$?
}

# 使い方: expect_result <名前> <終了コード> <出力の1行目>   失敗のときは、続く行が審査の始め方の文だけであることも確かめる
expect_result() {
    local want="$3"
    [ "$2" -eq 0 ] || want="$3"$'\n'"$GUIDE"
    expect_eq "$1" "$RC $OUT" "$2 $want"
}

NOT_NEEDED="アプリのコードが変わっていないので、審査は要りません"
MATCH="審査の記録が、この PR の今のアプリのコードと合います"
MISSING="::error::審査の記録がありません"
MISMATCH="::error::審査の記録が、この PR の今のアプリのコードと合いません"
UNABLE="::error::審査の記録を調べられませんでした"

# --- 審査が要るか -----------------------------------------------------------------

if want doc_only; then
    start_pr
    echo '追記' >>docs/guide.md
    save '文書の変更'
    run_check
    expect_result "文書だけの PR は、記録が無くても成功する" 0 "$NOT_NEEDED"
fi

# --- 誰が出した PR か、どこに書いたか ---------------------------------------------

if want any_author; then
    start_pr
    add_check
    # スクリプトは PR の作成者を引数に取らない。動かした人の環境変数を変えても答えが変わらないことを確かめる
    for actor in 'dependabot[bot]' 'github-actions[bot]' 'outsider'; do
        export GITHUB_ACTOR="$actor" GITHUB_TRIGGERING_ACTOR="$actor"
        run_check
        expect_result "作成者が bot でも外の人でも、記録が無ければ赤になる: $actor" 1 "$MISSING"
    done
    unset GITHUB_ACTOR GITHUB_TRIGGERING_ACTOR
    # 記録の形の行を、一覧に無い鍵で署名して、外の人がコメントに書いた場合
    comments "$(review outsider-pc stranger)"
    run_check
    expect_result "作成者が bot でも外の人でも、記録が無ければ赤になる: 一覧に無い鍵の記録" 1 "$MISSING"
fi

if want claimed_elsewhere; then
    label="本文とコメントとコミットに審査を済ませたと書いても赤になる"
    start_pr
    add_check
    good=$(review owner-pc owner)
    # コミットのメッセージに、正しく署名した記録を書いても、コメントでなければ読まない
    git commit -q --allow-empty -m "脆弱性の審査を済ませました
$good"
    git push -q -f origin "HEAD:refs/pull/$PR/head"
    # PR の本文にも、同じ記録を書く
    perl -MJSON::PP -e 'print encode_json({ body => "審査を済ませました\n$ARGV[0]" })' "$good" >"$WORK/pr.json"
    comments '脆弱性の審査を済ませました。問題はありません' \
        "<!-- $NAMESPACE v1 owner-pc 済み 済み 済み -->"
    run_check
    expect_result "$label" 1 "$MISSING"
    if grep -qv 'issues/7/comments' "$WORK/gh.log"; then
        ng "${label}: PR のコメントの一覧のほかを GitHub から読んだ: $(cat "$WORK/gh.log")"
    else
        ok "${label}: GitHub からは PR のコメントの一覧だけを読む"
    fi
fi

# --- 記録とアプリのコード ---------------------------------------------------------

if want match_then_change; then
    label="合う記録があれば成功し、記録のあとにアプリのコードが変わると赤になる"
    start_pr
    add_check
    # 記録の前後に別の行と別のコメントがあり、行の終わりが CRLF でも読む
    # 日本語の文字のすぐあとに $'…' を書くと、Windows の Git Bash が構文の誤りにするので、printf で組み立てる
    comments 'はじめのコメント' "$(printf '審査の記録です\r\n%s\r\n以上' "$(review owner-pc owner)")"
    run_check
    expect_result "$label" 0 "$MATCH"
    if grep -q 'per_page=100' "$WORK/gh.log" && grep -q -- '--paginate' "$WORK/gh.log"; then
        ok "${label}: コメントの一覧をすべてのページで読む"
    else
        ng "${label}: コメントの一覧の読み方: $(cat "$WORK/gh.log")"
    fi
    perl -0777 -i -pe 's/render\(user\)/render(user, id)/' backend/internal/user.go
    save '記録のあとの変更'
    run_check
    expect_result "$label: 記録のあとの変更" 1 "$MISMATCH"
fi

# --- CI の記録 ---------------------------------------------------------------------

if want ci_record; then
    label="CI の App が書いた CI の記録だけを認める"
    start_pr
    add_check
    ci_line=$(cd "$WORK/dev" && echo "<!-- $NAMESPACE v1 ci $(git merge-base HEAD main) $(perl "$APP_TREE" HEAD) -->")
    comments_by "keirekipro-ci[bot]" Bot "$(printf "審査しました\r\n%s" "$ci_line")"
    run_check
    expect_result "$label" 0 "$MATCH"
    # 同じ行を、ほかの人や、名前だけ同じ User が書いても認めない
    for who in "someone User" "keirekipro-ci User" "keirekipro-ci[bot] User" "github-actions[bot] Bot"; do
        comments_by "${who% *}" "${who#* }" "$ci_line"
        run_check
        expect_result "${label}: ほかの人が書いた CI の記録: $who" 1 "$MISSING"
    done
    # 記録のあとにアプリのコードが変わると合わない
    comments_by "keirekipro-ci[bot]" Bot "$ci_line"
    perl -0777 -i -pe "s/render\\(user\\)/render(user, id)/" backend/internal/user.go
    save "記録のあとの変更"
    run_check
    expect_result "${label}: 記録のあとの変更" 1 "$MISMATCH"
    # 行の形が違えば読まない
    comments_by "keirekipro-ci[bot]" Bot "$ci_line 余り" "<!-- $NAMESPACE v1 ci $ROOT -->"
    run_check
    expect_result "${label}: 形の違う行" 1 "$MISSING"
fi

# --- opened のときの待ち ----------------------------------------------------------

if want wait_opened; then
    label="opened のときは、90秒の間にあとから付いた記録を読んで成功する"
    start_pr
    add_check
    comments "$(review owner-pc owner)"
    cp "$WORK/pages" "$WORK/later"
    comments
    echo 3 >"$WORK/later_at"
    run_check --wait 90
    expect_result "$label" 0 "$MATCH"
    expect_eq "${label}: 10秒ずつ待つ" "$(sort -u "$WORK/sleep.log")" "10"
    expect_eq "${label}: 記録が付いたところで待つのをやめる" "$(cat "$WORK/sleeps")" "3"

    # 90秒たっても付かなければ赤になる
    start_pr
    add_check
    run_check --wait 90
    expect_result "${label}: 90秒たっても付かないとき" 1 "$MISSING"
    expect_eq "${label}: 90秒たっても付かないとき、待つのは9回" "$(cat "$WORK/sleeps")" "9"

    # 合わない記録も、付け直されるのを待つ。はじめは1つ前のコミットの記録だけがある
    stale=$(review owner-pc owner)
    perl -0777 -i -pe 's/render\(user\)/render(user, id)/' backend/internal/user.go
    save '記録のあとの変更'
    comments "$(review owner-pc owner)"
    cp "$WORK/pages" "$WORK/later"
    echo 2 >"$WORK/later_at"
    comments "$stale"
    rm -f "$WORK/sleeps"
    run_check --wait 90
    expect_result "${label}: はじめは合わない記録だけがあるとき" 0 "$MATCH"
    expect_eq "${label}: はじめは合わない記録だけがあるとき、待つのは2回" "$(cat "$WORK/sleeps")" "2"

    # --wait を付けなければ待たない
    start_pr
    add_check
    run_check
    expect_result "${label}: --wait を付けないとき" 1 "$MISSING"
    if [ -e "$WORK/sleeps" ]; then
        ng "${label}: --wait を付けないのに待った"
    else
        ok "${label}: --wait を付けなければ待たない"
    fi
fi

# --- 赤のときの文 -----------------------------------------------------------------

if want messages; then
    label="赤のときの文が、決まった3つの文のどれかと、審査の始め方の文だけである"
    start_pr
    add_check
    # 指摘の中身を書いたコメントと、検証できない記録があっても、文に出さない
    comments '指摘: SQL インジェクション(backend/internal/user.go)' \
        "<!-- $NAMESPACE v1 owner-pc $ROOT 指摘あり AAAA -->"
    run_check
    expect_result "${label}: 記録が無い" 1 "$MISSING"
    comments "$(git checkout -q main && git checkout -q -B other && echo 'x' >backend/internal/other.go &&
        git add -A && git commit -q -m other && review owner-pc owner; git checkout -q pr)"
    run_check
    expect_result "${label}: 合わない記録" 1 "$MISMATCH"
    touch "$WORK/gh_fail"
    run_check
    expect_result "${label}: GitHub の読み取りの失敗" 2 "$UNABLE: gh api"
    rm -f "$WORK/gh_fail"
    # 判定が終了コード2で終わったとき: main の鍵の一覧を壊す
    git checkout -q main
    echo 'broken' >.github/vuln-review/allowed_signers
    git add -A && git commit -q -m '一覧を壊す' && git push -q origin main
    git checkout -q pr
    run_check
    expect_result "${label}: 判定ができない" 2 "$UNABLE: vuln-review-match.sh"
    FORCE_HEAD=0123456789abcdef0123456789abcdef01234567
    run_check
    FORCE_HEAD=
    expect_result "${label}: head のコミットが無い" 2 "$UNABLE: git fetch"
    # 番号 8 の PR は origin に無い
    RC=0
    OUT=$(cd "$WORK/checkout" && bash "$SCRIPT" 8 "$(cd "$WORK/dev" && git rev-parse HEAD)" 2>&1) || RC=$?
    expect_eq "${label}: PR の head を取ってこられない" "$RC $OUT" \
        "2 $UNABLE: git fetch"$'\n'"${GUIDE/prs\/7.md/prs\/8.md}"
fi

if want read_failure; then
    label="GitHub の読み取りに失敗すると終了コード2で終わる"
    start_pr
    add_check
    touch "$WORK/gh_fail"
    run_check --wait 90
    expect_result "$label" 2 "$UNABLE: gh api"
    if [ -e "$WORK/sleeps" ]; then
        ng "${label}: 読み取りに失敗したのに待った"
    else
        ok "${label}: 読み取りに失敗したら待たない"
    fi
    # 待っている間の読み取りの失敗も、終了コード2で終わる
    echo 2 >"$WORK/later_at"
    printf 'broken' >"$WORK/later"
    rm -f "$WORK/gh_fail"
    comments
    run_check --wait 90
    expect_result "${label}: 待っている間の読み取りの失敗" 2 "$UNABLE: gh api"
    rm -f "$WORK/gh_fail"
    for broken in '{"message":"Not Found"}' '[{"id":1,"body":"a"}] 余り' '[{"id":1,"body":{"x":1}}]' '[1]'; do
        printf '%s' "$broken" >"$WORK/pages"
        run_check
        expect_result "${label}: 一覧の形が違う: $broken" 2 "$UNABLE: gh api"
    done
fi

# --- 引数 -------------------------------------------------------------------------

if want arguments; then
    label="引数の形が違えば、調べずに終了コード2で終わる"
    start_pr
    add_check
    for args in '' "$PR" "x1 0123456789abcdef0123456789abcdef01234567" "$PR ABC" \
        "$PR 0123456789abcdef0123456789abcdef01234567 --wait" "$PR 0123456789abcdef0123456789abcdef01234567 --wait x" \
        "$PR 0123456789abcdef0123456789abcdef01234567 --other 1"; do
        RC=0
        # shellcheck disable=SC2086 # 引数を空白で分けて渡す
        OUT=$(bash "$SCRIPT" $args 2>&1) || RC=$?
        if [ "$RC" -eq 2 ] && grep -qF "${UNABLE#::error::}" <<<"$OUT"; then
            ok "${label}: [$args]"
        else
            ng "${label}: [$args](終了コード: $RC 出力: [$OUT])"
        fi
    done
    if [ -e "$WORK/gh.log" ]; then
        ng "${label}: GitHub を読んだ"
    else
        ok "${label}: GitHub を読まない"
    fi
fi

# --- ワークフロー -----------------------------------------------------------------

if want workflow; then
    label="ワークフローは、main を取り出して main のスクリプトだけを動かす"
    if perl -0777 -ne '
        my @want = (
            qr/^name: Vulnerability Review$/m,
            qr/^on:\n  pull_request:\n    types: \[opened, synchronize, reopened\]\n    branches: \[main\]\n\n/m,
            qr/^permissions: \{\}$/m,
            qr/^  group: vuln-review-\$\{\{ github\.event\.pull_request\.number \}\}-\$\{\{ github\.event\.pull_request\.head\.sha \}\}\n  cancel-in-progress: true$/m,
            qr/^  vuln-review:\n    name: vuln-review\n/m,
            qr/^    permissions:\n      contents: read\n      pull-requests: read\n    timeout-minutes: 10\n/m,
            qr/^          ref: main\n          fetch-depth: 0\n          persist-credentials: false\n/m,
            qr/bash \.github\/scripts\/check-vuln-review\.sh "\$PR_NUMBER" "\$HEAD_SHA" --wait 90\n/,
            qr/bash \.github\/scripts\/check-vuln-review\.sh "\$PR_NUMBER" "\$HEAD_SHA"\n/,
            qr/if \[ "\$ACTION" = opened \]; then/,
        );
        my @missing;
        for my $re (@want) { push @missing, "$re" unless $_ =~ $re }
        # 取り出す手順は1つだけで、取り出すのは main だけである
        my $checkouts = () = /uses: actions\/checkout@/g;
        push @missing, "checkout が1つでない: $checkouts" unless $checkouts == 1;
        my @refs = /^\s+ref: (.*)$/mg;
        push @missing, "main のほかを取り出している: @refs" unless "@refs" eq "main";
        # 動かすコマンドは、取り出した main の check-vuln-review.sh だけである
        my @runs = /^\s+(bash \S+)/mg;
        push @missing, "ほかのコマンドを動かしている: @runs"
            if grep { $_ ne "bash .github/scripts/check-vuln-review.sh" } @runs;
        if (@missing) { print "$_\n" for @missing; exit 1 }
    ' "$WORKFLOW" >"$WORK/workflow.out" 2>&1; then
        ok "$label"
    else
        ng "${label}: $(cat "$WORK/workflow.out")"
    fi
fi

finish_tests
