#!/usr/bin/env bash
# =====================================================================
# stryker-changed-lines-ignorer.mjs(Stryker の Ignorer のプラグイン kp-changed-lines)の自動テスト
#
# node でプラグインを読み込み、Babel の path の形をまねた偽のノードを shouldIgnore に渡して、
# 返した値と投げた例外を確かめる。場合ごとに node を1回動かすので、プラグインが変えた行の JSON を
# 読むのは、場合ごとに1回である。
# node が無いときは、場合を飛ばさずに失敗で終わる。
#
# コンテナで流すコマンド(作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq coreutils nodejs >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-stryker-changed-lines-ignorer.sh'
# apk add の nodejs は、プラグインを読み込むために入れる。
# 場合を1つだけ流すときは、docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す。
# =====================================================================
set -uo pipefail

PLUGIN="$(cd "$(dirname "$0")/.." && pwd)/stryker-changed-lines-ignorer.mjs"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

if ! command -v node >/dev/null 2>&1; then
    echo "FAIL: node がありません。このテストは node でプラグインを読み込みます"
    exit 1
fi

# Stryker を動かす frontend/ に当たるフォルダ
FE="$WORK/frontend"
mkdir -p "$FE/src"
LINES="$WORK/changed-lines.json"
printf '%s\n' '{"src/a.ts":[[3,5],[15,15]],"src/b.tsx":[[1,1]]}' >"$LINES"

# 使い方: call <ノードの JSON>。$FE で node を動かし、shouldIgnore の結果を1行で返す。
# 返した値は「result:<値>」(undefined は「result:undefined」)、例外は「throw:<文>」
# 環境変数 KP_CHANGED_LINES_FILE は呼ぶ側で決める
call() {
    (cd "$FE" && node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { strykerPlugins } = await import(pathToFileURL(process.argv[1]).href);
const path = JSON.parse(process.argv[2]);
try {
    const result = strykerPlugins[0].value.shouldIgnore(path);
    console.log("result:" + (result === undefined ? "undefined" : result));
} catch (error) {
    console.log("throw:" + error.message);
}
' "$PLUGIN" "$1" 2>&1)
}

# 使い方: node_at <ファイルの名前> <始めの行> <終わりの行>。偽のノードの JSON を出す
node_at() {
    printf '{"node":{"loc":{"start":{"line":%d,"column":0},"end":{"line":%d,"column":1}}},"hub":{"file":{"opts":{"filename":"%s"}}}}' "$2" "$3" "$1"
}

REASON="result:kp-changed-lines: 変えた行に重ならない"

if want "変えた行に重なるノードを外さない"; then
    meta=$(cd "$FE" && node --input-type=module -e '
import { pathToFileURL } from "node:url";
const { strykerPlugins } = await import(pathToFileURL(process.argv[1]).href);
console.log([strykerPlugins.length, strykerPlugins[0].kind, strykerPlugins[0].name, typeof strykerPlugins[0].value.shouldIgnore].join(" "));
' "$PLUGIN" 2>&1)
    expect_eq "プラグインの種類と名前" "$meta" "1 Ignore kp-changed-lines function"
    expect_eq "範囲の中の1行のノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 4 4)")" "result:undefined"
    expect_eq "範囲の始めの行に終わるノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 1 3)")" "result:undefined"
    expect_eq "範囲の終わりの行から始まるノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 5 8)")" "result:undefined"
    expect_eq "tsx のファイルのノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/b.tsx" 1 1)")" "result:undefined"
fi

if want "変えた行に重ならないノードを理由付きで外す"; then
    expect_eq "範囲の前のノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 1 2)")" "$REASON"
    expect_eq "2つの範囲のあいだのノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 6 14)")" "$REASON"
    expect_eq "範囲のあとのノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 16 30)")" "$REASON"
fi

if want "10行目から20行目のノードの15行目だけを変えたときに外さない"; then
    expect_eq "15行目を含む複数行のノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/a.ts" 10 20)")" "result:undefined"
fi

if want "位置の無いノードを外さない"; then
    expect_eq "loc の無いノード" "$(KP_CHANGED_LINES_FILE="$LINES" call "{\"node\":{},\"hub\":{\"file\":{\"opts\":{\"filename\":\"$FE/src/a.ts\"}}}}")" "result:undefined"
fi

if want "環境変数が無いときに例外を投げる"; then
    got=$(unset KP_CHANGED_LINES_FILE && call "$(node_at "$FE/src/a.ts" 4 4)")
    expect_eq "環境変数が無い" "$got" "throw:kp-changed-lines: 環境変数 KP_CHANGED_LINES_FILE がありません"
fi

if want "変えた行の JSON を読めないときに例外を投げる"; then
    got=$(KP_CHANGED_LINES_FILE="$WORK/none.json" call "$(node_at "$FE/src/a.ts" 4 4)")
    if [[ $got == "throw:kp-changed-lines: 変えた行の JSON を読めません"* ]]; then ok "ファイルが無い"; else ng "ファイルが無い(実際: [$got])"; fi
    printf '%s\n' '{"src/a.ts":' >"$WORK/broken.json"
    got=$(KP_CHANGED_LINES_FILE="$WORK/broken.json" call "$(node_at "$FE/src/a.ts" 4 4)")
    if [[ $got == "throw:kp-changed-lines: 変えた行の JSON を読めません"* ]]; then ok "JSON として読めない"; else ng "JSON として読めない(実際: [$got])"; fi
    printf '%s\n' '{"src/a.ts":[[5,3]]}' >"$WORK/shape.json"
    got=$(KP_CHANGED_LINES_FILE="$WORK/shape.json" call "$(node_at "$FE/src/a.ts" 4 4)")
    if [[ $got == "throw:kp-changed-lines: 変えた行の JSON の src/a.ts の範囲の形が違います"* ]]; then ok "範囲の形が違う"; else ng "範囲の形が違う(実際: [$got])"; fi
fi

if want "ファイルの名前を取れないときに例外を投げる"; then
    got=$(KP_CHANGED_LINES_FILE="$LINES" call '{"node":{"loc":{"start":{"line":4},"end":{"line":4}}},"hub":{"file":{"opts":{}}}}')
    expect_eq "filename が無い" "$got" "throw:kp-changed-lines: ノードのファイルの名前を取れません"
    got=$(KP_CHANGED_LINES_FILE="$LINES" call '{"node":{"loc":{"start":{"line":4},"end":{"line":4}}}}')
    expect_eq "hub が無い" "$got" "throw:kp-changed-lines: ノードのファイルの名前を取れません"
fi

if want "変えた行の JSON に無いファイルで例外を投げる"; then
    got=$(KP_CHANGED_LINES_FILE="$LINES" call "$(node_at "$FE/src/other.ts" 4 4)")
    expect_eq "一覧に無いファイル" "$got" "throw:kp-changed-lines: src/other.ts は変えた行の JSON にありません"
fi

finish_tests
