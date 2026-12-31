# shellcheck shell=bash
# =====================================================================
# .github/scripts/tests/ のテストが共通に使う処理
#
# 各テストは、作業の場所が要るところで、次の2行で読み込む。
#   # shellcheck source=.github/scripts/tests/lib-test.sh
#   . "$(dirname "$0")/lib-test.sh"
# 名前が test- で始まらないので、guardrails の CI はこのファイルを1本のテストとして流さない。
#
# 読み込むと、次のものができる。
#   WORK    : 作業の場所の一時フォルダ。テストが終わるときに消す
#   FAILED  : 失敗した確かめがあれば 1 になる
#   CASE    : 環境変数 KP_TEST_CASE の値。空でなければ、その名前の場合だけを流す
#   RAN     : 流した場合の数
# 同じ名前の関数をテストの中で定義し直すと、そのテストではテストの定義が使われる。
# =====================================================================

WORK=$(mktemp -d) || exit 1
[ -n "$WORK" ] && [ -d "$WORK" ] || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILED=0
CASE="${KP_TEST_CASE:-}"
RAN=0

ok() { echo "  ok: $1"; }
ng() { echo "  NG: $1" >&2; FAILED=1; }
# 使い方: expect_eq <名前> <実際の値> <期待する値>
expect_eq() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1(期待: [$3] 実際: [$2])"; fi; }
# fail の2つ目の引数は、括弧に入れて添える
pass() { echo "PASS: $1"; }
fail() {
    if [ "$#" -ge 2 ]; then
        echo "FAIL: $1 ($2)"
    else
        echo "FAIL: $1"
    fi
    FAILED=1
}

# 文字列かファイルに、探す文字列を含む行があるか無いかを確認する。
# 使い方: expect_has        [-x|-E] <名前> <対象の文字列> <探す文字列>
#         expect_lacks      [-x|-E] <名前> <対象の文字列> <探す文字列>
#         expect_file_has   [-x|-E] <名前> <ファイル> <探す文字列>
#         expect_file_lacks [-x|-E] <名前> <ファイル> <探す文字列>
# -x を付けると、行の全体が探す文字列と同じ行を探す。-E を付けると、探す文字列を拡張正規表現として読む。
# ファイルが無いとき、expect_file_has は失敗にし、expect_file_lacks は成功にする。
# 呼び出しの記録のように、1回も書かれなければ作られないファイルにも使うためである
expect_has() {
    local mode=-F
    case "$1" in -x) mode=-xF && shift ;; -E) mode=-E && shift ;; esac
    if grep -q "$mode" -- "$3" <<<"$2"; then ok "$1"; else ng "$1(含むはずの文字列: [$3] 実際: [$2])"; fi
}
expect_lacks() {
    local mode=-F
    case "$1" in -x) mode=-xF && shift ;; -E) mode=-E && shift ;; esac
    if grep -q "$mode" -- "$3" <<<"$2"; then ng "$1(含まないはずの文字列: [$3] 実際: [$2])"; else ok "$1"; fi
}
expect_file_has() {
    local mode=-F
    case "$1" in -x) mode=-xF && shift ;; -E) mode=-E && shift ;; esac
    if grep -q "$mode" -- "$3" "$2" 2>/dev/null; then
        ok "$1"
    else
        ng "$1(${2##*/} に [$3] がありません。先頭: $(head -c 1500 "$2" 2>/dev/null))"
    fi
}
expect_file_lacks() {
    local mode=-F
    case "$1" in -x) mode=-xF && shift ;; -E) mode=-E && shift ;; esac
    if grep -q "$mode" -- "$3" "$2" 2>/dev/null; then ng "$1(${2##*/} に [$3] があります)"; else ok "$1"; fi
}

