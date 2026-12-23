#!/usr/bin/env bash
# =====================================================================
# stryker-shards.sh の自動テスト(guardrails CI の script-tests と、mutation-report CI から実行)
#
# 一時の git のリポジトリで組の分け方を確かめ、作った報告で合わせ方を確かめる。
# mutation-report.yaml の組の数と、合わせるときに渡す組の数が同じことも確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/stryker-shards.sh"
STRYKER_CONFIG="$(cd "$(dirname "$0")/../../.." && pwd)/frontend/stryker.config.json"
WORKFLOW="$(cd "$(dirname "$0")/../../workflows" && pwd)/mutation-report.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

REPO="$WORK/repo"
BASE="$WORK/base.json"
OUT=""
RC=0

# 使い方: put <最上位からの相対パス> <バイト数>
put() {
    mkdir -p "$(dirname "$REPO/$1")"
    head -c "$2" /dev/zero | tr '\0' 'x' >"$REPO/$1"
}
new_repo() {
    rm -rf "$REPO"
    mkdir -p "$REPO"
    git -c init.defaultBranch=main init -q "$REPO"
}
jq -n '{testRunner: "vitest", mutate: ["src/**/*.{ts,tsx}"], ignoreStatic: true, incremental: true,
        reporters: ["json"]}' >"$BASE"

