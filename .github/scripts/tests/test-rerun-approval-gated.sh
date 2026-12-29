#!/usr/bin/env bash
# =====================================================================
# rerun-approval-gated.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを実行する。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。実行には jq が必要である。
# =====================================================================
set -uo pipefail

GITHUB_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

SCRIPT="$GITHUB_DIR/scripts/rerun-approval-gated.sh"
export GITHUB_REPOSITORY=example/repo GITHUB_REPOSITORY_OWNER=owner
HEAD=1111111111111111111111111111111111111111
OLD=2222222222222222222222222222222222222222
APPROVED_AT=2026-01-01T10:00:00Z
BEFORE=2026-01-01T09:00:00Z
AFTER=2026-01-01T11:00:00Z

# 再実行の呼び出しは、実行の番号を reruns に残す。rerun-error があれば、その中身を出して失敗する。
# 読み取りは、calls に種類を残す
export FAKE="$WORK/fake"
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'S'
#!/usr/bin/env bash
case "$*" in
*"-X POST repos/example/repo/actions/runs/"*"/rerun-failed-jobs"*)
    id=${4#repos/example/repo/actions/runs/}
    echo "${id%%/*}" >>"$FAKE/reruns"
    [ ! -e "$FAKE/rerun-error" ] || { cat "$FAKE/rerun-error" >&2; exit 1; }
    ;;
*"/check-runs?per_page=100&filter=all"*) echo checks >>"$FAKE/calls"; cat "$FAKE/checks.json" ;;
*"/pulls/7/reviews"*) echo reviews >>"$FAKE/calls"; cat "$FAKE/reviews.json" ;;
*"repos/example/repo/pulls/7"*) echo pull >>"$FAKE/calls"; cat "$FAKE/pull.json" ;;
*"/actions/runs?head_sha="*)
    echo runs >>"$FAKE/calls"
    # runs-first.json があれば、1回目の読み取りにだけ使う
    if [ -e "$FAKE/runs-first.json" ]; then
        cat "$FAKE/runs-first.json"
        rm "$FAKE/runs-first.json"
    else
        cat "$FAKE/runs.json"
    fi
    ;;
*) exit 1 ;;
esac
S
chmod +x "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH"

