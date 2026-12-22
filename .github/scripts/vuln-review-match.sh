#!/usr/bin/env bash
# =====================================================================
# 脆弱性の審査が要るかと、審査の記録が今のコードに合うかを判定する
#
# 使い方: bash vuln-review-match.sh <H のコミット> <main のコミット> <allowed_signers のファイル> [<CI の記録のファイル>] < <記録の行の並び>
#   リポジトリの中で動かす。GitHub は読まない。標準出力に、次の語のどれか1つを出し、終了コード0で終わる。
#     not-needed : アプリのコードが変わっていない
#     match      : 合う記録がある
#     missing    : 一覧の鍵で署名を検証できる記録も、CI の記録も1つも無い
#     mismatch   : 検証できる記録か CI の記録はあるが、今のコードに合わない
#   判定できないときは、理由を標準エラーに出して終了コード2で終わる。標準出力には何も出さない。
#
# 記録の行の形: <!-- keirekipro-vuln-review v1 <PC の行の名前> <B0 のコミット> <D の木> <署名> -->
#   署名は、ssh-keygen -Y sign が出す BEGIN と END の行の間の文字を、1行につないだものである。この形でない行は読み飛ばす。
#
# CI の記録のファイル: 1行に「<B0 のコミット> <D の木>」を書いたファイル。CI の審査(vuln-review.yaml と vuln-review-ci.yaml)が付けた記録である。
#   署名を確かめないので、呼ぶ側が、CI の GitHub App が書いたコメントの記録だけを書く。この形でない行は読み飛ばす。
#   渡さなければ、CI の記録は無いものとして判定する。
#
# 記号の意味
#   H  : PR の最新のコミット
#   B1 : H と今の main の分かれ目。分かれ目とは、両方に入っているコミットのうち、最も新しいものである
#   B0 : 審査したときの分かれ目
#   D  : 審査したときの、アプリのコードの木の ID
#
# テスト: .github/scripts/tests/test-vuln-review-match.sh
# =====================================================================
set -uo pipefail
# 文字の範囲 [a-z] の意味を、どの環境でも同じにする
export LC_ALL=C

NAMESPACE=keirekipro-vuln-review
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

# 一覧の形を確かめ、注釈と空の行を除いた行を $WORK/signers に、行の名前を $WORK/names に書く
read_signers() {
    local line shape
    shape='^((owner|developer)-[a-z0-9-]{1,32}) namespaces="'"$NAMESPACE"'" ssh-ed25519 [A-Za-z0-9+/]{68}$'
    : >"$WORK/signers"
    : >"$WORK/names"
    [ -f "$1" ] && [ -r "$1" ] || die "鍵の一覧を読めません: $1"
    while IFS= read -r line || [ -n "$line" ]; do
        # Windows の作業フォルダでは、行の終わりが CRLF になることがある
        line=${line%$'\r'}
        case "$line" in '' | '#'*) continue ;; esac
        [[ "$line" =~ $shape ]] || die "鍵の一覧に、形の違う行があります: $line"
        if grep -qxF -- "${BASH_REMATCH[1]}" "$WORK/names"; then
            die "鍵の一覧に、同じ名前の行が2つあります: ${BASH_REMATCH[1]}"
        fi
        printf '%s\n' "${BASH_REMATCH[1]}" >>"$WORK/names"
        printf '%s\n' "$line" >>"$WORK/signers"
    done <"$1"
}

