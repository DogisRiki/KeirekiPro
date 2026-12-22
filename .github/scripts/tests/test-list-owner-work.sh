#!/usr/bin/env bash
# =====================================================================
# list-owner-work.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 一時のリポジトリに main のコミットを作り、PATH の先頭に置いた偽の gh が、
# Production Release の実行とジョブと PR を GitHub の API と同じ形で返す。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail
unset GITHUB_REPOSITORY GITHUB_STEP_SUMMARY GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/list-owner-work.sh"
WORKFLOW="$(cd "$(dirname "$0")/../.." && pwd)/workflows/release.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

# 偽の gh は、API のパスの / と ? を _ に替えた名前のファイルを返す。無ければ 404 で失敗する
mkdir -p "$WORK/bin" "$WORK/api" "$WORK/repo"
cat >"$WORK/bin/gh" <<'SH'
#!/usr/bin/env bash
path="${2#repos/owner/repo/}"
path="${path%%\?*}"
printf '%s\n' "$path" >>"$FAKE_LOG"
cat "$FAKE_API/${path//\//_}" 2>/dev/null || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
SH
chmod +x "$WORK/bin/gh"

cd "$WORK/repo" || exit 1
git init -q -b main . || exit 1
git config user.name test
git config user.email test@example.invalid
SHA=()
for n in 0 1 2 3 4; do
    git commit -q --allow-empty -m "feat: 変更$n (#$n)"
    SHA[n]=$(git rev-parse HEAD)
done

# 使い方: pull <コミットの添字> <本文> [マージしたコミット]
pull() {
    jq -n --arg n "$1" --arg body "$2" --arg merge "${3:-${SHA[$1]}}" \
        '[{number: ($n | tonumber), title: "feat: 変更<\($n)>", html_url: "https://example.test/pull/\($n)", body: $body,
           merged_at: "2026-12-20T00:00:00Z", base: {ref: "main"}, merge_commit_sha: $merge}]' \
        >"$WORK/api/commits_${SHA[$1]}_pulls"
}
# 使い方: releases <id:始まった時刻>... / jobs <id> <ジョブの名前:結果>...
releases() {
    printf '%s\n' "$@" | jq -R 'capture("^(?<id>[0-9]+):(?<t>.*)$") | {id: (.id | tonumber), run_started_at: .t}' |
        jq -s '{workflow_runs: .}' >"$WORK/api/actions_workflows_release.yaml_runs"
}
jobs() {
    local id="$1"
    shift
    printf '%s\n' "$@" | jq -R 'capture("^(?<name>.*):(?<conclusion>[a-z]+)$")' |
        jq -s '{jobs: .}' >"$WORK/api/actions_runs_${id}_jobs"
}
run() {
    : >"$WORK/summary.md"
    : >"$WORK/gh.log"
    PATH="$WORK/bin:$PATH" FAKE_API="$WORK/api" FAKE_LOG="$WORK/gh.log" \
        GH_TOKEN=dummy GITHUB_REPOSITORY=owner/repo GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" "$1" >"$WORK/out.log" 2>&1
    RC=$?
    SUMMARY=$(cat "$WORK/summary.md")
}
has() { if [[ "$2" == *"$3"* ]]; then ok "$1"; else ng "$1(無い文字列: [$3] 全体: [$2])"; fi; }
lacks() { if [[ "$2" != *"$3"* ]]; then ok "$1"; else ng "$1(あった文字列: [$3])"; fi; }
# 前の場合が書いた応答を消し、どの PR にも作業が無い状態から始める
reset() {
    rm -f "$WORK/api/"*
    local n
    for n in 0 1 2 3 4; do pull "$n" "## 概要"; done
    releases 100:2026-12-20T01:00:00Z
    jobs 100 "resolve-source:success" "本番に出したコミット ${SHA[1]}:success"
}

WORK_BODY=$'## 概要\n概要の文\n\n## マージのあとにすること\n\n1. 所有者が Terraform Apply を動かす\n2. 所有者が Production Release を動かす\n\n## 検証の結果\n検証の文'

if want lists-since-previous-release; then
    reset
    pull 1 "${WORK_BODY/Terraform Apply/前に出した作業}"
    pull 2 "$WORK_BODY"
    pull 4 "${WORK_BODY/Terraform Apply/まだ出さない作業}"
    run "${SHA[3]}"
    expect_eq "成功で終わる" "$RC" 0
    has "PR の番号と題名を、HTML の記号を文字にして出す" "$SUMMARY" "### [PR #2](https://example.test/pull/2) feat: 変更&lt;2&gt;"
    has "作業の中身を出す" "$SUMMARY" $'1. 所有者が Terraform Apply を動かす\n2. 所有者が Production Release を動かす'
    lacks "ほかの節を出さない" "$SUMMARY" "検証の文"
    lacks "前回本番に出した PR を出さない" "$SUMMARY" "前に出した作業"
    lacks "今回出すコミットよりあとの PR を出さない" "$SUMMARY" "まだ出さない作業"
    lacks "作業の無い PR を出さない" "$SUMMARY" "PR #3"
