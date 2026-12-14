#!/usr/bin/env bash
# =====================================================================
# run-script-tests.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 一時の git のリポジトリに偽のテストを置き、流したテストの名前をファイルに書かせて、
# 流すテストの選び方、組の分け方、合否を確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# git の外の道具もネットワークも使わない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/run-script-tests.sh"
SOURCE_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

REPO="$WORK/repo"
export RAN_LOG="$WORK/ran.txt"
mkdir -p "$REPO/.github/scripts/tests" "$REPO/.claude/hooks/tests" "$REPO/frontend"
git init -q "$REPO"
g() { git -C "$REPO" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }

# 使い方: put_test <パス> <終了コード> <詰め物の文字数>
# 流されると自分のパスを RAN_LOG に書く偽のテストを置く。詰め物で、ファイルの大きさを変える
put_test() {
    {
        echo "echo \"$1\" >>\"\$RAN_LOG\""
        echo "echo \"OUTPUT-OF ${1##*/}\""
        printf '# %*s\n' "$3" x
        echo "exit $2"
    } >"$REPO/$1"
}

# スクリプトの ALWAYS の一覧のテストと同じ名前の、偽のテストを置く
always=()
while IFS= read -r t; do
    always+=("$t")
done < <(sed -n '/^ALWAYS=(/,/^)/p' "$SCRIPT" | sed -n 's/^ *\(\.github\/[^ ]*\)$/\1/p')
n=0
for t in "${always[@]}"; do
    n=$((n + 1))
    put_test "$t" 0 $((n * 10))
done
extra=(.claude/hooks/tests/test-hook-a.sh .claude/hooks/tests/test-hook-b.sh .github/scripts/tests/test-extra.sh)
for t in "${extra[@]}"; do
    put_test "$t" 0 500
done
# test- で始まらないファイルと、2つのフォルダの外のテストは流さない
put_test .github/scripts/tests/lib-test.sh 0 5
put_test frontend/test-outside.sh 0 5
g add -A
g commit -qm base
BASE=$(g rev-parse HEAD)
echo x >"$REPO/frontend/a.txt"
g add -A
g commit -qm "frontend だけを変える"
FRONT=$(g rev-parse HEAD)
echo y >"$REPO/.claude/b.txt"
g add -A
g commit -qm ".claude を変える"
HOOKS=$(g rev-parse HEAD)

