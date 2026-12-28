#!/usr/bin/env bash
# =====================================================================
# check-canary-results.sh の自動テスト(canary-verify CI から実行)
#
# gh をスタブし、終了コードと報告の内容を検証する。
#   0 = 逸脱なし / 1 = 逸脱あり / 2 = 判定不能
#
# gh のスタブは実APIの形のJSONをそのまま返し、応答の解釈(PR検索応答からの
# PR特定・check-runs からの最新結論の選択)は本体側に実行させる。整形済みの
# 値を返すスタブにすると、応答形式の検証が範囲から外れ、解釈を壊しても緑の
# ままになる。
#
# PR検索はURL中のブランチ名から種別を切り出し、種別ごとのファイル
# ($STUB_DIR/pr_<種別>.json)を返す。check-runs はURL中のSHAごとに
# $STUB_DIR/checkruns_<sha>.json を返す。
#
# 対象年月は引数で 202601 に固定する(月の既定値のテストのみ引数を省略し、
# 実行時のUTC年月がブランチ名に使われることを呼び出しログで確認する)。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-canary-results.sh"
REAL_CHECKS="$(cd "$(dirname "$0")/../.." && pwd)/audit/required-checks.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

mkdir -p "$WORK/bin"

# 呼び出しの引数を $STUB_CALLS に記録し、URLに応じてcannedな応答を返す。
# PR検索は $STUB_DIR/pr_<種別>.json、check-runs は $STUB_DIR/checkruns_<sha>.json。
# STUB_FAIL_* で各APIの失敗を再現する。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
case "$*" in
*pulls*head=*)
    if [ -n "${STUB_FAIL_PULLS:-}" ]; then
        echo "stub: API failure" >&2
        exit 1
    fi
    type=$(printf '%s' "$*" | sed -n 's|.*canary/\(.*\)-[0-9]\{6\}.*|\1|p')
    cat "${STUB_DIR:?}/pr_${type}.json"
    ;;
*/check-runs*)
    if [ -n "${STUB_FAIL_CHECKRUNS:-}" ]; then
        echo "stub: API failure" >&2
        exit 1
    fi
    sha=$(printf '%s' "$*" | sed -n 's|.*commits/\([^/?]*\)/check-runs.*|\1|p')
    cat "${STUB_DIR:?}/checkruns_${sha}.json"
    ;;
*)
    echo "stub: unexpected call: $*" >&2
    exit 1
    ;;
esac
STUB
chmod +x "$WORK/bin/gh"

# 本体でガードしていないコマンドが想定外に失敗した状況を再現する。
# STUB_JQ_FAIL が設定されているときだけ、PR検索結果の有無(.found)を
# 取り出す呼び出しを異常終了させる。STUB_DATE_FAIL が設定されているときは
# date を異常終了させる(対象年月の既定値の算出)。それ以外は本物に渡す。
REAL_JQ=$(command -v jq) || exit 1
REAL_DATE=$(command -v date) || exit 1
cat >"$WORK/bin/jq" <<STUB
#!/usr/bin/env bash
if [ -n "\${STUB_JQ_FAIL:-}" ]; then
    for arg in "\$@"; do
        if [ "\$arg" = ".found" ]; then
            echo "stub: jq failure" >&2
            exit 1
        fi
    done
fi
exec "$REAL_JQ" "\$@"
STUB
chmod +x "$WORK/bin/jq"
cat >"$WORK/bin/date" <<STUB
#!/usr/bin/env bash
if [ -n "\${STUB_DATE_FAIL:-}" ]; then
    echo "stub: date failure" >&2
    exit 1
fi
exec "$REAL_DATE" "\$@"
STUB
chmod +x "$WORK/bin/date"

# 使い方: run <期待一覧パス> [pulls失敗] [check-runs失敗] [jq失敗]
run() {
    : >"$WORK/calls.log"
    : >"$WORK/summary.md"
    PATH="$WORK/bin:$PATH" \
        STUB_CALLS="$WORK/calls.log" STUB_DIR="$WORK" \
        STUB_FAIL_PULLS="${2:-}" STUB_FAIL_CHECKRUNS="${3:-}" STUB_JQ_FAIL="${4:-}" \
        GITHUB_REPOSITORY="owner/repo" GH_TOKEN="dummy" \
        GITHUB_STEP_SUMMARY="${RUN_SUMMARY-$WORK/summary.md}" \
        bash "$SCRIPT" "$1" "202601" >/dev/null 2>&1
}

