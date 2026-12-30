# shellcheck shell=bash
# =====================================================================
# /ship-it の手順7で、PR を待つ間に裏で動かすスクリプトの共通の処理
# (wait-checks.sh / wait-approval.sh から source して使う)
#
# 呼び出し側は、read_pr_number、start_beat の順に呼ぶ。
# =====================================================================

usage() {
    echo "使い方: bash .claude/scripts/ship/${0##*/} $usage_args" >&2
    exit 64
}

# 使い方: read_pr_number <使い方の文に出す引数の並び> <スクリプトが受け取った引数>...
# PR 番号を pr に入れる。番号でなければ、使い方を出して 64 で終わる
read_pr_number() {
    usage_args="$1"
    pr="${2:-}"
    case "$pr" in
        '' | *[!0-9]*) usage ;;
    esac
}

# 使い方: start_beat <心拍のファイルの名前の始め>
# 心拍のファイルの場所を beat に入れ、終わるときに心拍のファイルを消すようにする。
# Stop フック check-ship-watch-before-stop.sh が、.claude/.state/ship-watch/<名前の始め>-<PR番号> の時刻を読む
start_beat() {
    local top state_dir
    top=$(git rev-parse --show-toplevel 2>/dev/null) || {
        echo "git のリポジトリの外で動かした。作業フォルダの最上位で動かしてください。" >&2
        exit 64
    }
    state_dir="${top//\\//}/.claude/.state/ship-watch"
    beat="$state_dir/$1-$pr"
    mkdir -p "$state_dir" || exit 1
    trap 'rm -f "$beat" "$beat.tmp"' EXIT
    trap 'exit 143' TERM INT HUP
}
