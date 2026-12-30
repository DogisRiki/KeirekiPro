# shellcheck shell=bash
# =====================================================================
# PR の分かれ目のコミット(base と head の merge-base)を求めて取り出す共通の処理
# (check-go-release-age.sh / check-ci-tool-release-age.sh から source して使う)
#
# source すると、一時フォルダを作って TMP に入れ、終了のときに削除する。作れなければ 2 で終わる。
# 呼び出し側は、引数と環境変数を確かめたあとの、一時フォルダを使い始める場所で source する。
# =====================================================================

TMP=$(mktemp -d) || exit 2
[ -n "$TMP" ] && [ -d "$TMP" ] || exit 2
trap 'rm -rf "$TMP"' EXIT

# 使い方: err <文>。::error:: の行を出す。% は GitHub の書式で %25 にする
err() {
    echo "::error::${1//%/%25}"
}

# 使い方: merge_base_fetch <リポジトリ> <base> <head> [local]
# 比較の API で分かれ目のコミットを求めて MB に入れ、origin から取り出す。
# local を渡すと、コミットがローカルにあるときは取り出さない。
# 求められないか取り出せなければ、::error:: の行を出して 2 で終わる
merge_base_fetch() {
    if ! gh api "repos/$1/compare/$2...$3" >"$TMP/compare.json" 2>"$TMP/err"; then
        err "分かれ目のコミットを取れませんでした(比較の API が失敗しました: $(head -n 1 "$TMP/err"))。ジョブを Re-run してください"
        exit 2
    fi
    MB=$(jq -r '.merge_base_commit.sha? // empty' "$TMP/compare.json" 2>/dev/null)
    if ! [[ "$MB" =~ ^[0-9a-f]{40}$ ]]; then
        err "分かれ目のコミットを取れませんでした(比較の API の応答に merge_base_commit.sha がありません)"
        exit 2
    fi
    if [ "${4:-}" = local ] && git cat-file -e "${MB}^{commit}" 2>/dev/null; then
        return 0
    fi
    if ! git fetch --quiet --no-tags --depth=1 origin "$MB" 2>"$TMP/err"; then
        err "分かれ目のコミット ${MB} を取れませんでした(git fetch が失敗しました: $(head -n 1 "$TMP/err"))"
        exit 2
    fi
}