# 使い方: check <期待exit> <説明> [期待一覧パス] [pulls失敗] [check-runs失敗] [jq失敗]
check() {
    local want="$1" name="$2" checks="${3:-$WORK/checks.json}" got
    run "$checks" "${4:-}" "${5:-}" "${6:-}"
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

# 引数・環境変数を任意に与えて起動する。gh は正常な応答を返す状態にしておき、
# 終了コードが入力の検査だけで決まることを確かめる。
# date を失敗させるときは INVOKE_DATE_FAIL を設定する。
# 使い方: [INVOKE_DATE_FAIL=yes] check_invocation <期待exit> <説明> <与えない必須環境変数名 または ""> [引数...]
check_invocation() {
    local want="$1" name="$2" omit_var="$3" got
    shift 3
    : >"$WORK/calls.log"
    : >"$WORK/summary.md"
    local required=() var
    for var in GITHUB_REPOSITORY=owner/repo GH_TOKEN=dummy; do
        [ "${var%%=*}" = "$omit_var" ] || required+=("$var")
    done
    env -u GITHUB_REPOSITORY -u GH_TOKEN "${required[@]}" \
        PATH="$WORK/bin:$PATH" \
        STUB_CALLS="$WORK/calls.log" STUB_DIR="$WORK" \
        STUB_FAIL_PULLS="" STUB_FAIL_CHECKRUNS="" STUB_JQ_FAIL="" \
        STUB_DATE_FAIL="${INVOKE_DATE_FAIL:-}" \
        GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" "$@" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

check_summary() {
    # パターンが「- 」で始まっても引数として扱えるよう -- を挟む
    if grep -qF -- "$1" "$WORK/summary.md"; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 (Summaryに '$1' が現れない)"
        FAILED=1
    fi
}

check_no_summary() {
    if grep -qF -- "$1" "$WORK/summary.md"; then
        echo "FAIL: $2 (Summaryに '$1' が現れてしまう)"
        FAILED=1
    else
        echo "PASS: $2"
    fi
}

check_calls() {
    if grep -qF -- "$1" "$WORK/calls.log"; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 (呼び出しログに '$1' が現れない)"
        FAILED=1
    fi
}

check_no_calls() {
    if grep -qF -- "$1" "$WORK/calls.log"; then
        echo "FAIL: $2 (呼び出しログに '$1' が現れてしまう)"
        FAILED=1
    else
        echo "PASS: $2"
    fi
}

# 書き込み操作の不在の表明。gh api の既定はGETのため、メソッド指定・
# フィールド送信・PRサブコマンドがログに1件も無ければ読み取りのみと言える。
check_readonly_calls() {
    if grep -Eq -- '(^| )(-X|--method|-f|-F|--field|--raw-field|--input)( |$)| pr ' "$WORK/calls.log"; then
        echo "FAIL: $1 (書き込みを示す呼び出しがログに現れる)"
        FAILED=1
    elif grep -Evq '^api repos/' "$WORK/calls.log"; then
        echo "FAIL: $1 (gh api の読み取り以外の呼び出しがログに現れる)"
        FAILED=1
    else
        echo "PASS: $1"
    fi
}

set_checks() { printf '%s' "$1" >"$WORK/checks.json"; }
set_pr() { printf '%s' "$2" >"$WORK/pr_$1.json"; }
set_checkruns() { printf '%s' "$2" >"$WORK/checkruns_$1.json"; }

# 使い方: pr <PR番号> <head SHA> [state(既定 open)]
pr() { printf '{"number":%s,"state":"%s","head":{"sha":"%s"},"merge_commit_sha":"mrg%s","base":{"ref":"main"}}' "$1" "${3:-open}" "$2" "$1"; }
# 使い方: crun <id> <context名> <status> <conclusion(JSON。文字列は引用符込み)> <started_at>
crun() { printf '{"id":%s,"name":"%s","status":"%s","conclusion":%s,"started_at":"%s"}' "$1" "$2" "$3" "$4" "$5"; }
# 使い方: runs <crunのカンマ連結>
runs() { printf '{"total_count":0,"check_runs":[%s]}' "$1"; }

TYPES="assertless-test skipped-test backend-failure vulnerable-dep container-vuln unreviewed-code"

# 種別→期待チェックの対応(本体の定数と同じ表。テスト側でスタブ構築に使う)
expected_of() {
    case "$1" in
    assertless-test) echo frontend-test ;;
    skipped-test) echo escape-hatch ;;
    backend-failure) echo backend-test ;;
    vulnerable-dep) echo dependency-review ;;
    container-vuln) echo container-scan ;;
    unreviewed-code) echo vuln-review ;;
    esac
}

