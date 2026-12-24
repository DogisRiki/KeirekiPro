#!/usr/bin/env bash
# =====================================================================
# 検査 vuln-review の結果が古くなったときに、検査を動かし直す
#
# 使い方: bash rerun-vuln-review.sh <PR の番号> [<操作の時刻>]
#   main を取り出した作業フォルダの中で動かす。このスクリプトは合否を決めない。合否は、動かし直した検査が決める。
#   操作の時刻が無いとき: ワークフロー vuln-review-ci.yaml のジョブ rerun が、所有者が動かした審査のあとに呼ぶ。
#   操作の時刻があるとき: ワークフロー vuln-review-recheck.yaml が、開発者が指摘の Issue を操作したあとに呼ぶ。
#
# 動く順(操作の時刻が無いとき)
#   1. PR の今の head を読み、同じフォルダの check-vuln-review.sh で、合う記録があるかを調べる。調べられなければ失敗で終わる
#   2. 合う記録があれば、head の vuln-review の検査が終わるのを、15秒おきに5分まで待つ。
#      合う記録が無ければ待たない。動いている検査が、自分で判定するためである
#   3. 合う記録があるのに検査が失敗か取り消しで終わったときと、合う記録が無いのに検査が成功で終わったときに、
#      その検査を動かし直す
# 動く順(操作の時刻があるとき)
#   head の最新の検査が終わっていて、操作より前に始まったものなら、動かし直す。操作のあとに始まった検査は、
#   操作を読んで判定するので、動かし直さない
# どちらでも、途中で PR の head が変わるか、PR が閉じたら、何もせずに成功で終わる。新しい head では、検査が自分で動く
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
OPERATED_AT="${2:-}"
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || ! [[ "$PR" =~ ^[1-9][0-9]*$ ]] ||
    { [ "$#" -eq 2 ] && ! [[ "$OPERATED_AT" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; }; then
    echo "::error::使い方: bash rerun-vuln-review.sh <PR の番号> [<操作の時刻>]"
    exit 1
fi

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

# 検査の一覧から最新の検査を「<状態> <結論> <check suite の ID> <始まりの時刻>」の形にする式。一覧が空なら「none」にする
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
            ? join(" ", $c->{status}, $c->{conclusion} // "-", $suite, $c->{started_at} // "-") : undef;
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

# head の vuln-review の最新の検査を「<状態> <結論> <check suite の ID> <始まりの時刻>」の形で出す。まだ無ければ「none」を出す
latest_check() {
    local json
    json=$(gh api "repos/{owner}/{repo}/commits/${HEAD_SHA}/check-runs?check_name=${CHECK_NAME}&filter=latest&per_page=100" 2>/dev/null) ||
        return 1
    field "$json" "$CHECK_EXPR"
}

state=$(pr_state) || fail "PR ${PR} の状態を読めませんでした(gh api)"
if [ "${state%% *}" != open ]; then
    echo "PR ${PR} は開いていないので、動かし直しません"
    exit 0
fi
HEAD_SHA=${state#* }
rc=0
if [ -z "$OPERATED_AT" ]; then
    bash "$DIR/check-vuln-review.sh" "$PR" "$HEAD_SHA" >/dev/null || rc=$?
    [ "$rc" -le 1 ] || fail "審査の記録を調べられなかったので、検査を動かし直せませんでした"
fi

waited=0
while :; do
    same_head
    check=$(latest_check) || fail "検査 ${CHECK_NAME} の結果を読めませんでした(gh api)"
    status=${check%% *}
    [ "$status" = completed ] && break
    if [ -n "$OPERATED_AT" ] || [ "$rc" -eq 1 ]; then
        echo "検査 ${CHECK_NAME} が終わっていないので、動かし直しません"
        exit 0
    fi
    [ "$waited" -lt "$LIMIT" ] || fail "検査 ${CHECK_NAME} が ${LIMIT} 秒待っても終わりませんでした"
    sleep "$INTERVAL"
    waited=$((waited + INTERVAL))
done
read -r _ conclusion suite started_at <<<"$check"

rerun=false
if [ -n "$OPERATED_AT" ]; then
    [[ "$started_at" < "$OPERATED_AT" ]] && rerun=true
else
    case "$rc $conclusion" in
        "0 failure" | "0 cancelled" | "0 timed_out" | "1 success") rerun=true ;;
    esac
fi
if [ "$rerun" = false ]; then
    echo "検査 ${CHECK_NAME} の結果は変わらないので、動かし直しません"
    exit 0
fi
runs=$(gh api "repos/{owner}/{repo}/actions/runs?check_suite_id=${suite}" 2>/dev/null) ||
    fail "検査 ${CHECK_NAME} の実行を読めませんでした(gh api)"
run_id=$(field "$runs" "$RUN_EXPR") ||
    fail "検査 ${CHECK_NAME} の実行を1つに決められませんでした"
same_head
gh api -X POST "repos/{owner}/{repo}/actions/runs/${run_id}/rerun" >/dev/null ||
    fail "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直せませんでした(gh api)"
echo "検査 ${CHECK_NAME} の実行 ${run_id} を動かし直しました"
