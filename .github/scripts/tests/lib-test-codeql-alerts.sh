# shellcheck shell=bash
# =====================================================================
# CodeQL の警告の一覧を gh で読むスクリプトのテストが共通に使う処理
#
# test-check-audit-codeql-alerts.sh と test-check-codeql-pr-alerts.sh が、lib-test.sh のあとに読み込む。
# 読み込む前に、STUB_LISTS に、一覧ごとに「<一覧の名前> <警告の API の URL に含まれる文字列の glob>」の行を入れておく。
#
# 読み込むと、gh のスタブが PATH の先頭に入り、次の関数が使える。
#   reset_all、check、check_calls、start_case(CASE_HOOK に入れてある)
# テストは、次の2つの関数を定義する。
#   run           : スクリプトを1回実行し、終了コードを RC に、標準エラーを $WORK/err.log に入れる
#   check_no_leak : 引数の名前の場合の出力に、公開してはいけない警告の内容が無いことを確認する
# =====================================================================

mkdir -p "$WORK/bin"

# 呼び出しの引数を $STUB_CALLS に1行ずつ記録する。
# URL が STUB_LISTS の glob に当たる最初の一覧の $STUB_DIR/<名前>.json に、--jq の式を当てる。
# <名前>.page2.json があれば、2ページ目として同じ式を別に当てて続けて出す
# (--paginate と --jq を併せたときの gh と同じく、式はページごとに当たる)。
# STUB_FAIL に一覧の名前を入れると、その一覧の呼び出しだけ失敗させる。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
url=""
prog=""
want=0
for a in "$@"; do
    if [ "$want" = 1 ]; then
        prog="$a"
        want=0
        continue
    fi
    case "$a" in
    --jq) want=1 ;;
    repos/*) url="$a" ;;
    esac
done
name=""
while read -r list pattern; do
    case "$url" in
    *code-scanning/alerts*$pattern*)
        name="$list"
        break
        ;;
    esac
done <<<"${STUB_LISTS:?}"
if [ -z "$name" ]; then
    echo "stub: unexpected call: $*" >&2
    exit 1
fi
if [ "${STUB_FAIL:-}" = "$name" ]; then
    echo "gh: Server Error (HTTP 500)" >&2
    exit 1
fi
jq -r "$prog" "${STUB_DIR:?}/${name}.json" || exit 1
if [ -f "${STUB_DIR}/${name}.page2.json" ]; then
    jq -r "$prog" "${STUB_DIR}/${name}.page2.json" || exit 1
fi
STUB
chmod +x "$WORK/bin/gh"

export PATH="$WORK/bin:$PATH"
export STUB_LISTS
export STUB_DIR="$WORK/stub"
export STUB_CALLS="$WORK/calls.txt"
export GITHUB_REPOSITORY="owner/repo"

# どの一覧も警告0件にし、呼び出しの記録と STUB_FAIL を空にする
reset_all() {
    local list
    rm -rf "$STUB_DIR"
    mkdir -p "$STUB_DIR"
    while read -r list _; do
        echo "[]" >"$STUB_DIR/$list.json"
    done <<<"$STUB_LISTS"
    : >"$STUB_CALLS"
    export STUB_FAIL=""
}

# 使い方: check <期待する終了コード> <名前>
check() {
    run
    expect_rc "$2" "$1"
    check_no_leak "$2"
}

# 使い方: check_calls <gh の引数の一部> <名前>
check_calls() { expect_file_has "$2" "$STUB_CALLS" "$1"; }

start_case() {
    echo "--- $1 ---"
    reset_all
}
# shellcheck disable=SC2034 # lib-test.sh の want が読む
CASE_HOOK=start_case
