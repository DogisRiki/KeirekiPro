#!/usr/bin/env bash
# =====================================================================
# Dependabot の PR に足すコミットのメッセージの自動テスト
#
# update-pr-branches.yaml と relock-actions.yaml の手順の中身を読み取り、gh などを
# 偽物に差し替えて動かし、docker のほかの Dependabot の PR でだけ、コミットのメッセージに
# [dependabot skip] が入ることを確かめる。外部への問い合わせは行わない。
# =====================================================================
set -uo pipefail

unset GITHUB_REPOSITORY GITHUB_API_URL GITHUB_STEP_SUMMARY GITHUB_OUTPUT

WORKFLOWS="$(cd "$(dirname "$0")/../.." && pwd)/workflows"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

# 使い方: step_script <ワークフロー> <手順の名前>  手順の run の中身を、字下げを外して出す
step_script() {
    awk -v name="- name: $2" '
        { line = $0; sub(/^ +/, "", line) }
        line == name { found = 1; next }
        found && line ~ /^- name: / { exit }
        found && line == "run: |" { indent = index($0, "run:") + 1; body = 1; next }
        body && $0 != "" && match($0, /[^ ]/) <= indent { exit }
        body { print substr($0, indent + 1) }
    ' "$WORKFLOWS/$1"
}
step_script update-pr-branches.yaml "Update out-of-date PR branches" >"$WORK/update.sh"
step_script relock-actions.yaml "Commit lockfile" >"$WORK/relock.sh"
for f in update relock; do
    if [ ! -s "$WORK/$f.sh" ] || ! bash -n "$WORK/$f.sh"; then
        echo "FAIL: ワークフローから手順の中身を読み取れない($f)"
        exit 1
    fi
done

RUN="$WORK/run"
mkdir -p "$WORK/bin" "$RUN/.github/scripts"
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
"api repos/owner/repo/pulls/"*)
    [ -f "${STUB:?}/pull-${2##*/}.json" ] || { echo "gh: Server Error (HTTP 502)" >&2; exit 1; }
    cat "$STUB/pull-${2##*/}.json"
    ;;
"api repos/owner/repo/compare/main..."*) echo "${BEHIND:-2}" ;;
"api -X POST repos/owner/repo/merges "* | "api -X PUT repos/owner/repo/pulls/"*"/update-branch")
    printf '%s\n' "$*" >>"$STUB/writes.log"
    cat "$STUB/reply"
    exit "$(cat "$STUB/reply-rc")"
    ;;
"api graphql --input - --jq "*) cat >"$STUB/graphql.json" ;;
"api --method DELETE /installation/token") ;;
*) echo "stub: unexpected call: $*" >&2; exit 1 ;;
esac
STUB
printf '#!/usr/bin/env bash\ncat >/dev/null\necho x\n' >"$WORK/bin/openssl"
cat >"$WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
[[ "$*" != *"--data @-"* ]] || cat >/dev/null
echo '{"id": 1, "token": "t"}'
STUB
chmod +x "$WORK/bin/"*
# 更新する PR を選ぶスクリプトの代わり。選ばれた番号を環境変数で渡す
cat >"$RUN/.github/scripts/select-prs-to-update.sh" <<'STUB'
printf "%s\n" "$SELECTED"
STUB

# 使い方: set_pull <番号> <作成者> <ブランチ>
set_pull() {
    jq -n --argjson n "$1" --arg a "$2" --arg r "$3" '{number: $n, draft: false, labels: [], user: {login: $a},
        head: {ref: $r, sha: "abc", repo: {full_name: "owner/repo"}}}' >"$WORK/stub/pull-$1.json"
}
# 使い方: set_reply <終了コード> <応答>
set_reply() {
    printf '%s' "$2" >"$WORK/stub/reply"
    echo "$1" >"$WORK/stub/reply-rc"
}
reset_stub() {
    mkdir -p "$WORK/stub"
    rm -f "$WORK/stub/"*
    : >"$WORK/stub/writes.log"
    set_reply 0 '{"sha": "abc"}'
}
# 使い方: run_update <きっかけ> <番号...>
run_update() {
    OUT=$(cd "$RUN" && PATH="$WORK/bin:$PATH" STUB="$WORK/stub" GH_TOKEN=t READ_TOKEN=r REPO=owner/repo \
        EVENT_NAME="$1" HEAD_SHA="" PR_NUMBER="${2%% *}" SELECTED="$2" bash "$WORK/update.sh" 2>&1)
    RC=$?
    WRITES=$(cat "$WORK/stub/writes.log")
}
# 使い方: run_relock <作成者> <ブランチ>
run_relock() {
    OUT=$(PATH="$WORK/bin:$PATH" STUB="$WORK/stub" APP_CLIENT_ID=id APP_PRIVATE_KEY=key AUTHOR="$1" BRANCH="$2" \
        HEAD_SHA=abc LOCKFILE=bG9jaw== GITHUB_REPOSITORY=owner/repo GITHUB_API_URL=https://api.example.test \
        bash "$WORK/relock.sh" 2>&1)
    RC=$?
    HEADLINE=$(jq -r '.variables.input.message.headline' "$WORK/stub/graphql.json" 2>/dev/null)
}
expect_has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else ng "$1(「$3」が無い: $2)"; fi; }

