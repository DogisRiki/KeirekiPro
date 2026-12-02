#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix-snapshot.sh の自動テスト(claude-auto-fix-target.yaml の cooldown-graph と cooldown-judge から実行)
#
# PATH の先頭に偽の go と gh と sleep を置き、go list の出力と GitHub の応答を場合ごとに返す。
# 偽の gh は、呼ばれた引数と、送られた一覧を記録する。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 名前は make make-bad submit submit-bad-list submit-bad-env submit-fail submit-wait usage。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail
unset GITHUB_REPOSITORY GITHUB_RUN_ID GH_TOKEN BASE HEAD BRANCH SNAPSHOT_TRIES SNAPSHOT_SLEEP

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/claude-auto-fix-snapshot.sh"
WORK=$(mktemp -d) || exit 1
[ -n "$WORK" ] && [ -d "$WORK" ] || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILED=0
RAN=0
CASE="${KP_TEST_CASE:-}"

ok() { echo "PASS: $1"; }
ng() {
    echo "FAIL: $1 ($2)"
    FAILED=1
}
want() { if [ -z "$CASE" ] || [ "$CASE" = "$1" ]; then RAN=$((RAN + 1)); return 0; fi; return 1; }
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1" "期待: [$3] 実際: [$2]"; fi; }
expect_has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else ng "$1" "含むはずの文: [$3] 実際: [$2]"; fi; }

mkdir -p "$WORK/bin" "$WORK/backend"
# 偽の go: go list の形に「not .Indirect」があれば direct、無ければ indirect のファイルを出す
cat >"$WORK/bin/go" <<'SH'
#!/usr/bin/env bash
printf '%s|%s\n' "$PWD" "$*" >>"$FAKE/go.calls"
k=indirect
case "$*" in *"not .Indirect"*) k=direct ;; esac
[ ! -e "$FAKE/go.fail.$k" ] || exit 1
cat "$FAKE/$k"
SH
# 偽の gh: POST なら送られた一覧を写して result を出し、比較なら見出し(無ければ失敗)を出す。
# warn.<回> があれば、その回の比較の応答に、一覧の数の違いを知らせるヘッダの値として入れる
cat >"$WORK/bin/gh" <<'SH'
#!/usr/bin/env bash
printf '%s|%s\n' "${GH_TOKEN:-}" "$*" >>"$FAKE/gh.calls"
case "$*" in
*"-X POST"*)
    while [ "$#" -gt 0 ]; do [ "$1" != --input ] || cp "$2" "$FAKE/sent.json"; shift; done
    [ ! -e "$FAKE/post.fail" ] || exit 1
    cat "$FAKE/post.result"
    ;;
*--include*)
    n=$(($(cat "$FAKE/compares") + 1))
    echo "$n" >"$FAKE/compares"
    [ ! -e "$FAKE/compare.fail.$n" ] || exit 1
    printf 'HTTP/2.0 200 OK\r\nX-Github-Dependency-Graph-Snapshot-Warnings: %s\r\n\r\n[]' "$(cat "$FAKE/warn.$n" 2>/dev/null)"
    ;;
*) exit 9 ;;
esac
SH
cat >"$WORK/bin/sleep" <<'SH'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/sleeps"
SH
chmod +x "$WORK/bin/"*

MAIN=1111111111111111111111111111111111111111
TIP=2222222222222222222222222222222222222222
BR=fix/claude-auto-fix-cooldown-npm-1
GOOD='{"pkg:golang/a.test/x@v1.0.0":{"package_url":"pkg:golang/a.test/x@v1.0.0","relationship":"direct","dependencies":[]}}'

