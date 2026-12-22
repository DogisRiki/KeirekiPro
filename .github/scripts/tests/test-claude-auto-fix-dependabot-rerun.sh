#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix-dependabot-rerun.sh の自動テスト
#
# gh を PATH の先頭に置いた偽物に替える。偽の gh は、API の呼び出しに、フォルダ FX に置いた検査の記録と
# 実行とジョブと PR のファイルを返し、呼ばれた引数を FAKE_LOG に1行ずつ書く。期待一覧は、本物の
# .github/audit/required-checks.json を使う。
#
# 場合の名前を KP_TEST_CASE に入れると、その場合だけを流す(例: KP_TEST_CASE=once_ready)。
# 名前は args wait_running wait_workflow once_ready gated with_gated missing unreadable rerun_failed gated_job
# timed_out needs_failed two_calls_needs two_jobs refused head_moved new_head forbidden。
# forbidden は、すべての場合の呼び出しの記録を読むので、forbidden を選ぶとすべての場合を流す。
# 偽の git も PATH の先頭に置き、呼ばれた引数を FAKE_LOG に書く。
# =====================================================================
set -uo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$HERE/claude-auto-fix-dependabot-rerun.sh"
REQ="$HERE/../audit/required-checks.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

# forbidden の場合は、すべての場合の記録を読むので、forbidden を選んだときはすべての場合を流す
want() {
    if [ -z "$CASE" ] || [ "$CASE" = "$1" ] || [ "$CASE" = forbidden ]; then RAN=$((RAN + 1)); return 0; fi
    return 1
}

FX="$WORK/fx"
BIN="$WORK/bin"
mkdir -p "$FX" "$BIN"
export FX FAKE_LOG="$WORK/gh.log"
ALL_LOG="$WORK/gh-all.log"
: >"$ALL_LOG"
export GITHUB_REPOSITORY="owner/repo" GH_TOKEN="fake-token"

SHA1=1111111111111111111111111111111111111111
SHA2=2222222222222222222222222222222222222222
SHA3=3333333333333333333333333333333333333333

# --- 偽の gh ----------------------------------------------------------------------------
# api: 呼ばれた先に合う FX のファイルを返す。--slurp があれば、ファイルを1ページの配列で包む。
#   repos/owner/repo/commits/<SHA>/check-runs...   FX/checkruns-<SHA>.json(無ければ失敗する)
#   repos/owner/repo/actions/runs?head_sha=<SHA>... FX/wfruns-<SHA>.json(無ければ実行の無い一覧)
#   repos/owner/repo/actions/runs/<ID>/jobs...      FX/jobs-<ID>.json
#   repos/owner/repo/actions/runs/<ID>              FX/run-<ID>.json(2回目からは、FX/run-<ID>-2.json があればそれ)
#   repos/owner/repo/pulls/<番号>                   FX/pull-<番号>.json
#   書き込み(-X か --method が付いた呼び出し)は、FAIL_WRITE が空なら成功する
# 呼ばれた先が FAIL_EP の文字列を含めば、標準エラーに HTTP 502 の文を出して失敗する
cat >"$BIN/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_LOG"
[ "$1" = api ] || exit 1
slurp=0 write=0 ep=""
for a in "$@"; do
    case "$a" in
    --slurp) slurp=1 ;;
    -X | --method) write=1 ;;
    repos/*) ep="$a" ;;
    esac
done
if [ -n "${FAIL_EP:-}" ] && [[ "$ep" == *"$FAIL_EP"* ]]; then
    echo "gh: Server Error (HTTP 502)" >&2
    exit 1
fi
if [ "$write" -eq 1 ]; then
    [ -z "${FAIL_WRITE:-}" ] || { echo "gh: $FAIL_WRITE" >&2; exit 1; }
    exit 0
fi
path="${ep%%\?*}"
case "$path" in
repos/owner/repo/commits/*/check-runs) f="checkruns-$(basename "$(dirname "$path")").json" ;;
repos/owner/repo/actions/runs)
    sha="${ep#*head_sha=}"
    f="wfruns-${sha%%&*}.json"
    [ -f "$FX/$f" ] || printf '{"workflow_runs":[]}' >"$FX/$f"
    ;;