# 使い方: run <引数…>。$REPO の最上位で動かし、$OUT と $RC に結果を入れる
run() {
    OUT=$(cd "$REPO" && bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(出力に「$2」が無い: $OUT)"; fi; }
# 使い方: files <組の番号>。その組の設定の mutate を1行に並べる
files() { jq -r '.mutate | join(" ")' "$WORK/shard-$1.json"; }
# 使い方: report <組の番号> <ファイル>:<状態>…
report() {
    local i="$1"
    shift
    mkdir -p "$WORK/reports/stryker-report-$i/mutation"
    printf '%s\n' "$@" | jq -R -s '{schemaVersion: "1", thresholds: {high: 80, low: 60},
        files: ([split("\n")[] | select(. != "") | split(":")
            | {key: .[0], value: {language: "typescript", source: "", mutants: [{id: "1", status: .[1]}]}}] | from_entries)}' \
        >"$WORK/reports/stryker-report-$i/mutation/mutation.json"
}

if want config; then
    echo "[config] 対象のファイルを、大きい順に折り返しながら組へ配る"
    new_repo
    n=0
    for f in a b c d e f g h i; do
        put "frontend/src/$f.ts" $((900 - n * 100))
        n=$((n + 1))
    done
    put frontend/src/a.test.ts 5000
    put frontend/src/__tests__/x.ts 5000
    put frontend/src/test/util.ts 5000
    put frontend/src/lib/api/generated/model.ts 5000
    put frontend/vite.config.ts 5000
    git -C "$REPO" add -A
    put frontend/src/untracked.ts 5000
    for i in 1 2 3 4; do
        run config "$i" 4 "$BASE" "$WORK/shard-$i.json"
        expect_eq "組 $i の終了コード" "$RC" 0
    done
    expect_eq "組 1" "$(files 1)" "src/a.ts src/h.ts src/i.ts"
    expect_eq "組 2" "$(files 2)" "src/b.ts src/g.ts"
    expect_eq "組 3" "$(files 3)" "src/c.ts src/f.ts"
    expect_eq "組 4" "$(files 4)" "src/d.ts src/e.ts"
    expect_eq "mutate と incremental のほかは元のまま写す" "$(jq -cS 'del(.mutate)' "$WORK/shard-1.json")" \
        "$(jq -cS 'del(.mutate, .incremental)' "$BASE")"
fi

if want mutate; then
    echo "[mutate] 対象のファイルの一覧が stryker.config.json の mutate と同じ"
    # shellcheck source=.github/scripts/stryker-shards.sh
    globs=$(. "$SCRIPT" && printf '%s\n' "${MUTATE_GLOBS[@]}")
    # shellcheck source=.github/scripts/stryker-shards.sh
    regexes=$(. "$SCRIPT" && echo "${#MUTATE_REGEXES[@]}")
    expect_eq "一覧の文字列" "$globs" "$(jq -r '.mutate[]' "$STRYKER_CONFIG")"
    expect_eq "正規表現の数" "$regexes" "$(jq '.mutate | length' "$STRYKER_CONFIG")"
fi

if want targets; then
    echo "[targets] テストのファイルと生成したファイルと src の外のファイルを除く"
    new_repo
    for f in src/ok.ts src/deep/view.tsx src/lib/api/client.ts src/x.test.ts src/x.test.tsx src/deep/y.test.tsx src/__tests__/y.ts \
        src/deep/__tests__/z.tsx src/test/setup.ts src/lib/api/generated/api.ts vite.config.ts src/style.css; do
        put "frontend/$f" 10
    done
    put other/src/a.ts 10
    git -C "$REPO" add -A
    run config 1 1 "$BASE" "$WORK/shard-1.json"
    expect_eq "終了コード" "$RC" 0
    expect_eq "測る対象のファイルだけが入る" "$(files 1)" "src/deep/view.tsx src/lib/api/client.ts src/ok.ts"
fi

if want config_fail; then
    echo "[config_fail] 測らないファイルが出る形では、設定を作らずに失敗する"
    new_repo
    put frontend/src/a.ts 10
    git -C "$REPO" add -A
    run config 2 2 "$BASE" "$WORK/shard-x.json"
    expect_eq "ファイルの無い組" "$RC" 1
    put 'frontend/src/[id].ts' 10
    git -C "$REPO" add -A
    run config 1 1 "$BASE" "$WORK/shard-x.json"
    expect_eq "グロブの記号を含むファイル" "$RC" 1
    has "そのファイルの名前を出す" "src/[id].ts"
    for args in "0 4" "5 4" "1 x" "1 0"; do
        # shellcheck disable=SC2086 # 2つの引数に分けて渡す
        run config $args "$BASE" "$WORK/shard-x.json"
        expect_eq "誤った番号 ${args}" "$RC" 2
    done
    run unknown
    expect_eq "知らないサブコマンド" "$RC" 2
fi

if want merge; then
    echo "[merge] すべての組の結果を1つに合わせる"
    new_repo
    rm -rf "$WORK/reports"
    report 1 src/a.ts:Killed src/b.ts:Survived
    report 2 src/c.ts:Timeout
    run merge 2 "$WORK/reports" "$WORK/merged/mutation.json"
    expect_eq "終了コード" "$RC" 0
    expect_eq "すべてのファイルの変異が入る" \
        "$(jq -r '[.files | to_entries[] | "\(.key)=\(.value.mutants[0].status)"] | join(" ")' "$WORK/merged/mutation.json")" \
        "src/a.ts=Killed src/b.ts=Survived src/c.ts=Timeout"
    expect_eq "ファイルのほかの値を残す" "$(jq -r .schemaVersion "$WORK/merged/mutation.json")" 1
fi

if want merge_fail; then
    echo "[merge_fail] 1つの組でも欠けたら、合わせた結果を書かずに失敗する"
    new_repo
    # 使い方: expect_no_merge <説明>
    expect_no_merge() {
        rm -rf "$WORK/merged"
        run merge 2 "$WORK/reports" "$WORK/merged/mutation.json"
        expect_eq "$1: 終了コード" "$RC" 1
        expect_eq "$1: 結果を書かない" "$(find "$WORK/merged" -type f 2>/dev/null)" ""
    }
    rm -rf "$WORK/reports"
    report 1 src/a.ts:Killed
    expect_no_merge "組 2 の報告が無い"
    has "欠けた組を出す" "組 2/2 の結果がありません"
    mkdir -p "$WORK/reports/stryker-report-2/mutation"
    echo 'not json' >"$WORK/reports/stryker-report-2/mutation/mutation.json"
    expect_no_merge "組 2 の報告を読めない"
    report 2
    expect_no_merge "組 2 が何も測っていない"
    report 2 src/a.ts:Survived
    expect_no_merge "同じファイルが2つの組にある"
fi

if want workflow; then
    echo "[workflow] ワークフローの組の数がそろっている"
    shards=$(sed -n 's/^ *shard: \[\(.*\)\]$/\1/p' "$WORKFLOW")
    count=$(sed -n "s/^ *STRYKER_SHARDS: '\([0-9]*\)'\$/\1/p" "$WORKFLOW")
    expect_eq "matrix の組が 1 から STRYKER_SHARDS まで並ぶ" "$shards" "$(seq -s ', ' 1 "${count:-0}")"
fi

finish_tests
