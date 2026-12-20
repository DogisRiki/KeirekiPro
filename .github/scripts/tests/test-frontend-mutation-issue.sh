#!/usr/bin/env bash
# =====================================================================
# frontend-mutation-issue.sh(変異テストの結果から Issue を作るスクリプト)の自動テスト
#
# gh を偽物に替える。偽の gh は、場合ごとに $FAKE_DIR/api に置いた JSON を API の答えとして返し、
# $FAKE_DIR/artifacts に置いたフォルダを成果物として取り出し、呼ばれた引数を $FAKE_DIR/gh.log に記録する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
#
# コンテナで流すコマンド(作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq coreutils tzdata >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-frontend-mutation-issue.sh'
# apk add の tzdata は、提案する作業の Issue の日を日本の時刻で求める場合のために入れる。
# alpine には時間帯の情報が無く、TZ=Asia/Tokyo を指定しても、エラーも警告も出さずに UTC の時刻で日が求められるためである。
# 場合を1つだけ流すときは、docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(cd "$TESTS_DIR/.." && pwd)/frontend-mutation-issue.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

REPO_NAME=owner/repo
SHA_A=0123456789abcdef0123456789abcdef01234567
SHA_B=89abcdef0123456789abcdef0123456789abcdef

# --- 偽の gh ---------------------------------------------------------------------

mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_DIR/gh.log"
[ -z "${FAKE_SLEEP:-}" ] || sleep "$FAKE_SLEEP"
if [ "$1" = run ] && [ "$2" = download ]; then
    name="" dir=""
    shift 2
    while [ "$#" -gt 0 ]; do
        case $1 in
        -n) name=$2; shift 2 ;;
        -D) dir=$2; shift 2 ;;
        *) shift ;;
        esac
    done
    [ -n "$name" ] && [ -d "$FAKE_DIR/artifacts/$name" ] || exit 1
    mkdir -p "$dir" && cp -R "$FAKE_DIR/artifacts/$name/." "$dir/"
    exit
fi
if [ "$1" = api ]; then
    shift
    path=""
    for a in "$@"; do
        case $a in -*) ;; *) [ -n "$path" ] || path=$a ;; esac
    done
    f="$FAKE_DIR/api/$(printf '%s' "$path" | tr '/?&=' '____')"
    [ -f "$f" ] || exit 1
    cat "$f"
    exit
fi
exit 1
EOF
chmod +x "$WORK/bin/gh"
export FAKE_DIR="$WORK/fake"
export PATH="$WORK/bin:$PATH"
export GITHUB_REPOSITORY=$REPO_NAME

# 使い方: reset_fake。場合ごとに、偽の gh の答えと記録を空にする
reset_fake() {
    rm -rf "$FAKE_DIR"
    mkdir -p "$FAKE_DIR/api" "$FAKE_DIR/artifacts"
    : >"$FAKE_DIR/gh.log"
}

# 使い方: api_resp <API のパス> <JSON>。偽の gh がそのパスで返す JSON を置く
api_resp() { printf '%s\n' "$2" >"$FAKE_DIR/api/$(printf '%s' "$1" | tr '/?&=' '____')"; }

# 使い方: artifact <成果物の名前> <result.json の中身>
artifact() { mkdir -p "$FAKE_DIR/artifacts/$1" && printf '%s\n' "$2" >"$FAKE_DIR/artifacts/$1/result.json"; }

# 使い方: run_issue <引数>…。標準出力を OUT、終了コードを RC に入れる
run_issue() {
    OUT=$(bash "$SCRIPT" "$@" 2>"$WORK/stderr")
    RC=$?
}

# 使い方: pass_run <run_id> <head_sha> [<attempt>]。検査のワークフローの、成功で終わった pull_request の実行
pass_run() {
    api_resp "repos/$REPO_NAME/actions/runs/$1" \
        "{\"id\":$1,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$2\",\"run_attempt\":${3:-1}}"
}

# --- resolve-push ----------------------------------------------------------------