# 使い方: run_shard <引数>...  出力を OUT に、終了コードを RC に入れる
run_shard() {
    OUT=$(cd "$REPO" && bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
# 使い方: run_all_shards <組の数> <base> <head>  すべての組を流し、流したテストを1行に1つ RAN_LIST に入れる
run_all_shards() {
    local s
    : >"$RAN_LOG"
    for ((s = 1; s <= $1; s++)); do
        run_shard "$s" "$1" "$2" "$3"
        expect_eq "${1}組のうち${s}番目: 成功する" "$RC" 0
    done
    RAN_LIST=$(LC_ALL=C sort "$RAN_LOG")
}
sorted() { printf '%s\n' "$@" | LC_ALL=C sort; }
# 使い方: has <名前> <文字列>  OUT に文字列があることを確かめる
has() { if grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(出力に「$2」が無い: $OUT)"; fi; }

if want all_once; then
    echo "[all_once] .claude/ を変えたら、すべてのテストをどれか1つの組で1回だけ流す"
    for c in 1 3 4; do
        run_all_shards "$c" "$BASE" "$HOOKS"
        expect_eq "${c}組: すべてのテストを1回ずつ流す" "$RAN_LIST" "$(sorted "${always[@]}" "${extra[@]}")"
    done
fi

if want always_only; then
    echo "[always_only] .github/ も .claude/ も変えていなければ、いつも流すテストだけを1回ずつ流す"
    run_all_shards 4 "$BASE" "$FRONT"
    expect_eq "いつも流すテストだけを流す" "$RAN_LIST" "$(sorted "${always[@]}")"
fi

if want unreadable_diff; then
    echo "[unreadable_diff] 差を読めなければ、すべてのテストを流す"
    run_all_shards 4 0000000000000000000000000000000000000001 "$FRONT"
    expect_eq "すべてのテストを流す" "$RAN_LIST" "$(sorted "${always[@]}" "${extra[@]}")"
fi

if want balance; then
    echo "[balance] 大きいテストから順に、別々の組に入れる"
    : >"$RAN_LOG"
    for s in 1 2 3; do
        run_shard "$s" 3 "$BASE" "$HOOKS"
    done
    # 大きい3本(extra)が、3つの組に1本ずつ入る
    for s in 1 2 3; do
        : >"$RAN_LOG"
        run_shard "$s" 3 "$BASE" "$HOOKS"
        expect_eq "${s}番目の組に入った大きいテストの数" \
            "$(grep -cE 'test-hook-a|test-hook-b|test-extra' "$RAN_LOG")" 1
    done
fi

if want failure; then
    echo "[failure] 1本でも落ちれば失敗し、落ちたテストの出力を最後に出す"
    put_test .claude/hooks/tests/test-hook-a.sh 3 500
    g add -A
    run_shard 1 1 "$BASE" "$HOOKS"
    expect_eq "終了コード" "$RC" 1
    has "落ちたテストの名前を出す" "::error::.claude/hooks/tests/test-hook-a.sh が失敗しました"
    expect_eq "最後に出すテストの出力は、落ちたテストのもの" \
        "$(grep -F 'OUTPUT-OF' <<<"$OUT" | tail -n 1)" "OUTPUT-OF test-hook-a.sh"
    expect_eq "失敗として出すテストは1本" "$(grep -c '^::error::' <<<"$OUT")" 1
    g checkout -q "$HOOKS" -- .
fi

if want missing_always; then
    echo "[missing_always] いつも流すテストのファイルが無ければ、流さずに失敗する"
    mv "$REPO/${always[0]}" "$WORK/moved.sh"
    : >"$RAN_LOG"
    run_shard 1 4 "$BASE" "$FRONT"
    expect_eq "終了コード" "$RC" 2
    has "読めないファイルの名前を出す" "${always[0]}"
    expect_eq "1本も流さない" "$(wc -l <"$RAN_LOG" | tr -d ' ')" 0
    mv "$WORK/moved.sh" "$REPO/${always[0]}"
fi

if want bad_args; then
    echo "[bad_args] 呼び方を誤れば、終了コード 2 で失敗する"
    run_shard 5 4 "$BASE" "$HOOKS"
    expect_eq "組の番号が組の数より大きい" "$RC" 2
    run_shard 0 4 "$BASE" "$HOOKS"
    expect_eq "組の番号が0" "$RC" 2
    run_shard 1 "" "$BASE" "$HOOKS"
    expect_eq "組の数が空" "$RC" 2
    run_shard 1 4 "$BASE"
    expect_eq "引数が足りない" "$RC" 2
fi

if want workflow; then
    echo "[workflow] いつも流すテストのファイルがあり、ワークフローの組の数がそろっている"
    for t in "${always[@]}"; do
        expect_eq "ファイルがある: $t" "$([ -f "$SOURCE_ROOT/$t" ] && echo yes)" yes
    done
    yaml="$SOURCE_ROOT/.github/workflows/guardrails.yaml"
    shards=$(sed -n "s/^  SCRIPT_TEST_SHARDS: '\([0-9]*\)'\$/\1/p" "$yaml")
    expect_eq "matrix の組の番号は、1 から SCRIPT_TEST_SHARDS まで" \
        "$(sed -n 's/^        shard: \[\(.*\)\]$/\1/p' "$yaml" | tr -d ' ')" "$(seq -s, 1 "${shards:-0}")"
fi

finish_tests