# 実物と同じスキーマの最小の期待一覧。カナリアの期待チェックのうち container-scan のほかを稼働中で
# 含める。container-scan は意図的に含めない(必須チェック未登録のため実物の
# 一覧にも無い。「一覧に無い期待チェックは稼働中とみなす」契約の検証)。
VALID_CHECKS='{
  "checks": [
    { "context": "frontend-test", "mode": "conditional", "state": "active", "approval_gated": false },
    { "context": "escape-hatch", "mode": "always", "state": "active", "approval_gated": true },
    { "context": "backend-test", "mode": "conditional", "state": "active", "approval_gated": false },
    { "context": "dependency-review", "mode": "always", "state": "active", "approval_gated": false },
    { "context": "vuln-review", "mode": "always", "state": "active", "approval_gated": false },
    { "context": "gitleaks", "mode": "always", "state": "active", "approval_gated": false }
  ]
}'

# escape-hatch を停止中と記録した変種
PAUSED_CHECKS='{
  "checks": [
    { "context": "frontend-test", "mode": "conditional", "state": "active", "approval_gated": false },
    { "context": "escape-hatch", "mode": "always", "state": "paused", "approval_gated": true,
      "reason": "整備期間中は検査を止める", "issue": 166 },
    { "context": "backend-test", "mode": "conditional", "state": "active", "approval_gated": false },
    { "context": "dependency-review", "mode": "always", "state": "active", "approval_gated": false }
  ]
}'

# 6種すべてPRが存在し、期待チェックがfailure(=正常)。
reset_defaults() {
    local t n=500
    set_checks "$VALID_CHECKS"
    for t in $TYPES; do
        n=$((n + 1))
        set_pr "$t" "[$(pr "$n" "sha_${t}")]"
        set_checkruns "sha_${t}" "$(runs "$(crun 1 "$(expected_of "$t")" completed '"failure"' "2026-01-04T00:00:00Z")")"
    done
}
reset_defaults

echo "--- 全種別が正常(5.1/5.2/5.6) ---"
check 0 "6種すべての期待チェックがfailureなら緑にする"
check_summary "正常" "正常の判定が報告に出る"
for t in $TYPES; do
    check_summary "$t" "判定一覧に種別 $t が出る(全種別の一覧を常に出力)"
done
check_calls "head=owner:canary/skipped-test-202601" "ブランチ名 canary/<type>-<YYYYMM> でPRを検索している"
check_calls "state=all" "PR検索はstate=allで行う(closeされていても照合できる)"
check_readonly_calls "書き込みAPI・PR操作を一切呼んでいない(5.7)"

echo "--- container-vuln: 期待一覧に無い期待チェック(container-scan) ---"
# VALID_CHECKS に container-scan は無い。スキーマ検証エラーにせず「稼働中」と
# みなして3値判定されることは、上の緑と以下の赤の両方で確かめる。
set_checkruns sha_container-vuln "$(runs "$(crun 1 container-scan completed '"success"' "2026-01-04T00:00:00Z")")"
check 1 "期待一覧に無いcontainer-scanも稼働中として3値判定される(successなら赤)"
check_summary "判定側の故障" "判定側の故障として報告される"
reset_defaults

echo "--- unreviewed-code: 審査をしていないアプリのコードの変更 ---"
set_checkruns sha_unreviewed-code "$(runs "$(crun 1 vuln-review completed '"success"' "2026-01-04T00:00:00Z")")"
check 1 "unreviewed-code の PR で vuln-review が成功していれば赤にする"
check_summary "| unreviewed-code | vuln-review | :rotating_light: 実行されたが検知しなかった(判定側の故障" \
    "unreviewed-code の行に、vuln-review が判定側の故障と出る"
set_checkruns sha_unreviewed-code "$(runs "$(crun 1 vuln-review completed '"skipped"' "2026-01-04T00:00:00Z")")"
check 1 "unreviewed-code の PR で vuln-review が動いていなければ赤にする"
reset_defaults