NPM=dependabot/npm_and_yarn/frontend/vite-7.1.2
ACTIONS=dependabot/github_actions/github-actions-cfb82bfe1d
DOCKER=dependabot/docker/docker/db/postgres-84962f8
# checkov の版上げは pip の PR で、ブランチの名前の途中に docker/ が入る
PIP=dependabot/pip/docker/terraform/checkov-3.4.15
BOT='dependabot[bot]'
PLAIN="chore: ワークフローの変更に合わせて actions.lock を作り直す"

for event in push workflow_run pull_request; do
    for ref in "$NPM" "$ACTIONS" "$PIP"; do
        reset_stub
        set_pull 11 "$BOT" "$ref"
        run_update "$event" 11
        expect_eq "$event: $ref への取り込みは、メッセージに [dependabot skip] を入れる" "$RC|$WRITES" \
            "0|api -X POST repos/owner/repo/merges -f base=$ref -f head=main -f commit_message=Merge branch 'main' into $ref [dependabot skip]"
    done
    while read -r author ref; do
        reset_stub
        set_pull 11 "$author" "$ref"
        run_update "$event" 11
        expect_eq "$event: $author の $ref への取り込みは、update-branch のまま変えない" "$RC|$WRITES" \
            "0|api -X PUT repos/owner/repo/pulls/11/update-branch"
    done <<<"$BOT $DOCKER
someone feat/x
someone $NPM"
done

reset_stub
set_pull 11 "$BOT" "$NPM"
set_reply 0 ''
run_update push 11
expect_eq "取り込むものが無い応答は失敗にしない" "$RC|$OUT" "0|すでに最新です: #11"

reset_stub
set_pull 11 "$BOT" "$NPM"
set_reply 1 '{"message":"Merge conflict","status":"409"}gh: Merge conflict (HTTP 409)'
run_update push 11
expect_eq "Dependabot の PR の衝突は、警告だけで失敗にしない" "$RC" 0
expect_has "Dependabot の PR の衝突は、Dependabot が作り直すことを出す" "$OUT" "::warning::#11 は衝突しているため最新化できません。Dependabot が作り直さないときは、解決が要ります。"

reset_stub
set_pull 11 "$BOT" "$DOCKER"
set_reply 1 'gh: merge conflict between base and head (HTTP 422)'
run_update push 11
expect_eq "docker の PR の衝突の警告は変えない" "$RC|$OUT" "0|::warning::#11 は衝突しているため最新化できません。解決が要ります。"

reset_stub
set_pull 11 "$BOT" "$NPM"
set_reply 1 'gh: Resource not accessible by integration (HTTP 403)'
run_update push 11
expect_eq "取り込みの想定外の失敗は、ジョブを失敗にする" "$RC" 1

reset_stub
set_pull 12 "$BOT" "$NPM"
run_update push "11 12"
expect_eq "読めない PR があると失敗にし、残りの PR は取り込む" "$RC|$(grep -c merges <<<"$WRITES")" "1|1"

reset_stub
set_pull 11 "" "$NPM"
set_pull 12 "$BOT" "$NPM"
jq ".user = null" "$WORK/stub/pull-11.json" >"$WORK/stub/tmp" && mv "$WORK/stub/tmp" "$WORK/stub/pull-11.json"
run_update push "11
12"
expect_eq "作成者の欄が空の PR は update-branch で取り込み、残りの PR へ進む" "$RC|$(grep -c update-branch <<<"$WRITES")|$(grep -c merges <<<"$WRITES")" "0|1|1"

for ref in "$ACTIONS" "$NPM" "$PIP"; do
    reset_stub
    run_relock "$BOT" "$ref"
    expect_eq "Relock Actions: $ref のコミットに [dependabot skip] を入れる" "$RC|$HEADLINE" "0|$PLAIN [dependabot skip]"
done
while read -r author ref; do
    reset_stub
    run_relock "$author" "$ref"
    expect_eq "Relock Actions: $author の $ref のコミットのメッセージは変えない" "$RC|$HEADLINE" "0|$PLAIN"
done <<<"$BOT $DOCKER
someone feat/x
someone $ACTIONS"

finish_tests
