#!/usr/bin/env bash
# =====================================================================
# lib-notice-comment.sh の自動テスト(guardrails CI の script-tests から実行)
#
# gh をスタブし、目印つきの知らせのコメントを「同じ目印が無いときだけ」付けること、
# 目印を数える相手が知らせの作成者だけであること、メンションの
# 有無、コメントの一覧を読めないときに付けないこと、最新の知らせの種類の取り出しを
# 検証する。
#
# スタブは lib-test-fake-comments.sh のものを使う。
# コメントの一覧は REST の応答の形(.user.login が github-actions[bot])で返す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
#
# ライブラリは呼び出し側と同じ厳しい設定(set -Eeuo pipefail と ERR の trap)の
# 下で source して呼ぶ。関数の中の失敗が呼び出し側の trap に漏れないことを
# 確かめるため。
# =====================================================================
set -uo pipefail

LIB="$(cd "$(dirname "$0")/.." && pwd)/lib-notice-comment.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
# shellcheck source=.github/scripts/tests/lib-test-fake-comments.sh
. "$(dirname "$0")/lib-test-fake-comments.sh"
# shellcheck source=.github/scripts/tests/lib-test-strict-call.sh
. "$(dirname "$0")/lib-test-strict-call.sh"

BOT="github-actions[bot]"
MARKER="<!-- auto-merge-notice kind=failed head=abc123 -->"

# 使い方: pages <1ページ目の要素...> [-- <2ページ目の要素...>]
# gh api --paginate(--slurp なし)は、ページごとの配列を続けて出力する。
pages() {
    local -a cur=()
    local a
    for a in "$@"; do
        if [ "$a" = "--" ]; then
            printf '%s\n' "${cur[@]}" | jq -cs '.'
            cur=()
        else
            cur+=("$a")
        fi
    done
    if [ "${#cur[@]}" -gt 0 ]; then
        printf '%s\n' "${cur[@]}" | jq -cs '.'
    else
        printf '[]\n'
    fi
}

