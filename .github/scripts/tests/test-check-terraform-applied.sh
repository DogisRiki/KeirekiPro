#!/usr/bin/env bash
# =====================================================================
# check-terraform-applied.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 一時のリポジトリに terraform の変更のコミットを作り、PATH の先頭に置いた偽の gh が、
# Terraform Apply の実行の一覧を GitHub の API と同じ形で返す。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail
unset GITHUB_REPOSITORY GITHUB_STEP_SUMMARY GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE SKIP_REASON

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-terraform-applied.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

mkdir -p "$WORK/bin" "$WORK/repo/terraform/modules/ses" "$WORK/repo/backend"
cat >"$WORK/bin/gh" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >"$FAKE_LOG"
[ -z "${FAKE_FAIL:-}" ] || { echo "gh: Service Unavailable (HTTP 503)" >&2; exit 1; }
cat "$FAKE_RUNS"
SH
chmod +x "$WORK/bin/gh"

cd "$WORK/repo" || exit 1
git init -q -b main . || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false

# 使い方: commit <変数の名前> <ファイル> <中身> <題名>
commit() {
    printf '%s\n' "$3" >"$2"
    git add -A
    git commit -q -m "$4"
    printf -v "$1" '%s' "$(git rev-parse HEAD)"
}
BASE='' APP='' DOC='' TF='' LATER='' REVERT=''
commit BASE terraform/main.tf 'v1' 'feat: 初めの構成 (#1)'
commit APP backend/main.go 'v1' 'feat: アプリの変更 (#2)'
commit DOC terraform/CLAUDE.md 'v1' 'docs: 作業の決まり (#3)'
printf 'v1\n' >terraform/.tflint.hcl
printf 'v1\n' >terraform/.checkov.yaml
printf 'v1\n' >terraform/modules/ses/README.md
git add -A && git commit -q -m 'chore: 検査の設定 (#4)'
DOC=$(git rev-parse HEAD)
commit TF terraform/modules/ses/main.tf 'v1' 'feat: キューを足す <b>& (#5)'
commit LATER backend/main.go 'v2' 'feat: キューを読む (#6)'
git rm -q terraform/modules/ses/main.tf && git commit -q -m 'revert: キューを消す (#7)'
REVERT=$(git rev-parse HEAD)

# 使い方: apply_run <コミット> <始まった時刻> [ブランチ] [結果]
apply_run() {
    printf '{"head_sha":"%s","html_url":"https://example.test/run-%s","run_started_at":"%s","head_branch":"%s","conclusion":"%s"}' \
        "$1" "${1:0:7}" "$2" "${3:-main}" "${4:-success}"
}
# 使い方: run <本番に出すコミット> <実行の一覧(カンマ区切りの JSON)> [理由]
run() {
    printf '{"workflow_runs":[%s]}' "$2" >"$WORK/runs.json"
    : >"$WORK/summary.md"
    PATH="$WORK/bin:$PATH" FAKE_RUNS="$WORK/runs.json" FAKE_LOG="$WORK/gh.log" FAKE_FAIL="${FAKE_FAIL:-}" \
        GH_TOKEN=dummy GITHUB_REPOSITORY=owner/repo GITHUB_STEP_SUMMARY="$WORK/summary.md" SKIP_REASON="${3:-}" \
        bash "$SCRIPT" "$1" >"$WORK/out.log" 2>&1
    RC=$?
    SUMMARY=$(cat "$WORK/summary.md")
    OUT=$(cat "$WORK/out.log")
}
# 使い方: has <名前> <全体> <含むはずの文字列> / lacks <名前> <全体> <含まないはずの文字列>
has() { if [[ "$2" == *"$3"* ]]; then ok "$1"; else ng "$1(無い文字列: [$3] 全体: [$2])"; fi; }
lacks() { if [[ "$2" != *"$3"* ]]; then ok "$1"; else ng "$1(あった文字列: [$3])"; fi; }

T1=2026-12-14T10:00:00Z T2=2026-12-15T10:00:00Z

if want stops-on-unapplied; then
    run "$LATER" "$(apply_run "$BASE" $T1)"
    expect_eq "適用していない変更があれば止まる" "$RC" 1
    has "先に Terraform Apply を動かすよう出す" "$SUMMARY" "## 先に Terraform Apply を動かしてください"
    has "止まった理由をログにも出す" "$OUT" "::error::先に Terraform Apply を動かしてください"
    has "terraform を変えたコミットを出し、HTML の記号を文字にする" "$SUMMARY" "[\`${TF:0:8}\`](https://github.com/owner/repo/commit/${TF}) feat: キューを足す &lt;b&gt;&amp; (#5)"
    lacks "アプリだけのコミットを出さない" "$SUMMARY" "(#6)"
    lacks "文書だけのコミットを出さない" "$SUMMARY" "(#3)"
    has "main の成功した実行だけを問い合わせる" "$(cat "$WORK/gh.log")" "workflows/terraform-apply.yaml/runs?branch=main&status=success"
