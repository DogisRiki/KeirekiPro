#!/usr/bin/env bash
# =====================================================================
# wait-ecs-deployment.sh の自動テスト(guardrails CI の script-tests から実行)
#
# PATH の先頭に偽の aws を置き、呼ばれるたびに返すサービスの状態を替えて、待ち方と合否を確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/wait-ecs-deployment.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

NEW=arn:aws:ecs:ap-northeast-1:000000000000:task-definition/app:12
OLD=arn:aws:ecs:ap-northeast-1:000000000000:task-definition/app:11
export ECS_WAIT_INTERVAL=0 ECS_WAIT_LIMIT=20
export FIX="$WORK/fixture"
mkdir -p "$WORK/bin" "$FIX"
# 偽の aws: n 回目の問い合わせに service.<n>.json を返す。無ければ、n より前で最後に置いた状態を返す。
# service.<n>.fail があれば失敗する
cat >"$WORK/bin/aws" <<'AWS'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FIX/calls.txt"
n=$(($(cat "$FIX/count" 2>/dev/null || echo 0) + 1))
echo "$n" >"$FIX/count"
[ ! -f "$FIX/service.$n.fail" ] || exit 254
while [ "$n" -gt 1 ] && [ ! -f "$FIX/service.$n.json" ]; do n=$((n - 1)); done
cat "$FIX/service.$n.json"
AWS
chmod +x "$WORK/bin/aws"
export PATH="$WORK/bin:$PATH"

# 使い方: service <n> <動いている数> <求める数> <status>=<タスク定義>=<rolloutState> ...
# n 回目の問い合わせに返すサービスの状態を書く
service() {
    local n="$1" running="$2" desired="$3"
    shift 3
    printf '%s\n' "$@" | jq -R -s --argjson running "$running" --argjson desired "$desired" '
        {failures: [], services: [{runningCount: $running, desiredCount: $desired,
            deployments: [split("\n")[] | select(. != "") | split("=")
                | {status: .[0], taskDefinition: .[1], rolloutState: .[2]}]}]}' >"$FIX/service.$n.json"
}
reset() { rm -f "$FIX"/*; }
run() {
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(出力に「$2」が無い: $OUT)"; fi; }
count() { cat "$FIX/count" 2>/dev/null || echo 0; }

if want completed; then
    echo "[completed] 新しい版の入れ替えが完了していれば、すぐに成功する"
    reset
    service 1 1 1 "PRIMARY=$NEW=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 0
    expect_eq "1回だけ問い合わせる" "$(count)" 1
    expect_eq "渡したクラスターとサービスを読む" "$(cat "$FIX/calls.txt")" \
        "ecs describe-services --cluster cluster --services svc --output json"
fi

if want late_completed; then
    echo "[late_completed] タスクの数がそろったあとに遅れて完了しても、成功する(#1221)"
    reset
    service 1 2 1 "PRIMARY=$NEW=IN_PROGRESS" "ACTIVE=$OLD=COMPLETED"
    service 2 1 1 "PRIMARY=$NEW=IN_PROGRESS"
    service 4 1 1 "PRIMARY=$NEW=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 0
    expect_eq "完了を読むまで待つ" "$(count)" 4
fi

if want old_remains; then
    echo "[old_remains] 前の版のデプロイが残っている間と、タスクの数がそろわない間は待つ"
    reset
    service 1 1 1 "PRIMARY=$NEW=COMPLETED" "ACTIVE=$OLD=COMPLETED"
    service 2 2 1 "PRIMARY=$NEW=COMPLETED"
    service 3 1 1 "PRIMARY=$NEW=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 0
    expect_eq "3回目の状態で決める" "$(count)" 3
fi

if want not_listed_yet; then
    echo "[not_listed_yet] 更新の直後に新しい版がまだ載っていなくても、失敗にしない"
    reset
    service 1 1 1 "PRIMARY=$OLD=COMPLETED"
    service 2 1 1 "PRIMARY=$NEW=IN_PROGRESS" "ACTIVE=$OLD=COMPLETED"
    service 3 1 1 "PRIMARY=$NEW=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 0
    expect_eq "3回目の状態で決める" "$(count)" 3
fi

if want failed; then
    echo "[failed] 新しい版のデプロイが失敗したら、すぐに失敗する"
    reset
    service 1 1 1 "PRIMARY=$NEW=IN_PROGRESS" "ACTIVE=$OLD=COMPLETED"
    service 2 1 1 "PRIMARY=$OLD=IN_PROGRESS" "ACTIVE=$NEW=FAILED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 1
    expect_eq "2回目の状態で決める" "$(count)" 2
    has "失敗したことを出す" "新しい版のデプロイが失敗しました"
fi

if want rolled_back; then
    echo "[rolled_back] 元の版に戻り、失敗したデプロイが一覧から消えていても、失敗する(#1067)"
    reset
    service 1 1 1 "PRIMARY=$NEW=IN_PROGRESS" "ACTIVE=$OLD=COMPLETED"
    service 2 1 1 "PRIMARY=$OLD=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 1
    expect_eq "2回目の状態で決める" "$(count)" 2
    has "元の版に戻した可能性を出す" "元の版に戻した可能性があります"
fi

if want timeout; then
    echo "[timeout] 制限の時間のうちに完了しなければ、失敗する"
    for rows in "PRIMARY=$NEW=IN_PROGRESS" "PRIMARY=$OLD=COMPLETED"; do
        reset
        service 1 1 1 "$rows"
        ECS_WAIT_LIMIT=0 run cluster svc "$NEW"
        expect_eq "終了コード(${rows})" "$RC" 1
        has "完了しなかったことを出す(${rows})" "0秒のうちに完了しませんでした"
    done
fi

if want read_error; then
    echo "[read_error] 状態を読めなかったときは、読み直す"
    reset
    : >"$FIX/service.1.fail"
    echo '{"services": [], "failures": [{"reason": "MISSING"}]}' >"$FIX/service.2.json"
    service 3 1 1 "PRIMARY=$NEW=COMPLETED"
    run cluster svc "$NEW"
    expect_eq "終了コード" "$RC" 0
    expect_eq "3回目の状態で決める" "$(count)" 3
    has "読めなかったことを出す" "::warning::サービスの状態を読めませんでした"

    reset
    : >"$FIX/service.1.fail"
    ECS_WAIT_LIMIT=0 run cluster svc "$NEW"
    expect_eq "読めないまま制限の時間が過ぎたら、失敗する" "$RC" 1
fi

if want bad_args; then
    echo "[bad_args] 引数が足りないか空なら、問い合わせずに失敗する"
    reset
    run cluster svc
    expect_eq "引数が2つ" "$RC" 2
    run cluster svc ""
    expect_eq "タスク定義が空" "$RC" 2
    expect_eq "問い合わせない" "$(count)" 0
fi

finish_tests
