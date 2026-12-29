#!/usr/bin/env bash
# =====================================================================
# status-check-runs.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを実行する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。実行には jq が必要である。
# =====================================================================
set -uo pipefail

GITHUB_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GITHUB_REPOSITORY=example/repo
SCRIPT="$GITHUB_DIR/scripts/status-check-runs.sh"
SHA=0123456789abcdef0123456789abcdef01234567

export FAKE="$WORK/fake"
mkdir -p "$WORK/bin" "$FAKE"
cat >"$WORK/bin/gh" <<'S'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/calls"
[ -e "$FAKE/statuses.json" ] || { echo "HTTP 502" >&2; exit 1; }
cat "$FAKE/statuses.json"
S
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# 使い方: status <id> <名前> <状態> [書き込んだアカウント]
status() {
    jq -nc --argjson id "$1" --arg context "$2" --arg state "$3" --arg login "${4:-github-actions[bot]}" '{
        id: $id, context: $context, state: $state, creator: {login: $login},
        created_at: "2026-12-01T00:00:0\($id % 10)Z", updated_at: "2026-12-01T00:01:0\($id % 10)Z",
        target_url: "https://example.com/run/\($id)"}'
}
# 使い方: pages <ページの JSON の配列>...
pages() { printf '%s\n' "$@" | jq -sc . >"$FAKE/statuses.json"; }
run() {
    : >"$FAKE/calls"
    OUT=$(bash "$SCRIPT" "$@" 2>"$WORK/err")
    STATUS=$?
}

name="状態ごとに、検査の記録の形にする"
if want "$name"; then
    for row in 'success completed "success"' 'failure completed "failure"' 'error completed "failure"' 'pending in_progress null'; do
        read -r state status conclusion <<<"$row"
        pages "[$(status 1 checks-ran "$state")]"
        run "$SHA"
        expect_eq "$name: $state" "$STATUS $(jq -c '[.check_runs[] | [.name, .status, .conclusion, .commit_status]]' <<<"$OUT")" \
            "0 [[\"checks-ran\",\"$status\",$conclusion,\"$state\"]]"
    done
    pages "[$(status 1 checks-ran success)]"
    run "$SHA"
    expect_eq "$name: ほかの欄" "$(jq -c '.check_runs[] | del(.name, .status, .conclusion, .commit_status)' <<<"$OUT")" \
        '{"id":1,"started_at":"2026-12-01T00:00:01Z","completed_at":"2026-12-01T00:01:01Z","details_url":"https://example.com/run/1","app":{"slug":"github-actions"}}'
    pages "[$(status 4 checks-ran pending)]"
    run "$SHA"
    expect_eq "$name: 完了していなければ completed_at は null" "$(jq -c '.check_runs[] | .completed_at' <<<"$OUT")" null
    expect_eq "$name: 1行で出す" "$(wc -l <<<"$OUT" | tr -d ' ')" 1
    expect_eq "$name: head のコミットのステータスを全ページ読む" "$(cat "$FAKE/calls")" \
        "api repos/example/repo/commits/${SHA}/statuses?per_page=100 --paginate --slurp"
fi
name="結果がステータスに書き込まれる検査のほかの名前のステータスは出さない"
if want "$name"; then
    pages "[$(status 2 gitleaks success),$(status 1 checks-ran failure)]"
    run "$SHA"
    expect_eq "$name" "$(jq -c '[.check_runs[] | [.name, .conclusion]]' <<<"$OUT")" '[["checks-ran","failure"]]'
fi
name="同じ名前のステータスは、最新の1つだけを出す"
if want "$name"; then
    pages "[$(status 9 checks-ran success),$(status 5 checks-ran pending)]" "[$(status 3 checks-ran failure)]"
    run "$SHA"
    expect_eq "$name" "$(jq -c '[.check_runs[] | [.id, .name, .conclusion]]' <<<"$OUT")" '[[9,"checks-ran","success"]]'
fi
name="GitHub Actions のトークンのほかが書き込んだステータスは出さない"
if want "$name"; then
    pages "[$(status 9 checks-ran success someone),$(status 5 checks-ran failure)]"
    run "$SHA"
    expect_eq "$name" "$(jq -c '[.check_runs[] | [.id, .conclusion]]' <<<"$OUT")" '[[5,"failure"]]'
    pages "[$(status 9 checks-ran success someone)]"
    run "$SHA"
    expect_eq "$name: 1つも無ければ空の一覧を出す" "$OUT" '{"check_runs":[]}'
fi
name="ステータスが無ければ空の一覧を出す"
if want "$name"; then
    pages "[]"
    run "$SHA"
    expect_eq "$name: 終了コード" "$STATUS" 0
    expect_eq "$name" "$OUT" '{"check_runs":[]}'
fi
name="読めなければ、何も出さずに 1 で終了する"
if want "$name"; then
    rm -f "$FAKE/statuses.json"
    run "$SHA"
    expect_eq "$name: 問い合わせの失敗" "$STATUS:$OUT" "1:"
    echo '{"message": "Not Found"}' >"$FAKE/statuses.json"
    run "$SHA"
    expect_eq "$name: 一覧でない応答" "$STATUS:$OUT" "1:"
    pages '[{"context": "checks-ran"}]'
    run "$SHA"
    expect_eq "$name: 欄の欠けた応答" "$STATUS:$OUT" "1:"
fi
name="引数が head の SHA でなければ、問い合わせずに 1 で終了する"
if want "$name"; then
    pages "[]"
    for args in "" "a/b" "$SHA extra"; do
        # shellcheck disable=SC2086 # 引数を空白で分けて渡す
        run $args
        expect_eq "$name: [$args]" "$STATUS:$OUT:$(cat "$FAKE/calls")" "1::"
    done
fi

finish_tests
