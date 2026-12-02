#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix の一時のブランチのコミットについて、Go の部品の一覧を作って GitHub に送るスクリプト
# (claude-auto-fix-target.yaml の cooldown-graph と cooldown-judge のジョブから実行)
#
# なぜ必要か:
#   check-dependency-cooldown.sh は、main とコミットの部品の差を GitHub の比較の API で読む。main のコミットには
#   dependency-graph.yaml が Go の部品の一覧を送っているので、比べる側のコミットにも同じ形の一覧が無いと、
#   比較の API が一覧の数の違いを知らせ、判定できない。
#   PR の検査は actions/go-dependency-submission で一覧を送るが、この道具は送る先のコミットを選べず、
#   main のコミットに送ってしまう。そのため、同じ形の一覧をこのスクリプトで作って送る。
#
# 使い方:
#   claude-auto-fix-snapshot.sh make <backend のフォルダ> <出力のファイル>
#     本番の実行ファイルに入る Go の部品を go list で調べ、一覧を JSON で書く。
#     部品が1つも見つからなければ失敗する。GitHub には何も送らない
#   claude-auto-fix-snapshot.sh submit <make が書いたファイル>
#     一覧の形を確かめ、送る先のコミットとブランチを足して GitHub に送る。送ったあと、比較の API が
#     一覧の数の違いを知らせなくなるまで待つ。待っても消えなければ、判定のスクリプトに任せて 0 で終わる
#
# submit は、make を動かしたジョブを信じない。make のジョブは Claude の変更のコードを読むためである。
#   コミット、ブランチ、道具の名前は submit が自分で付け、一覧の中身は部品の形だけを受け付ける。
#   ブランチは fix/claude-auto-fix-cooldown- で始まるものだけを受け付け、main の一覧を書き換えない。
#
# 環境変数(submit だけが読む):
#   GH_TOKEN GITHUB_REPOSITORY GITHUB_RUN_ID
#   BASE  比べる相手の main のコミット / HEAD 送る先のコミット / BRANCH 送る先のブランチ
#   SNAPSHOT_TRIES(既定 18) SNAPSHOT_SLEEP(既定 10) 待つ回数と、1回ごとの秒数
#
# 終了コード: 0 = 作れたか送れた / 1 = 作れないか送れない / 2 = 引数か環境変数の形が違う
# テスト: .github/scripts/tests/test-claude-auto-fix-snapshot.sh
# =====================================================================
set -uo pipefail

# 一覧の名前と、一覧を作った道具の名前。main と PR の一覧(go-dependency-submission v2.0.3 と、
# dependency-graph.yaml の submit ジョブ)と同じにする。違うと、比較の API が別の一覧とみなす
GO_TARGET=cmd/keirekipro/main.go
DETECTOR='{"name":"actions/go-dependency-submission","url":"https://github.com/actions/go-dependency-submission","version":"0.0.1"}'
CORRELATOR="submit-${GO_TARGET}"

usage() {
    echo "::error::$1(使い方: claude-auto-fix-snapshot.sh make <backend のフォルダ> <出力のファイル> か submit <一覧のファイル>)"
    exit 2
}
fail() {
    echo "::error::$1"
    exit 1
}

# 使い方: list_modules <true|false>。間接の部品(true)か直接の部品(false)を「パス@版」で1行ずつ書く。
# 差し替え(replace)があれば、差し替えた先を書く。go-dependency-submission と同じ問い合わせである
list_modules() {
    local cond='not .Indirect'
    [ "$1" = false ] || cond='.Indirect'
    go list -deps -f \
        "{{define \"M\"}}{{if ${cond}}}{{.Path}}@{{.Version}}{{end}}{{end}}{{with .Module}}{{if not .Main}}{{if .Replace}}{{template \"M\" .Replace}}{{else}}{{template \"M\" .}}{{end}}{{end}}{{end}}" \
        "$GO_TARGET"
}

make_list() {
    local dir="$1" out="$2" direct indirect
    cd "$dir" || fail "フォルダ ${dir} に移れません"
    direct=$(list_modules false) || fail "直接の部品を go list で調べられません"
    indirect=$(list_modules true) || fail "間接の部品を go list で調べられません"
    jq -n --arg d "$direct" --arg i "$indirect" '
        def rows($text; $rel): $text | split("\n") | map(select(length > 0))[]
            | (rindex("@")) as $at | {path: .[:$at], version: .[$at + 1:]}
            | ("pkg:golang/" + (.path | split("/") | map(@uri) | join("/")) + "@" + (.version | @uri)) as $p
            | {($p): {package_url: $p, relationship: $rel, dependencies: []}};
        reduce (rows($i; "indirect"), rows($d; "direct")) as $r ({}; . + $r)' >"$TMP/list" ||
        fail "部品の一覧を作れません"
    check_list "$TMP/list"
    cat "$TMP/list" >"$out" || fail "${out} に書けません"
    echo "部品の一覧を作りました($(jq length "$TMP/list") 件)。"
}

