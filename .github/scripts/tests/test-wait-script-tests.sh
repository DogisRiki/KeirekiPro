#!/usr/bin/env bash
# =====================================================================
# wait-script-tests.sh の自動テスト(guardrails CI の script-tests から実行)
#
# PATH の先頭に偽の gh を置き、呼ばれるたびに返すジョブの一覧を替えて、待ち方と合否を確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/wait-script-tests.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GITHUB_REPOSITORY=owner/repo GITHUB_RUN_ID=77 GITHUB_RUN_ATTEMPT=2
export GITHUB_EVENT_NAME=pull_request
SHA=0123456789abcdef0123456789abcdef01234567
OTHER_SHA=89abcdef0123456789abcdef0123456789abcdef
export HEAD_SHA="$SHA"
export SCRIPT_TESTS_INTERVAL=0 SCRIPT_TESTS_LIMIT=20
export FIX="$WORK/fixture"
mkdir -p "$WORK/bin" "$FIX"
# 偽の gh: ジョブの一覧の n 回目の問い合わせに jobs.<n>.json を返す。無ければ、n より前で最後に置いた一覧を返す。
# jobs.<n>.fail があれば失敗する。記録の問い合わせには log.<ジョブの番号>.txt を返す。
# 実行の一覧の問い合わせにも、同じ数え方で runs.<n>.json を返す
cat >"$WORK/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FIX/calls.txt"
case "$2" in
    */attempts/*/jobs*)
        n=$(($(cat "$FIX/count" 2>/dev/null || echo 0) + 1))
        echo "$n" >"$FIX/count"
        [ ! -f "$FIX/jobs.$n.fail" ] || exit 1
        while [ "$n" -gt 1 ] && [ ! -f "$FIX/jobs.$n.json" ]; do n=$((n - 1)); done
        cat "$FIX/jobs.$n.json"
        ;;
    */workflows/guardrails.yaml/runs*)
        n=$(($(cat "$FIX/runs-count" 2>/dev/null || echo 0) + 1))
        echo "$n" >"$FIX/runs-count"
        [ ! -f "$FIX/runs.$n.fail" ] || exit 1
        while [ "$n" -gt 1 ] && [ ! -f "$FIX/runs.$n.json" ]; do n=$((n - 1)); done
        cat "$FIX/runs.$n.json"
        ;;
    */logs)
        id=${2%/logs}
        cat "$FIX/log.${id##*/}.txt"
        ;;
    *)
        echo "偽の gh が知らない呼び方: $*" >&2
        exit 99
        ;;