if want "resolve-push: マージのコミットから PR を選ぶ"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[
        {\"number\":10,\"merged_at\":null,\"merge_commit_sha\":\"$SHA_A\"},
        {\"number\":11,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_B\"},
        {\"number\":12,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_A\"}]"
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "マージされ、マージのコミットが同じ PR の番号" "$OUT" 12
    expect_eq "コミットの PR の一覧を読む" "$(cat "$FAKE_DIR/gh.log")" "api repos/$REPO_NAME/commits/$SHA_A/pulls"
fi

if want "resolve-push: 合う PR が無ければ何も書かない"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[
        {\"number\":10,\"merged_at\":null,\"merge_commit_sha\":\"$SHA_A\"},
        {\"number\":11,\"merged_at\":\"2026-12-20T00:00:00Z\",\"merge_commit_sha\":\"$SHA_B\"}]"
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "何も書かない" "$OUT" ""
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[]"
    run_issue resolve-push "$SHA_A"
    expect_eq "PR の無いコミットでも終了コードが0" "$RC" 0
    expect_eq "PR の無いコミットでは何も書かない" "$OUT" ""
fi

if want "resolve-push: API の失敗で1で終わる"; then
    reset_fake
    run_issue resolve-push "$SHA_A"
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    expect_eq "理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: コミット $SHA_A の PR を読めません"
fi

# --- resolve-run -----------------------------------------------------------------

if want "resolve-run: 成果物の PR の番号を書く"; then
    reset_fake
    pass_run 500 "$SHA_A" 2
    artifact frontend-mutation-diff-result-2 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    run_issue resolve-run 500
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "PR の番号" "$OUT" 42
    if grep -qx -- "run download 500 -R $REPO_NAME -n frontend-mutation-diff-result-2 -D .*" "$FAKE_DIR/gh.log"; then
        ok "実行の run_attempt の成果物を取り出す"
    else
        ng "実行の run_attempt の成果物を取り出す(記録: [$(cat "$FAKE_DIR/gh.log")])"
    fi
fi

if want "resolve-run: head.sha の違う成果物の番号を捨てる"; then
    reset_fake
    pass_run 500 "$SHA_A"
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_B\"}}"
    run_issue resolve-run 500
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "何も書かない" "$OUT" ""
fi

if want "resolve-run: 検査のワークフローでない実行を捨てる"; then
    reset_fake
    api_resp "repos/$REPO_NAME/actions/runs/500" \
        "{\"id\":500,\"path\":\".github/workflows/ci.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    run_issue resolve-run 500
    expect_eq "ほかのワークフローでは終了コードが0" "$RC" 0
    expect_eq "ほかのワークフローでは何も書かない" "$OUT" ""
    expect_eq "ほかのワークフローでは成果物を取り出さない" "$(grep -c 'run download' "$FAKE_DIR/gh.log")" 0
    api_resp "repos/$REPO_NAME/actions/runs/500" \
        "{\"id\":500,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"push\",\"status\":\"completed\",\"conclusion\":\"success\",\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
    run_issue resolve-run 500
    expect_eq "pull_request でない実行では終了コードが0" "$RC" 0
    expect_eq "pull_request でない実行では何も書かない" "$OUT" ""
fi

if want "resolve-run: 成功でない実行を捨てる"; then
    reset_fake
    artifact frontend-mutation-diff-result-1 '{"pr":42}'
    api_resp "repos/$REPO_NAME/pulls/42" "{\"number\":42,\"head\":{\"sha\":\"$SHA_A\"}}"
    for conclusion in failure cancelled null; do
        [ "$conclusion" = null ] && c=null || c="\"$conclusion\""
        api_resp "repos/$REPO_NAME/actions/runs/500" \
            "{\"id\":500,\"path\":\".github/workflows/frontend-mutation-diff.yaml\",\"event\":\"pull_request\",\"status\":\"completed\",\"conclusion\":$c,\"head_sha\":\"$SHA_A\",\"run_attempt\":1}"
        run_issue resolve-run 500
        expect_eq "$conclusion では終了コードが0" "$RC" 0
        expect_eq "$conclusion では何も書かない" "$OUT" ""
    done
    expect_eq "成果物を取り出さない" "$(grep -c 'run download' "$FAKE_DIR/gh.log")" 0
fi

if want "resolve-run: 成果物を取り出せなければ1で終わる"; then
    reset_fake
    pass_run 500 "$SHA_A"
    run_issue resolve-run 500
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    expect_eq "取り出せない理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 実行 500 の成果物 frontend-mutation-diff-result-1 を取り出せません"
    artifact frontend-mutation-diff-result-1 '{"pr":"42; x"}'
    run_issue resolve-run 500
    expect_eq "pr が番号でなければ終了コードが1" "$RC" 1
    expect_eq "pr が番号でなければ何も書かない" "$OUT" ""
    expect_eq "pr が番号でない理由" "$(cat "$WORK/stderr")" "frontend-mutation-issue.sh: 実行 500 の result.json の pr が PR の番号ではありません"
    expect_eq "pr が番号でなければ PR を読まない" "$(grep -c "pulls/" "$FAKE_DIR/gh.log")" 0
fi

# --- gh の打ち切り ----------------------------------------------------------------

if want "gh が返らなければ打ち切って1で終わる"; then
    reset_fake
    api_resp "repos/$REPO_NAME/commits/$SHA_A/pulls" "[]"
    start=$(date +%s)
    OUT=$(FAKE_SLEEP=30 FMD_GH_TIMEOUT=1 bash "$SCRIPT" resolve-push "$SHA_A" 2>"$WORK/stderr")
    RC=$?
    expect_eq "終了コードが1" "$RC" 1
    expect_eq "何も書かない" "$OUT" ""
    if [ $(($(date +%s) - start)) -lt 20 ]; then ok "待ち続けない"; else ng "待ち続けない"; fi
fi

# --- 入口 ------------------------------------------------------------------------

if want "引数の誤りで終了コード2を返す"; then
    reset_fake
    run_issue
    expect_eq "サブコマンドが無い" "$RC" 2
    run_issue unknown
    expect_eq "知らないサブコマンド" "$RC" 2
    run_issue resolve-push abc
    expect_eq "resolve-push の sha が40桁の16進数でない" "$RC" 2
    run_issue resolve-push
    expect_eq "resolve-push の引数が無い" "$RC" 2
    run_issue resolve-run 0x1
    expect_eq "resolve-run の番号が数でない" "$RC" 2
    OUT=$(GITHUB_REPOSITORY='' bash "$SCRIPT" resolve-push "$SHA_A" 2>/dev/null)
    expect_eq "GITHUB_REPOSITORY が無い" "$?" 2
    expect_eq "引数の誤りでは gh を呼ばない" "$(wc -l <"$FAKE_DIR/gh.log" | tr -d ' ')" 0
fi

finish_tests