reset() {
    printf '[]\n' >"$WORK/comments.json"
    printf 'PR #12 の自動マージを予約できませんでした。\n\nしてほしいこと: 調べてください。\n' >"$WORK/body.md"
    unset STUB_FAIL_ON
    export GH_TOKEN="dummy" GITHUB_REPOSITORY="owner/repo" GITHUB_REPOSITORY_OWNER="owner"
    : >"$CALLS"
    rm -f "$WORK"/bodies/*.txt
}

# 使い方: check_post_count <期待する件数> <説明>
check_post_count() {
    local got
    got=$(grep -cE -- '^api -X POST ' "$CALLS" || true)
    if [ "$got" -eq "$1" ]; then
        pass "$2"
    else
        fail "$2 (期待 $1 件 / 実際 ${got} 件)"
        echo "     実際: $(tr '\n' '|' <"$CALLS")"
    fi
}

# 使い方: check_posted_body <期待する本文のファイル> <説明>
# 最初のコメントの呼び出しに渡された本文が、期待と1バイトも違わないことを確かめる。
check_posted_body() {
    local n f=""
    n=$(grep -nE -- '^api -X POST ' "$CALLS" | head -n 1 | cut -d: -f1)
    if [ -n "$n" ] && [ -f "$WORK/bodies/${n}.txt" ]; then
        f="$WORK/bodies/${n}.txt"
    fi
    if [ -n "$f" ] && cmp -s "$f" "$1"; then
        pass "$2"
    else
        fail "$2"
        [ -z "$f" ] || echo "     実際: $(tr '\n' '|' <"$f")"
        echo "     期待: $(tr '\n' '|' <"$1")"
    fi
}

POST_RE='^api -X POST '

check_source_only
# shellcheck disable=SC2016 # $1 は、起動する bash の中で展開させる
run_shell 'set -uo pipefail; source "$1"; notice_post abc x y z; echo "呼び出し元が続く"'
if grep -qF "呼び出し元が続く" "$OUT"; then
    pass "関数は失敗しても exit せず、呼び出し元が続く"
else
    fail "関数は失敗しても exit せず、呼び出し元が続く"
fi

echo "--- 目印が無ければ付ける(要件 2.8・5.3) ---"
reset
pages "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "関係のないコメント")" >"$WORK/comments.json"
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "目印のコメントが無ければ付けて 0 を返す"
check_called '^api --paginate repos/owner/repo/issues/12/comments$' "コメントの一覧は REST の Issue コメントの一覧をページ送りで読む"
check_called '^api -X POST repos/owner/repo/issues/12/comments -F body=@' "指定の番号にコメントする"
check_post_count 1 "コメントは1回だけ"
printf '@owner PR #12 の自動マージを予約できませんでした。\n\nしてほしいこと: 調べてください。\n\n%s\n' "$MARKER" >"$WORK/expected.md"
check_posted_body "$WORK/expected.md" "mention が yes なら先頭行の頭に所有者へのメンションを付け、末尾に目印を付ける"
check_out "" "標準出力には何も出さない(呼び出し側の result= の行を汚さない)"
others=$(grep -vE '^api (--paginate|-X POST) repos/owner/repo/issues/12/comments( |$)' "$CALLS" || true)
if [ -z "$others" ]; then
    pass "指定の番号のコメントの一覧とコメントのほかに gh を呼ばない"
else
    fail "指定の番号のコメントの一覧とコメントのほかに gh を呼ばない (${others})"
fi
printf 'PR #12 の自動マージを予約できませんでした。\n\nしてほしいこと: 調べてください。\n' >"$WORK/body-original.md"
if cmp -s "$WORK/body.md" "$WORK/body-original.md"; then
    pass "渡した本文のファイルを書き換えない"
else
    fail "渡した本文のファイルを書き換えない"
fi

reset
run_strict notice_post 12 "$MARKER" "$WORK/body.md" no
check_exit 0 "コメントが1件も無い PR にも付けて 0 を返す"
printf 'PR #12 の自動マージを予約できませんでした。\n\nしてほしいこと: 調べてください。\n\n%s\n' "$MARKER" >"$WORK/expected.md"
check_posted_body "$WORK/expected.md" "mention が no ならメンションを付けない(本文と目印だけ)"
if grep -qF "@owner" "$WORK"/bodies/*.txt 2>/dev/null; then
    fail "mention が no のコメントに所有者へのメンションが無い"
else
    pass "mention が no のコメントに所有者へのメンションが無い"
fi

echo "--- 目印があれば付けない(要件 2.8・5.3) ---"
reset
pages "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "@owner 予約できませんでした。

${MARKER}")" >"$WORK/comments.json"
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "同じ目印のコメントが既にあれば 0 を返す"
check_not_called "$POST_RE" "同じ目印のコメントが既にあれば付けない"

reset
pages "$(comment 1 someone 2026-01-01T00:00:00Z "1ページ目")" -- \
    "$(comment 2 "$BOT" 2026-01-02T00:00:00Z "本文 ${MARKER}")" >"$WORK/comments.json"
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "目印が2ページ目にあっても 0 を返す"
check_not_called "$POST_RE" "目印が2ページ目にあっても見つけて付けない"

echo "--- 2度続けて呼んでも知らせは1件(要件 2.8・5.3) ---"
reset
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
posted=""
for f in "$WORK"/bodies/*.txt; do
    [ -f "$f" ] && posted="$f"
done
if [ -n "$posted" ]; then
    pages "$(comment 5 "$BOT" 2026-01-03T00:00:00Z "$(cat "$posted")")" >"$WORK/comments.json"
fi
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "1度目に付けたコメントが一覧にあれば、2度目は 0 を返す"
check_post_count 1 "1度目に付けたコメントを2度目が見つけ、知らせを増やさない"

echo "--- 別の目印・他人が書いた目印は数えない(目印の偽装) ---"
reset
pages "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "<!-- auto-merge-notice kind=failed head=000000 -->")" \
    "$(comment 2 "$BOT" 2026-01-01T00:00:00Z "<!-- auto-merge-notice kind=stopped head=abc123 -->")" >"$WORK/comments.json"
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "別のコミット・別の種類の目印しか無ければ付けて 0 を返す"
check_post_count 1 "別のコミット・別の種類の目印は同じ知らせとして数えない"

reset
pages "$(comment 1 someone 2026-01-01T00:00:00Z "$MARKER")" \
    "$(comment 2 github-actions 2026-01-01T00:00:00Z "$MARKER")" \
    "$(comment 3 owner 2026-01-01T00:00:00Z "$MARKER")" >"$WORK/comments.json"
run_strict notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 0 "他人が同じ目印を書いていても付けて 0 を返す"
check_post_count 1 "他人(名前が似た利用者・所有者を含む)が書いた同じ目印は数えない"

echo "--- コメントの一覧を読めないときは付けない ---"
reset
export STUB_FAIL_ON=list
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントの一覧を取れなければ 1 を返す"
check_not_called "$POST_RE" "コメントの一覧を取れなければ付けない(重複を作らない)"

reset
printf 'not json' >"$WORK/comments.json"
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントの一覧を解釈できなければ 1 を返す"
check_not_called "$POST_RE" "コメントの一覧を解釈できなければ付けない"

reset
printf '{"message": "Not Found"}\n' >"$WORK/comments.json"
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントの一覧が配列でなければ 1 を返す"
check_not_called "$POST_RE" "コメントの一覧が配列でなければ付けない"

reset
: >"$WORK/comments.json"
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントの一覧の応答が空なら 1 を返す"
check_not_called "$POST_RE" "コメントの一覧の応答が空なら付けない"

reset
printf '[{"id": 1, "body": 5}]\n' >"$WORK/comments.json"
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントの形が想定と違えば 1 を返す"
check_not_called "$POST_RE" "コメントの形が想定と違えば付けない"

echo "--- コメントを付けられない・引数や環境変数の不足 ---"
reset
export STUB_FAIL_ON=post
run_rc notice_post 12 "$MARKER" "$WORK/body.md" yes
check_exit 1 "コメントに失敗したら 1 を返す"

reset
run_rc notice_post abc "$MARKER" "$WORK/body.md" yes
check_exit 1 "番号が数字でなければ 1 を返す"
check_not_called '.' "番号が不正なら gh を呼ばない"

reset
run_rc notice_post 12 "" "$WORK/body.md" yes
check_exit 1 "目印が空なら 1 を返す"
check_not_called '.' "目印が空なら gh を呼ばない"

reset
run_rc notice_post 12 "$MARKER" "$WORK/missing.md" yes
check_exit 1 "本文のファイルが無ければ 1 を返す"
check_not_called '.' "本文のファイルが無ければ gh を呼ばない"

reset
run_rc notice_post 12 "$MARKER" "$WORK/body.md" maybe
check_exit 1 "mention が yes でも no でもなければ 1 を返す"
check_not_called '.' "mention が不正なら gh を呼ばない"

for v in GH_TOKEN GITHUB_REPOSITORY GITHUB_REPOSITORY_OWNER; do
    reset
    unset "$v"
    run_rc notice_post 12 "$MARKER" "$WORK/body.md" no
    check_exit 1 "${v} が無ければ 1 を返す"
    check_not_called '.' "${v} が無ければ gh を呼ばない"
done

echo "--- 最新の知らせの種類を取り出す ---"
# 一覧の並びと作成日時の順をわざとずらし、作成日時で新旧を比べることを確かめる
reset
pages "$(comment 4 "$BOT" 2026-01-04T00:00:00Z "@owner 止めました。

<!-- auto-merge-notice kind=stopped head=def456 -->")" \
    "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "<!-- auto-merge-notice kind=failed head=abc123 -->")" -- \
    "$(comment 3 "$BOT" 2026-01-03T00:00:00Z "予約が付きました。

<!-- auto-merge-notice kind=resolved head=abc123 -->")" \
    "$(comment 2 "$BOT" 2026-01-02T00:00:00Z "目印の無いコメント")" >"$WORK/comments.json"
run_strict notice_last_kind 12 auto-merge-notice
check_exit 0 "一覧を読めれば 0 を返す"
check_out "stopped" "作成日時がいちばん新しい知らせの kind を出す(ページをまたぐ)"
check_called '^api --paginate repos/owner/repo/issues/12/comments$' "種類の取り出しも REST の Issue コメントの一覧で読む"
check_not_called "$POST_RE" "種類の取り出しでは何も書き込まない"

reset
pages "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "<!-- auto-merge-notice kind=failed head=abc123 -->")" \
    "$(comment 2 someone 2026-01-05T00:00:00Z "<!-- auto-merge-notice kind=resolved head=abc123 -->")" \
    "$(comment 3 "$BOT" 2026-01-06T00:00:00Z "<!-- issue-close-notice pr=12 kind=refs-only -->")" \
    "$(comment 4 "$BOT" 2026-01-07T00:00:00Z "<!-- auto-merge-notice-extra kind=other head=abc123 -->")" >"$WORK/comments.json"
run_strict notice_last_kind 12 auto-merge-notice
check_out "failed" "他人が書いた目印と、接頭辞が違う目印は数えない"
run_strict notice_last_kind 12 issue-close-notice
check_out "refs-only" "kind が目印の途中にあっても、ハイフンを含んでいても取り出す"

reset
pages "$(comment 1 "$BOT" 2026-01-01T00:00:00Z "関係のないコメント")" >"$WORK/comments.json"
run_strict notice_last_kind 12 auto-merge-notice
check_exit 0 "知らせが無くても 0 を返す"
check_out "" "知らせが無ければ何も出さない"

reset
export STUB_FAIL_ON=list
run_rc notice_last_kind 12 auto-merge-notice
check_exit 1 "種類の取り出しで一覧を取れなければ 1 を返す"
check_out "" "一覧を取れなければ何も出さない"

reset
printf '{"message": "Not Found"}\n' >"$WORK/comments.json"
run_rc notice_last_kind 12 auto-merge-notice
check_exit 1 "種類の取り出しで一覧が配列でなければ 1 を返す"

reset
run_rc notice_last_kind 12 ""
check_exit 1 "接頭辞が空なら 1 を返す"
check_not_called '.' "接頭辞が空なら gh を呼ばない"

reset
run_rc notice_last_kind 12 'auto.*'
check_exit 1 "接頭辞に英数字・ハイフン・下線以外があれば 1 を返す"
check_not_called '.' "接頭辞が不正なら gh を呼ばない"

reset
run_rc notice_last_kind abc auto-merge-notice
check_exit 1 "種類の取り出しで番号が数字でなければ 1 を返す"
check_not_called '.' "種類の取り出しで番号が不正なら gh を呼ばない"

finish_tests
