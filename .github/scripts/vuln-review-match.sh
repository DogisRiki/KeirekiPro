#!/usr/bin/env bash
# =====================================================================
# 脆弱性のレビューが必要かと、レビューの記録が現在のコードに合うかを判定する
#
# 使い方: bash vuln-review-match.sh <H のコミット> <main のコミット> < <CI の記録>
#   リポジトリの中で実行する。GitHub は読まない。標準出力に、次の語のどれか1つを出力し、終了コード0で終了する。
#     not-needed : アプリのコードが変わっていない
#     match      : 合う記録がある
#     missing    : 記録が1つも無い
#     mismatch   : 記録はあるが、現在のコードに合わない
#   判定できないときは、理由を標準エラーに出力して終了コード2で終了する。標準出力には何も出力しない。
#
# CI の記録: 1行に「<B0 のコミット> <D の木>」を書いた行の並び。CI のレビュー(vuln-review.yaml と vuln-review-ci.yaml)が付けた記録である。
#   このスクリプトは、誰が書いた記録かを確認しない。呼ぶ側が、CI の GitHub App が書いたコメントの記録だけを渡す。この形でない行は読み飛ばす。
#
# 記号の意味
#   H  : PR の最新のコミット
#   B1 : H と今の main の分かれ目。分かれ目とは、両方に入っているコミットのうち、最も新しいものである
#   B0 : レビューしたときの分かれ目
#   D  : レビューしたときの、アプリのコードの木の ID
#
# テスト: .github/scripts/tests/test-vuln-review-match.sh
# =====================================================================
set -uo pipefail
# 文字の範囲 [a-z] の意味を、どの環境でも同じにする
export LC_ALL=C

APP_TREE="$(cd "$(dirname "$0")" && pwd)/vuln-review-app-tree.pl"

# 判定のスクリプトの全体を終わらせる。$( ) の中から呼んだときは、呼んだ側で || exit 2 を付ける
die() {
    echo "vuln-review-match: $1" >&2
    exit 2
}

# git merge-tree の --merge-base に木の ID を渡せるのは 2.45 からである
check_git_version() {
    local version
    version=$(git --version) || die "git を動かせません"
    [[ "$version" =~ ^git\ version\ ([0-9]+)\.([0-9]+) ]] || die "git の版を読めません: $version"
    if [ "${BASH_REMATCH[1]}" -lt 2 ] || { [ "${BASH_REMATCH[1]}" -eq 2 ] && [ "${BASH_REMATCH[2]}" -lt 45 ]; }; then
        die "git 2.45 以上が要ります。今の版: $version"
    fi
}

commit_id() {
    git rev-parse --verify --quiet --end-of-options "$1^{commit}" || die "コミットを読めません: $1"
}

# コミットの、アプリのコードだけの木の ID を出す
app_tree() {
    perl "$APP_TREE" "$1" || die "アプリのコードの木を作れません: $1"
}

# 使い方: merge_trees <元の木> <木> <木>   取り込んだ木の ID を出す。衝突したら1を返す
merge_trees() {
    local out rc=0
    out=$(git -c merge.renames=true -c merge.directoryRenames=conflict \
        merge-tree --write-tree --merge-base="$1" "$2" "$3") || rc=$?
    [ "$rc" -le 1 ] || die "git merge-tree が失敗しました"
    [ "$rc" -eq 0 ] && printf '%s\n' "${out%%$'\n'*}"
    return "$rc"
}

# 使い方: fits <B0> <D>   レビューしたときから、PR がアプリのコードに加えた変更が変わっていなければ 0 を返す
fits() {
    local tree_b0 restored replayed rc=0
    # B0 が今の main の履歴に無いコミットのときも、合わない記録として扱う
    git merge-base --is-ancestor "$1" "$B1" 2>/dev/null || return 1
    tree_b0=$(app_tree "$1") || exit 2
    if [ "$tree_b0" = "$TREE_B1" ]; then
        [ "$TREE_H" = "$2" ]
        return
    fi
    # H の木から、B0 のあとの main の変更を戻すと、レビューした木になるか
    restored=$(merge_trees "$TREE_B1" "$TREE_H" "$tree_b0") || rc=$?
    [ "$rc" -ne 2 ] || exit 2
    [ "$rc" -eq 0 ] && [ "$restored" = "$2" ] || return 1
    # 戻した木に main の変更を足すと、H の木に戻るか。PR が main の変更を取り消したことは、この向きでだけ分かる
    replayed=$(merge_trees "$tree_b0" "$restored" "$TREE_B1") || rc=$?
    [ "$rc" -ne 2 ] || exit 2
    [ "$rc" -eq 0 ] && [ "$replayed" = "$TREE_H" ]
}

[ "$#" -eq 2 ] || die "使い方: bash vuln-review-match.sh <H のコミット> <main のコミット>"
check_git_version
# 先に全部読む。読まずに終わると、記録を渡す側のコマンドが書き込みの途中で失敗する
records=$(cat) || die "記録を読めません"

H=$(commit_id "$1") || exit 2
MAIN=$(commit_id "$2") || exit 2
B1=$(git merge-base "$H" "$MAIN") || die "main との分かれ目が見つかりません"
TREE_H=$(app_tree "$H") || exit 2
TREE_B1=$(app_tree "$B1") || exit 2

if [ "$TREE_H" = "$TREE_B1" ]; then
    echo not-needed
    exit 0
fi

RECORD='^([0-9a-f]{40,64}) ([0-9a-f]{40,64})$'
answer=missing
while IFS= read -r line; do
    line=${line%$'\r'}
    [[ "$line" =~ $RECORD ]] || continue
    answer=mismatch
    if fits "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; then
        answer=match
        break
    fi
done <<<"$records"
echo "$answer"