# 使い方: expect_rc <名前> <期待する終了コード>。テストが RC に入れた、直前の実行の終了コードを比べる。
# テストが標準エラーを $WORK/err.log に書いていれば、失敗の理由に添える
expect_rc() {
    if [ "$RC" -eq "$2" ]; then pass "$1"; else fail "$1" "expected exit $2, got $RC / 標準エラー: $(head -c 400 "$WORK/err.log" 2>/dev/null)"; fi
}
# 使い方: expect_calls <名前> <grep の式> <回数>。呼び出しの記録 $WORK/calls.log の、式に当たる行の数を比べる
expect_calls() {
    local n
    n=$(grep -c -- "$2" "$WORK/calls.log")
    if [ "$n" -eq "$3" ]; then pass "$1"; else fail "$1" "「$2」が ${n} 回(期待は $3 回)"; fi
}

# 失敗した確認の原因を CI の記録だけで読めるように、テストの ng から呼ぶ
show_run_logs() {
    local pair
    for pair in "標準出力:out.txt" "標準エラー:err.txt" "gh の呼び出し:calls.log" "書き込み:writes.log"; do
        [ "${pair#*:}" != writes.log ] || [ -s "$WORK/writes.log" ] || continue
        echo "  --- ${pair%%:*} ---"
        sed 's/^/  /' "$WORK/${pair#*:}"
    done
}