fi

if want no-work; then
    reset
    run "${SHA[4]}"
    expect_eq "作業が無くても成功で終わる" "$RC" 0
    has "作業が無いことを出す" "$SUMMARY" "マージのあとにすることが書かれた PR はありません"
fi

if want picks-latest-full-release; then
    reset
    pull 2 "$WORK_BODY"
    releases 200:2026-12-20T02:00:00Z 300:2026-12-20T03:00:00Z 100:2026-12-20T01:00:00Z
    jobs 200 "本番に出したコミット ${SHA[2]}:success"
    jobs 300 "backend-release / deploy:success" "本番に出したコミット ${SHA[3]}:skipped"
    run "${SHA[4]}"
    has "片方だけを出した実行を飛ばし、その前の実行のコミットから調べる" "$SUMMARY" "\`${SHA[2]:0:8}\` のあとから"
    lacks "その実行で本番に出た PR を出さない" "$SUMMARY" "PR #2"
fi

if want rollback; then
    reset
    pull 1 "$WORK_BODY"
    run "${SHA[0]}"
    expect_eq "前回より古いコミットを出すときも成功で終わる" "$RC" 0
    has "古いコミットを出すときは、作業が無いことを出す" "$SUMMARY" "書かれた PR はありません"
fi

if want no-record; then
    reset
    jobs 100 "resolve-source:success" "backend-release / deploy:success"
    pull 0 "$WORK_BODY"
    run "${SHA[4]}"
    expect_eq "前回の記録が無くても成功で終わる" "$RC" 0
    has "記録が無いことを出す" "$SUMMARY" "前回本番に出したコミットの記録が無い"
    has "直近の PR を最初のコミットまで調べる" "$SUMMARY" "PR #0"
fi

if want skips-other-pulls; then
    reset
    pull 2 "$WORK_BODY" "${SHA[4]}"
    run "${SHA[3]}"
    lacks "そのコミットを作っていない PR を出さない" "$SUMMARY" "PR #2"
fi

if want section-edges; then
    reset
    fence='```'
    pull 2 $'## マージのあとにすること\r\n\r\n1. 打つ\r\n\r\n   '"$fence"$'bash\r\n   aws x\r\n## コマンドの中の行\r\n   '"$fence"$'\r\n\r\n### 小さい見出し\r\n<!-- 閉じていないコメント\r\n\r\nRefs: #5\r\nCloses #5\r\n\r\n🤖 Generated with x'
    pull 3 $'## マージのあとにすること\n\n1. 閉じていない\n\n   '"$fence"$'bash\n   aws y'
    pull 4 "$WORK_BODY"
    run "${SHA[4]}"
    has "コードブロックの中の ## を見出しとして読まない" "$SUMMARY" $'## コマンドの中の行\n   '"$fence"$'\n\n### 小さい見出し'
    has "コメントの始まりを文字として出す" "$SUMMARY" "&lt;!-- 閉じていないコメント"
    lacks "Issue の番号の行を出さない" "$SUMMARY" "Closes #5"
    lacks "署名の行を出さない" "$SUMMARY" "Generated with"
    has "閉じていないコードブロックを、同じ字下げで閉じる" "$SUMMARY" $'   aws y\n   '"$fence"$'\n\n### [PR #4]'
    reset
    pull 2 "$(printf '## マージのあとにすること\n'; seq -f '- 作業%g' 1 200)"
    run "${SHA[4]}"
    has "上限までの行を出す" "$SUMMARY" $'- 作業100\n'
    lacks "上限を超えた行を出さない" "$SUMMARY" "作業101"
    has "続きがあることを出す" "$SUMMARY" "続きは PR の本文で読んでください"
fi

if want undecidable; then
    reset
    rm "$WORK/api/commits_${SHA[2]}_pulls"
    run "${SHA[3]}"
    expect_eq "PR を読めなければ 2 で終わる" "$RC" 2
    reset
    rm "$WORK/api/actions_runs_100_jobs"
    run "${SHA[3]}"
    expect_eq "前回の実行のジョブを読めなければ 2 で終わる" "$RC" 2
    run main
    expect_eq "番号でない引数は 2 で終わる" "$RC" 2
fi

if want job-name-matches-workflow; then
    # スクリプトが読むジョブの名前と、release.yaml が付ける名前がずれると、前回の記録がいつも見つからなくなる
    # shellcheck disable=SC2016
    expected='    name: 本番に出したコミット ${{ needs.resolve-source.outputs.deploy_sha }}'
    if grep -qxF "$expected" "$WORKFLOW"; then ok "release.yaml のジョブの名前と同じ形を読む"; else ng "release.yaml に、読むジョブの名前がありません"; fi
fi

finish_tests
