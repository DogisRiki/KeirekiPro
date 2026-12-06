#!/bin/bash
# =====================================================================
# 文字化けを見つけるフック(.claude/hooks/check-encoding.sh)のテスト
#
# 実行: bash .claude/hooks/tests/test-check-encoding.sh
# 次の7つの場合を確かめる。
#   場合1: .go のファイルに不正な UTF-8 のバイト列があると、フックが止める(終了コード 2)
#   場合2: .go のファイルに置換文字(U+FFFD)があると、フックが止める(終了コード 2)
#   場合3: 正しい UTF-8 の .go のファイルは、フックが通す(終了コード 0)
#   場合4: .tmpl のファイルに不正な UTF-8 のバイト列があると、フックが止める(終了コード 2)
#   場合5: 対象の拡張子でない .bin のファイルは、不正な UTF-8 のバイト列があってもフックが通す(終了コード 0)
#   場合6: .md のファイルに不正な UTF-8 のバイト列があると、フックが止める(終了コード 2。前からの対象)
#   場合7: 名前に é を含む .md のファイルに不正な UTF-8 のバイト列があると、フックが止める(終了コード 2)
# ファイルは一時フォルダにだけ書き、終わったら消す。
# 前提: bash・perl(JSON::PP)・iconv。
# =====================================================================
set -u

HOOK="$(cd "$(dirname "$0")/.." && pwd)/check-encoding.sh"

pass=0
fail=0

ok() {
    pass=$((pass + 1))
    printf 'ok: %s\n' "$1"
}

ng() { # <場合の名前> <理由>
    fail=$((fail + 1))
    printf 'FAIL: %s\n' "$1"
    printf '    %s\n' "$2"
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# フックに渡す入力を作り、フックを動かして終了コードを返す
run_hook() { # <ファイルのパス>
    local payload
    payload=$(perl -MJSON::PP -e 'print JSON::PP->new->encode({tool_name => "Write", tool_input => {file_path => $ARGV[0]}})' -- "$1")
    printf '%s' "$payload" | bash "$HOOK" >/dev/null 2>&1
}

expect() { # <場合の名前> <ファイルのパス> <期待する終了コード>
    local rc=0
    run_hook "$2" || rc=$?
    if [ "$rc" -eq "$3" ]; then
        ok "$1"
    else
        ng "$1" "期待する終了コード $3 / 実際 $rc"
    fi
}

# 不正な UTF-8 のバイト列(0xff は UTF-8 のどの位置にも現れない)
printf 'package main\n// \xff\n' >"$TMP/bad.go"
# 置換文字 U+FFFD(UTF-8 で ef bf bd)
printf 'package main\n// \xef\xbf\xbd\n' >"$TMP/replacement.go"
printf 'package main\n// 日本語の説明\n' >"$TMP/good.go"
printf '<p>\xff</p>\n' >"$TMP/bad.html.tmpl"
printf '\xff\n' >"$TMP/data.bin"
printf '# \xff\n' >"$TMP/bad.md"

expect "場合1: .go のファイルの不正な UTF-8 のバイト列を止める" "$TMP/bad.go" 2
expect "場合2: .go のファイルの置換文字を止める" "$TMP/replacement.go" 2
expect "場合3: 正しい UTF-8 の .go のファイルを通す" "$TMP/good.go" 0
expect "場合4: .tmpl のファイルの不正な UTF-8 のバイト列を止める" "$TMP/bad.html.tmpl" 2
expect "場合5: 対象の拡張子でない .bin のファイルを通す" "$TMP/data.bin" 0
expect "場合6: .md のファイルの不正な UTF-8 のバイト列を止める" "$TMP/bad.md" 2

# 場合7: 名前に é だけを含むファイルも見つけて止める(#1089。前は名前の é を1バイトで受け取っていたため、
# ファイルの名前をバイトのまま扱う macOS と Linux では、ファイルを見つけられずに調べずに通していた)
printf '# \xff\n' >"$TMP/café.md"
expect "場合7: 名前に é を含む .md のファイルの不正な UTF-8 のバイト列を止める" "$TMP/café.md" 2

echo
echo "成功 ${pass} 件 / 失敗 ${fail} 件"
[ "$fail" -eq 0 ]
