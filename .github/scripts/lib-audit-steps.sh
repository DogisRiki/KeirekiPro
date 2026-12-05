# shellcheck shell=bash
# =====================================================================
# 週次監査(audit-weekly.yaml)とカナリア照合(canary-verify.yaml)の
# Judge・Notify・Conclude の各ステップが source して使う共通の関数(#1088)
#
# 関数を定義するだけで、シェルの設定(set -e など)は呼び出し側のステップが決める。
# 2つのワークフローで違うもの(自己テストの一覧、本判定の検査、文に出す名前、
# 通知の種類、再実行の案内の文)は、呼び出し側が引数で渡す。
# 報告ファイル ${RUNNER_TEMP}/audit-report.md は Judge が作り、Notify が Issue の本文に載せる。
# 書き込みに失敗したら、Issueで内容を伝えられないため判定不能に倒す。
# =====================================================================

AUDIT_LIB_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
AUDIT_REPORT=""
AUDIT_OVERALL=none

# Judge の始め。報告ファイルを作り、判定の結果(AUDIT_OVERALL)を none にする
audit_judge_begin() {
    AUDIT_REPORT="${RUNNER_TEMP}/audit-report.md"
    AUDIT_OVERALL=none
    if ! : >"$AUDIT_REPORT"; then
        echo "::error::報告ファイルを作成できませんでした: ${AUDIT_REPORT}"
        AUDIT_OVERALL=undecidable
    fi
}

# 報告を Job Summary と報告ファイルの両方へ追記する
audit_emit() {
    printf '%s\n' "$1" >>"$GITHUB_STEP_SUMMARY"
    if ! printf '%s\n' "$1" >>"$AUDIT_REPORT"; then
        echo "::error::報告ファイルへの書き込みに失敗しました: ${AUDIT_REPORT}"
        AUDIT_OVERALL=undecidable
    fi
}

# audit_selftests <テストの名前>...
# tests/<名前>.sh を途中で失敗しても全部流す。1本でも落ちたら判定不能にして 1 を返す
audit_selftests() {
    local t failed=0
    for t in "$@"; do
        echo "::group::${t}.sh"
        if ! bash "${AUDIT_LIB_DIR}/tests/${t}.sh"; then
            echo "::error::${t}.sh が失敗しました。"
            failed=1
        fi
        echo "::endgroup::"
    done
    if [ "$failed" -eq 0 ]; then return 0; fi
    audit_emit "### 判定スクリプトの自己テストの失敗"
    audit_emit ""
    audit_emit "判定スクリプトのテストに失敗したため、本判定を実行しませんでした(判定不能)。失敗したテストは実行ログの Judge ステップで確認できます。"
    AUDIT_OVERALL=undecidable
    return 1
}

# run_check <項目名> <見出し> <スクリプト> [引数...]
# 終了コードを 0=逸脱なし / 1=逸脱あり / それ以外=判定不能 と読み、判定不能を逸脱ありより優先して集める。
# 報告は GITHUB_STEP_SUMMARY を一時ファイルへ向けて受け、Job Summary と報告ファイルへ写す
run_check() {
    local name="$1" title="$2" part rc
    shift 2
    part="${RUNNER_TEMP}/audit-summary-${name}.md"
    : >"$part"
    echo "::group::${name}(${title})"
    GITHUB_STEP_SUMMARY="$part" bash "$@"
    rc=$?
    echo "::endgroup::"
    if ! cat "$part" >>"$GITHUB_STEP_SUMMARY"; then
        echo "::warning::${name} の報告を Job Summary に写せませんでした。"
    fi
    if ! cat "$part" >>"$AUDIT_REPORT"; then
        echo "::error::${name} の報告を報告ファイルに写せませんでした。"
        AUDIT_OVERALL=undecidable
    fi
    case "$rc" in
        0) echo "${name}: 逸脱なし" ;;
        1) echo "${name}: 逸脱あり"; if [ "$AUDIT_OVERALL" = none ]; then AUDIT_OVERALL=deviation; fi ;;
        2) echo "${name}: 判定不能"; AUDIT_OVERALL=undecidable ;;
        *)
            # 契約外の終了コードでは判定スクリプトの報告が無いことがあるため、
            # 理由をここで補う
            echo "::error::${name} が想定外の終了コード ${rc} で終了しました。"
            audit_emit ""
            audit_emit "- ${name}: 判定スクリプトが想定外の終了コード ${rc} で終了したため、判定不能として扱います。"
            AUDIT_OVERALL=undecidable
            ;;
    esac
}

# audit_judge_end <名前>: 結果をステップ出力 result(none / deviation / undecidable)に書く
audit_judge_end() {
    echo "${1}の結果: ${AUDIT_OVERALL}"
    # 書けなければ result は空になり、Notify と Conclude が判定不能として扱う
    if ! echo "result=${AUDIT_OVERALL}" >>"$GITHUB_OUTPUT"; then
        echo "::error::判定結果をステップ出力に書けませんでした。判定不能として扱われます。"
    fi
}

# audit_notify <通知の種類>: 環境変数 RESULT を監査通知Issueに反映する。
# RESULT が空(Judge が想定外に終了した)なら判定不能として通知する
audit_notify() {
    local kind="$1" report="${RUNNER_TEMP}/audit-report.md" result="${RESULT:-}"
    if [ -z "$result" ]; then
        echo "::warning::判定ステップが結果を出力しませんでした。判定不能として通知します。"
        result=undecidable
        printf '\n%s\n' "- 判定ステップが結果を出力せずに終了しました(判定不能)。実行ログの Judge ステップを確認してください。" >>"$report"
    fi
    bash "${AUDIT_LIB_DIR}/audit-issue.sh" "$kind" "$result" "$report"
}

# audit_conclude <名前> <再実行の案内> [<判定のやり直しの補足>]
# 環境変数 RESULT と NOTIFY_OUTCOME から、逸脱なし・逸脱ありで通知が成功したときだけ 0 を返す。
# 補足は、判定をやり直す文にだけ付ける
audit_conclude() {
    local name="$1" rerun="$2" note="${3:-}" failed=0
    case "${RESULT:-}" in
        none) echo "${name}: 逸脱なし" ;;
        deviation) echo "::notice::${name}で逸脱を検知しました。内容はIssue「${name}: 逸脱あり」と Job Summary を確認してください。" ;;
        undecidable)
            echo "::error::${name}は判定不能でした。理由はIssue「${name}: 判定不能」と Job Summary を確認し、${rerun}${note}。"
            failed=1
            ;;
        *)
            echo "::error::判定ステップが結果を出力しませんでした(判定不能)。実行ログの Judge ステップを確認し、${rerun}${note}。"
            failed=1
            ;;
    esac
    if [ "${NOTIFY_OUTCOME:-}" != success ]; then
        echo "::error::監査通知Issueへの反映が成功しませんでした(Notify: ${NOTIFY_OUTCOME:-未実行})。Issueは更新されていないか、途中までしか更新されていません。判定の結果は Job Summary を、原因は実行ログの Test notifier / Notify ステップを確認し、${rerun}。"
        failed=1
    fi
    return "$failed"
}