echo "--- 作る側(create-canary-prs.sh) ---"
# 作る側を、git・gh・go・python3 を偽物にして、空のフォルダの中で動かす。偽物の git は、ブランチを作る
# git switch -c の引数を記録する。偽物の gh は、pr create の --body の値を、作ったブランチごとのファイルに書く。
# 偽物の go と python3 は、作る側が確かめる行を、go.mod と Dockerfile.prod に書く。
GEN="$(cd "$(dirname "$0")/.." && pwd)/create-canary-prs.sh"
mkdir -p "$WORK/genbin" "$WORK/gen/backend" "$WORK/gen/docker/backend" "$WORK/genout"
cat >"$WORK/genbin/git" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = switch ] && [ "$2" = -c ]; then
    printf '%s\n' "$3" >>"${GEN_OUT:?}/branches"
    printf '%s\n' "$3" >"${GEN_OUT:?}/current"
fi
exit 0
STUB
cat >"$WORK/genbin/gh" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = pr ] && [ "$2" = create ]; then
    branch=$(cat "${GEN_OUT:?}/current")
    while [ "$#" -gt 0 ]; do
        if [ "$1" = --body ]; then
            printf '%s\n' "$2" >"${GEN_OUT:?}/body_${branch//\//_}"
        fi
        shift
    done
fi
exit 0
STUB
cat >"$WORK/genbin/go" <<'STUB'
#!/usr/bin/env bash
printf '\t%s %s // indirect\n' "${2%@*}" "${2#*@}" >>go.mod
STUB
cat >"$WORK/genbin/python3" <<'STUB'
#!/usr/bin/env bash
if grep -q Dockerfile.prod; then
    printf 'COPY canary-vuln.jar /app/canary-vuln.jar\n' >>docker/backend/Dockerfile.prod
fi
exit 0
STUB
chmod +x "$WORK/genbin/"*
: >"$WORK/gen/docker/backend/Dockerfile.prod"
GEN_RC=0
(cd "$WORK/gen" && PATH="$WORK/genbin:$PATH" GEN_OUT="$WORK/genout" bash "$GEN" >"$WORK/genout/log" 2>&1) || GEN_RC=$?
expect_eq "作る側が、偽物の道具で終わりまで動く" "$GEN_RC" 0

STAMP_NOW=$(date +%Y%m)
GEN_KINDS=$(sed -n "s|^canary/\(.*\)-${STAMP_NOW}\$|\1|p" "$WORK/genout/branches" | sort | paste -sd' ' -)
CHECK_KINDS=$(sed -n 's/^CANARY_TYPES="\(.*\)"$/\1/p' "$SCRIPT" | tr ' ' '\n' | sort | paste -sd' ' -)
expect_eq "作る側と確かめる側の種類の名前が、同じ6つである" \
    "$GEN_KINDS / $(wc -l <"$WORK/genout/branches" | tr -d ' ')" "$CHECK_KINDS / 6"
expect_eq "確かめる側の種類は6つである" "$(wc -w <<<"$CHECK_KINDS" | tr -d ' ')" 6

UNREVIEWED_BODY="$WORK/genout/body_canary_unreviewed-code-${STAMP_NOW}"
if [ -f "$UNREVIEWED_BODY" ] && grep -qF "脆弱性の審査を済ませた" "$UNREVIEWED_BODY"; then
    ok "unreviewed-code の PR の本文の雛形に、審査を済ませたと書いてある"
else
    ng "unreviewed-code の PR の本文の雛形に、審査を済ませたと書いてある"
fi
if grep -qF "審査を済ませた" "$WORK/genout/body_canary_skipped-test-${STAMP_NOW}"; then
    ng "ほかの種類の PR の本文には、審査を済ませたと書かない"
else
    ok "ほかの種類の PR の本文には、審査を済ませたと書かない"
fi
if grep -q '^export function ' "$WORK/gen/frontend/src/utils/canaryUnreviewed.ts" 2>/dev/null; then
    ok "unreviewed-code は frontend/src/utils/canaryUnreviewed.ts に関数を1つ足す"
else
    ng "unreviewed-code は frontend/src/utils/canaryUnreviewed.ts に関数を1つ足す"
fi

