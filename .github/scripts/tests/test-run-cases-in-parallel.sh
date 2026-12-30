#!/usr/bin/env bash
# =====================================================================
# lib-test.sh の run_cases_in_parallel の自動テスト
#
# 場合を分けて書いた小さなテストを一時フォルダに作って実行し、終了コードと出力を確認する。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
unset KP_TEST_CASE

# 使い方: run_sample   標準入力の場合を持つテストを作って実行し、出力を OUT に、終了コードを RC に入れる
run_sample() {
    {
        printf 'set -uo pipefail\n. "%s/lib-test.sh"\nCASE_HOOK=show_case\n' "$TESTS_DIR"
        # shellcheck disable=SC2016 # 作るテストの中の変数を、そのまま書く
        printf 'if [ -z "$CASE" ]; then\n    run_cases_in_parallel "$0"\n    finish_tests\n    exit\nfi\n'
        cat
        printf 'finish_tests\n'
    } >"$WORK/sample.sh"
    RC=0
    OUT=$(bash "$WORK/sample.sh" 2>&1) || RC=$?
}

# 場合の名前と確認の行だけを、出力された順に1行に並べる
shown() { grep -E '^(\[|  (ok|NG): )' <<<"$OUT" | tr '\n' ' '; }

run_sample <<'EOF'
if want slow; then
    sleep 1
    ok "遅い確認"
fi
if want fast; then
    ok "速い確認"
fi
EOF
expect_eq "すべての場合を1回ずつ実行し、ファイルに書かれた順に出力する" "$RC $(shown)" "0 [slow]   ok: 遅い確認 [fast]   ok: 速い確認 "

run_sample <<'EOF'
if want bad; then
    ng "失敗する確認"
fi
if want good; then
    ok "成功する確認"
fi
EOF
expect_eq "1つの場合の確認が失敗すれば、全体が失敗する" "$RC $(shown)" \
    "1 [bad]   NG: 失敗する確認   NG: bad: 場合が失敗で終了しました [good]   ok: 成功する確認 "

run_sample <<'EOF'
if want broken; then
    exit 3
fi
if want good; then
    ok "成功する確認"
fi
EOF
expect_eq "確認を出力せずに途中で終了した場合があれば、全体が失敗する" "$RC $(shown)" \
    "1 [broken]   NG: broken: 場合が失敗で終了しました [good]   ok: 成功する確認 "

run_sample <<'EOF'
if want good; then
    ok "成功する確認"
fi
name=hidden
if want "$name"; then
    ok "名前を読み取れない場合の確認"
fi
EOF
expect_eq "名前を読み取れない場合があれば、1つも実行せずに失敗する" "$RC $(shown)" \
    "1   NG: 場合の名前を読み取れない want の呼び出しか、同じ名前の場合があります "

run_sample <<'EOF'
if want same; then
    ok "1つ目の確認"
fi
if want same; then
    ok "2つ目の確認"
fi
EOF
expect_eq "同じ名前の場合が2つあれば、1つも実行せずに失敗する" "$RC $(shown)" \
    "1   NG: 場合の名前を読み取れない want の呼び出しか、同じ名前の場合があります "

run_sample </dev/null
expect_eq "場合が1つも無ければ失敗する" "$RC" "1"

finish_tests