repos/owner/repo/actions/runs/*/jobs) f="jobs-$(basename "$(dirname "$path")").json" ;;
repos/owner/repo/actions/runs/*)
    # 2回目からは、FX/run-<ID>-2.json があればそれを返す(動かし直しの API が失敗したあとの読み直し)
    id=$(basename "$path")
    f="run-${id}.json"
    if [ -f "$FX/.read-run-${id}" ] && [ -f "$FX/run-${id}-2.json" ]; then f="run-${id}-2.json"; fi
    : >"$FX/.read-run-${id}"
    ;;
repos/owner/repo/pulls/*) f="pull-$(basename "$path").json" ;;
*) exit 1 ;;
esac
[ -f "$FX/$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
if [ "$slurp" -eq 1 ]; then jq -c '[.]' "$FX/$f"; else cat "$FX/$f"; fi
EOF
chmod +x "$BIN/gh"
# 偽の git: 呼ばれた引数を、git を頭に付けて FAKE_LOG に書き、失敗する(forbidden の場合が push を見つける)
cat >"$BIN/git" <<'EOF'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >>"$FAKE_LOG"
exit 1
EOF
chmod +x "$BIN/git"
export PATH="$BIN:$PATH"

# --- 補助の関数 -------------------------------------------------------------------------
# 場合ごとに、偽の GitHub を空にする
# 前の場合の偽の gh の呼び出しの記録は、ALL_LOG に足してから消す(forbidden の場合が、すべての場合の記録を読む)
reset() {
    [ ! -f "$FAKE_LOG" ] || cat "$FAKE_LOG" >>"$ALL_LOG"
    rm -f "$FX"/*.json "$FX"/.read-run-* "$FAKE_LOG" "$WORK/stuck.json"
    unset FAIL_EP FAIL_WRITE
}
# 2回目の呼び出しの前に、偽の gh の呼び出しの記録と実行の読み直しの目印を、前の呼び出しの分だけ空にする
next_call() {
    [ ! -f "$FAKE_LOG" ] || cat "$FAKE_LOG" >>"$ALL_LOG"
    rm -f "$FX"/.read-run-* "$FAKE_LOG"
}
# PR の head のコミットを置く: pull <番号> <SHA>
pull() { jq -nc --argjson n "$1" --arg sha "$2" '{number: $n, head: {sha: $sha}}' >"$FX/pull-$1.json"; }
# 実行を置く: run <実行の ID> <head の SHA> <status> <run_attempt> [2回目からの status] [2回目からの run_attempt]
run() {
    jq -nc --argjson id "$1" --arg sha "$2" --arg st "$3" --argjson a "$4" \
        '{id: $id, head_sha: $sha, status: $st, run_attempt: $a}' >"$FX/run-$1.json"
    if [ $# -ge 6 ]; then
        jq -nc --argjson id "$1" --arg sha "$2" --arg st "$5" --argjson a "$6" \
            '{id: $id, head_sha: $sha, status: $st, run_attempt: $a}' >"$FX/run-$1-2.json"
    fi
}
# 実行の最新の回のジョブを置く: job <実行の ID> <ジョブの ID> <名前> <conclusion>
job() {
    local f="$FX/jobs-$1.json"
    [ -f "$f" ] || printf '{"total_count":0,"jobs":[]}' >"$f"
    jq -c --argjson id "$2" --arg name "$3" --arg c "$4" \
        '.jobs += [{id: $id, name: $name, status: "completed", conclusion: $c}] | .total_count = (.jobs | length)' "$f" >"$f.tmp" &&
        mv "$f.tmp" "$f"
}
# 実行の最新の回のジョブを空にする: clear_jobs <実行の ID>
clear_jobs() { rm -f "$FX/jobs-$1.json"; }
# 頼んだ書き込みの API の先を、呼んだ順にカンマ区切りで出す(例: actions/runs/100/rerun-failed-jobs)
writes() {
    grep -E -- '(^| )(-X|--method)( |$)' "$FAKE_LOG" 2>/dev/null | grep -oE 'repos/owner/repo/[^ ]+' |
        sed 's#^repos/owner/repo/##' | paste -sd, -
}
# 止まった PR を一覧に足す: stuck <番号> <SHA> <赤の検査の名前...>
stuck() {
    local n="$1" sha="$2"
    shift 2
    [ -f "$WORK/stuck.json" ] || printf '[]' >"$WORK/stuck.json"
    jq -c --argjson n "$n" --arg sha "$sha" '. + [{number: $n, sha: $sha,
        red: [$ARGS.positional[] | {name: ., conclusion: "failure"}]}]' "$WORK/stuck.json" --args "$@" >"$WORK/stuck.tmp" &&
        mv "$WORK/stuck.tmp" "$WORK/stuck.json"
}
# 検査の記録を足す: checkrun <SHA> <名前> <status> <conclusion> <started_at> <id> <実行の ID> <ジョブの ID>
checkrun() {
    local f="$FX/checkruns-$1.json"
    [ -f "$f" ] || printf '{"check_runs":[]}' >"$f"
    jq -c --arg name "$2" --arg st "$3" --arg c "$4" --arg at "$5" --argjson id "$6" --arg run "$7" --arg job "$8" \
        '.check_runs += [{id: $id, name: $name, status: $st, conclusion: (if $c == "" then null else $c end), started_at: $at,
          details_url: "https://github.com/owner/repo/actions/runs/\($run)/job/\($job)"}]' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}
# head のコミットの実行を足す: wfrun <SHA> <ワークフローの名前> <status> <head のリポジトリ>
wfrun() {
    local f="$FX/wfruns-$1.json"
    [ -f "$f" ] || printf '{"workflow_runs":[]}' >"$f"
    jq -c --arg name "$2" --arg st "$3" --arg repo "$4" \
        '.workflow_runs += [{id: 900, name: $name, status: $st, head_repository: {full_name: $repo}}]' "$f" >"$f.tmp" &&
        mv "$f.tmp" "$f"
}
# スクリプトを動かす。引数を渡さなければ、本物の期待一覧と止まった PR の一覧を渡す
run_rerun() {
    [ $# -gt 0 ] || set -- "$REQ" "$WORK/stuck.json"
    bash "$SCRIPT" "$@" >"$WORK/out" 2>"$WORK/err"
    RC=$?
}
# PR の結果の行の欄を出す: field <番号> <jq の欄>
field() { jq -r --argjson n "$1" "select(.number == \$n) | $2" "$WORK/out" 2>/dev/null; }
# PR の notes に文が入っているかを確かめる: has_note <確かめの名前> <番号> <文の一部>
has_note() {
    if jq -e --argjson n "$2" --arg s "$3" 'select(.number == $n) | any(.notes[]; contains($s))' "$WORK/out" >/dev/null 2>&1; then
        ok "$1"
    else
        ng "$1(notes: $(field "$2" '.notes | join(" / ")'))"
    fi
}
# 出力のどの行も、設計の呼び出し方の欄が決めた書式で、止まった PR の一覧と同じ数だけあることを確かめる
check_lines() {
    local want_n bad
    want_n=$(jq 'length' "$WORK/stuck.json")
    bad=$(jq -c 'select((keys == ["action", "notes", "number", "sha"]) and (.number | type) == "number"
        and (.sha | test("^[0-9a-f]{40}$")) and (.action | IN("wait", "rerun", "head-moved", "ready", "error"))
        and (.notes | type) == "array" and all(.notes[]; type == "string") | not)' "$WORK/out" 2>&1)
    if [ -z "$bad" ] && [ "$(grep -c . "$WORK/out")" = "$want_n" ]; then
        ok "出力の行が決まった書式で、PR ごとに1行ある"
    else
        ng "出力の行が決まった書式で、PR ごとに1行ある(出力: $(tr '\n' ' ' <"$WORK/out") 書式の違う行: ${bad})"
    fi
}
# GitHub に書く呼び出しが無いことを確かめる
no_write() {
    if grep -Eq -- '(^| )(-X|--method)( |$)' "$FAKE_LOG" 2>/dev/null; then
        ng "$1(GitHub に書く呼び出しがありました: $(grep -E -- '(^| )(-X|--method)( |$)' "$FAKE_LOG" | head -1))"
    else
        ok "$1"
    fi
}

# --- 場合 -------------------------------------------------------------------------------
# 引数か環境変数が足りなければ2で終わる
if want args; then
    echo "== args"
    reset
    stuck 1 "$SHA1" frontend-test
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T01:00:00Z 2 100 1000
    run_rerun
    expect_eq "引数と環境がそろっていれば0で終わる" "$RC" 0
    check_lines
    next_call
    run_rerun "$REQ"
    expect_eq "引数が1つなら2で終わる" "$RC" 2
    expect_eq "引数が1つなら標準出力に何も出さない" "$(cat "$WORK/out")" ""
    run_rerun "$REQ" "$WORK/stuck.json" extra
    expect_eq "引数が3つなら2で終わる" "$RC" 2
    expect_eq "引数が3つなら標準出力に何も出さない" "$(cat "$WORK/out")" ""
    GH_TOKEN="" run_rerun
    expect_eq "GH_TOKEN が無ければ2で終わる" "$RC" 2
    expect_eq "GH_TOKEN が無ければ標準出力に何も出さない" "$(cat "$WORK/out")" ""
    GITHUB_REPOSITORY="" run_rerun
    expect_eq "GITHUB_REPOSITORY が無ければ2で終わる" "$RC" 2
    expect_eq "GITHUB_REPOSITORY が無ければ標準出力に何も出さない" "$(cat "$WORK/out")" ""
    run_rerun "$WORK/none.json" "$WORK/stuck.json"
    expect_eq "期待一覧を読めなければ2で終わる" "$RC" 2
    expect_eq "期待一覧を読めなければ標準出力に何も出さない" "$(cat "$WORK/out")" ""
    printf '[{"number": 1, "sha": "abc", "red": []}]' >"$WORK/bad-stuck.json"
    run_rerun "$REQ" "$WORK/bad-stuck.json"
    expect_eq "止まった PR の一覧の SHA の形が違えば2で終わる" "$RC" 2
    expect_eq "止まった PR の一覧の SHA の形が違えば標準出力に何も出さない" "$(cat "$WORK/out")" ""
    if [ -s "$FAKE_LOG" ]; then ng "引数か環境の誤りでは GitHub を読まない"; else ok "引数か環境の誤りでは GitHub を読まない"; fi
fi

# 動いている検査の記録があれば wait を返し、動かし直しの API を呼ばない
if want wait_running; then
    echo "== wait_running"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" frontend-test in_progress "" 2026-12-01T00:05:00Z 2 101 1001
    stuck 2 "$SHA2" backend-test
    checkrun "$SHA2" backend-test completed failure 2026-12-01T00:00:00Z 3 200 2000
    checkrun "$SHA2" backend-test completed failure 2026-12-01T01:00:00Z 4 200 2000
    checkrun "$SHA2" some-unlisted-check in_progress "" 2026-12-01T01:05:00Z 5 201 2001
    run_rerun
    expect_eq "期待一覧に載る検査が動いていれば wait を返す" "$(field 1 .action)" wait
    has_note "動いている検査の名前を notes に書く" 1 "動いている検査: frontend-test"
    expect_eq "期待一覧に載らない検査だけが動いていても待たない" "$(field 2 .action)" ready
    expect_eq "どの PR も読めれば0で終わる" "$RC" 0
    no_write "動いている検査を待つときは、動かし直しの API を呼ばない"
    check_lines
fi

# 検査の記録が無い終わっていない実行があれば wait を返す
if want wait_workflow; then
    echo "== wait_workflow"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" backend-test completed failure 2026-12-01T01:00:00Z 2 100 1000
    wfrun "$SHA1" "CI Workflow" queued owner/repo
    stuck 2 "$SHA2" backend-test
    checkrun "$SHA2" backend-test completed failure 2026-12-01T00:00:00Z 3 200 2000
    checkrun "$SHA2" backend-test completed failure 2026-12-01T01:00:00Z 4 200 2000
    wfrun "$SHA2" "Some Other Workflow" queued owner/repo
    wfrun "$SHA2" "CI Workflow" queued someone/fork
    wfrun "$SHA2" "CodeQL" completed owner/repo
    run_rerun
    expect_eq "CAF_CHECK_WORKFLOWS に載るこのリポジトリの実行が終わっていなければ wait を返す" "$(field 1 .action)" wait
    has_note "終わっていない実行の名前を notes に書く" 1 "終わっていない実行: CI Workflow"
    expect_eq "名前が載らない実行とほかのリポジトリの実行は待たない" "$(field 2 .action)" ready
    if grep -Fq "actions/runs?head_sha=${SHA1}" "$FAKE_LOG"; then ok "head のコミットの実行を読む"; else ng "head のコミットの実行を読む"; fi
    no_write "終わっていない実行を待つときは、動かし直しの API を呼ばない"
    check_lines
fi

# 同じ実行の同じ名前の検査の記録が2つの開始時刻を持てば ready を返す
if want once_ready; then
    echo "== once_ready"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" backend-test completed failure 2026-12-01T01:00:00Z 2 100 1003
    stuck 2 "$SHA2" frontend-test
    checkrun "$SHA2" frontend-test completed failure 2026-11-30T00:00:00Z 5 190 1900
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T00:00:00Z 6 200 2001
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T01:00:00Z 7 200 2002
    # 古い実行の記録は、最新の実行の開始時刻の数に入れない。最新の実行の記録が同じ開始時刻で2つあっても、
    # 開始時刻は1つと数える
    stuck 3 "$SHA3" frontend-test
    checkrun "$SHA3" frontend-test completed failure 2026-11-30T00:00:00Z 8 290 2900
    checkrun "$SHA3" frontend-test completed failure 2026-12-01T00:00:00Z 9 300 3001
    checkrun "$SHA3" frontend-test completed failure 2026-12-01T00:00:00Z 10 300 3001
    pull 3 "$SHA3"
    run 300 "$SHA3" completed 1
    job 300 3001 frontend-test failure
    run_rerun
    expect_eq "同じ実行の検査の記録が2つの開始時刻を持てば ready を返す" "$(field 1 .action)" ready
    has_note "一度動かし直された検査を notes に書く" 1 "backend-test は一度動かし直されたので、動かし直さない"
    expect_eq "古い実行にも記録があり、最新の実行に2つの開始時刻があれば ready を返す" "$(field 2 .action)" ready
    if [ "$(field 3 .action)" != ready ] && [ -n "$(field 3 .action)" ]; then
        ok "最新の実行に開始時刻が1つしかない検査があれば ready を返さない"
    else
        ng "最新の実行に開始時刻が1つしかない検査があれば ready を返さない(実際: [$(field 3 .action)])"
    fi
    if jq -e --argjson n 3 'select(.number == $n) | any(.notes[]; contains("一度動かし直された"))' "$WORK/out" >/dev/null 2>&1; then
        ng "最新の実行に開始時刻が1つしかない検査を、一度動かし直されたと数えない"
    else
        ok "最新の実行に開始時刻が1つしかない検査を、一度動かし直されたと数えない"
    fi
    expect_eq "どの PR も読めれば0で終わる" "$RC" 0
    expect_eq "一度動かし直された検査は動かし直さず、開始時刻が1つの検査の実行だけを動かし直す" "$(writes)" \
        "actions/runs/300/rerun-failed-jobs"
    check_lines
fi

# 承認を待つ検査と dependency-cooldown を動かし直す検査に入れない
if want gated; then
    echo "== gated"
    reset
    stuck 1 "$SHA1" escape-hatch dependency-cooldown dependency-review
    checkrun "$SHA1" escape-hatch completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" dependency-cooldown completed failure 2026-12-01T00:00:00Z 2 101 1010
    checkrun "$SHA1" dependency-review completed failure 2026-12-01T00:00:00Z 3 102 1020
    checkrun "$SHA1" dependency-review completed failure 2026-12-01T01:00:00Z 4 102 1020
    run_rerun
    expect_eq "承認を待つ検査だけが残れば ready を返す" "$(field 1 .action)" ready
    has_note "承認を待つ検査を notes に書く" 1 "escape-hatch は承認を待つ検査なので、動かし直さない"
    has_note "dependency-cooldown を承認を待つ検査として notes に書く" 1 "dependency-cooldown は承認を待つ検査なので、動かし直さない"
    has_note "dependency-review は動かし直す検査に入れる" 1 "dependency-review は一度動かし直されたので、動かし直さない"
    no_write "承認を待つ検査は、動かし直しの API を呼ばない"
    check_lines
fi

# CAF_RERUN_WITH_GATED の検査を動かし直さず notes に理由を書く
if want with_gated; then
    echo "== with_gated"
    reset
    stuck 1 "$SHA1" dependency-graph-submit dependency-graph-generate
    checkrun "$SHA1" dependency-graph-submit completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" dependency-graph-generate completed failure 2026-12-01T00:00:00Z 2 100 1001
    run_rerun
    expect_eq "CAF_RERUN_WITH_GATED の検査だけが残れば ready を返す" "$(field 1 .action)" ready
    has_note "dependency-graph-submit を動かし直さない理由を書く" 1 \
        "dependency-graph-submit は、承認を待つ検査を一緒に動かし直さないと動かし直せないので、動かし直さない"
    has_note "dependency-graph-generate を動かし直さない理由を書く" 1 \
        "dependency-graph-generate は、承認を待つ検査を一緒に動かし直さないと動かし直せないので、動かし直さない"
    no_write "CAF_RERUN_WITH_GATED の検査は、動かし直しの API を呼ばない"
    check_lines
fi

# 検査の記録が無い赤の検査と、検査の記録から実行を読めない赤の検査は、動かし直さず notes に理由を書く
if want missing; then
    echo "== missing"
    reset
    stuck 1 "$SHA1" backend-test frontend-test
    checkrun "$SHA1" some-unlisted-check completed success 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 2 101 1010
    jq -c '.check_runs |= map(if .name == "frontend-test" then .details_url = "https://example.test/not-a-run" else . end)' \
        "$FX/checkruns-${SHA1}.json" >"$FX/cr.tmp" && mv "$FX/cr.tmp" "$FX/checkruns-${SHA1}.json"
    run_rerun
    expect_eq "動かし直せる検査が残らなければ ready を返す" "$(field 1 .action)" ready
    has_note "検査の記録が無い検査の理由を書く" 1 "backend-test は検査の記録から実行を読めないので、動かし直さない"
    has_note "実行を読めない検査の理由を書く" 1 "frontend-test は検査の記録から実行を読めないので、動かし直さない"
    no_write "検査の記録から実行を読めない検査は、動かし直しの API を呼ばない"
    check_lines
fi

# 検査の記録を読めない PR を error にし、ほかの PR の判定を続けて1で終わる
if want unreadable; then
    echo "== unreadable"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    stuck 2 "$SHA2" backend-test
    checkrun "$SHA2" backend-test completed failure 2026-12-01T00:00:00Z 3 200 2000
    checkrun "$SHA2" backend-test completed failure 2026-12-01T01:00:00Z 4 200 2000
    export FAIL_EP="commits/${SHA1}/check-runs"
    run_rerun
    expect_eq "検査の記録を読めない PR は error にする" "$(field 1 .action)" error
    has_note "gh のエラーの文を notes に書く" 1 "HTTP 502"
    expect_eq "読めない PR のあとの PR の判定を続ける" "$(field 2 .action)" ready
    expect_eq "error の PR があれば1で終わる" "$RC" 1
    check_lines
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1000
    export FAIL_EP="actions/runs?head_sha=${SHA1}"
    run_rerun
    expect_eq "実行を読めない PR は error にする" "$(field 1 .action)" error
    expect_eq "実行を読めない PR があれば1で終わる" "$RC" 1
    check_lines
fi

# 開始時刻が1つの赤の検査だけの実行では rerun-failed-jobs を呼んで rerun を返す
if want rerun_failed; then
    echo "== rerun_failed"
    reset
    stuck 1 "$SHA1" frontend-test
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 1 100 1001
    checkrun "$SHA1" backend-test completed success 2026-12-01T00:00:00Z 2 100 1002
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1001 frontend-test failure
    job 100 1002 backend-test success
    job 100 1003 docker-smoke skipped
    run_rerun
    expect_eq "開始時刻が1つの赤の検査だけの実行では rerun を返す" "$(field 1 .action)" rerun
    expect_eq "rerun-failed-jobs を1回だけ呼ぶ" "$(writes)" "actions/runs/100/rerun-failed-jobs"
    has_note "動かし直した検査の名前を notes に書く" 1 "frontend-test を動かし直すよう頼んだ"
    if grep -Fq "pulls/1" "$FAKE_LOG"; then ok "頼む直前に PR の head のコミットを読み直す"; else ng "頼む直前に PR の head のコミットを読み直す"; fi
    expect_eq "どの PR も読めれば0で終わる" "$RC" 0
    check_lines
fi

# 承認を待つ検査が赤の実行では、ジョブ1つを最新の回のジョブの ID で動かし直す
if want gated_job; then
    echo "== gated_job"
    reset
    stuck 1 "$SHA1" escape-hatch gitleaks
    checkrun "$SHA1" escape-hatch completed failure 2026-12-01T00:00:00Z 1 100 1000
    checkrun "$SHA1" gitleaks completed failure 2026-12-01T00:00:00Z 2 100 1001
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    # 検査の記録の details_url のジョブの ID(1001)ではなく、最新の回のジョブの一覧の ID(1005)を使う
    job 100 1000 escape-hatch failure
    job 100 1005 gitleaks failure
    run_rerun
    expect_eq "承認を待つ検査が赤の実行でも rerun を返す" "$(field 1 .action)" rerun
    expect_eq "最新の回のジョブの ID で、ジョブ1つだけの動かし直しを呼ぶ" "$(writes)" "actions/jobs/1005/rerun"
    has_note "承認を待つ検査を notes に書く" 1 "escape-hatch は承認を待つ検査なので、動かし直さない"
    check_lines
fi

# 結論が timed_out のジョブの実行では rerun-failed-jobs を呼ばずにジョブ1つを動かし直す
if want timed_out; then
    echo "== timed_out"
    reset
    stuck 1 "$SHA1" frontend-test
    checkrun "$SHA1" frontend-test completed timed_out 2026-12-01T00:00:00Z 1 100 1001
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1001 frontend-test timed_out
    run_rerun
    expect_eq "結論が timed_out のジョブの実行でも rerun を返す" "$(field 1 .action)" rerun
    expect_eq "rerun-failed-jobs を呼ばずにジョブ1つを ID で動かし直す" "$(writes)" "actions/jobs/1001/rerun"
    check_lines
fi

# backend-go と backend-test の赤と、analyze (go) と codeql-complete の赤では rerun-failed-jobs を呼ぶ
if want needs_failed; then
    echo "== needs_failed"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1003
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1002 backend-go failure
    job 100 1003 backend-test failure
    stuck 2 "$SHA2" codeql-complete
    checkrun "$SHA2" codeql-complete completed failure 2026-12-01T00:00:00Z 2 200 2003
    pull 2 "$SHA2"
    run 200 "$SHA2" completed 1
    job 200 2001 "analyze (go)" failure
    job 200 2002 "analyze (javascript-typescript)" success
    job 200 2003 codeql-complete failure
    run_rerun
    expect_eq "backend-go と backend-test の赤では rerun を返す" "$(field 1 .action)" rerun
    expect_eq "analyze (go) と codeql-complete の赤では rerun を返す" "$(field 2 .action)" rerun
    expect_eq "どちらの実行でも rerun-failed-jobs を呼ぶ" "$(writes)" \
        "actions/runs/100/rerun-failed-jobs,actions/runs/200/rerun-failed-jobs"
    check_lines
fi

# backend-mutation-diff だけが赤のときも backend-test と一緒に動かし直す
if want needs_mutation_failed; then
    echo "== needs_mutation_failed"
    reset
    stuck 1 "$SHA1" backend-test
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 1 100 1003
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1002 backend-go success
    job 100 1004 backend-mutation-diff failure
    job 100 1003 backend-test failure
    run_rerun
    expect_eq "backend-mutation-diff と backend-test の赤では rerun を返す" "$(field 1 .action)" rerun
    expect_eq "rerun-failed-jobs を呼ぶ" "$(writes)" "actions/runs/100/rerun-failed-jobs"
    check_lines
fi

# frontend-test の timed_out と backend-go と backend-test の failure を2回の呼び出しで動かし直す
if want two_calls_needs; then
    echo "== two_calls_needs"
    reset
    stuck 1 "$SHA1" frontend-test backend-test
    checkrun "$SHA1" frontend-test completed timed_out 2026-12-01T00:00:00Z 1 100 1001
    checkrun "$SHA1" backend-test completed failure 2026-12-01T00:00:00Z 2 100 1003
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1001 frontend-test timed_out
    job 100 1002 backend-go failure
    job 100 1003 backend-test failure
    run_rerun
    expect_eq "1回目の呼び出しは rerun を返す" "$(field 1 .action)" rerun
    expect_eq "1回目の呼び出しは frontend-test を ID で動かし直す" "$(writes)" "actions/jobs/1001/rerun"
    # frontend-test がまた赤で終わった
    next_call
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T02:00:00Z 3 100 1011
    run 100 "$SHA1" completed 2
    clear_jobs 100
    job 100 1011 frontend-test failure
    job 100 1002 backend-go failure
    job 100 1003 backend-test failure
    run_rerun
    expect_eq "2回目の呼び出しは rerun を返す" "$(field 1 .action)" rerun
    expect_eq "2回目の呼び出しは backend-test ではなく backend-go を ID で動かし直す" "$(writes)" "actions/jobs/1002/rerun"
    has_note "一度動かし直された frontend-test を notes に書く" 1 "frontend-test は一度動かし直されたので、動かし直さない"
    check_lines
fi

# 赤のジョブ A と B を2回の呼び出しで1つずつ動かし直し、所有者が A を先に動かし直したときも B だけを動かし直す
if want two_jobs; then
    echo "== two_jobs"
    reset
    stuck 1 "$SHA1" frontend-test e2e-smoke
    checkrun "$SHA1" frontend-test completed timed_out 2026-12-01T00:00:00Z 1 100 1001
    checkrun "$SHA1" e2e-smoke completed failure 2026-12-01T00:00:00Z 2 100 1002
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1
    job 100 1001 frontend-test timed_out
    job 100 1002 e2e-smoke failure
    run_rerun
    expect_eq "1回目の呼び出しは A を ID で動かし直す" "$(writes)" "actions/jobs/1001/rerun"
    # A がまた赤で終わった
    next_call
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T02:00:00Z 3 100 1011
    run 100 "$SHA1" completed 2
    clear_jobs 100
    job 100 1011 frontend-test failure
    job 100 1002 e2e-smoke failure
    run_rerun
    expect_eq "2回目の呼び出しは rerun を返す" "$(field 1 .action)" rerun
    expect_eq "2回目の呼び出しは rerun-failed-jobs を呼ばずに B だけを ID で動かし直す" "$(writes)" "actions/jobs/1002/rerun"
    check_lines
    # 所有者が、failure で終わった A だけを先に動かし直し、A がまた赤で終わった
    reset
    stuck 2 "$SHA2" frontend-test e2e-smoke
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T00:00:00Z 4 200 2001
    checkrun "$SHA2" e2e-smoke completed failure 2026-12-01T00:00:00Z 5 200 2002
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T02:00:00Z 6 200 2011
    pull 2 "$SHA2"
    run 200 "$SHA2" completed 2
    job 200 2011 frontend-test failure
    job 200 2002 e2e-smoke failure
    run_rerun
    expect_eq "所有者が A を先に動かし直したときは rerun を返す" "$(field 2 .action)" rerun
    expect_eq "所有者が A を先に動かし直したときも B だけを ID で動かし直す" "$(writes)" "actions/jobs/2002/rerun"
    check_lines
fi

# 動かし直しの API が断られ、実行が終わったままなら notes にエラーの文を書いて ready、実行が動いていれば wait を返す
if want refused; then
    echo "== refused"
    reset
    stuck 1 "$SHA1" frontend-test
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 1 100 1001
    pull 1 "$SHA1"
    run 100 "$SHA1" completed 1 completed 1
    job 100 1001 frontend-test failure
    stuck 2 "$SHA2" frontend-test
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T00:00:00Z 2 200 2001
    pull 2 "$SHA2"
    run 200 "$SHA2" completed 1 in_progress 1
    job 200 2001 frontend-test failure
    stuck 3 "$SHA3" frontend-test
    checkrun "$SHA3" frontend-test completed failure 2026-12-01T00:00:00Z 3 300 3001
    pull 3 "$SHA3"
    run 300 "$SHA3" completed 1 completed 2
    job 300 3001 frontend-test failure
    export FAIL_WRITE="This workflow run cannot be rerun (HTTP 403)"
    run_rerun
    expect_eq "断られて実行が終わったままなら ready を返す" "$(field 1 .action)" ready
    has_note "断られたときは gh のエラーの文を notes に書く" 1 "This workflow run cannot be rerun (HTTP 403)"
    has_note "断られたときは検査の名前を notes に書く" 1 "frontend-test は、GitHub が動かし直しを断ったので、動かし直さない"
    expect_eq "断られて実行が動いていれば wait を返す" "$(field 2 .action)" wait
    has_note "ほかの呼び出しが先に動かし直していることを notes に書く" 2 "ほかの呼び出しが先に動かし直しているので待つ"
    expect_eq "断られて回の数が増えていれば wait を返す" "$(field 3 .action)" wait
    expect_eq "断られても0で終わる" "$RC" 0
    check_lines
fi

# 頼む直前に PR の head が変わっていれば何も呼ばずに head-moved を返し、実行の head_sha が違えばその実行を動かし直さない
if want head_moved; then
    echo "== head_moved"
    reset
    stuck 1 "$SHA1" frontend-test
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 1 100 1001
    pull 1 "$SHA3"
    run 100 "$SHA1" completed 1
    job 100 1001 frontend-test failure
    stuck 2 "$SHA2" frontend-test
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T00:00:00Z 2 200 2001
    pull 2 "$SHA2"
    run 200 "$SHA3" completed 1
    job 200 2001 frontend-test failure
    run_rerun
    expect_eq "PR の head が変わっていれば head-moved を返す" "$(field 1 .action)" head-moved
    has_note "変わった先の head のコミットを notes に書く" 1 "PR の head のコミットが ${SHA3} に変わっていた"
    if grep -Fq "actions/runs/100" "$FAKE_LOG"; then
        ng "PR の head が変わっていれば実行を読まない"
    else
        ok "PR の head が変わっていれば実行を読まない"
    fi
    expect_eq "実行の head_sha が PR の head と違えば ready を返す" "$(field 2 .action)" ready
    has_note "実行の head_sha が違うことを notes に書く" 2 "実行 200 の head のコミットが PR の head のコミットと違う"
    expect_eq "どちらの PR でも動かし直しの API を呼ばない" "$(writes)" ""
    check_lines
fi

# 新しい head のコミットの赤の検査を、古い head のコミットの動かし直しによらず1回動かし直す
if want new_head; then
    echo "== new_head"
    reset
    # 古い head のコミットでは、frontend-test が一度動かし直されている
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T00:00:00Z 1 100 1001
    checkrun "$SHA1" frontend-test completed failure 2026-12-01T01:00:00Z 2 100 1011
    stuck 1 "$SHA2" frontend-test
    checkrun "$SHA2" frontend-test completed failure 2026-12-01T03:00:00Z 3 500 5001
    pull 1 "$SHA2"
    run 500 "$SHA2" completed 1
    job 500 5001 frontend-test failure
    run_rerun
    expect_eq "新しい head のコミットの赤の検査では rerun を返す" "$(field 1 .action)" rerun
    expect_eq "新しい head のコミットの実行で rerun-failed-jobs を呼ぶ" "$(writes)" "actions/runs/500/rerun-failed-jobs"
    check_lines
fi

# どの場合でも、取り消しの API と PR を閉じる API とコメントの API と Dependabot の PR への push を呼ばない。
# すべての場合の偽の gh と偽の git の呼び出しの記録を読み、gh の api のほかを呼ばず、書き込みが2つの動かし直しの
# API だけであることを確かめる
if want forbidden; then
    echo "== forbidden"
    reset
    if [ "$(grep -c . "$ALL_LOG")" -gt 0 ] && ! grep -qv '^api ' "$ALL_LOG"; then
        ok "どの場合でも gh の api のほかを呼ばない(git の push と gh pr のコマンドを含む)"
    else
        ng "どの場合でも gh の api のほかを呼ばない(api でない呼び出し: $(grep -v '^api ' "$ALL_LOG" | head -3 | tr '\n' ' '))"
    fi
    grep -E -- '(^| )(-X|--method)( |$)' "$ALL_LOG" >"$WORK/all-writes"
    bad=$(grep -oE 'repos/owner/repo/[^ ]+' "$WORK/all-writes" |
        grep -vE '^repos/owner/repo/actions/(runs/[0-9]+/rerun-failed-jobs|jobs/[0-9]+/rerun)$')
    if [ -s "$WORK/all-writes" ] && [ -z "$bad" ] && ! grep -qvE -- '(-X|--method) POST( |$)' "$WORK/all-writes"; then
        ok "書き込みは2つの動かし直しの API の POST だけで、取り消しと PR を閉じる API とコメントの API を呼ばない"
    else
        ng "書き込みは2つの動かし直しの API の POST だけ(ほかの書き込み: ${bad} $(grep -vE -- '(-X|--method) POST( |$)' "$WORK/all-writes" | head -3 | tr '\n' ' '))"
    fi
fi

finish_tests
