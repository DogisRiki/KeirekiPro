#!/usr/bin/env bash
# =====================================================================
# rerun-vuln-review.sh の自動テスト
#
# gh と sleep は偽物に替える。偽の gh は、問い合わせの種類ごとに、$WORK/<種類>.seq の行を1回に1行ずつ返す
# (行が尽きたら最後の行を返し続ける)。--jq があれば、返す行にその式を当てる。rerun の呼び出しは $WORK/gh.log に残す。
# 多くの場合は、スクリプトの写しの横に偽の check-vuln-review.sh を置き、その終了コードを $WORK/check_rc で決める。
# にせの記録の場合は、本物の check-vuln-review.sh と vuln-review-match.sh を横に置き、一時の origin で判定させる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS_DIR="$(dirname "$TESTS_DIR")"
SCRIPT="$SCRIPTS_DIR/rerun-vuln-review.sh"
WORKFLOW="$(cd "$TESTS_DIR/../.." && pwd)/workflows/vuln-review-ci.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
CASE_HOOK=show_case

export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

NAMESPACE=keirekipro-vuln-review
PR=7
H=1111111111111111111111111111111111111111
H2=2222222222222222222222222222222222222222

mkdir -p "$WORK/bin" "$WORK/fake" "$WORK/real"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_DIR/gh.log"
# 使い方: next <種類>   その種類の次の行を出す。行が尽きたら最後の行を出す
next() {
    local n total
    n=$(($(cat "$FAKE_DIR/$1.n" 2>/dev/null || echo 0) + 1))
    echo "$n" >"$FAKE_DIR/$1.n"
    total=$(wc -l <"$FAKE_DIR/$1.seq")
    [ "$n" -le "$total" ] || n=$total
    sed -n "${n}p" "$FAKE_DIR/$1.seq"
}
jq_prog="" prev=""
for a in "$@"; do
    [ "$prev" != --jq ] || jq_prog="$a"
    prev="$a"
done
# 本物の gh と同じに、--jq があれば、返す JSON にその式を当てる。式が error で終われば、0 でない終了コードで終わる
filter() { if [ -n "$jq_prog" ]; then jq -r "$jq_prog"; else cat; fi; }
case "$*" in
    *"-X POST "*/rerun) [ -e "$FAKE_DIR/rerun_fail" ] && exit 1; echo '{}' ;;
    *pulls/*) [ -e "$FAKE_DIR/pr_fail" ] && exit 1; next pr | filter ;;
    *check-runs*) [ -e "$FAKE_DIR/checks_fail" ] && exit 1; next checks | filter ;;
    *"actions/runs?check_suite_id="*) filter <"$FAKE_DIR/runs.json" ;;
    *issues/*/comments*) cat "$FAKE_DIR/pages" ;;
    *) exit 1 ;;
esac
EOF
cat >"$WORK/bin/sleep" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_DIR/sleep.log"
EOF
cat >"$WORK/fake/check-vuln-review.sh" <<'EOF'
printf '%s\n' "$*" >>"$FAKE_DIR/check.log"
exit "$(cat "$FAKE_DIR/check_rc")"
EOF
chmod +x "$WORK/bin/gh" "$WORK/bin/sleep"
cp "$SCRIPT" "$WORK/fake/"
for f in rerun-vuln-review.sh check-vuln-review.sh vuln-review-match.sh vuln-review-app-tree.pl; do
    cp "$SCRIPTS_DIR/$f" "$WORK/real/" || exit 1
done
export FAKE_DIR="$WORK"
export PATH="$WORK/bin:$PATH"

