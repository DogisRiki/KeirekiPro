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
export SCRIPT_TESTS_INTERVAL=0 SCRIPT_TESTS_LIMIT=20
export FIX="$WORK/fixture"
mkdir -p "$WORK/bin" "$FIX"
# 偽の gh: ジョブの一覧の n 回目の問い合わせに jobs.<n>.json を返す。無ければ、n より前で最後に置いた一覧を返す。
# jobs.<n>.fail があれば失敗する。記録の問い合わせには log.<ジョブの番号>.txt を返す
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

# 使い方: jobs <n> <組の番号>:<状態>:<結論> ...
# n 回目の問い合わせに返すジョブの一覧を書く。ジョブの番号は、組の番号に100を足した数にする。
# 実際の一覧と同じく、ほかのジョブも混ぜる
jobs() {
    local n="$1"
    shift
    printf '%s\n' "$@" | jq -R -s '
        {jobs: ([{id: 1, name: "escape-hatch", status: "in_progress", conclusion: null},
                 {id: 2, name: "size-check", status: "completed", conclusion: "failure"}]
            + [split("\n")[] | select(. != "") | split(":")
               | {id: ((.[0] | tonumber) + 100), name: "script-tests \(.[0])", status: .[1],
                  conclusion: (if .[2] == "" then null else .[2] end)}])}' >"$FIX/jobs.$n.json"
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
    has "落ちた組の数を出す" "2 組のうち 2 組が通りませんでした。"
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

if want limit; then
    echo "[limit] 制限の時間のうちに終わらなければ失敗する"
    reset
    jobs 1 1:completed:success 2:in_progress:
    SCRIPT_TESTS_LIMIT=0 run 3
    expect_eq "終了コード" "$RC" 1
    has "終わらない組と、見つからない組を出す" "2 in_progress - 102 / 3 missing - -"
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
    expect_eq "問い合わせない" "$([ -e "$FIX/calls.txt" ] && echo called)" ""
fi

finish_tests