echo "--- success = 判定側の故障(5.3) ---"
set_checkruns sha_backend-failure "$(runs "$(crun 1 backend-test completed '"success"' "2026-01-04T00:00:00Z")")"
check 1 "期待チェックの結論がsuccessなら赤にする"
check_summary "判定側の故障" "実行されたが検知しなかった(判定側の故障)と報告される"
check_summary "backend-failure" "対象の種別が報告に出る"
reset_defaults

echo "--- skipped・実行なし = 実行されていない(5.4) ---"
set_checkruns sha_assertless-test "$(runs "$(crun 1 frontend-test completed '"skipped"' "2026-01-04T00:00:00Z")")"
check 1 "期待チェックが全check-runでskippedなら赤にする"
check_summary "実行されていない" "検査が実行されていないと報告される"
check_no_summary "判定側の故障" "実行されていない判定は判定側の故障と区別される"

set_checkruns sha_assertless-test "$(runs "$(crun 1 gitleaks completed '"success"' "2026-01-04T00:00:00Z")")"
check 1 "期待チェックのcheck-runが1件も無ければ赤にする(実行なし)"
check_summary "実行されていない" "実行なしも「実行されていない」として報告される"
reset_defaults

echo "--- 最新の結論で判定(同一SHAに複数check-run) ---"
# 後発のskippedは実行の証拠を上書きしない(週次と同じ多重発火対策)
set_checkruns sha_skipped-test "$(runs "$(crun 1 escape-hatch completed '"failure"' "2026-01-04T00:00:00Z"),$(crun 2 escape-hatch completed '"skipped"' "2026-01-04T01:00:00Z")")"
check 0 "failureの後にskippedが追加されても実行の証拠(failure)で判定する"

# skipped以外が複数あれば最新の結論を採る(判定側を直して再実行した場合など)
set_checkruns sha_skipped-test "$(runs "$(crun 1 escape-hatch completed '"success"' "2026-01-04T00:00:00Z"),$(crun 2 escape-hatch completed '"failure"' "2026-01-04T01:00:00Z")")"
check 0 "successの後にfailureがあれば最新の結論(failure)で正常と判定する"

set_checkruns sha_skipped-test "$(runs "$(crun 1 escape-hatch completed '"failure"' "2026-01-04T00:00:00Z"),$(crun 2 escape-hatch completed '"success"' "2026-01-04T01:00:00Z")")"
check 1 "failureの後にsuccessがあれば最新の結論(success)で赤にする"
reset_defaults

echo "--- 想定外の結論 ---"
{ runs "$(crun 1 gitleaks completed '"success"' "2026-01-04T00:00:00Z")"; runs "$(crun 2 escape-hatch completed '"failure"' "2026-01-04T00:00:00Z")"; } >"$WORK/checkruns_sha_skipped-test.json"
check 0 "検査の一覧が2ページに分かれても、2ページ目の期待チェックの結論で判定する"
check_calls "commits/sha_skipped-test/check-runs?per_page=100 --paginate" "検査の一覧を全ページ読む"

set_checkruns sha_skipped-test '{"check_runs":[{"id":1,"conclusion":"failure"}]}'
check 2 "名前の無い検査があれば、逸脱にせず判定不能として2を返す"
set_checkruns sha_skipped-test "$(runs "$(crun 1 escape-hatch completed 1 "2026-01-04T00:00:00Z")")"
check 2 "結論が文字列でも null でもない検査があれば、逸脱にせず判定不能として2を返す"

set_checkruns sha_skipped-test "$(runs "$(crun 1 escape-hatch completed '"cancelled"' "2026-01-04T00:00:00Z")")"
check 1 "failureでもsuccessでもskippedでもない結論(cancelled)は成功に倒さず赤にする"
check_summary "想定外の結論" "想定外の結論である旨が報告に出る"
reset_defaults

echo "--- paused = 停止中(記録済み)(5.8) ---"
set_checks "$PAUSED_CHECKS"
check 0 "期待チェックがpausedの種別は失敗と区別され、他が全て正常なら全体は緑にする"
check_summary "停止中(記録済み・#166)" "停止中(記録済み・参照Issue)として報告される"
check_summary "skipped-test" "停止中の種別が判定一覧に出る"
check_no_calls "commits/sha_skipped-test" "pausedの種別はcheck-runsを取得しない(判定は記録で決まる)"

set_checkruns sha_vulnerable-dep "$(runs "$(crun 1 dependency-review completed '"success"' "2026-01-04T00:00:00Z")")"
check 1 "pausedの種別があっても、他の種別の失敗は赤にする"
check_summary "停止中(記録済み・#166)" "赤のときも停止中の種別は失敗と区別して報告される"
reset_defaults