esac
GH
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# 使い方: jobs <n> <組の番号か shellcheck>:<状態>:<結論> ...
# n 回目の問い合わせに返すジョブの一覧を書く。ジョブの番号は、組の番号に100を足した数にする(shellcheck は200)。
# 実際の一覧と同じく、ほかのジョブも混ぜる
jobs() {
    local n="$1"
    shift
    printf '%s\n' "$@" | jq -R -s '
        {jobs: ([{id: 1, name: "escape-hatch", status: "in_progress", conclusion: null},
                 {id: 2, name: "size-check", status: "completed", conclusion: "failure"}]
            + [split("\n")[] | select(. != "") | split(":")
               | (if .[0] == "shellcheck" then {id: 200, name: "shellcheck"}
                  else {id: ((.[0] | tonumber) + 100), name: "script-tests \(.[0])"} end)
                 + {status: .[1],
                  conclusion: (if .[2] == "" then null else .[2] end)}])}' >"$FIX/jobs.$n.json"
}
# 使い方: runs <n> <実行の番号>:<通し番号>:<回>:<イベント>:<コミット> ...
# n 回目の問い合わせに返す Guardrails の実行の一覧を書く
runs() {
    local n="$1"
    shift
    printf '%s\n' "$@" | jq -R -s '
        {workflow_runs: [split("\n")[] | select(. != "") | split(":")
            | {id: (.[0] | tonumber), run_number: (.[1] | tonumber), run_attempt: (.[2] | tonumber),
               event: .[3], head_sha: .[4]}]}' >"$FIX/runs.$n.json"
}
reset() { rm -f "$FIX"/*; }
run() {
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(出力に「$2」が無い: $OUT)"; fi; }

if want all_success; then
    echo "[all_success] すべての組が success なら、終わるまで待ってから成功する"
    reset
    jobs 1 1:completed:success
    jobs 2 1:completed:success 2:queued:
    jobs 3 1:completed:success 2:in_progress:
    jobs 4 1:completed:success 2:completed:success
    run 2
    expect_eq "終了コード" "$RC" 0
    expect_eq "4回目の一覧で決める" "$(cat "$FIX/count")" 4
    expect_eq "いまの回のジョブの一覧だけを読む" "$(sort -u "$FIX/calls.txt")" \
        "api repos/owner/repo/actions/runs/77/attempts/2/jobs?per_page=100"
fi

if want not_success; then
    echo "[not_success] success のほかの結果の組があれば失敗する"
    for c in failure cancelled skipped timed_out; do
        reset
        jobs 1 1:completed:success "2:completed:${c}"
        printf 'line1\nLOG-OF-2\n' >"$FIX/log.102.txt"
        run 2
        expect_eq "${c}: 終了コード" "$RC" 1
        has "${c}: 落ちた組と結果を出す" "::error::script-tests 2 の結果が success ではありません(結果: ${c})"
        has "${c}: 落ちた組の記録の場所を出す" "https://github.com/owner/repo/actions/runs/77/job/102"
        has "${c}: 落ちた組の記録を出す" "LOG-OF-2"
    done
fi

if want waits_for_rest; then
    echo "[waits_for_rest] 1つの組が落ちても、ほかの組が終わるまで待つ"
    reset
    jobs 1 1:completed:failure 2:in_progress:
    jobs 2 1:completed:failure 2:completed:failure
    seq 1 1000 | sed 's/^/log-line-/' >"$FIX/log.101.txt"
    run 2
    expect_eq "終了コード" "$RC" 1
    has "落ちた組の数を出す" "2 個のジョブのうち 2 個が通りませんでした。"
    has "記録の終わりを出す" "log-line-1000"
    expect_eq "記録は終わりの300行だけを出す" "$(grep -c '^log-line-' <<<"$OUT")" 300
    has "記録を読めなくても続ける" "(記録を読めませんでした)"
fi

if want read_failure; then
    echo "[read_failure] 一覧を1回読めなくても、読み直す"
    reset
    touch "$FIX/jobs.1.fail"
    jobs 2 1:completed:success
    echo 'これは JSON ではない' >"$FIX/jobs.3.json"
    jobs 2 1:in_progress:
    jobs 4 1:completed:success
    run 1
    expect_eq "終了コード" "$RC" 0
    expect_eq "4回目の一覧で決める" "$(cat "$FIX/count")" 4
fi

if want named_job; then
    echo "[named_job] 名前を渡したジョブの結果も合否に入れる"
    reset
    jobs 1 1:completed:success shellcheck:in_progress:
    jobs 2 1:completed:success shellcheck:completed:success
    run 1 shellcheck
    expect_eq "通れば成功する" "$RC" 0
    expect_eq "終わるまで待つ" "$(cat "$FIX/count")" 2
    has "通ったジョブの名前を出す" "shellcheck: 通りました"
    reset
    jobs 1 1:completed:success shellcheck:completed:failure
    echo "SC2086 の指摘" >"$FIX/log.200.txt"
    run 1 shellcheck
    expect_eq "落ちれば失敗する" "$RC" 1
    has "落ちたジョブの名前と結果を出す" "::error::shellcheck の結果が success ではありません(結果: failure)"
    has "落ちたジョブの記録を出す" "SC2086 の指摘"
    reset
    jobs 1 1:completed:success
    SCRIPT_TESTS_LIMIT=0 run 1 shellcheck
    expect_eq "ジョブが無ければ失敗する" "$RC" 1
    has "無いジョブの名前を出す" "missing - - shellcheck"
fi

if want review; then
    echo "[review] 承認の実行では、同じコミットの pull_request の実行の結果を読む"
    export GITHUB_EVENT_NAME=pull_request_review
    reset
    runs 1 500:10:1:pull_request:"$SHA" 502:12:3:pull_request:"$SHA" 501:11:1:pull_request:"$SHA" \
        503:13:1:pull_request_review:"$SHA" 504:14:1:pull_request:"$OTHER_SHA"
    jobs 1 1:completed:success shellcheck:completed:success
    run 1 shellcheck
    expect_eq "合格済みなら成功する" "$RC" 0
    expect_eq "いちばん新しい pull_request の実行の、最新の回を読む" "$(cat "$FIX/calls.txt")" \
        "api repos/owner/repo/actions/workflows/guardrails.yaml/runs?event=pull_request&head_sha=${SHA}&per_page=100
api repos/owner/repo/actions/runs/502/attempts/3/jobs?per_page=100"
    for c in failure cancelled skipped; do
        reset
        runs 1 502:12:1:pull_request:"$SHA"
        jobs 1 "1:completed:${c}" shellcheck:completed:success
        run 1 shellcheck
        expect_eq "${c}: 落ちていれば失敗する" "$RC" 1
        has "${c}: 読んだ実行の記録の場所を出す" "https://github.com/owner/repo/actions/runs/502/job/101"
    done
    reset
    runs 1
    SCRIPT_TESTS_LIMIT=0 run 1
    expect_eq "実行が無ければ失敗する" "$RC" 1
    has "実行が無いことを出す" "コミット ${SHA} の pull_request の実行が見つかりませんでした"
    expect_eq "自分の実行のジョブを代わりに読まない" "$(grep -c '/jobs' "$FIX/calls.txt")" 0
    reset
    runs 1 504:14:1:pull_request:"$OTHER_SHA"
    SCRIPT_TESTS_LIMIT=0 run 1
    expect_eq "別のコミットの実行しか無ければ失敗する" "$RC" 1
    reset
    touch "$FIX/runs.1.fail"
    runs 2
    runs 3 502:12:1:pull_request:"$SHA"
    runs 4 502:12:2:pull_request:"$SHA"
    jobs 1 1:in_progress:
    jobs 2 1:completed:success
    run 1
    expect_eq "読めない回、実行の無い回、動いている回のあとに成功する" "$RC" 0
    expect_eq "待つ間に動かし直されたら、新しい回を読む" "$(tail -n 1 "$FIX/calls.txt")" \
        "api repos/owner/repo/actions/runs/502/attempts/2/jobs?per_page=100"
    reset
    echo '{"message":"Not Found"}' >"$FIX/runs.1.json"
    SCRIPT_TESTS_LIMIT=0 run 1
    expect_eq "一覧の形が違えば失敗する" "$RC" 1
    export GITHUB_EVENT_NAME=pull_request
fi

if want limit; then
    echo "[limit] 制限の時間のうちに終わらなければ失敗する"
    reset
    jobs 1 1:completed:success 2:in_progress:
    SCRIPT_TESTS_LIMIT=0 run 3
    expect_eq "終了コード" "$RC" 1
    has "終わらない組と、見つからない組を出す" "in_progress - 102 script-tests 2 / missing - - script-tests 3"
    reset
    touch "$FIX/jobs.1.fail"
    SCRIPT_TESTS_LIMIT=0 run 1
    expect_eq "一覧を読めないまま過ぎても失敗する" "$RC" 1
fi

if want bad_args; then
    echo "[bad_args] 組の数が数でなければ、終了コード 2 で失敗する"
    reset
    run ""
    expect_eq "空" "$RC" 2
    run 0
    expect_eq "0" "$RC" 2
    GITHUB_EVENT_NAME=push run 1
    expect_eq "知らないイベント" "$RC" 2
    GITHUB_EVENT_NAME=pull_request_review HEAD_SHA="" run 1
    expect_eq "承認の実行でコミットが空" "$RC" 2
    expect_eq "問い合わせない" "$([ -e "$FIX/calls.txt" ] && echo called)" ""
fi

name="escape-hatch が、2つのジョブの完了のあとに、結果に関わらず開始する"
if want "$name"; then
    # always() が無いと、待つジョブが失敗したときに escape-hatch がスキップされ、必須の検査が合格として扱われる
    job=$(awk '/^  escape-hatch:/ { on = 1; next } on && /^  [A-Za-z0-9_-]+:/ { exit } on { sub(/\r$/, ""); print }' \
        "$(dirname "$SCRIPT")/../workflows/guardrails.yaml")
    expect_eq "$name: needs" "$(grep -cxF '    needs: [script-tests, shellcheck]' <<<"$job")" 1
    expect_eq "$name: if" "$(grep -cxF '    if: always()' <<<"$job")" 1
fi

finish_tests