# 使い方: signed_by <行の名前> <B0> <D> <署名>   記録の署名を、一覧のその名前の鍵で検証する
signed_by() {
    printf '%s v1\nbase %s\ntree %s\n' "$NAMESPACE" "$2" "$3" >"$WORK/message"
    {
        echo '-----BEGIN SSH SIGNATURE-----'
        fold -w 70 <<<"$4"
        echo '-----END SSH SIGNATURE-----'
    } >"$WORK/signature"
    # Windows の ssh-keygen は /tmp で始まるパスを読めないので、フォルダに移って名前だけを渡す
    (cd "$WORK" && ssh-keygen -Y verify -f signers -I "$1" -n "$NAMESPACE" -s signature <message) >/dev/null 2>&1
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

# 使い方: fits <B0> <D>   審査したときから、PR がアプリのコードに加えた変更が変わっていなければ 0 を返す
fits() {
    local tree_b0 restored replayed rc=0
    # B0 が今の main の履歴に無いコミットのときも、合わない記録として扱う
    git merge-base --is-ancestor "$1" "$B1" 2>/dev/null || return 1
    tree_b0=$(app_tree "$1") || exit 2
    if [ "$tree_b0" = "$TREE_B1" ]; then
        [ "$TREE_H" = "$2" ]
        return
    fi
    # H の木から、B0 のあとの main の変更を戻すと、審査した木になるか
    restored=$(merge_trees "$TREE_B1" "$TREE_H" "$tree_b0") || rc=$?
    [ "$rc" -ne 2 ] || exit 2
    [ "$rc" -eq 0 ] && [ "$restored" = "$2" ] || return 1
    # 戻した木に main の変更を足すと、H の木に戻るか。PR が main の変更を取り消したことは、この向きでだけ分かる
    replayed=$(merge_trees "$tree_b0" "$restored" "$TREE_B1") || rc=$?
    [ "$rc" -ne 2 ] || exit 2
    [ "$rc" -eq 0 ] && [ "$replayed" = "$TREE_H" ]
}

# --- 本体 ------------------------------------------------------------------------

[ "$#" -eq 3 ] || [ "$#" -eq 4 ] ||
    die "使い方: bash vuln-review-match.sh <H のコミット> <main のコミット> <allowed_signers のファイル> [<CI の記録のファイル>]"
CI_RECORDS="${4:-}"
if [ -n "$CI_RECORDS" ]; then
    [ -f "$CI_RECORDS" ] && [ -r "$CI_RECORDS" ] || die "CI の記録のファイルを読めません: $CI_RECORDS"
fi
command -v ssh-keygen >/dev/null || die "ssh-keygen がありません"
check_git_version
WORK=$(mktemp -d) || die "一時フォルダを作れません"
trap 'rm -rf "$WORK"' EXIT
# 先に全部読む。読まずに終わると、記録を渡す側のコマンドが書き込みの途中で失敗する
cat >"$WORK/records" || die "記録を読めません"

H=$(commit_id "$1") || exit 2
MAIN=$(commit_id "$2") || exit 2
B1=$(git merge-base "$H" "$MAIN") || die "main との分かれ目が見つかりません"
TREE_H=$(app_tree "$H") || exit 2
TREE_B1=$(app_tree "$B1") || exit 2

# 鍵の一覧より先に判定する。一覧が壊れたときに、一覧を直す PR まで止まらないようにするためである
if [ "$TREE_H" = "$TREE_B1" ]; then
    echo not-needed
    exit 0
fi

read_signers "$3"

RECORD='^<!-- '"$NAMESPACE"' v1 ([a-z0-9-]+) ([0-9a-f]{40,64}) ([0-9a-f]{40,64}) ([A-Za-z0-9+/]+=*) -->$'
answer=missing
while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ "$line" =~ $RECORD ]] || continue
    base=${BASH_REMATCH[2]}
    tree=${BASH_REMATCH[3]}
    signed_by "${BASH_REMATCH[1]}" "$base" "$tree" "${BASH_REMATCH[4]}" || continue
    answer=mismatch
    if fits "$base" "$tree"; then
        answer=match
        break
    fi
done <"$WORK/records"

if [ "$answer" != match ] && [ -n "$CI_RECORDS" ]; then
    CI_RECORD='^([0-9a-f]{40,64}) ([0-9a-f]{40,64})$'
    while IFS= read -r line || [ -n "$line" ]; do
        line=${line%$'\r'}
        [[ "$line" =~ $CI_RECORD ]] || continue
        answer=mismatch
        if fits "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"; then
            answer=match
            break
        fi
    done <"$CI_RECORDS"
fi
echo "$answer"
