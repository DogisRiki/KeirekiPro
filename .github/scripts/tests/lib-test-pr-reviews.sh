# shellcheck shell=bash
# =====================================================================
# PR のレビューか変更したファイルを、ページに分けて gh で読むスクリプトのテストが共通に使う処理
#
# test-check-owner-approval.sh と test-check-screen-files.sh が、lib-test.sh のあとに読み込む。
# 読み込むと、PATH の先頭に gh のスタブを置き、次のものを定義する。
#   STUB_DIR   : スタブが返すページを置くフォルダ(page1.json、page2.json …)
#   STUB_CALLS : gh の呼び出しの引数を1行ずつ記録するファイル
#   page、reset_all、run、expect_verdict、expect_unknown
# run の対象は、テストが SCRIPT に入れたスクリプトである。
#
# スタブは、本物の API の形のページを、--paginate と --slurp を併せたときの gh と同じく、
# ページの配列の配列にして返す。スクリプトの jq の式は本物の jq で評価する。
# 整形済みの値を返すスタブにすると、応答の読み方を壊してもテストが成功するためである。
# =====================================================================

mkdir -p "$WORK/bin"

# 下の正規表現に一致する /pulls/<番号> は、PR の本体を読む呼び出しである
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
if [ "${STUB_FAIL:-}" = 1 ]; then
    echo "gh: Server Error (HTTP 500)" >&2
    exit 1
fi
if [[ "$2" =~ /pulls/[0-9]+$ ]]; then
    if [ "${STUB_TOTAL:-}" = fail ]; then
        echo "gh: Server Error (HTTP 500)" >&2
        exit 1
    fi
    total="${STUB_TOTAL:-$(jq -s 'map(length) | add' "${STUB_DIR:?}"/page*.json)}"
    jq -n --argjson total "$total" '{number: 42, changed_files: $total}' | jq -r "$4"
    exit 0
fi
if [ -f "${STUB_DIR:?}/raw.txt" ]; then
    cat "${STUB_DIR}/raw.txt"
    exit 0
fi
jq -s . "${STUB_DIR}"/page*.json
STUB
chmod +x "$WORK/bin/gh"

export PATH="$WORK/bin:$PATH"
export STUB_DIR="$WORK/stub"
export STUB_CALLS="$WORK/calls.txt"
export GITHUB_REPOSITORY="owner/repo"

# 使い方: page <ページの番号> [<項目の JSON>...]。項目が無ければ空のページになる
page() {
    local n="$1" body
    shift
    body=$(
        IFS=,
        echo "$*"
    )
    printf '[%s]\n' "$body" >"$STUB_DIR/page${n}.json"
}

reset_all() {
    mkdir -p "$STUB_DIR"
    find "$STUB_DIR" -mindepth 1 -delete
    page 1
    : >"$STUB_CALLS"
    STUB_FAIL=""
    STUB_TOTAL=""
    export STUB_FAIL STUB_TOTAL
}

run() {
    bash "$SCRIPT" "$@" >"$WORK/out.txt" 2>"$WORK/err.txt"
    RC=$?
    OUT=$(cat "$WORK/out.txt")
    ERR=$(cat "$WORK/err.txt")
}

# 使い方: expect_verdict <期待する標準出力> <期待する標準エラー>。判定できたことを確認する
expect_verdict() {
    expect_eq "終了コード" "$RC" 0
    expect_eq "標準出力" "$OUT" "$1"
    expect_eq "標準エラー" "$ERR" "$2"
}
expect_unknown() {
    expect_eq "終了コード" "$RC" 2
    expect_eq "標準出力が空" "$OUT" ""
}
