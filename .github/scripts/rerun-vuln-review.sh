#!/usr/bin/env bash
# =====================================================================
# 所有者が動かした審査で記録のコメントが付いたときに、赤の検査 vuln-review を動かし直す
#
# 使い方: bash rerun-vuln-review.sh <PR の番号>
#   main を取り出した作業フォルダの中で動かす。ワークフロー vuln-review-ci.yaml のジョブ rerun が、審査のあとに呼ぶ。
#   このスクリプトは合否を決めない。合否は、動かし直した検査 vuln-review が決める。
#
# 動く順
#   1. PR の今の head を読み、同じフォルダの check-vuln-review.sh を動かす。
#      終了コードが1なら、合う記録が無いので、何もせずに成功で終わる。
#      審査で指摘があったときと審査が済まなかったときは、動かし直しても赤のままなので、動かし直さない。
#      終了コードが2なら、調べられなかったので、失敗で終わる
#   2. head の vuln-review の検査の最新の結果を、15秒おきに5分まで待つ
#   3. 結果が失敗か取り消しなら、その実行の rerun-failed-jobs を1回呼ぶ。成功していれば何もしない
#   4. 途中で PR の head が変わるか、PR が閉じたら、何もせずに成功で終わる。新しい head では、検査が自分で動くためである
#
# 終了コード: 0 は成功(動かし直したときも、動かし直さなかったときも)。
#   1 は失敗(調べられなかった、5分待っても検査が終わらない、動かし直しに失敗した、引数の形が違う)
#
# テスト: .github/scripts/tests/test-rerun-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK_NAME=vuln-review
INTERVAL=15
LIMIT=300

PR="${1:-}"
if [ "$#" -ne 1 ] || ! [[ "$PR" =~ ^[1-9][0-9]*$ ]]; then
    echo "::error::使い方: bash rerun-vuln-review.sh <PR の番号>"
    exit 1
fi

# 使い方: fail <文>   失敗として文を出し、終了コード1で終わる
fail() {
    echo "::error::$1"
    exit 1
}

# 標準入力の JSON を読み、引数の perl の式の値を1行で出す perl の文。$d に読んだ値が入る。
# JSON として読めないか、式の値が無ければ、終了コード2で終わる
read -r -d '' FIELD_PERL <<'EOF' || true
    my $d = eval { JSON::PP->new->utf8->decode(do { local $/; <STDIN> }) };
    exit 2 unless defined $d;
    my $v = eval $ARGV[0];
    exit 2 unless defined $v && !ref $v;
    print "$v\n";
EOF

# 使い方: field <JSON> <perl の式>
field() {
    perl -MJSON::PP -e "$FIELD_PERL" "$2" <<<"$1"
}

# PR の状態と head を「<状態> <head>」の形にする式
read -r -d '' PR_STATE_EXPR <<'EOF' || true
    my $s = ref $d eq "HASH" ? $d->{state} : undef;
    my $h = ref $d eq "HASH" && ref $d->{head} eq "HASH" ? $d->{head}{sha} : undef;
    defined $s && defined $h && $h =~ /\A[0-9a-f]{40}\z/ ? "$s $h" : undef
EOF

