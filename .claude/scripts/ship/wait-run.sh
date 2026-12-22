#!/bin/bash
# =====================================================================
# 所有者が手で動かす Terraform Apply と Production Release を、Claude が見届けるために裏で動かすスクリプト
#
# 使い方:
#   bash .claude/scripts/ship/wait-run.sh next <ワークフローのファイル名> <時刻>
#     時刻(2026-12-22T03:48:55Z の形)か、そのあとに始まった最初の実行を待つ。
#     その実行が承認を待つ状態になるか、終わったら、何が起きたかを1行出して 0 で終わる。
#   bash .claude/scripts/ship/wait-run.sh done <実行の番号>
#     その実行が終わるのを待ち、結果を1行出して 0 で終わる。承認を待つ状態では終わらない。
#
# Claude は Bash の run_in_background で動かしてから返答を終える。このスクリプトが終わると Claude が呼び戻されるので、
# 所有者は、実行を動かしたことも、実行の結果も、チャットに書かなくてよい。
# このスクリプトは GitHub の記録を読むだけで、実行の起動も承認もしない。
#
# GitHub を続けて5回読めなかったときは、そのことを1行出して 1 で終わる。呼び方の誤りは 64 で終わる。
# 所有者がいつ動かすかは決まっていないので、待つ時間の上限は設けない。
#
# テスト: .claude/scripts/ship/tests/test-wait-run.sh
# 前提: bash と perl(JSON::PP)と gh。jqには依存しない。
# =====================================================================
set -u

usage() {
    echo "使い方: bash .claude/scripts/ship/wait-run.sh next <ワークフローのファイル名> <時刻> または done <実行の番号>" >&2
    exit 64
}

[ $# -ge 1 ] || usage
mode="$1"
run=""
case "$mode" in
    next)
        [ $# -eq 3 ] || usage
        workflow="$2"
        since="$3"
        [[ "$workflow" =~ ^[A-Za-z0-9_-]+\.ya?ml$ ]] || usage
        [[ "$since" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || usage
        ;;
    done)
        [ $# -eq 2 ] || usage
        run="$2"
        [[ "$run" =~ ^[0-9]+$ ]] || usage
        ;;
    *) usage ;;
esac
# 読み直しの間隔(秒)。テストが短くするために変えられる
interval="${SHIP_WAIT_INTERVAL:-60}"
max_fail=5

# 時刻のあとに始まった実行のうち、最も早く始まったものの番号を出す。無ければ何も出さない。読めなければ 0 でない値で終わる
find_run() {
    gh run list --workflow "$workflow" --created ">=$since" --limit 100 --json databaseId,createdAt 2>/dev/null | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "ARRAY";
        my ($first) = sort { $a->{createdAt} cmp $b->{createdAt} || $a->{databaseId} <=> $b->{databaseId} } @$d;
        print $first->{databaseId} if $first;
    ' 2>/dev/null
}

# 実行の「状態 結果 URL」をタブ区切りの1行で出す。読めなければ 0 でない値で終わる
read_run() {
    gh run view "$run" --json status,conclusion,url 2>/dev/null | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "HASH" && $d->{status};
        printf "%s\t%s\t%s\n", $d->{status}, $d->{conclusion} || "none", $d->{url} // "";
    ' 2>/dev/null
}

# 承認を待っている環境の数を出す。読めなければ 0 でない値で終わる。
# 承認者のいない環境でも、始まる直前に実行の状態が waiting になりうるので、状態だけでは決めない
pending_approvals() {
    gh api "repos/{owner}/{repo}/actions/runs/$run/pending_deployments" 2>/dev/null | perl -MJSON::PP -e '
        local $/; my $d = eval { JSON::PP::decode_json(<STDIN>) };
        exit 1 unless ref $d eq "ARRAY";
        print scalar grep { ref $_->{reviewers} eq "ARRAY" && @{ $_->{reviewers} } } @$d;
    ' 2>/dev/null
}

# 1回分の読み取り。待ち終わる出来事があれば1行出してスクリプトを終える。読めなければ 1 を返す
check_once() {
    local line status conclusion url pending
    if [ -z "$run" ]; then
        run=$(find_run) || { run=""; return 1; }
        [ -n "$run" ] || return 0
    fi
    line=$(read_run) || return 1
    IFS=$'\t' read -r status conclusion url <<<"$line"
    if [ "$status" = completed ]; then
        echo "実行 $run が終わった。結果: $conclusion。$url"
        exit 0
    fi
    if [ "$mode" = next ] && [ "$status" = waiting ]; then
        pending=$(pending_approvals) || return 1
        if [ "$pending" -gt 0 ]; then
            echo "実行 $run が承認を待っている。$url"
            exit 0
        fi
    fi
    return 0
}

fails=0
while :; do
    if check_once; then
        fails=0
    else
        fails=$((fails + 1))
        if [ "$fails" -ge "$max_fail" ]; then
            echo "GitHub の実行の記録を続けて${max_fail}回読めなかった。"
            exit 1
        fi
    fi
    sleep "$interval"
done