# 使い方: checks <実行の番号:検査の名前:結論>...
checks() {
    printf '%s\n' "$@" | jq -R 'split(":") | {name: .[1], status: "completed", conclusion: .[2],
        details_url: "https://github.com/example/repo/actions/runs/\(.[0])/job/9"}' |
        jq -s '[{check_runs: .}]' >"$FAKE/checks.json"
}
# 使い方: reviews <人;状態;時刻[;コミット]>...   コミットを省くと HEAD
reviews() {
    printf '%s\n' "$@" | jq -R --arg head "$HEAD" 'split(";") | {user: {login: .[0]}, state: .[1], submitted_at: .[2], commit_id: (.[3] // $head)}' |
        jq -s '[.]' >"$FAKE/reviews.json"
}
# 使い方: pull <状態> <head> <リポジトリ>
pull() {
    jq -n --arg state "$1" --arg sha "$2" --arg repo "$3" '{state: $state, head: {sha: $sha, repo: {full_name: $repo}}}' >"$FAKE/pull.json"
}
# 使い方: runs <番号;ワークフロー;イベント;状態;結論;回;開始の時刻>...
runs() {
    printf '%s\n' "$@" | jq -R 'split(";") | {id: (.[0] | tonumber), name: .[1], event: .[2], status: .[3],
        conclusion: (if .[4] == "-" then null else .[4] end), run_attempt: (.[5] | tonumber), run_started_at: .[6]}' |
        jq -s '[{workflow_runs: .}]' >"$FAKE/runs.json"
}
# 所有者が承認していて、承認の前に開始された pull_request の実行 10 の escape-hatch が失敗している状態にする
new_case() {
    mkdir -p "$FAKE"
    rm -f "$FAKE"/*
    : >"$FAKE/reruns"
    : >"$FAKE/calls"
    checks 10:escape-hatch:failure
    reviews "owner;APPROVED;$APPROVED_AT"
    pull open "$HEAD" example/repo
    runs "10;Guardrails;pull_request;completed;failure;1;$BEFORE"
}
# 使い方: run_script [<引数>...]   引数を省くと PR 7 と HEAD。終了コードを STATUS に入れる
run_script() {
    if [ "$#" -eq 0 ]; then set -- 7 "$HEAD"; fi
    bash "$SCRIPT" "$@" >/dev/null 2>&1
    STATUS=$?
}
# 使い方: expect_reruns <場合の名前> <再実行されるはずの実行の番号を空白でつないだもの>
expect_reruns() {
    expect_eq "$1" "$(tr '\n' ' ' <"$FAKE/reruns" | sed 's/ $//')" "$2"
    expect_eq "$1: 終了コード" "$STATUS" 0
}

name="承認の前に開始されて失敗した pull_request の実行を再実行する"
if want "$name"; then
    new_case
    run_script
    expect_reruns "$name" 10
fi
name="対象の検査が失敗していなければ、レビューも実行も読まない"
if want "$name"; then
    new_case
    checks 10:escape-hatch:success 11:frontend-test:failure
    run_script
    expect_reruns "$name" ""
    expect_eq "$name: 検査の一覧だけを読む" "$(tr '\n' ' ' <"$FAKE/calls")" "checks "
fi
name="所有者がこのコミットを承認していなければ再実行しない"
if want "$name"; then
    new_case
    reviews "other;APPROVED;$APPROVED_AT"
    run_script
    expect_reruns "$name: 所有者でない人の承認" ""
    new_case
    reviews "owner;APPROVED;$APPROVED_AT;$OLD"
    run_script
    expect_reruns "$name: 古いコミットへの承認" ""
    new_case
    reviews "owner;APPROVED;$APPROVED_AT" "owner;DISMISSED;$AFTER"
    run_script
    expect_reruns "$name: 承認のあとに取り消した" ""
    new_case
    reviews "owner;APPROVED;$APPROVED_AT" "owner;COMMENTED;$AFTER"
    run_script
    expect_reruns "$name: 承認のあとのコメントは数えない" 10
fi
name="PR が開いていないか、最新のコミットが違うか、fork からなら再実行しない"
if want "$name"; then
    new_case
    pull closed "$HEAD" example/repo
    run_script
    expect_reruns "$name: 閉じている" ""
    new_case
    pull open "$OLD" example/repo
    run_script
    expect_reruns "$name: 最新のコミットが違う" ""
    new_case
    pull open "$HEAD" someone/repo
    run_script
    expect_reruns "$name: fork" ""
fi
name="最新の回が承認のあとに開始された pull_request の実行は再実行しない"
if want "$name"; then
    new_case
    runs "10;Guardrails;pull_request;completed;failure;2;$AFTER"
    run_script
    expect_reruns "$name" ""
fi
name="実行中の実行は再実行しない"
if want "$name"; then
    new_case
    runs "10;Guardrails;pull_request;in_progress;-;1;$BEFORE"
    run_script
    expect_reruns "$name" ""
fi
name="完了した実行が実行中と返されたら、読み直してから再実行する"
if want "$name"; then
    new_case
    runs "10;Guardrails;pull_request;in_progress;-;1;$BEFORE"
    cp "$FAKE/runs.json" "$FAKE/runs-first.json"
    runs "10;Guardrails;pull_request;completed;failure;1;$BEFORE"
    RERUN_RETRY_INTERVAL=0 run_script 7 "$HEAD" 10
    expect_reruns "$name" 10
    expect_eq "$name: 実行の一覧を2回読む" "$(grep -c '^runs$' "$FAKE/calls")" 2
    new_case
    runs "10;Guardrails;pull_request;in_progress;-;1;$BEFORE"
    RERUN_RETRY_INTERVAL=0 run_script 7 "$HEAD" 10
    expect_reruns "$name: 3回読んでも実行中なら再実行しない" ""
    expect_eq "$name: 3回で止める" "$STATUS:$(grep -c '^runs$' "$FAKE/calls")" "0:3"
    new_case
    runs "10;Guardrails;pull_request;in_progress;-;1;$BEFORE"
    run_script
    expect_eq "$name: 番号を渡されなければ読み直さない" "$(grep -c '^runs$' "$FAKE/calls")" 1
fi
name="成功で完了した実行は、前の回の検査が失敗していても再実行しない"
if want "$name"; then
    new_case
    runs "10;Guardrails;pull_request;completed;success;2;$BEFORE"
    run_script
    expect_reruns "$name" ""
fi
name="同じワークフローの同じイベントの実行が実行中なら再実行しない"
if want "$name"; then
    new_case
    checks 20:escape-hatch:cancelled
    runs "20;Guardrails;pull_request_review;completed;cancelled;1;$AFTER" "21;Guardrails;pull_request_review;in_progress;-;1;$AFTER"
    run_script
    expect_reruns "$name" ""
    new_case
    checks 10:escape-hatch:failure
    runs "10;Guardrails;pull_request;completed;failure;1;$BEFORE" "21;Guardrails;pull_request_review;in_progress;-;1;$AFTER"
    run_script
    expect_reruns "$name: 別のイベントの実行が実行中でも再実行する" 10
fi
name="pull_request_review の実行は、同じワークフローの pull_request の実行が完了してから再実行する"
if want "$name"; then
    new_case
    checks 20:escape-hatch:failure
    runs "10;Guardrails;pull_request;in_progress;-;2;$AFTER" "20;Guardrails;pull_request_review;completed;failure;1;$AFTER"
    run_script
    expect_reruns "$name: 実行中なら再実行しない" ""
    runs "10;Guardrails;pull_request;completed;success;2;$AFTER" "20;Guardrails;pull_request_review;completed;failure;1;$AFTER"
    run_script
    expect_reruns "$name" 20
    new_case
    checks 20:gate-weakening:failure
    runs "10;Guardrails;pull_request;in_progress;-;2;$AFTER" "20;Gate Guard;pull_request_review;completed;failure;1;$AFTER"
    run_script
    expect_reruns "$name: 別のワークフローの pull_request の実行は待たない" 20
fi
name="承認の前に開始された pull_request_review の実行は、2回目でも再実行する"
if want "$name"; then
    new_case
    checks 20:escape-hatch:failure
    runs "20;Guardrails;pull_request_review;completed;failure;2;$BEFORE"
    run_script
    expect_reruns "$name" 20
fi
name="承認のあとに開始された pull_request_review の実行は、1回目か、取り消されたときだけ再実行する"
if want "$name"; then
    new_case
    checks 20:gate-weakening:cancelled
    runs "20;Gate Guard;pull_request_review;completed;cancelled;1;$AFTER"
    run_script
    expect_reruns "$name" 20
    new_case
    checks 20:gate-weakening:cancelled
    runs "20;Gate Guard;pull_request_review;completed;cancelled;2;$AFTER"
    run_script
    expect_reruns "$name: 取り消された実行は2回目でも再実行する" 20
    new_case
    checks 20:gate-weakening:failure
    runs "20;Gate Guard;pull_request_review;completed;failure;2;$AFTER"
    run_script
    expect_reruns "$name: 2回目の失敗は再実行しない" ""
fi
name="同じワークフローの同じイベントに当てはまる実行が複数あれば、新しい1つだけを再実行する"
if want "$name"; then
    new_case
    checks 20:escape-hatch:cancelled 22:escape-hatch:failure 10:escape-hatch:failure 30:dependency-gate:failure
    runs "20;Guardrails;pull_request_review;completed;cancelled;1;$AFTER" "22;Guardrails;pull_request_review;completed;failure;1;$AFTER" \
        "10;Guardrails;pull_request;completed;failure;1;$BEFORE" "30;Dependency Gate;pull_request;completed;failure;1;$BEFORE"
    run_script
    expect_reruns "$name" "30 10 22"
fi
name="先に再実行されていたときは成功で終了する"
if want "$name"; then
    new_case
    echo '{"message": "The workflow run containing this job is not finished or has no failed jobs"}' >"$FAKE/rerun-error"
    run_script
    expect_reruns "$name" 10
fi
name="再実行に失敗したら 1 で終了する"
if want "$name"; then
    new_case
    echo "HTTP 500" >"$FAKE/rerun-error"
    run_script
    expect_eq "$name" "$STATUS" 1
fi
name="読めなければ 1 で終了し、再実行しない"
if want "$name"; then
    for file in checks reviews pull runs; do
        new_case
        rm "$FAKE/$file.json"
        run_script
        expect_eq "$name: $file" "$STATUS:$(cat "$FAKE/reruns")" "1:"
    done
fi
name="引数の形が違えば 1 で終了する"
if want "$name"; then
    new_case
    for args in "" "7" "x $HEAD" "7 abc" "7 $HEAD extra" "7 $HEAD 10 extra"; do
        # shellcheck disable=SC2086 # 引数を空白で分けて渡す
        bash "$SCRIPT" $args >/dev/null 2>&1
        STATUS=$?
        expect_eq "$name: [$args]" "$STATUS:$(cat "$FAKE/reruns")" "1:"
    done
fi

name="checks-ran-status.yaml が、きっかけのワークフローの名前で再実行を省かない"
if want "$name"; then
    # 同じコミットで待ちに入れる実行は1つだけで、対象のワークフローの完了の実行は、
    # ほかのワークフローの完了の実行に置き換えられて取り消される。名前で省くと、残った実行が再実行しない
    step=$(awk '/^      - name: Rerun approval-gated/ { on = 1 } on && /^$/ { exit } on { sub(/\r$/, ""); print }' \
        "$GITHUB_DIR/workflows/checks-ran-status.yaml")
    expect_eq "$name: 条件" "$(grep -cxF "        if: steps.pr.outputs.number != ''" <<<"$step")" 1
    expect_eq "$name: 名前を読まない" "$(grep -c 'workflow_run.name' <<<"$step")" 0
fi

finish_tests