# 検査の一覧から最新の検査を「<状態> <結論> <check suite の ID>」の形にする式。一覧が空なら「none」にする
read -r -d '' CHECK_EXPR <<'EOF' || true
    my $runs = ref $d eq "HASH" ? $d->{check_runs} : undef;
    if (ref $runs ne "ARRAY") { undef }
    elsif (!@$runs) { "none" }
    else {
        # 動かし直すと検査がもう1つでき、最新が先に来るとは限らないので、始まりの新しいものを採る
        my ($c) = sort { ($b->{started_at} // "") cmp ($a->{started_at} // "") || ($b->{id} // 0) <=> ($a->{id} // 0) }
            grep { ref $_ eq "HASH" } @$runs;
        my $suite = ref $c eq "HASH" && ref $c->{check_suite} eq "HASH" ? $c->{check_suite}{id} : undef;
        defined $c->{status} && defined $suite && $suite =~ /\A[0-9]+\z/
            ? join(" ", $c->{status}, $c->{conclusion} // "-", $suite) : undef;
    }
EOF

# check suite の実行の一覧から、ただ1つの実行の ID を出す式。1つでなければ値を出さない
read -r -d '' RUN_EXPR <<'EOF' || true
    my $r = ref $d eq "HASH" && ref $d->{workflow_runs} eq "ARRAY" ? $d->{workflow_runs} : [];
    @$r == 1 && ref $r->[0] eq "HASH" && ($r->[0]{id} // "") =~ /\A[1-9][0-9]*\z/ ? $r->[0]{id} : undef
EOF

# PR の状態と head を「<状態> <head>」の形で出す
pr_state() {
    local json
    json=$(gh api "repos/{owner}/{repo}/pulls/${PR}" 2>/dev/null) || return 1
    field "$json" "$PR_STATE_EXPR"
}

# head が変わっていなければ 0 を返す。変わったか PR が閉じたら、その旨を出して成功で終わる
same_head() {
    local now
    now=$(pr_state) || fail "PR ${PR} の状態を読めませんでした(gh api)"
    if [ "$now" != "open $HEAD_SHA" ]; then
        echo "PR ${PR} の head が変わったか、PR が閉じたので、動かし直しません。新しい head では検査が自分で動きます"
        exit 0
    fi
}

# head の vuln-review の最新の検査を「<状態> <結論> <check suite の ID>」の形で出す。まだ無ければ「none」を出す
latest_check() {
    local json
    json=$(gh api "repos/{owner}/{repo}/commits/${HEAD_SHA}/check-runs?check_name=${CHECK_NAME}&filter=latest&per_page=100" 2>/dev/null) ||
        return 1
    field "$json" "$CHECK_EXPR"
}

# 1. 合う記録があるかを確かめる
state=$(pr_state) || fail "PR ${PR} の状態を読めませんでした(gh api)"
if [ "${state%% *}" != open ]; then
    echo "PR ${PR} は開いていないので、動かし直しません"
    exit 0
fi
HEAD_SHA=${state#* }
rc=0
bash "$DIR/check-vuln-review.sh" "$PR" "$HEAD_SHA" || rc=$?
case "$rc" in
    0) ;;
    1)
        echo "合う審査の記録が無いので、検査を動かし直しません"
        exit 0
        ;;
    *) fail "審査の記録を調べられなかったので、検査を動かし直せませんでした" ;;
esac

# 2. 検査が終わるまで待つ
waited=0
while :; do
    same_head
    check=$(latest_check) || fail "検査 ${CHECK_NAME} の結果を読めませんでした(gh api)"
    status=${check%% *}
    [ "$status" = completed ] && break
    [ "$waited" -lt "$LIMIT" ] || fail "検査 ${CHECK_NAME} が ${LIMIT} 秒待っても終わりませんでした"
    sleep "$INTERVAL"
    waited=$((waited + INTERVAL))
done
read -r _ conclusion suite <<<"$check"

# 3. 失敗か取り消しなら動かし直す
case "$conclusion" in
    failure | cancelled | timed_out) ;;
    *)
        echo "検査 ${CHECK_NAME} の結果は ${conclusion} なので、動かし直しません"
        exit 0
        ;;
esac
runs=$(gh api "repos/{owner}/{repo}/actions/runs?check_suite_id=${suite}" 2>/dev/null) ||
    fail "検査 ${CHECK_NAME} の実行を読めませんでした(gh api)"
run_id=$(field "$runs" "$RUN_EXPR") ||
    fail "検査 ${CHECK_NAME} の実行を1つに決められませんでした"
same_head
gh api -X POST "repos/{owner}/{repo}/actions/runs/${run_id}/rerun-failed-jobs" >/dev/null ||
    fail "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直せませんでした(gh api)"
echo "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直しました"