fi

if want passes-when-applied; then
    run "$LATER" "$(apply_run "$TF" $T1)"
    expect_eq "適用済みなら進む" "$RC" 0
    expect_eq "適用済みなら Summary に何も出さない" "$SUMMARY" ""
    run "$LATER" "$(apply_run "$LATER" $T1)"
    expect_eq "同じコミットを適用済みなら進む" "$RC" 0
fi

if want ignores-docs-and-lint-config; then
    run "$DOC" "$(apply_run "$APP" $T1)"
    expect_eq "文書と検査の設定だけの変更では止まらない" "$RC" 0
fi

if want rollback-to-older-commit; then
    run "$APP" "$(apply_run "$LATER" $T1)"
    expect_eq "適用したコミットより古いコミットを出すときは止まらない" "$RC" 0
fi

if want reverted-change; then
    run "$REVERT" "$(apply_run "$APP" $T1)"
    expect_eq "変えてから元に戻した設定では止まらない" "$RC" 0
fi

if want picks-latest-started; then
    run "$LATER" "$(apply_run "$BASE" $T2),$(apply_run "$TF" $T1)"
    expect_eq "古い実行をやり直したあとは、そのコミットと比べる" "$RC" 1
    run "$LATER" "$(apply_run "$BASE" $T1),$(apply_run "$TF" $T2)"
    expect_eq "並び順によらず、最後に始まった実行と比べる" "$RC" 0
    run "$LATER" "$(apply_run "$TF" $T2 main failure),$(apply_run "$TF" $T2 topic),$(apply_run "$BASE" $T1)"
    expect_eq "失敗した実行と main のほかの実行を、適用済みに数えない" "$RC" 1
fi

if want no-apply-run; then
    run "$LATER" ""
    expect_eq "成功した Terraform Apply が無ければ止まる" "$RC" 1
    has "見つからないことを出す" "$SUMMARY" "成功した Terraform Apply の実行が見つかりません"
fi

if want reason-given; then
    run "$LATER" "$(apply_run "$BASE" $T1)" $'  使わない部品を消すため <i>\n## 見出し  '
    expect_eq "理由があれば進む" "$RC" 0
    has "理由を1行で、HTML の記号を文字にして出す" "$SUMMARY" "- 書かれた理由: 使わない部品を消すため &lt;i&gt; ## 見出し"$'\n'
    has "理由で進むときも、変更したコミットを出す" "$SUMMARY" "(#5)"
    lacks "理由で進むときは、止めた文を出さない" "$SUMMARY" "先に Terraform Apply を動かしてください"
    run "$LATER" "$(apply_run "$BASE" $T1)" $' \t '
    expect_eq "空白だけの理由では進まない" "$RC" 1
    run "$LATER" "$(apply_run "$TF" $T1)" "理由"
    expect_eq "適用済みなら、理由があっても Summary に何も出さない" "$RC/$SUMMARY" "0/"
fi

if want undecidable; then
    FAKE_FAIL=1 run "$LATER" ""
    expect_eq "実行の一覧を読めなければ 2 で終わる" "$RC" 2
    run "$LATER" "$(apply_run "$BASE" $T1)"
    printf '{"message":"x"}' >"$WORK/runs.json"
    PATH="$WORK/bin:$PATH" FAKE_RUNS="$WORK/runs.json" FAKE_LOG="$WORK/gh.log" GH_TOKEN=dummy GITHUB_REPOSITORY=owner/repo \
        bash "$SCRIPT" "$LATER" >/dev/null 2>&1
    expect_eq "実行の一覧の形が違えば 2 で終わる" "$?" 2
    run "$LATER" "$(apply_run "$(printf 'f%.0s' {1..40})" $T1)"
    expect_eq "適用したコミットが履歴に無ければ 2 で終わる" "$RC" 2
    run "$(printf 'e%.0s' {1..40})" "$(apply_run "$BASE" $T1)"
    expect_eq "出すコミットが履歴に無ければ 2 で終わる" "$RC" 2
    run main "$(apply_run "$BASE" $T1)"
    expect_eq "番号でない引数は 2 で終わる" "$RC" 2
fi

finish_tests
