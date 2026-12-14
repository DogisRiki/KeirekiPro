#!/bin/bash
# =====================================================================
# hook-json.sh(フックの入力の JSON から値を取り出す共通の部品)のテスト
#
# 実行: bash .claude/hooks/tests/test-hook-json.sh
# 部品を読み込んだシェルに入力の JSON を渡し、extract と extract_bool が出すバイト列を確かめる。
# あわせて、JSON を読む11本のフックが、自分で入力を読まずに部品を読み込んでいることを確かめる(#1089)。
# 前提: bash・perl(JSON::PP)・od。
# =====================================================================
set -u

HOOKS="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$HOOKS/hook-json.sh"

pass=0
fail=0

# expect <場合の名前> <入力の JSON> <期待するバイト列(od -An -tx1 の形。空なら何も出さない)> <関数> [<欄> ...]
expect() {
    local name="$1" payload="$2" want="$3" got
    shift 3
    # shellcheck source=.claude/hooks/hook-json.sh
    got=$(printf '%s' "$payload" | { . "$LIB"; "$@"; } | od -An -tx1 | tr -s ' \n' ' ' | sed 's/^ //; s/ $//')
    if [ "$got" = "$want" ]; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n    期待: [%s]\n    実際: [%s]\n' "$name" "$want" "$got"
    fi
}

echo "--- 文字列と数"
expect "英数字の文字列を出す" '{"a":"ab c"}' "61 62 20 63" extract a
expect "入れ子の欄をたどって出す" '{"t":{"c":"ls"}}' "6c 73" extract t c
expect "数を出す" '{"a":12}' "31 32" extract a
expect "改行を含む文字列をそのまま出す" '{"a":"x\ny"}' "78 0a 79" extract a
expect "日本語を UTF-8 で出す" '{"a":"日本"}' "e6 97 a5 e6 9c ac" extract a
expect "é だけを含む文字列も UTF-8 で出す" '{"a":"café"}' "63 61 66 c3 a9" extract a
expect "入れ子の欄の é も UTF-8 で出す" '{"t":{"p":"é.md"}}' "c3 a9 2e 6d 64" extract t p
expect "日本語と é をまぜた文字列を UTF-8 で出す" '{"a":"日é"}' "e6 97 a5 c3 a9" extract a

echo "--- 真偽値"
expect "extract は真偽値を出さない" '{"a":true}' "" extract a
expect "extract_bool は真を true で出す" '{"a":true}' "74 72 75 65" extract_bool a
expect "extract_bool は偽を false で出す" '{"t":{"a":false}}' "66 61 6c 73 65" extract_bool t a
expect "extract_bool も文字列はそのまま出す" '{"a":"café"}' "63 61 66 c3 a9" extract_bool a

echo "--- 出さない場合"
expect "null を出さない" '{"a":null}' "" extract_bool a
expect "オブジェクトを出さない" '{"a":{"b":1}}' "" extract_bool a
expect "配列を出さない" '{"a":[1]}' "" extract_bool a
expect "無い欄を出さない" '{"a":"x"}' "" extract b
expect "文字列の下の欄を出さない" '{"a":"x"}' "" extract a b
expect "JSON でない入力では何も出さない" 'not json' "" extract a
expect "空の入力では何も出さない" '' "" extract a
expect "全体が配列の入力では何も出さない" '[1]' "" extract a

echo "--- 11本のフックが部品を読み込む"
for h in protect-main check-verify-before-stop session-registry resume-after-usage-limit record-spec-review \
    restore-after-compact check-spec-review-before-stop check-ship-watch-before-stop check-encoding check-owner-commands-before-stop \
    check-repeated-request-before-stop; do
    if grep -q '^\. .*/hook-json\.sh"$' "$HOOKS/$h.sh" && ! grep -q '^extract()\|^payload=' "$HOOKS/$h.sh"; then
        pass=$((pass + 1))
        printf 'ok: %s.sh が部品を読み込み、自分では入力を読まない\n' "$h"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s.sh が部品を読み込み、自分では入力を読まない\n' "$h"
    fi
done

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