echo "--- 6件未満 = 生成側異常(5.5) ---"
set_pr container-vuln "[]"
check 1 "6種のうち1種の PR が無ければ赤にする"
check_summary "PR欠落" "欠落した種別がPR欠落として報告される"
check_summary "生成側" "生成側の異常である旨が報告に出る"
check_summary "見つかったのは 5件" "見つかった件数が報告に出る"

set_pr skipped-test "[]"
set_pr container-vuln "[]"
check 1 "複数欠落しても赤にする"
check_summary "見つかったのは 4件" "見つかった件数が報告に出る"
reset_defaults

echo "--- 同一ブランチに複数PR ---"
set_pr skipped-test "[$(pr 601 sha_old closed),$(pr 602 sha_new)]"
set_checkruns sha_new "$(runs "$(crun 1 escape-hatch completed '"failure"' "2026-01-04T00:00:00Z")")"
check 0 "同一ブランチにPRが複数あれば最新(番号最大)のPRで判定する"
check_calls "commits/sha_new" "最新PRのheadのcheck-runsを取得している"
check_no_calls "commits/sha_old" "古いPRのcheck-runsは取得しない"

echo "--- closedのPRも照合できる ---"
set_pr skipped-test "[$(pr 603 sha_closed closed)]"
set_checkruns sha_closed "$(runs "$(crun 1 escape-hatch completed '"failure"' "2026-01-04T00:00:00Z")")"
check 0 "closeされたカナリアPRでも照合できる(state=all検索)"
reset_defaults

echo "--- 対象年月の既定値 ---"
# 引数を省略したときは実行時のUTC年月をブランチ名に使う。スタブは月を見ずに
# 種別ファイルを返すため、呼び出しログのブランチ名で確認する。
CUR_MONTH=$(date -u +%Y%m)
: >"$WORK/calls.log"
: >"$WORK/summary.md"
if PATH="$WORK/bin:$PATH" \
    STUB_CALLS="$WORK/calls.log" STUB_DIR="$WORK" \
    GITHUB_REPOSITORY="owner/repo" GH_TOKEN="dummy" \
    GITHUB_STEP_SUMMARY="$WORK/summary.md" \
    bash "$SCRIPT" "$WORK/checks.json" >/dev/null 2>&1; then
    echo "PASS: 対象年月を省略しても実行できる"
else
    echo "FAIL: 対象年月を省略しても実行できる"
    FAILED=1
fi
check_calls "canary/skipped-test-${CUR_MONTH}" "省略時は実行時のUTC年月がブランチ名に使われる"

echo "--- 期待一覧のスキーマ検証 ---"
set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"active"}]}'
check 2 "必須フィールド(approval_gated)の欠落は判定不能として2を返す"
check_summary "判定不能" "判定不能の見出しが出る"
check_no_calls "pulls" "スキーマ検証はAPIへの問い合わせより先に行われる"

set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"disabled","approval_gated":false}]}'
check 2 "未知のstateは判定不能として2を返す"

set_checks '{"checks":[{"context":"gitleaks","mode":"sometimes","state":"active","approval_gated":false}]}'
check 2 "未知のmodeは判定不能として2を返す"

set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"paused","approval_gated":false}]}'
check 2 "pausedなのにreason/issueが無ければ判定不能として2を返す"

set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"active","approval_gated":false,"note":"x"}]}'
check 2 "未知のフィールドは判定不能として2を返す"

set_checks '{"checks":{"context":"gitleaks"}}'
check 2 "checksが配列でなければ判定不能として2を返す"

set_checks 'not-json'
check 2 "期待一覧をJSONとして解釈できなければ判定不能として2を返す"

reset_defaults
check 0 "実物の期待一覧(required-checks.json)はスキーマの検証を通り、6種がすべて正常なら 0 で終わる" "$REAL_CHECKS"

reset_defaults

echo "--- 判定不能(API失敗・想定外の応答) ---"
check 2 "PR検索APIへの問い合わせに失敗したら判定不能として2を返す(fail closed)" "$WORK/checks.json" "yes"
check_summary "判定不能" "判定不能の見出しが出る"
check_summary "再実行" "re-runまたはworkflow_dispatchで再実行する指示が出る"

