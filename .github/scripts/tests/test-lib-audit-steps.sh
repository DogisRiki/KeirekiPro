#!/usr/bin/env bash
# =====================================================================
# lib-audit-steps.sh の自動テスト
#
# 週次監査とカナリア照合の Judge・Notify・Conclude の各ステップと同じ形で
# 関数を呼び、結果の集め方、報告ファイルと Job Summary とステップ出力に
# 書くもの、通知に渡すもの、結論の文と終了コードを確かめる。
#
# 判定スクリプトと自己テストと audit-issue.sh は、このテストの作業の場所に
# 写した lib-audit-steps.sh の隣に置いた偽物を使う。実際のAPIは叩かない。
# =====================================================================
set -uo pipefail

LIB_SRC="$(cd "$(dirname "$0")/.." && pwd)/lib-audit-steps.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

LIB_DIR="$WORK/lib"
mkdir -p "$LIB_DIR/tests" "$WORK/checks"
cp "$LIB_SRC" "$LIB_DIR/lib-audit-steps.sh"
LIB="$LIB_DIR/lib-audit-steps.sh"

# 偽の判定スクリプト: 報告に1行書き、引数の終了コードで終わる
cat >"$WORK/checks/check.sh" <<'EOF'
echo "report-of-$1" >>"$GITHUB_STEP_SUMMARY"
exit "$2"
EOF
# 偽の自己テスト: 名前のとおりに通るか落ちる。流れたことを記録に書く
cat >"$LIB_DIR/tests/test-pass.sh" <<'EOF'
echo "test-pass" >>"$SELFTEST_LOG"
exit 0
EOF
cat >"$LIB_DIR/tests/test-fail.sh" <<'EOF'
echo "test-fail" >>"$SELFTEST_LOG"
exit 1
EOF
# 偽の audit-issue.sh: 受けた引数と報告ファイルの中身を記録し、NOTIFY_RC で終わる
cat >"$LIB_DIR/audit-issue.sh" <<'EOF'
printf '%s %s\n' "$1" "$2" >"$NOTIFY_LOG"
cat "$3" >"$NOTIFY_LOG.report"
exit "${NOTIFY_RC:-0}"
EOF

export SELFTEST_LOG="$WORK/selftest.log"
export NOTIFY_LOG="$WORK/notify.log"

# 1つの場合のための RUNNER_TEMP と Job Summary とステップ出力を作り直す
reset_env() {
    RUNNER_TEMP="$WORK/runner-$1"
    mkdir -p "$RUNNER_TEMP"
    GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary.md"
    GITHUB_OUTPUT="$RUNNER_TEMP/output"
    : >"$GITHUB_STEP_SUMMARY"
    : >"$GITHUB_OUTPUT"
    : >"$SELFTEST_LOG"
    export RUNNER_TEMP GITHUB_STEP_SUMMARY GITHUB_OUTPUT
}

# Judge のステップと同じ形で流す。引数は run_check に渡す終了コードの並び。
# SELFTESTS に自己テストの名前を空白区切りで入れる
run_judge() {
    (
        set +e
        set -uo pipefail
        # shellcheck source=.github/scripts/lib-audit-steps.sh
        . "$LIB"
        audit_judge_begin
        # shellcheck disable=SC2086
        if audit_selftests ${SELFTESTS:-test-pass}; then
            i=0
            for rc in "$@"; do
                i=$((i + 1))
                run_check "c${i}" "見出し${i}" "$WORK/checks/check.sh" "c${i}" "$rc"
            done
        fi
        audit_judge_end 週次監査
    ) >"$RUNNER_TEMP/log" 2>&1
}

result_of() { sed -n 's/^result=//p' "$GITHUB_OUTPUT"; }

if want judge-none; then
    reset_env judge-none
    run_judge 0 0
    expect_eq "全部 0 なら逸脱なし" "$(result_of)" none
    expect_eq "報告ファイルに各検査の報告が入る" "$(cat "$RUNNER_TEMP/audit-report.md")" "$(printf 'report-of-c1\nreport-of-c2')"
    expect_eq "Job Summary にも各検査の報告が入る" "$(cat "$GITHUB_STEP_SUMMARY")" "$(printf 'report-of-c1\nreport-of-c2')"
    if grep -qx '週次監査の結果: none' "$RUNNER_TEMP/log"; then ok "結果をログに出す"; else ng "結果をログに出す"; fi
    if grep -qx '::group::c1(見出し1)' "$RUNNER_TEMP/log"; then ok "検査ごとのログのまとまりを作る"; else ng "検査ごとのログのまとまりを作る"; fi
