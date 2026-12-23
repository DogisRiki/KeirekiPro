#!/usr/bin/env bash
# =====================================================================
# 検査を弱める PR を止める(gate-guard.yaml のジョブ gate-weakening から実行)
#
# main を取り出したフォルダで動かし、main のスクリプトだけで合否を決める。PR の側のスクリプトで決めると、
# PR が判定を書き換えて合格にできるためである。
#
# サブコマンド:
#   diff <head の SHA>
#     PR の変更を gate-weakening.pl で調べ、検査を弱める変更が1つでもあれば 1 で終わる。
#   old-tests <head の SHA>
#     PR が変えたテストを、変える前の中身に戻し、PR のスクリプトに流す。1本でも落ちれば 1 で終わる。
#     PR がスクリプトとテストを一緒に緩めると、PR のテストは通るが、変える前のテストは落ちるためである。
#     PR のスクリプトを動かすので、GitHub の鍵を渡さずに、diff のあとの最後の手順で呼ぶ。
#
# 終了コード: 0 = 合格、1 = 所有者の承認が要る、2 = 判定できない
# テスト: .github/scripts/tests/test-check-gate-weakening.sh
# 使い方: check-gate-weakening.sh <diff|old-tests> <head の SHA>
#   head のコミットは、先に fetch しておく。環境変数 GATE_BASE_REF(初期値 origin/main)は、分かれ目を求める相手
# =====================================================================
set -uo pipefail

die() {
    echo "::error::check-gate-weakening: $1"
    exit 2
}

mode="${1:-}" head="${2:-}"
[ $# -eq 2 ] && [[ "$head" =~ ^[0-9a-f]{40}$ ]] || die "使い方: check-gate-weakening.sh <diff|old-tests> <head の SHA>"
here=$(cd "$(dirname "$0")" && pwd) || die "スクリプトの場所を読めません"
base=$(git merge-base "${GATE_BASE_REF:-origin/main}" "$head") || die "main と PR の分かれ目を求められません"

case "$mode" in
diff)
    found=$(perl "$here/gate-weakening.pl" "$base" "$head") || die "PR の変更を調べられませんでした"
    if [ -z "$found" ]; then
        echo "検査を弱める変更はありません。"
        exit 0
    fi
    while IFS=$'\t' read -r kind path reason; do
        # GitHub Actions は % を特別に読むので、% を書き換える
        echo "::error::${path//%/%25}: ${reason//%/%25}(${kind})"
    done <<<"$found"
    echo "検査を弱める恐れのある変更が $(grep -c . <<<"$found") 件あります。所有者が承認するまで、この PR はマージされません。"
    exit 1
    ;;
old-tests)
    list=$(perl "$here/gate-weakening.pl" --old-tests "$base" "$head") || die "流し直すテストを選べませんでした"
    if [ -z "$list" ]; then
        echo "PR は、今あるテストを変えていません。"
        exit 0
    fi
    work=$(mktemp -d) || die "一時のフォルダを作れません"
    # Claude の Bash は、/tmp/… の形の引数を Windows の git に渡すときに直さないので、先にドライブ文字の形にする
    work=$(cd "$work" && { pwd -W 2>/dev/null || pwd; }) || die "一時のフォルダの場所を読めません"
    trap 'git worktree remove --force "$work/tree" >/dev/null 2>&1; rm -rf "$work"' EXIT
    git worktree add --quiet --detach "$work/tree" "$head" || die "PR の中身を取り出せません"
    mapfile -d '' -t old < <(git ls-tree -r -z --name-only "$base" -- .github .claude | grep -zE '/tests/')
    git -C "$work/tree" checkout --quiet "$base" -- "${old[@]}" || die "変える前のテストを取り出せません"
    mapfile -t tests <<<"$list"
    cd "$work/tree" || die "PR の中身のフォルダに移れません"
    # shellcheck disable=SC2016 # $0 と $1 は、下の bash -c が受け取る引数である
    printf '%s\0' "${tests[@]}" | xargs -0 -n 1 -P "$(nproc)" bash -c '
        log="$0/$(tr / _ <<<"$1").log"
        if bash "$1" >"$log" 2>&1 </dev/null; then : >"$log.ok"; fi' "$work"
    bad=0
    for t in "${tests[@]}"; do
        log="$work/$(tr / _ <<<"$t").log"
        [ -e "$log.ok" ] && continue
        bad=$((bad + 1))
        echo "::group::${t}"
        tail -n 100 "$log" | sed 's/^::/ ::/'
        echo "::endgroup::"
        echo "::error::${t}: 変える前のテストを、この PR のスクリプトに流すと落ちます"
    done
    if [ "$bad" -gt 0 ]; then
        echo "${#tests[@]} 本のうち ${bad} 本が落ちました。所有者が承認するまで、この PR はマージされません。"
        exit 1
    fi
    echo "変える前のテスト ${#tests[@]} 本が、すべて通りました。"
    ;;
*)
    die "知らないサブコマンドです: ${mode}"
    ;;
esac
