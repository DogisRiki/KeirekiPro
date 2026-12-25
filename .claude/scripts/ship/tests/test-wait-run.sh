#!/bin/bash
# =====================================================================
# .claude/scripts/ship/wait-run.sh(Terraform Apply と Production Release の確認のときにバックグラウンドで動かすスクリプト)のテスト
#
# 実行: bash .claude/scripts/ship/tests/test-wait-run.sh
# PATH の先頭に偽の gh を置き、呼ばれるたびに返す中身を差し替える。本物の GitHub には触れない。
# 前提: bash・perl(JSON::PP)。ホストの Git Bash から流す。
# =====================================================================
set -u

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/wait-run.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
FIX="$TMP_ROOT/fixture"
mkdir -p "$TMP_ROOT/bin" "$FIX"

# 偽の gh: 「run list」は list、「run view」は view、「api」は api の種類ごとに回数を数え、
# n 回目に <種類>.<n> を出す。無ければ、n より前で最後に置いた番号のファイルを出す。中身が FAIL なら 1 で終わる
cat >"$TMP_ROOT/bin/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_GH_DIR/calls.txt"
case "$1 ${2:-}" in
    "run list") kind=list ;;
    "run view") kind=view ;;
    api*) kind=api ;;
    *) exit 9 ;;
esac
n=$(( $(cat "$FAKE_GH_DIR/count.$kind" 2>/dev/null || echo 0) + 1 ))
echo "$n" >"$FAKE_GH_DIR/count.$kind"
k=$n
while [ "$k" -gt 1 ] && [ ! -f "$FAKE_GH_DIR/$kind.$k" ]; do k=$((k - 1)); done
body=$(cat "$FAKE_GH_DIR/$kind.$k" 2>/dev/null) || exit 1
[ "$body" = FAIL ] && exit 1
printf '%s' "$body"
GH
chmod +x "$TMP_ROOT/bin/gh"
export FAKE_GH_DIR="$FIX" SHIP_WAIT_INTERVAL=0
export PATH="$TMP_ROOT/bin:$PATH"
[ "$(command -v gh)" = "$TMP_ROOT/bin/gh" ] || { echo "偽の gh が PATH の先頭に来ていない"; exit 1; }

pass=0
fail=0
SINCE=2026-12-22T03:48:55Z
URL=https://example.test/runs/7

die() { printf '%s\n' "$*"; exit 1; }

run_test() { # <テスト名> <関数>
    local out
    rm -rf "${FIX:?}"/*
    if out=$("$2" 2>&1); then
        pass=$((pass + 1)); printf 'ok: %s\n' "$1"
    else
        fail=$((fail + 1)); printf 'FAIL: %s\n' "$1"; printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

put() { printf '%s' "$2" >"$FIX/$1"; } # <種類.回数> <中身>
view() { printf '{"status":"%s","conclusion":"%s","url":"%s"}' "$1" "${2:-}" "$URL"; }
LIST7='[{"databaseId":7,"createdAt":"2026-12-22T04:00:00Z"}]'
PENDING='[{"environment":{"name":"production"},"reviewers":[{"type":"User"}]}]'

expect() { # <終了コード> <標準出力> <引数>...
    local rc want_rc="$1" want="$2" out
    shift 2
    out=$(timeout 30 bash "$SCRIPT" "$@" 2>/dev/null)
    rc=$?
    [ "$rc" = "$want_rc" ] || die "終了コードが $rc で、$want_rc ではない。標準出力: $out"
    [ "$out" = "$want" ] || die "標準出力が「$out」で、「$want」ではない"
}

t_waits_for_approval() {
    put list.1 '[]'; put list.3 "$LIST7"
    put view.1 "$(view in_progress)"; put view.3 "$(view waiting)"
    put api.1 "$PENDING"
    expect 0 "実行 7 が承認を待っている。$URL" next terraform-apply.yaml "$SINCE"
    [ "$(cat "$FIX/count.view")" = 3 ] || die "承認を待つ前に終わった"
    grep -qF -- "run list --workflow terraform-apply.yaml --created >=$SINCE --limit 100" "$FIX/calls.txt" || die "gh run list の呼び方が違う"
    grep -qF "actions/runs/7/pending_deployments" "$FIX/calls.txt" || die "承認待ちを読む先が違う"
}

t_waiting_without_reviewers_continues() {
    put list.1 "$LIST7"
    put view.1 "$(view waiting)"; put view.3 "$(view completed success)"
    put api.1 '[{"environment":{"name":"terraform-plan"},"reviewers":[]}]'; put api.2 '[]'
    expect 0 "実行 7 が終わった。結果: success。$URL" next terraform-apply.yaml "$SINCE"
}

t_next_completed() {
    put list.1 "$LIST7"
    put view.1 "$(view completed failure)"
    expect 0 "実行 7 が終わった。結果: failure。$URL" next release.yaml "$SINCE"
}

t_picks_earliest() {
    put list.1 '[{"databaseId":9,"createdAt":"2026-12-22T05:00:00Z"},{"databaseId":7,"createdAt":"2026-12-22T04:00:00Z"}]'
    put view.1 "$(view completed success)"
    expect 0 "実行 7 が終わった。結果: success。$URL" next release.yaml "$SINCE"
}

t_done_ignores_approval() {
    put view.1 "$(view waiting)"; put view.2 "$(view in_progress)"; put view.4 "$(view completed cancelled)"
    put api.1 "$PENDING"
    expect 0 "実行 7 が終わった。結果: cancelled。$URL" "done" 7
    [ "$(cat "$FIX/count.view")" = 4 ] || die "終わる前に抜けた"
}

t_transient_failure() {
    put list.1 FAIL; put list.2 "$LIST7"
    put view.1 FAIL; put view.2 "$(view waiting)"
    put api.1 FAIL; put api.2 "$PENDING"
    expect 0 "実行 7 が承認を待っている。$URL" next terraform-apply.yaml "$SINCE"
}

t_repeated_failure() {
    put list.1 FAIL
    expect 1 "GitHub の実行の記録を続けて5回読めなかった。" next terraform-apply.yaml "$SINCE"
    rm -rf "${FIX:?}"/*
    put view.1 FAIL
    expect 1 "GitHub の実行の記録を続けて5回読めなかった。" "done" 7
}

t_bad_arguments() {
    expect 64 ""
    expect 64 "" next terraform-apply.yaml
    expect 64 "" next terraform-apply.yaml "2026-12-22"
    expect 64 "" next "../x.yaml" "$SINCE"
    expect 64 "" "done" abc
    expect 64 "" other 7
    [ ! -f "$FIX/calls.txt" ] || die "引数が誤っているのに gh を呼んだ"
}

run_test "実行が始まるのを待ち、承認を待つ状態で終わる" t_waits_for_approval
run_test "承認者のいない環境の待ちでは終わらない" t_waiting_without_reviewers_continues
run_test "承認を待たずに終わった実行の結果を出す" t_next_completed
run_test "実行が2つあれば、先に始まったほうを選ぶ" t_picks_earliest
run_test "done は承認待ちでは終わらず、実行の終わりで終わる" t_done_ignores_approval
run_test "1回読めなくても待ち続ける" t_transient_failure
run_test "続けて5回読めなければ 1 で終わる" t_repeated_failure
run_test "呼び方の誤りは 64 で終わる" t_bad_arguments

printf '\n%d 件成功、%d 件失敗\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