fi

if want judge-deviation; then
    reset_env judge-deviation
    run_judge 0 1 0
    expect_eq "1 があれば逸脱あり" "$(result_of)" deviation
fi

if want judge-undecidable-wins; then
    reset_env judge-undecidable-wins
    run_judge 2 1
    expect_eq "2 のあとに 1 があっても判定不能" "$(result_of)" undecidable
    reset_env judge-undecidable-wins-2
    run_judge 1 2 0
    expect_eq "1 のあとに 2 があれば判定不能" "$(result_of)" undecidable
    expect_eq "判定不能のあとの検査も流す" "$(tail -n 1 "$RUNNER_TEMP/audit-report.md")" report-of-c3
fi

if want judge-unexpected-code; then
    reset_env judge-unexpected-code
    run_judge 0 7
    expect_eq "契約外の終了コードは判定不能" "$(result_of)" undecidable
    if grep -qx -- '- c2: 判定スクリプトが想定外の終了コード 7 で終了したため、判定不能として扱います。' "$RUNNER_TEMP/audit-report.md"; then
        ok "契約外の終了コードの理由を報告ファイルに書く"
    else
        ng "契約外の終了コードの理由を報告ファイルに書く"
    fi
fi

if want judge-selftest-fail; then
    reset_env judge-selftest-fail
    SELFTESTS="test-fail test-pass" run_judge 0
    expect_eq "自己テストが落ちたら判定不能" "$(result_of)" undecidable
    expect_eq "自己テストは落ちても全部流す" "$(cat "$SELFTEST_LOG")" "$(printf 'test-fail\ntest-pass')"
    if grep -q 'report-of-c1' "$RUNNER_TEMP/audit-report.md"; then ng "自己テストが落ちたら本判定を流さない"; else ok "自己テストが落ちたら本判定を流さない"; fi
    if grep -qx '### 判定スクリプトの自己テストの失敗' "$RUNNER_TEMP/audit-report.md" && grep -qx '### 判定スクリプトの自己テストの失敗' "$GITHUB_STEP_SUMMARY"; then
        ok "自己テストの失敗を報告ファイルと Job Summary に書く"
    else
        ng "自己テストの失敗を報告ファイルと Job Summary に書く"
    fi
    if grep -qx '::error::test-fail.sh が失敗しました。' "$RUNNER_TEMP/log"; then ok "落ちた自己テストの名前をログに出す"; else ng "落ちた自己テストの名前をログに出す"; fi
fi

if want judge-report-unwritable; then
    reset_env judge-report-unwritable
    mkdir -p "$RUNNER_TEMP/audit-report.md"
    run_judge 0
    expect_eq "報告ファイルを作れなければ判定不能" "$(result_of)" undecidable
fi

# Notify のステップと同じ形で流す。終了コードを返す
run_notify() {
    (
        set -euo pipefail
        # shellcheck source=.github/scripts/lib-audit-steps.sh
        . "$LIB"
        audit_notify "$1"
    ) >"$RUNNER_TEMP/log" 2>&1
}

if want notify-pass-through; then
    reset_env notify-pass-through
    printf 'body\n' >"$RUNNER_TEMP/audit-report.md"
    RESULT=deviation run_notify canary
    expect_eq "結果をそのまま通知する" "$?" 0
    expect_eq "通知の種類と結果を渡す" "$(cat "$NOTIFY_LOG")" "canary deviation"
    expect_eq "報告ファイルを渡す" "$(cat "$NOTIFY_LOG.report")" body
fi

if want notify-empty-result; then
    reset_env notify-empty-result
    printf 'body\n' >"$RUNNER_TEMP/audit-report.md"
    RESULT='' run_notify weekly
    expect_eq "結果が空なら判定不能として通知する" "$(cat "$NOTIFY_LOG")" "weekly undecidable"
    expect_eq "結果が空だった理由を報告ファイルに足す" "$(cat "$NOTIFY_LOG.report")" "$(printf 'body\n\n- 判定ステップが結果を出力せずに終了しました(判定不能)。実行ログの Judge ステップを確認してください。')"
fi

if want notify-failure; then
    reset_env notify-failure
    : >"$RUNNER_TEMP/audit-report.md"
    RESULT=none NOTIFY_RC=3 run_notify weekly
    expect_eq "通知が失敗したらステップを失敗にする" "$?" 3
fi

