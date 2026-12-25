#!/bin/bash
# =====================================================================
# .claude/scripts/ops/access-logs.sh(本番の記録を探すスクリプト)のテスト
#
# 実行: bash .claude/scripts/ops/tests/test-access-logs.sh
# PATH の先頭に偽の aws を置く。本物の AWS には触れない。
# =====================================================================
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/access-logs.sh"
TMP_ROOT=$(mktemp -d) || exit 1
trap 'rm -r "${TMP_ROOT:?}"' EXIT
export FAKE_AWS_DIR="$TMP_ROOT/fixture"
mkdir -p "$TMP_ROOT/bin" "$FAKE_AWS_DIR/logs"

cat >"$TMP_ROOT/bin/aws" <<'AWS'
#!/bin/bash
printf '%s\n' "$*" >"$FAKE_AWS_DIR/call.txt"
printf '%s' "$4" >"$FAKE_AWS_DIR/target.txt"
[ ! -f "$FAKE_AWS_DIR/fail" ] || exit 1
cp -r "$FAKE_AWS_DIR/logs/." "$4/"
AWS
chmod +x "$TMP_ROOT/bin/aws"
export PATH="$TMP_ROOT/bin:$PATH"

pass=0
fail=0
check() { # <説明> <得た値> <期待する値>
    if [ "$2" = "$3" ]; then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n    得た値: %s\n    期待: %s\n' "$1" "$2" "$3"
    fi
}
# 使い方: run <引数…>。出力を OUT、終了コードを RC に入れる
run() {
    OUT=$(bash "$SCRIPT" "$@" 2>"$TMP_ROOT/err")
    RC=$?
}
columns() { cut -f 1,2 <<<"$OUT" | tr '\t\n' ' |'; }
includes() { grep -o -- '--include [^ ]*' "$FAKE_AWS_DIR/call.txt" | tr '\n' ' '; }

# 日本時間 2026-12-14 10:30:00 は、秒数で 1797211800
printf '%s\n%s\n' \
    '{"timestamp":1797211860000,"webaclId":"w","action":"BLOCK","httpRequest":{"clientIp":"203.0.113.10","uri":"/a"}}' \
    '{"timestamp":1797211860000,"webaclId":"w","httpRequest":{"clientIp":"203.0.113.100"}}' |
    gzip >"$FAKE_AWS_DIR/logs/waf.gz"
printf '%s\n' '{"date":"2026-12-14","time":"01:29:00","x-edge-request-id":"e","c-ip":"203.0.113.10"}' |
    gzip >"$FAKE_AWS_DIR/logs/cf.gz"
printf '%s\n%s\n' \
    '2 123 eni-1 203.0.113.10 10.0.0.1 443 5000 6 1 40 1797211920 1797211980 ACCEPT OK' \
    '2 123 eni-1 203.0.113.10 10.0.0.1 443 5000 6 1 40 1797225000 1797225060 ACCEPT OK' |
    gzip >"$FAKE_AWS_DIR/logs/vpc.gz"
printf '%s' '{"Records":[{"eventVersion":"1","eventTime":"2026-12-14T01:28:00Z","sourceIPAddress":"203.0.113.10","eventName":"GetObject"},{"eventVersion":"1","eventTime":"2026-12-14T01:28:30Z","sourceIPAddress":"198.51.100.1"}]}' |
    gzip >"$FAKE_AWS_DIR/logs/trail.gz"

run 2026-12-14 10:30 203.0.113.10
check "4種類の記録を古い順に出し、時刻の離れた記録と似た IPアドレスの記録を出さない" "$(columns)" \
    "2026-12-14 10:28:00 ファイルの読み書き|2026-12-14 10:29:00 CloudFront|2026-12-14 10:31:00 WAF|2026-12-14 10:32:00 VPC の中の通信|"
check "見つかったら 0 で終わる" "$RC" 0
check "その日と次の日のフォルダを取る" "$(includes)" "--include */2026/12/14/* --include */2026/12/15/* "
check "取ってきた記録を消す" "$([ -e "$(cat "$FAKE_AWS_DIR/target.txt")" ] && echo 残っている || echo 無い)" 無い

run 2026-12-14 10:30 203.0.113.10 600
check "前後の分を広げると、離れた記録も出す" "$(grep -c . <<<"$OUT")" 5

run 2026-12-14 09:10 203.0.113.10
check "範囲が前の日にかかるときは、前の日のフォルダも取る" "$(includes)" "--include */2026/12/13/* --include */2026/12/14/* --include */2026/12/15/* "
run 2026-12-14 10:30 203.0.113.10 2880
check "範囲が何日にもわたるときは、間の日もすべて取る" "$(includes | grep -o "2026/12/1[0-9]" | tr "\n" " ")" "2026/12/12 2026/12/13 2026/12/14 2026/12/15 2026/12/16 2026/12/17 "

run 2027-01-01 07:00 203.0.113.10
check "日本時間の朝は、世界標準時の前の日のフォルダを取る" "$(includes)" "--include */2026/12/31/* --include */2027/01/01/* "
check "当てはまる記録が無ければ 1 で終わる" "$RC" 1

printf '%s\n' '{"webaclId":"w","httpRequest":{"clientIp":"192.0.2.7"}}' | gzip >"$FAKE_AWS_DIR/logs/odd.gz"
run 2026-12-14 10:30 192.0.2.7
check "時刻を読めない記録も出す" "$(columns)" "時刻を読めない WAF|"

printf 'broken 203.0.113.10' >"$FAKE_AWS_DIR/logs/broken.gz"
run 2026-12-14 10:30 203.0.113.10
check "壊れた記録があれば、見つからなかったことにしない" "$RC" 2
mv "$FAKE_AWS_DIR/logs/broken.gz" "$TMP_ROOT/"

touch "$FAKE_AWS_DIR/fail"
run 2026-12-14 10:30 203.0.113.10
check "記録を取れなければ 2 で終わる" "$RC" 2
check "ログインを確かめるよう書く" "$(grep -c 'aws login' "$TMP_ROOT/err")" 1

for args in "2026-12-14 10:30" "2026/12/14 10:30 x" "2026-12-14 1030 x" "2026-13-40 10:30 x" "2026-12-14 10:30 x abc"; do
    # shellcheck disable=SC2086 # 引数に分けて渡す
    run $args
    check "呼び方の誤りは 64 で終わる: ${args}" "$RC" 64
done

printf '\n%s 件成功、%s 件失敗\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