# 使い方: check_list <ファイル>。一覧が空でなく、どの要素も Go の部品の形だけであることを確かめる
check_list() {
    jq -e -s 'length == 1 and (.[0] | type == "object" and length > 0 and (to_entries | all(
        (.key | test("^pkg:golang/[A-Za-z0-9._~%/-]+@v[0-9][A-Za-z0-9._~%-]*$"))
        and (.value | type == "object" and (keys == ["dependencies", "package_url", "relationship"]))
        and .value.package_url == .key and .value.dependencies == []
        and (.value.relationship == "direct" or .value.relationship == "indirect"))))' "$1" >/dev/null 2>&1 ||
        fail "部品の一覧が空か、形が違います"
}

submit_list() {
    local file="$1" result headers i
    [ -n "${GH_TOKEN:-}" ] || usage "GH_TOKEN がありません"
    [[ "${GITHUB_REPOSITORY:-}" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || usage "GITHUB_REPOSITORY の形が違います"
    [[ "${GITHUB_RUN_ID:-}" =~ ^[1-9][0-9]*$ ]] || usage "GITHUB_RUN_ID の形が違います"
    [[ "${BASE:-}" =~ ^[0-9a-f]{40}$ ]] || usage "BASE の形が違います"
    [[ "${HEAD:-}" =~ ^[0-9a-f]{40}$ ]] || usage "HEAD の形が違います"
    [[ "${BRANCH:-}" =~ ^fix/claude-auto-fix-cooldown-[a-z0-9-]+$ ]] || usage "BRANCH の形が違います"
    check_list "$file"
    jq -n --slurpfile list "$file" --argjson detector "$DETECTOR" --arg target "$GO_TARGET" \
        --arg correlator "$CORRELATOR" --arg run "$GITHUB_RUN_ID" --arg sha "$HEAD" --arg ref "refs/heads/$BRANCH" '
        {version: 0, sha: $sha, ref: $ref, scanned: (now | todate), detector: $detector,
         job: {correlator: $correlator, id: $run},
         manifests: {($target): {name: $target, file: {source_location: ("backend/" + $target)}, resolved: $list[0]}}}' \
        >"$TMP/snapshot" || fail "送る一覧を作れません"
    result=$(gh api -X POST "repos/${GITHUB_REPOSITORY}/dependency-graph/snapshots" --input "$TMP/snapshot" --jq .result) ||
        fail "部品の一覧を GitHub に送れませんでした"
    case "$result" in
    SUCCESS | ACCEPTED) echo "部品の一覧を GitHub に送りました(${result})。" ;;
    *) fail "GitHub が部品の一覧を受け取りませんでした(${result})" ;;
    esac

    # GitHub が一覧を取り込むまで、比較の API は、一覧の数の違いを知らせるヘッダに値を入れて返す
    for ((i = 0; i < ${SNAPSHOT_TRIES:-18}; i++)); do
        [ "$i" -eq 0 ] || sleep "${SNAPSHOT_SLEEP:-10}"
        headers=$(gh api --include "repos/${GITHUB_REPOSITORY}/dependency-graph/compare/${BASE}...${HEAD}" 2>/dev/null) || continue
        if ! printf '%s\n' "$headers" | tr -d '\r' |
            grep -iqE '^x-github-dependency-graph-snapshot-warnings:[[:space:]]*[^[:space:]]'; then
            echo "GitHub が部品の一覧を取り込みました。"
            return 0
        fi
    done
    echo "::warning::GitHub が部品の一覧を取り込むのを待ちましたが、確かめられませんでした。判定はそのまま行います"
}

TMP=$(mktemp -d) || exit 1
[ -n "$TMP" ] && [ -d "$TMP" ] || exit 1
trap 'rm -rf "$TMP"' EXIT

case "${1:-}" in
make)
    [ "$#" -eq 3 ] || usage "引数の数が違います"
    make_list "$2" "$3"
    ;;
submit)
    [ "$#" -eq 2 ] || usage "引数の数が違います"
    submit_list "$2"
    ;;
*) usage "知らない形です: ${1:-}" ;;
esac