# Conclude のステップと同じ形で流す。2つのワークフローと同じ引数を渡す
WEEKLY_ARGS=(週次監査 "この実行を Re-run で再実行してください" "(新規の手動実行は使わない)")
CANARY_ARGS=(カナリア照合 "この実行の Re-run か新規の手動実行で再実行してください")
run_conclude() {
    (
        set -uo pipefail
        # shellcheck source=.github/scripts/lib-audit-steps.sh
        . "$LIB"
        audit_conclude "$@"
    ) >"$RUNNER_TEMP/log" 2>&1
}
log_is() { expect_eq "$1" "$(cat "$RUNNER_TEMP/log")" "$2"; }

if want conclude-weekly; then
    reset_env conclude-weekly
    RESULT=none NOTIFY_OUTCOME=success run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "逸脱なしで通知が成功したら成功" "$?" 0
    log_is "逸脱なしの文" "週次監査: 逸脱なし"
    RESULT=deviation NOTIFY_OUTCOME=success run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "逸脱ありで通知が成功したら成功" "$?" 0
    log_is "逸脱ありの文" "::notice::週次監査で逸脱を検知しました。内容はIssue「週次監査: 逸脱あり」と Job Summary を確認してください。"
    RESULT=undecidable NOTIFY_OUTCOME=success run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "判定不能なら失敗" "$?" 1
    log_is "週次監査の判定不能の文は Re-run だけを案内する" "::error::週次監査は判定不能でした。理由はIssue「週次監査: 判定不能」と Job Summary を確認し、この実行を Re-run で再実行してください(新規の手動実行は使わない)。"
    RESULT='' NOTIFY_OUTCOME=success run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "結果が空なら失敗" "$?" 1
    log_is "週次監査の結果が空の文" "::error::判定ステップが結果を出力しませんでした(判定不能)。実行ログの Judge ステップを確認し、この実行を Re-run で再実行してください(新規の手動実行は使わない)。"
    RESULT=none NOTIFY_OUTCOME=failure run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "通知が失敗したら失敗" "$?" 1
    log_is "週次監査の通知の失敗の文" "$(printf '%s\n%s' "週次監査: 逸脱なし" "::error::監査通知Issueへの反映が成功しませんでした(Notify: failure)。Issueは更新されていないか、途中までしか更新されていません。判定の結果は Job Summary を、原因は実行ログの Test notifier / Notify ステップを確認し、この実行を Re-run で再実行してください。")"
    RESULT=none NOTIFY_OUTCOME='' run_conclude "${WEEKLY_ARGS[@]}"
    expect_eq "通知が動かなかったら失敗" "$?" 1
    if grep -q '(Notify: 未実行)' "$RUNNER_TEMP/log"; then ok "通知が動かなかったことを文に出す"; else ng "通知が動かなかったことを文に出す"; fi
fi

if want conclude-canary; then
    reset_env conclude-canary
    RESULT=deviation NOTIFY_OUTCOME=success run_conclude "${CANARY_ARGS[@]}"
    log_is "カナリア照合の逸脱ありの文" "::notice::カナリア照合で逸脱を検知しました。内容はIssue「カナリア照合: 逸脱あり」と Job Summary を確認してください。"
    RESULT=undecidable NOTIFY_OUTCOME=success run_conclude "${CANARY_ARGS[@]}"
    log_is "カナリア照合の判定不能の文は新規の手動実行も案内する" "::error::カナリア照合は判定不能でした。理由はIssue「カナリア照合: 判定不能」と Job Summary を確認し、この実行の Re-run か新規の手動実行で再実行してください。"
    RESULT=garbage NOTIFY_OUTCOME=success run_conclude "${CANARY_ARGS[@]}"
    log_is "カナリア照合の結果が読めないときの文" "::error::判定ステップが結果を出力しませんでした(判定不能)。実行ログの Judge ステップを確認し、この実行の Re-run か新規の手動実行で再実行してください。"
    RESULT=none NOTIFY_OUTCOME=skipped run_conclude "${CANARY_ARGS[@]}"
    expect_eq "カナリア照合の通知が飛ばされたら失敗" "$?" 1
    if grep -qx '::error::監査通知Issueへの反映が成功しませんでした(Notify: skipped)。Issueは更新されていないか、途中までしか更新されていません。判定の結果は Job Summary を、原因は実行ログの Test notifier / Notify ステップを確認し、この実行の Re-run か新規の手動実行で再実行してください。' "$RUNNER_TEMP/log"; then
        ok "カナリア照合の通知の失敗の文"
    else
        ng "カナリア照合の通知の失敗の文"
    fi
fi

finish_tests