new_case() {
    FAKE="$WORK/fake"
    rm -rf "$FAKE" && mkdir -p "$FAKE"
    : >"$FAKE/direct"
    : >"$FAKE/indirect"
    : >"$FAKE/gh.calls"
    : >"$FAKE/go.calls"
    : >"$FAKE/sleeps"
    echo 0 >"$FAKE/compares"
    echo SUCCESS >"$FAKE/post.result"
    printf '%s' "$GOOD" >"$FAKE/list.json"
}
# 使い方: run <引数>...。追加の環境変数は ENVS に入れる
run() {
    OUT=$(cd "$WORK" && env FAKE="$FAKE" PATH="$WORK/bin:$PATH" "${ENVS[@]}" bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
ENVS=(X=1)
good_env() {
    ENVS=(GH_TOKEN=tok GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=77 BASE="$MAIN" HEAD="$TIP" BRANCH="$BR" SNAPSHOT_TRIES=3 SNAPSHOT_SLEEP=5)
}
posts() { grep -c -- "-X POST" "$FAKE/gh.calls"; }

if want make; then
    new_case
    printf 'a.test/x@v1.0.0\nb.test/Big/y@v2.0.0+incompatible\n' >"$FAKE/direct"
    # 差し替えなどで、同じ部品が直接と間接の両方に出たら、直接とみなす
    printf 'a.test/x@v1.0.0\nc.test/z@v0.0.0-20260101000000-abcdefabcdef\nc.test/z@v0.0.0-20260101000000-abcdefabcdef\n' >"$FAKE/indirect"
    run make backend "$FAKE/out.json"
    expect_eq "make が0で終わる" "$RC" 0
    expect_eq "make が、直接と間接の部品を、重ならない一覧に書く" \
        "$(jq -r 'to_entries | map("\(.key) \(.value.relationship)") | sort | join(",")' "$FAKE/out.json")" \
        "pkg:golang/a.test/x@v1.0.0 direct,pkg:golang/b.test/Big/y@v2.0.0%2Bincompatible direct,pkg:golang/c.test/z@v0.0.0-20260101000000-abcdefabcdef indirect"
    expect_eq "make が書く一覧の要素の形が、GitHub に送る形である" "$(jq -c '."pkg:golang/a.test/x@v1.0.0"' "$FAKE/out.json")" \
        "$(jq -c '."pkg:golang/a.test/x@v1.0.0"' <<<"$GOOD")"
    expect_eq "make が、渡したフォルダで go list を2回呼ぶ" "$(grep -c "^$WORK/backend|list -deps -f .* cmd/keirekipro/main.go$" "$FAKE/go.calls")" 2
    expect_eq "make が GitHub を呼ばない" "$(wc -l <"$FAKE/gh.calls")" 0
fi

if want make-bad; then
    new_case
    run make backend "$FAKE/out.json"
    expect_eq "部品が1つも無ければ1で終わる" "$RC" 1
    expect_eq "部品が1つも無ければ一覧を書かない" "$([ -e "$FAKE/out.json" ] && echo yes || echo no)" no
    for k in direct indirect; do
        new_case
        echo 'a.test/x@v1.0.0' >"$FAKE/$k"
        touch "$FAKE/go.fail.$k"
        run make backend "$FAKE/out.json"
        expect_eq "go list($k)が失敗したら1で終わる" "$RC" 1
    done
    new_case
    echo 'a.test/x@' >"$FAKE/direct"
    run make backend "$FAKE/out.json"
    expect_eq "版の無い部品があれば1で終わる" "$RC" 1
    new_case
    run make no-such-folder "$FAKE/out.json"
    expect_eq "フォルダが無ければ1で終わる" "$RC" 1
fi

if want submit; then
    new_case
    good_env
    run submit "$FAKE/list.json"
    expect_eq "submit が0で終わる" "$RC" 0
    expect_eq "submit が、GITHUB_TOKEN で1回だけ送る" "$(grep -c "^tok|api -X POST repos/o/r/dependency-graph/snapshots " "$FAKE/gh.calls")" 1
    expect_eq "submit が、一時のブランチとそのコミットを送る先にする" "$(jq -r '"\(.version) \(.sha) \(.ref)"' "$FAKE/sent.json")" \
        "0 $TIP refs/heads/$BR"
    expect_eq "submit が、main と PR の一覧と同じ道具の名前を付ける" "$(jq -r '"\(.detector.name) \(.detector.version) \(.detector.url) \(.job.correlator) \(.job.id)"' "$FAKE/sent.json")" \
        "actions/go-dependency-submission 0.0.1 https://github.com/actions/go-dependency-submission submit-cmd/keirekipro/main.go 77"
    expect_eq "submit が、受け取った一覧をそのまま送る" "$(jq -cS '.manifests' "$FAKE/sent.json")" \
        "$(jq -cS '{"cmd/keirekipro/main.go": {name: "cmd/keirekipro/main.go", file: {source_location: "backend/cmd/keirekipro/main.go"}, resolved: .}}' <<<"$GOOD")"
    expect_eq "submit が、日時を GitHub が読める形で書く" \
        "$(jq -r '.scanned | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")' "$FAKE/sent.json")" true
    expect_eq "取り込みが済んでいれば待たない" "$(cat "$FAKE/compares") $(wc -l <"$FAKE/sleeps")" "1 0"
    expect_eq "main と一時のブランチのコミットを比べる" "$(grep -c "compare/$MAIN\.\.\.$TIP" "$FAKE/gh.calls")" 1
    new_case
    echo ACCEPTED >"$FAKE/post.result"
    run submit "$FAKE/list.json"
    expect_eq "GitHub が ACCEPTED を返しても0で終わる" "$RC" 0
fi

if want submit-bad-list; then
    # 使い方: bad_list <説明> <一覧の中身>
    bad_list() {
        new_case
        good_env
        printf '%s' "$2" >"$FAKE/list.json"
        run submit "$FAKE/list.json"
        expect_eq "$1一覧を拒んで1で終わり、送らない" "$RC $(posts)" "1 0"
    }
    one() { jq -c ".\"pkg:golang/a.test/x@v1.0.0\" |= ($1)" <<<"$GOOD"; }
    bad_list "空の" '{}'
    bad_list "配列の" '[]'
    bad_list "JSON でない" 'x'
    bad_list "中身の無い" ''
    bad_list "2つ並んだ" "$GOOD$GOOD"
    bad_list "Go でない部品の" '{"pkg:npm/x@v1.0.0":{"package_url":"pkg:npm/x@v1.0.0","relationship":"direct","dependencies":[]}}'
    bad_list "名前と中身が違う" "$(one '.package_url = "pkg:golang/b.test/x@v1.0.0"')"
    bad_list "知らない関係の" "$(one '.relationship = "x"')"
    bad_list "依存の付いた" "$(one '.dependencies = ["pkg:golang/b.test/x@v1.0.0"]')"
    bad_list "知らない欄のある" "$(one '.metadata = {}')"
    bad_list "欄の足りない" "$(one 'del(.dependencies)')"
    bad_list "形の違う要素も混ざった" "$(jq -c '. + {"x": 1}' <<<"$GOOD")"
    new_case
    good_env
    run submit "$FAKE/no-such-file"
    expect_eq "一覧のファイルが無ければ1で終わり、送らない" "$RC $(posts)" "1 0"
fi

if want submit-bad-env; then
    # 使い方: bad_env <説明> <環境変数の上書き>
    bad_env() {
        new_case
        good_env
        ENVS+=("$2")
        run submit "$FAKE/list.json"
        expect_eq "$1と2で終わり、送らない" "$RC $(posts)" "2 0"
    }
    bad_env "GH_TOKEN が無い" GH_TOKEN=
    bad_env "GITHUB_REPOSITORY の形が違う" GITHUB_REPOSITORY=o/r/x
    bad_env "GITHUB_RUN_ID の形が違う" GITHUB_RUN_ID=x
    bad_env "BASE の形が違う" BASE=main
    bad_env "HEAD の形が違う" HEAD=
    bad_env "ブランチが main だ" BRANCH=main
    bad_env "ブランチの名前の始まりが違う" BRANCH=fix/claude-auto-fix-npm-1
    bad_env "ブランチの名前に使わない文字がある" "BRANCH=${BR}/../main"
fi

if want submit-fail; then
    new_case
    good_env
    touch "$FAKE/post.fail"
    run submit "$FAKE/list.json"
    expect_eq "送れなければ1で終わり、待たない" "$RC $(cat "$FAKE/compares")" "1 0"
    expect_has "送れなかったことを書く" "$OUT" "::error::部品の一覧を GitHub に送れませんでした"
    new_case
    echo INVALID >"$FAKE/post.result"
    run submit "$FAKE/list.json"
    expect_eq "GitHub が受け取らなければ1で終わり、待たない" "$RC $(cat "$FAKE/compares")" "1 0"
fi

if want submit-wait; then
    new_case
    good_env
    echo bm90IG1hdGNo >"$FAKE/warn.1"
    touch "$FAKE/compare.fail.2"
    run submit "$FAKE/list.json"
    expect_eq "一覧の数の違いの知らせと、比較の API の失敗の間は待ち、知らせが消えたら0で終わる" \
        "$RC $(cat "$FAKE/compares") $(tr '\n' ' ' <"$FAKE/sleeps")" "0 3 5 5 "
    expect_has "取り込みを確かめたことを書く" "$OUT" "GitHub が部品の一覧を取り込みました。"
    new_case
    for i in 1 2 3 4; do echo bm90IG1hdGNo >"$FAKE/warn.$i"; done
    run submit "$FAKE/list.json"
    expect_eq "知らせが消えなければ、決めた回数で待つのをやめ、0で終わる" "$RC $(cat "$FAKE/compares")" "0 3"
    expect_has "取り込みを確かめられなかったことを書く" "$OUT" "::warning::GitHub が部品の一覧を取り込むのを待ちましたが"
fi

if want usage; then
    good_env
    for a in "" "make" "make backend" "make backend a b" "submit" "submit a b" "other a b"; do
        new_case
        # shellcheck disable=SC2086 # 引数の数を変えて渡すために、わざと分ける
        run $a
        expect_eq "引数「$a」は2で終わる" "$RC" 2
    done
fi

if [ "$RAN" -eq 0 ]; then
    echo "KP_TEST_CASE の場合がありません: $CASE"
    exit 1
fi
if [ "$FAILED" -ne 0 ]; then
    echo "失敗したテストがあります。"
    exit 1
fi
echo "claude-auto-fix-snapshot.sh のテストはすべて通りました"