# 使い方: seq_of <種類> <行>…   偽の gh がその種類の問い合わせに返す行を決める
seq_of() {
    local kind="$1"
    shift
    printf '%s\n' "$@" >"$WORK/$kind.seq"
    rm -f "$WORK/$kind.n"
}
# 使い方: pr_json <状態> <head>
pr_json() { printf '{"state":"%s","head":{"sha":"%s"}}' "$1" "$2"; }
# 使い方: check_json <状態> [<結論>]   check suite の ID は 42 にする
check_json() {
    local conclusion=null
    [ -z "${2:-}" ] || conclusion="\"$2\""
    printf '{"check_runs":[{"id":9,"status":"%s","conclusion":%s,"started_at":"2026-12-15T00:00:00Z","check_suite":{"id":42}}]}' \
        "$1" "$conclusion"
}
NO_CHECK='{"check_runs":[]}'

# 毎回の状態を消し、PR を head が H の開いた PR にし、偽の検査の答えを0にする
reset_fakes() {
    rm -f "$WORK"/gh.log "$WORK"/sleep.log "$WORK"/check.log "$WORK"/*_fail
    echo 0 >"$WORK/check_rc"
    seq_of pr "$(pr_json open "$H")"
    seq_of checks "$(check_json completed failure)"
    echo '{"workflow_runs":[{"id":555}]}' >"$WORK/runs.json"
}

# 使い方: run_rerun [<スクリプトのフォルダ>] [<引数>…]   終了コードを RC に、出力を OUT に入れる
run_rerun() {
    local dir="${1:-$WORK/fake}"
    shift || true
    [ "$#" -gt 0 ] || set -- "$PR"
    RC=0
    OUT=$(bash "$dir/rerun-vuln-review.sh" "$@" 2>&1) || RC=$?
}

reruns() { grep -c -- '-X POST .*/rerun$' "$WORK/gh.log" 2>/dev/null || true; }
sleeps() { wc -l <"$WORK/sleep.log" 2>/dev/null | tr -d ' ' || true; }

# 使い方: expect_run <名前> <期待する終了コード: 0 か nonzero> <期待する動かし直しの回数>
expect_run() {
    local got_rc=0
    [ "$RC" -eq 0 ] || got_rc=nonzero
    expect_eq "$1" "$got_rc $(reruns)" "$2 $3"
    if [ "$got_rc $(reruns)" != "$2 $3" ]; then echo "    出力: $OUT" >&2; fi
}

if want rerun_on_red; then
    label="合う記録が付き、検査が失敗か取り消しなら、検査を1回動かし直す"
    for conclusion in failure cancelled timed_out; do
        reset_fakes
        seq_of checks "$(check_json completed "$conclusion")"
        run_rerun
        expect_run "${label}: $conclusion" 0 1
    done
    expect_eq "${label}: 検査の check suite の実行を動かし直す" \
        "$(grep -- '-X POST' "$WORK/gh.log")" "api -X POST repos/{owner}/{repo}/actions/runs/555/rerun"
    expect_eq "${label}: check-vuln-review.sh に PR の番号と今の head を渡す" "$(cat "$WORK/check.log")" "$PR $H"
    if grep -q "commits/$H/check-runs?check_name=vuln-review" "$WORK/gh.log" &&
        grep -q 'actions/runs?check_suite_id=42' "$WORK/gh.log"; then
        ok "${label}: head の vuln-review の検査と、その check suite の実行を読む"
    else
        ng "${label}: 読んだもの: $(cat "$WORK/gh.log")"
    fi
fi

if want success_noop; then
    label="検査が成功していれば何もしない"
    for conclusion in success neutral skipped; do
        reset_fakes
        seq_of checks "$(check_json completed "$conclusion")"
        run_rerun
        expect_run "${label}: $conclusion" 0 0
    done
fi

if want wait_until_done; then
    label="検査が終わるまで待つ"
    reset_fakes
    seq_of checks "$NO_CHECK" "$(check_json queued)" "$(check_json in_progress)" "$(check_json completed failure)"
    run_rerun
    expect_run "$label" 0 1
    expect_eq "${label}: 15秒ずつ3回待つ" "$(sort -u "$WORK/sleep.log") $(sleeps)" "15 3"

    reset_fakes
    seq_of checks "$(check_json in_progress)" "$(check_json completed success)"
    run_rerun
    expect_run "${label}: 待ったあとに成功していたとき" 0 0
fi

if want no_record; then
    label="合う記録が無いのに検査が成功していれば動かし直す"
    reset_fakes
    echo 1 >"$WORK/check_rc"
    seq_of checks "$(check_json completed success)"
    run_rerun
    expect_run "$label" 0 1
    reset_fakes
    echo 1 >"$WORK/check_rc"
    seq_of checks "$(check_json in_progress)"
    run_rerun
    expect_run "${label}: 動いている検査は待たない" 0 0
    expect_eq "${label}: 待つ回数" "$(sleeps)" ""
fi

if want operated; then
    label="操作の時刻を渡すと、操作より前に始まった検査だけを動かし直す"
    for conclusion in failure success; do
        reset_fakes
        seq_of checks "$(check_json completed "$conclusion")"
        run_rerun "$WORK/fake" "$PR" 2026-12-15T00:00:01Z
        expect_run "${label}: 操作の前に始まった検査($conclusion)" 0 1
    done
    if [ -e "$WORK/check.log" ]; then ng "${label}: 記録を調べない"; else ok "${label}: 記録を調べない"; fi
    reset_fakes
    run_rerun "$WORK/fake" "$PR" 2026-12-15T00:00:00Z
    expect_run "${label}: 操作のあとに始まった検査" 0 0
    reset_fakes
    seq_of checks "$(check_json in_progress)"
    run_rerun "$WORK/fake" "$PR" 2026-12-15T00:00:01Z
    expect_run "${label}: 動いている検査" 0 0
fi

if want newest_check; then
    label="検査が複数あれば、始まりがいちばん新しい検査で決める(始まりが同じなら ID の大きい検査)"
    # 使い方: run_json <ID> <結論> <始まりの時刻>   check suite の ID は、検査の ID に 100 を足した数にする
    run_json() {
        printf '{"id":%s,"status":"completed","conclusion":"%s","started_at":"%s","check_suite":{"id":%s}}' \
            "$1" "$2" "$3" "$(($1 + 100))"
    }
    early=$(run_json 9 success 2026-12-15T00:00:00Z)
    late=$(run_json 8 failure 2026-12-15T00:10:00Z)
    for pair in "$early,$late" "$late,$early" "$(run_json 7 success 2026-12-15T00:10:00Z),$late"; do
        reset_fakes
        seq_of checks "{\"check_runs\":[$pair]}"
        run_rerun
        expect_run "$label" 0 1
        expect_eq "${label}: その検査の check suite の実行を読む" \
            "$(grep -c 'actions/runs?check_suite_id=108' "$WORK/gh.log")" 1
    done
fi

if want fake_record; then
    label="にせの記録では動かし直さず、成功で終わる"
    reset_fakes
    echo 1 >"$WORK/check_rc"
    run_rerun
    expect_run "$label" 0 0

    cd "$WORK" || exit 1
    git init -q --bare -b main origin.git && git init -q -b main dev || exit 1
    cd dev || exit 1
    git config user.name test
    git config user.email test@example.invalid
    git config core.autocrlf false
    git config commit.gpgsign false
    git remote add origin ../origin.git
    mkdir -p backend
    printf 'package backend\n\nconst limit = 10\n' >backend/limit.go
    git add -A && git commit -q -m '最初のコミット' && git push -q origin main || exit 1
    git checkout -q -b pr
    sed -i.bak 's/10/20/' backend/limit.go && rm -f backend/limit.go.bak
    git add -A && git commit -q -m 'アプリのコードの変更' && git push -q origin "HEAD:refs/pull/$PR/head" || exit 1
    head=$(git rev-parse HEAD)
    # 使い方: commented_by <login> <type>   今の HEAD をレビューした CI の記録の行を1つのコメントにして、gh api --paginate の形で出力する
    commented_by() {
        local base tree at=2026-12-15T00:00:00Z
        base=$(git merge-base HEAD main)
        tree=$(perl "$WORK/real/vuln-review-app-tree.pl" HEAD)
        printf '[{"id":1,"user":{"login":"%s","type":"%s"},"created_at":"%s","updated_at":"%s","body":"<!-- %s v1 ci %s %s -->"}]' \
            "$1" "$2" "$at" "$at" "$NAMESPACE" "$base" "$tree"
    }
    (cd "$WORK" && git clone -q origin.git checkout) || exit 1

    reset_fakes
    seq_of pr "$(pr_json open "$head")"
    commented_by someone User >"$WORK/pages"
    RC=0
    OUT=$(cd "$WORK/checkout" && bash "$WORK/real/rerun-vuln-review.sh" "$PR" 2>&1) || RC=$?
    expect_run "${label}: CI の App のほかの人が書いた記録" 0 0
    if grep -q '動かし直しません' <<<"$OUT"; then
        ok "${label}: 動かし直さない理由を出す"
    else
        ng "${label}: 出力: $OUT"
    fi

    reset_fakes
    seq_of pr "$(pr_json open "$head")"
    commented_by 'keirekipro-ci[bot]' Bot >"$WORK/pages"
    RC=0
    OUT=$(cd "$WORK/checkout" && bash "$WORK/real/rerun-vuln-review.sh" "$PR" 2>&1) || RC=$?
    expect_run "${label}: CI の App が書いた、コードに合う記録なら動かし直す" 0 1
fi

if want head_changed; then
    label="途中で head が変わったら何もしない"
    reset_fakes
    seq_of pr "$(pr_json open "$H")" "$(pr_json open "$H")" "$(pr_json open "$H2")"
    seq_of checks "$(check_json in_progress)"
    run_rerun
    expect_run "${label}: 待っている間" 0 0

    reset_fakes
    seq_of pr "$(pr_json open "$H")" "$(pr_json open "$H")" "$(pr_json open "$H2")"
    run_rerun
    expect_run "${label}: 動かし直す直前" 0 0

    reset_fakes
    seq_of pr "$(pr_json open "$H")" "$(pr_json closed "$H")"
    run_rerun
    expect_run "${label}: 途中で PR が閉じたとき" 0 0
    reset_fakes
    seq_of pr "$(pr_json closed "$H")"
    run_rerun
    expect_run "${label}: はじめから閉じている PR" 0 0
    if [ -e "$WORK/check.log" ]; then
        ng "${label}: 閉じた PR の記録を調べた"
    else
        ok "${label}: 閉じた PR の記録は調べない"
    fi
fi

if want check_unable; then
    label="check-vuln-review.sh が終了コード2で終わると、0でない終了コードで終わる"
    reset_fakes
    echo 2 >"$WORK/check_rc"
    run_rerun
    expect_run "$label" nonzero 0
fi

if want timeout_or_rerun_fail; then
    label="5分待っても検査が終わらないときと、動かし直しに失敗したときは、0でない終了コードで終わる"
    reset_fakes
    seq_of checks "$(check_json in_progress)"
    run_rerun
    expect_run "${label}: 5分待っても終わらない" nonzero 0
    expect_eq "${label}: 15秒ずつ20回待つ" "$(sort -u "$WORK/sleep.log") $(sleeps)" "15 20"

    reset_fakes
    touch "$WORK/rerun_fail"
    run_rerun
    expect_run "${label}: 動かし直しに失敗した" nonzero 1

    reset_fakes
    touch "$WORK/pr_fail"
    run_rerun
    expect_run "${label}: PR を読めない" nonzero 0
    reset_fakes
    seq_of pr "$(pr_json open "${H%?}")"
    run_rerun
    expect_run "${label}: PR の head が40桁でない" nonzero 0
    reset_fakes
    touch "$WORK/checks_fail"
    run_rerun
    expect_run "${label}: 検査の結果を読めない" nonzero 0
    for runs in '{"workflow_runs":[]}' '{"workflow_runs":[{"id":555},{"id":556}]}' 'broken'; do
        reset_fakes
        echo "$runs" >"$WORK/runs.json"
        run_rerun
        expect_run "${label}: 実行の一覧が $runs" nonzero 0
    done
    reset_fakes
    seq_of checks '{"check_runs":[{"id":9,"status":"completed","conclusion":"failure"}]}'
    run_rerun
    expect_run "${label}: 検査に check suite が無い" nonzero 0
    reset_fakes
    seq_of checks '{"check_runs":[{"id":9,"status":"completed","conclusion":"failure","check_suite":{"id":"x"}}]}'
    run_rerun
    expect_run "${label}: check suite の ID が数でない" nonzero 0
    reset_fakes
    echo '{"workflow_runs":[{"id":"x"}]}' >"$WORK/runs.json"
    run_rerun
    expect_run "${label}: 実行の ID が数でない" nonzero 0
fi

if want arguments; then
    label="引数の形が違えば、GitHub を読まずに失敗で終わる"
    for args in '' 'x' '0' "$PR 8"; do
        reset_fakes
        read -r -a argv <<<"$args"
        RC=0
        OUT=$(bash "$WORK/fake/rerun-vuln-review.sh" ${argv[@]+"${argv[@]}"} 2>&1) || RC=$?
        if [ "$RC" -ne 0 ] && [ ! -e "$WORK/gh.log" ]; then
            ok "${label}: [$args]"
        else
            ng "${label}: [$args](終了コード: $RC 出力: $OUT)"
        fi
    done
fi

if want workflow; then
    label="ワークフローは手で動かすときだけ動き、検査を動かし直す権限を審査のジョブに持たせない"
    if perl -0777 -ne '
        my @want = (
            qr/^name: Vulnerability Review CI$/m,
            qr/^on:\n  workflow_dispatch:\n    inputs:\n      pr:\n/m,
            qr/^permissions: \{\}$/m,
            qr/^  review:\n    name: review\n    runs-on: ubuntu-latest\n    permissions:\n      contents: read\n      pull-requests: read\n    timeout-minutes: 300\n/m,
            qr/^  rerun:\n    name: rerun\n    needs: review\n    runs-on: ubuntu-latest\n    permissions:\n      actions: write\n      checks: read\n      contents: read\n      pull-requests: read\n    timeout-minutes: 15\n/m,
            qr/^        run: bash \.github\/scripts\/rerun-vuln-review\.sh "\$PR_NUMBER"$/m,
        );
        my @missing;
        for my $re (@want) { push @missing, "$re" unless $_ =~ $re }
        my ($on) = /^on:\n((?:  .*\n|\n)*?)(?=^\S)/m;
        my @events = ($on // "") =~ /^  (\w+):/mg;
        push @missing, "動くきっかけが workflow_dispatch のほかにある: @events" unless "@events" eq "workflow_dispatch";
        my @refs = /^\s+ref: (.*)$/mg;
        push @missing, "main のほかを取り出している: @refs" if !@refs || grep { $_ ne "main" } @refs;
        my @runs = /^\s+run: (.*)$/mg;
        push @missing, "ほかのコマンドを動かしている: @runs"
            if grep { !m{\Abash \.github/scripts/(?:vuln-review-ci|rerun-vuln-review)\.sh } } @runs;
        if (@missing) { print "$_\n" for @missing; exit 1 }
    ' "$WORKFLOW" >"$WORK/workflow.out" 2>&1; then
        ok "$label"
    else
        ng "${label}: $(cat "$WORK/workflow.out")"
    fi
fi

finish_tests