# $SCRIPT を1回実行して出力を読むテストのための3つの関数。
# $FIX は、スタブが読むファイルの置き場所である
reset() { rm -f "${FIX:?}"/*; }
# 使い方: exec_script [<引数>...]。標準出力と標準エラーを OUT に、終了コードを RC に入れる。
# 名前を run にすると、自分の run を引数なしで呼ぶテストに、shellcheck が SC2119 の警告を出す
exec_script() {
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
# 使い方: has <名前> <探す文字列>。OUT に、探す文字列があれば成功にする
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(出力に「$2」が無い: $OUT)"; fi; }

# ライブラリ $LIB の関数を、別のシェルで呼ぶテストのための3つの関数。
# 使い方: call <関数> [<引数>...]。標準出力を $WORK/out.txt に、標準エラーを $WORK/err.txt に、終了コードを RC に入れる
call() {
    bash -c '. "$1" && shift && "$@"' _ "$LIB" "$@" >"$WORK/out.txt" 2>"$WORK/err.txt"
    RC=$?
}
# 使い方: expect_rows <名前> <期待する終了コード> [<期待する行>...]。期待する行は、列を「|」で区切って書く。
# 直前の call の終了コードが同じで、標準出力が期待する行と同じ並びで一致すれば成功にする
expect_rows() {
    local desc="$1" rc="$2"
    shift 2
    if [ "$#" -eq 0 ]; then
        : >"$WORK/want.txt"
    else
        printf '%s\n' "$@" | tr '|' '\t' >"$WORK/want.txt"
    fi
    if [ "$RC" -eq "$rc" ] && cmp -s "$WORK/want.txt" "$WORK/out.txt"; then
        pass "$desc"
    else
        fail "$desc" "終了コード ${RC} / 期待: ${rc} / 出力: $(tr '\t' '|' <"$WORK/out.txt" | head -c 600) / 期待の出力: $(tr '\t' '|' <"$WORK/want.txt" | head -c 600) / 標準エラー: $(head -c 300 "$WORK/err.txt")"
    fi
}
expect_out() {
    local desc="$1"
    shift
    expect_rows "$desc" 0 "$@"
}

# 使い方: expect_workflow <名前> <ワークフローのファイル> <perl の文>
# perl の文は、ファイルの全文を $_ に受け取り、ワークフローに足りないものの説明を @missing に追加する。
# @missing が空なら成功にし、空でなければ、説明を添えて失敗にする
expect_workflow() {
    local out
    if out=$(perl -0777 -ne 'my @missing; '"$3"'; if (@missing) { print "$_\n" for @missing; exit 1 }' "$2" 2>&1); then
        ok "$1"
    else
        ng "$1: $out"
    fi
}

# 使い方: stub_timeout <応答しない PR の番号>
# timeout の偽物を $WORK/bin に置く。偽物は、渡された引数を $WORK/timeout.log に記録し、応答しない PR の処理だけを、
# 渡された上限のまま本物の timeout で実行する。ほかの PR は上限なしで実行する。テストの待ち時間を減らすために上限を
# 短くすると、PC の負荷が高いときに、成功するはずの PR も時間切れになるためである
stub_timeout() {
    local real
    real=$(command -v timeout) || return 1
    : >"$WORK/timeout.log"
    cat >"$WORK/bin/timeout" <<STUB || return 1
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$WORK/timeout.log"
if [ "\${!#}" != "$1" ]; then
    shift 3
    exec "\$@"
fi
exec "$real" "\$@"
STUB
    chmod +x "$WORK/bin/timeout"
}
# 使い方: expect_time_limits <名前> <上限の秒数> <PR の番号>...
# $SCRIPT が、並べた番号の PR だけを、この順に、どれも同じ上限を付けて実行したかを、stub_timeout の記録で確認する
expect_time_limits() {
    local name="$1" seconds="$2"
    shift 2
    expect_eq "$name" "$(cat "$WORK/timeout.log")" "$(printf -- "-k 10 ${seconds} bash ${SCRIPT} %s\n" "$@")"
}

write_required_checks() {
    cat >"$1" <<'EOF'
{"checks": [
  {"context": "frontend-test", "mode": "always", "state": "active", "approval_gated": false},
  {"context": "backend-test", "mode": "always", "state": "active", "approval_gated": false},
  {"context": "dependency-review", "mode": "always", "state": "active", "approval_gated": false},
  {"context": "escape-hatch", "mode": "always", "state": "active", "approval_gated": true},
  {"context": "dependency-gate", "mode": "always", "state": "active", "approval_gated": true},
  {"context": "pre-merge-check", "mode": "always", "state": "active", "approval_gated": true},
  {"context": "dependency-cooldown", "mode": "always", "state": "active", "approval_gated": true}
]}
EOF
}

# 最初のコミットと push は、呼んだテストが、自分のファイルを置いてから行う
init_review_repos() {
    cd "$WORK" || return 1
    git init -q --bare -b main origin.git || return 1
    git init -q -b main dev || return 1
    cd "$WORK/dev" || return 1
    git config user.name test
    git config user.email test@example.invalid
    git config core.autocrlf false
    git config commit.gpgsign false
    git remote add origin ../origin.git
    mkdir -p backend/internal docs
    cat >backend/internal/user.go <<'EOF'
package internal

func showUser(id string) error {
	user := find(id)
	return render(user)
}
EOF
    echo '手順' >docs/guide.md
}

# 使い方: if want <場合の名前>; then ... fi
# CASE が空か、場合の名前と同じなら、RAN を1つ増やして 0 を返す。
# CASE_HOOK に関数の名前を入れておくと、流す場合ごとに、その関数を場合の名前を引数にして呼ぶ
want() {
    if [ -z "$CASE" ] || [ "$CASE" = "$1" ]; then
        RAN=$((RAN + 1))
        if [ -n "${CASE_HOOK:-}" ]; then
            "$CASE_HOOK" "$1"
        fi
        return 0
    fi
    return 1
}
# UTC の 0 時の前の <秒> 秒のうちに呼ばれたら、0 時を過ぎるまで待つ。秒を省くと 120 秒にする。
# テストが UTC の今日の日付を読み、テストが呼ぶスクリプトも呼ばれたときに今日の日付を読み直すテストは、
# 読み込みの直後にこの関数を呼ぶ。テストの途中で 0 時を過ぎると、テストが読んだ日付とスクリプトが読んだ日付が
# 1日ずれて、確かめが失敗するためである。120 秒は、この関数を呼ぶテストのどれもが流れ終わる時間より長い。
# 使い方: wait_past_utc_midnight [<秒>]
wait_past_utc_midnight() {
    local margin="${1:-120}" left
    left=$((86400 - $(date -u +%s) % 86400))
    if [ "$left" -le "$margin" ]; then
        echo "UTC の 0 時まで ${left} 秒なので、0 時を過ぎるまで待ってからテストを始めます。"
        sleep "$((left + 1))"
    fi
}

# CASE_HOOK に入れて使う
show_case() { echo "[$1]"; }

# 標準入力の JSON を d に読み、式の値を出力する。使い方: js '<式>'
js() { node -e 'const d = JSON.parse(require("fs").readFileSync(0, "utf8")); const v = eval(process.argv[1]); console.log(typeof v === "string" ? v : JSON.stringify(v))' "$1"; }

# PC の git の設定に名前と署名があっても同じ結果になるように、git を実行する
g() { git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

# 使い方: run_cases_in_parallel <テストのファイル>
# テストのファイルの「if want <名前>; then」の行から場合の名前を読み、場合ごとに KP_TEST_CASE を設定してテストを起動し、
# CPU の数だけ同時に実行する。出力は、すべての場合が終了してから、ファイルに書かれた順に表示する。
# RAN に場合の数を入れ、失敗で終了した場合があれば FAILED を 1 にする。
# 場合がそれぞれ、自分の一時フォルダだけに書き、ほかの場合の結果を使わないテストで使う。
# 名前を読み取れない want の呼び出しがあるテストでは、実行されない場合が出ないように、1つも起動せずに失敗にする
run_cases_in_parallel() {
    local self="$1" dir="$WORK/cases" names calls name
    names=$(sed -n 's/^if want \([A-Za-z0-9_]*\); then$/\1/p' "$self")
    calls=$(grep -vE '^[[:space:]]*#' "$self" | grep -cE '(^|[^[:alnum:]_])want[[:space:]]')
    if [ -z "$names" ] || [ "$(grep -c . <<<"$names")" != "$calls" ] || [ -n "$(LC_ALL=C sort <<<"$names" | uniq -d)" ]; then
        ng "場合の名前を読み取れない want の呼び出しか、同じ名前の場合があります"
        return 1
    fi
    if ! mkdir -p "$dir"; then
        ng "場合ごとの出力を書くフォルダを作れません"
        return 1
    fi
    # shellcheck disable=SC2016 # $1 から $3 は、xargs が起動する bash の引数である
    xargs -n 1 -P "$(nproc 2>/dev/null || echo 4)" bash -c '
        KP_TEST_CASE="$3" bash "$1" >"$2/$3.log" 2>&1 </dev/null
        echo "$?" >"$2/$3.rc"
    ' _ "$self" "$dir" <<<"$names"
    for name in $names; do
        RAN=$((RAN + 1))
        cat "$dir/$name.log" 2>/dev/null
        # 終了コードのファイルを書けなかった場合も、失敗として数える
        [ "$(cat "$dir/$name.rc" 2>/dev/null)" = 0 ] || ng "$name: 場合が失敗で終了しました"
    done
}

# テストの最後の行で呼ぶ。KP_TEST_CASE の名前に合う場合が無かったときと、失敗した確かめがあったときは 1 を返し、
# どちらも無ければ 0 を返す。テストは、最後の行の返した値を終了コードにして終わる。
# exit で終わらせないのは、shellcheck が、exit で必ず終わるスクリプトの、名前で呼ばれない関数
# (変数に入れた名前で呼ぶ関数)を、呼ばれない関数として警告するためである
finish_tests() {
    local name
    name=$(basename "$0")
    if [ -n "$CASE" ] && [ "$RAN" -eq 0 ]; then
        echo "FAIL: KP_TEST_CASE=${CASE} に当たる場合がありません"
        return 1
    fi
    if [ "$FAILED" -ne 0 ]; then
        echo "::error::${name} で失敗した確かめがあります。"
        return 1
    fi
    echo "${name}: すべての確かめが通りました。"
    return 0
}
