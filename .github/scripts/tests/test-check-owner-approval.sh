#!/usr/bin/env bash
# =====================================================================
# check-owner-approval.sh の自動テスト(guardrails.yaml の Test scripts and hooks から実行)
#
# gh をスタブにし、終了コードと標準出力と標準エラーを確かめる。
#   0 = 判定できた(標準出力に true か false) / 2 = 判定不能
#
# gh のスタブは、本物の API の形のレビューのページを、--slurp のときの gh と同じく
# ページの配列の配列にして返す。スクリプトの jq の式は本物の jq で当たる。
# 整形済みの値を返すスタブにすると、応答の読み方を壊しても緑のままになるためである。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 実行には jq が要る(Linux のコンテナか CI で流す)。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-owner-approval.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

mkdir -p "$WORK/bin"

# --- gh のスタブ ---------------------------------------------------------------
# 呼び出しの引数を $STUB_CALLS に1行ずつ記録する。
# $STUB_DIR/page1.json、page2.json … を、名前の順に1つの配列にまとめて返す
# (--paginate と --slurp を併せたときの gh と同じ形)。
# STUB_FAIL が 1 なら失敗する。STUB_RAW のファイルがあれば、その中身をそのまま返す。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
if [ "${STUB_FAIL:-}" = 1 ]; then
    echo "gh: Server Error (HTTP 500)" >&2
    exit 1
fi
if [ -f "${STUB_DIR:?}/raw.txt" ]; then
    cat "${STUB_DIR}/raw.txt"
    exit 0
fi
jq -s . "${STUB_DIR}"/page*.json
STUB
chmod +x "$WORK/bin/gh"

export PATH="$WORK/bin:$PATH"
export STUB_DIR="$WORK/stub"
export STUB_CALLS="$WORK/calls.txt"
export GITHUB_REPOSITORY="owner/repo"
export GITHUB_REPOSITORY_OWNER="DogisRiki"
PR=42
HEAD=1111111111111111111111111111111111111111
OLD=2222222222222222222222222222222222222222

# 本物の API の形のレビューを1件作る。
# 引数: 番号 login state commit_id submitted_at
review() {
    printf '{"id":%s,"user":{"login":"%s","type":"User"},"body":"","state":"%s","commit_id":"%s","submitted_at":"%s","author_association":"OWNER"}' \
        "$1" "$2" "$3" "$4" "$5"
}

# 引数: ページの番号 レビュー…(レビューが無ければ空のページ)
page() {
    local n="$1" body
    shift
    body=$(
        IFS=,
        echo "$*"
    )
    printf '[%s]\n' "$body" >"$STUB_DIR/page${n}.json"
}

reset_all() {
    mkdir -p "$STUB_DIR"
    find "$STUB_DIR" -mindepth 1 -delete
    page 1
    : >"$STUB_CALLS"
    STUB_FAIL=""
    export STUB_FAIL
}

# スクリプトを流し、終了コードを RC、標準出力を OUT、標準エラーを ERR に入れる
run() {
    bash "$SCRIPT" "$@" >"$WORK/out.txt" 2>"$WORK/err.txt"
    RC=$?
    OUT=$(cat "$WORK/out.txt")
    ERR=$(cat "$WORK/err.txt")
}

# 判定できた場合の確かめ。引数: 期待する標準出力 期待する判定
expect_verdict() {
    expect_eq "終了コード" "$RC" 0
    expect_eq "標準出力" "$OUT" "$1"
    expect_eq "標準エラーの判定" "$ERR" "Owner review verdict: $2"
}

# 判定不能の場合の確かめ
expect_unknown() {
    expect_eq "終了コード" "$RC" 2
    expect_eq "標準出力が空" "$OUT" ""
}

if want approved; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict true APPROVED
    expect_eq "gh に渡す引数" "$(cat "$STUB_CALLS")" "api repos/owner/repo/pulls/42/reviews --paginate --slurp"
fi

if want no-reviews; then
    reset_all
    run "$PR" "$HEAD"
    expect_verdict false NONE
fi

if want approved-old-commit; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$OLD" 2026-01-01T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false NONE
fi

if want changes-requested-after-approval; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 DogisRiki CHANGES_REQUESTED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false CHANGES_REQUESTED
fi

if want approval-after-changes-requested; then
    reset_all
    page 1 "$(review 1 DogisRiki CHANGES_REQUESTED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 DogisRiki APPROVED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict true APPROVED
fi

if want dismissed-after-approval; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 DogisRiki DISMISSED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false DISMISSED
fi

if want comment-after-approval; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 DogisRiki COMMENTED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict true APPROVED
fi

if want other-user-approval; then
    reset_all
    page 1 "$(review 1 someone-else APPROVED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 'DogisRiki-bot' APPROVED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false NONE
fi

if want owner-name-case-differs; then
    reset_all
    page 1 "$(review 1 dogisriki APPROVED "$HEAD" 2026-01-01T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false NONE
fi

if want other-user-changes-requested-later; then
    reset_all
    page 1 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)" \
        "$(review 2 someone-else CHANGES_REQUESTED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict true APPROVED
fi

if want approval-on-second-page; then
    reset_all
    page 1 "$(review 1 DogisRiki CHANGES_REQUESTED "$HEAD" 2026-01-01T00:00:00Z)"
    page 2 "$(review 2 DogisRiki APPROVED "$HEAD" 2026-01-02T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict true APPROVED
fi

if want later-verdict-on-first-page; then
    reset_all
    page 1 "$(review 2 DogisRiki CHANGES_REQUESTED "$HEAD" 2026-01-02T00:00:00Z)"
    page 2 "$(review 1 DogisRiki APPROVED "$HEAD" 2026-01-01T00:00:00Z)"
    run "$PR" "$HEAD"
    expect_verdict false CHANGES_REQUESTED
fi

if want gh-fails; then
    reset_all
    STUB_FAIL=1
    export STUB_FAIL
    run "$PR" "$HEAD"
    expect_unknown
fi

if want broken-response; then
    reset_all
    echo "<html>not json</html>" >"$STUB_DIR/raw.txt"
    run "$PR" "$HEAD"
    expect_unknown
fi

if want missing-args; then
    reset_all
    run "$PR"
    expect_unknown
    run "" "$HEAD"
    expect_unknown
    run abc "$HEAD"
    expect_unknown
    run "$PR" not-a-sha
    expect_unknown
    expect_eq "gh を呼ばない" "$(cat "$STUB_CALLS")" ""
fi

if want missing-env; then
    reset_all
    GITHUB_REPOSITORY_OWNER="" run "$PR" "$HEAD"
    expect_unknown
    GITHUB_REPOSITORY="" run "$PR" "$HEAD"
    expect_unknown
    expect_eq "gh を呼ばない" "$(cat "$STUB_CALLS")" ""
fi

finish_tests
