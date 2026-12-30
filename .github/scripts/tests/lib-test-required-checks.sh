# shellcheck shell=bash
# =====================================================================
# 必須チェックの期待一覧(required-checks.json の形)を引数に取るスクリプトのテストが共通に使う処理
#
# test-check-audit-dependabot-stuck.sh、test-check-audit-skipped-required.sh、test-check-canary-results.sh が、
# lib-test.sh のあとに読み込む。読み込むと、次の関数を定義する。
#   set_checks、set_checkruns、crun、runs             : スタブの gh が返す応答を作る
#   check_summary、check_calls、check_no_calls        : 直前の実行の報告と、gh の呼び出しの記録を確認する
#   check_schema_errors、check_missing_inputs         : どのスクリプトも判定不能(2)にする入力を確認する
#
# 最後の2つは、テストが定義する次の関数を呼ぶ。
#   check <期待exit> <説明>  : $WORK/checks.json を期待一覧にして、スクリプトを実行する
#   check_invocation <期待exit> <説明> <与えない必須環境変数名 または ""> [引数...]
# 同じ誤りの確認でも、期待一覧を読むのはそれぞれのスクリプトなので、3本のどのテストからも呼ぶ。
# =====================================================================

set_checks() { printf '%s' "$1" >"$WORK/checks.json"; }
# 使い方: set_checkruns <SHA> <応答の JSON>
set_checkruns() { printf '%s' "$2" >"$WORK/checkruns_$1.json"; }
# 使い方: crun <id> <context名> <status> <conclusion(JSON。文字列は引用符込み)> <started_at>
crun() { printf '{"id":%s,"name":"%s","status":"%s","conclusion":%s,"started_at":"%s"}' "$1" "$2" "$3" "$4" "$5"; }
# 使い方: runs <crunのカンマ連結>
runs() { printf '{"total_count":0,"check_runs":[%s]}' "$1"; }

# 使い方: check_summary <探す文字列> <説明>。check_calls と check_no_calls も同じ
check_summary() { expect_file_has "$2" "$WORK/summary.md" "$1"; }
check_calls() { expect_file_has "$2" "$WORK/calls.log" "$1"; }
check_no_calls() { expect_file_lacks "$2" "$WORK/calls.log" "$1"; }

# 使い方: check_schema_errors <スクリプトが最初に問い合わせる API の、呼び出しの記録に残る文字列>
# 終わると $WORK/checks.json に誤った期待一覧が残るので、呼んだテストが元に戻す
check_schema_errors() {
    set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"active"}]}'
    check 2 "必須フィールド(approval_gated)の欠落は判定不能として2を返す"
    check_summary "判定不能" "判定不能の見出しが出る"
    check_no_calls "$1" "スキーマ検証はAPIへの問い合わせより先に行われる"

    set_checks '{"checks":[{"context":"gitleaks","mode":"always","state":"disabled","approval_gated":false}]}'
    check 2 "未知のstateは判定不能として2を返す"
    check_summary "判定不能" "判定不能の見出しが出る"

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
}

# 使い方: check_missing_inputs <期待一覧のパス> [<期待一覧のあとに渡す引数>...]
check_missing_inputs() {
    check_invocation 2 "期待一覧の引数が無ければ判定不能として2を返す" ""
    check_no_calls "repos/" "引数が無ければAPIへ問い合わせない"

    check_invocation 2 "期待一覧の引数が空文字なら判定不能として2を返す" "" "" "${@:2}"
    check_no_calls "repos/" "引数が空文字ならAPIへ問い合わせない"

    check_invocation 2 "GITHUB_REPOSITORY が無ければ判定不能として2を返す" GITHUB_REPOSITORY "$@"
    check_no_calls "repos/" "GITHUB_REPOSITORY が無ければAPIへ問い合わせない"

    check_invocation 2 "GH_TOKEN が無ければ判定不能として2を返す" GH_TOKEN "$@"
    check_no_calls "repos/" "GH_TOKEN が無ければAPIへ問い合わせない"
}