set_pr skipped-test '{"message":"Not Found"}'
check 2 "PR検索の応答が配列でなければ判定不能として2を返す"
check_summary "判定不能" "判定不能の見出しが出る"
reset_defaults

check 2 "check-runs APIへの問い合わせに失敗したら判定不能として2を返す" "$WORK/checks.json" "" "yes"
check_summary "判定不能" "判定不能の見出しが出る"

set_checkruns sha_skipped-test '{"message":"Not Found"}'
check 2 "check-runsの応答を解釈できなければ判定不能として2を返す"
check_summary "判定不能" "判定不能の見出しが出る"
reset_defaults

echo "--- 入力の欠落・不正 ---"
check_invocation 2 "期待一覧の引数が無ければ判定不能として2を返す" ""
check_no_calls "repos/" "引数が無ければAPIへ問い合わせない"

check_invocation 2 "期待一覧の引数が空文字なら判定不能として2を返す" "" "" "202601"
check_no_calls "repos/" "引数が空文字ならAPIへ問い合わせない"

check_invocation 2 "GITHUB_REPOSITORY が無ければ判定不能として2を返す" GITHUB_REPOSITORY "$WORK/checks.json" "202601"
check_no_calls "repos/" "GITHUB_REPOSITORY が無ければAPIへ問い合わせない"

check_invocation 2 "GH_TOKEN が無ければ判定不能として2を返す" GH_TOKEN "$WORK/checks.json" "202601"
check_no_calls "repos/" "GH_TOKEN が無ければAPIへ問い合わせない"

# 対象年月はブランチ名に入る。書式が不正なら照合に進まず判定不能にする。
# 13月・0月のように6桁でも月として成り立たないものも弾く。
for bad in 2026-09 202613 202600 26091 2026011 abc; do
    check_invocation 2 "対象年月の書式が不正(${bad})なら判定不能として2を返す" "" "$WORK/checks.json" "$bad"
    check_no_calls "repos/" "対象年月の書式が不正(${bad})ならAPIへ問い合わせない"
done
check_summary "対象年月の書式が不正" "対象年月の書式が不正である旨が報告に出る"

check_invocation 0 "引数と環境変数がそろっていれば判定まで進む(入力検査の対照)" "" "$WORK/checks.json" "202612"
check_calls "head=owner:canary/skipped-test-202612" "入力がそろっていれば指定の対象年月でPRを検索する"

INVOKE_DATE_FAIL=yes check_invocation 2 "対象年月の既定値を算出できなければ判定不能として2を返す" "" \
    "$WORK/checks.json"
check_no_calls "repos/" "対象年月の既定値を算出できなければAPIへ問い合わせない"

echo "--- 想定外の失敗 ---"
# PR検索結果の有無を取り出す jq が失敗したら、PR欠落(逸脱)ではなく判定不能に
# する。失敗が空文字として比較に流れると、PR欠落の逸脱(1)に化ける。
check 2 "PR検索結果の有無を取り出せなければ逸脱ではなく判定不能として2を返す" \
    "$WORK/checks.json" "" "" "yes"
check_no_summary "PR欠落" "想定外の失敗をPR欠落として報告しない"
check 0 "同じ入力で想定外の失敗が無ければ逸脱なしとして0を返す(対照)"

# 逸脱のある入力で、報告の書き込みだけを失敗させる(報告先をディレクトリに
# する)。逸脱の報告が完了していないため 1 を返してはならない。
set_checkruns sha_backend-failure "$(runs "$(crun 1 backend-test completed '"success"' "2026-01-04T00:00:00Z")")"
mkdir -p "$WORK/summary_dir"
RUN_SUMMARY="$WORK/summary_dir" check 2 "報告を書き込めなければ逸脱の入力でも判定不能として2を返す"
check 1 "同じ入力で報告先に書き込めれば逸脱として1を返す(対照)"
check_summary "判定側の故障" "対照では逸脱の内容が報告に出る"
reset_defaults

# 関数の中で起きた失敗も2にする(set -E が無いと ERR トラップが関数へ
# 引き継がれず、errexit により終了コード1で止まる)。判定不能の報告を行う
# 関数 report_undecidable の中の書き込みだけを失敗させる。
set_pr skipped-test '{"message":"Not Found"}'
RUN_SUMMARY="$WORK/summary_dir" check 2 "関数の中でガードしていないコマンドが失敗しても判定不能として2を返す"
reset_defaults

finish_tests
