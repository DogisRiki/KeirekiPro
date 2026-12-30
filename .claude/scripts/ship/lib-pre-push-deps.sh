# shellcheck shell=bash
# =====================================================================
# push の前に、増えた部品を CI と同じ判定で調べるスクリプトの共通の処理
# (pre-push-dependency-review.sh / pre-push-dependency-cooldown.sh から source して使う)
#
# 呼び出し側は、read_deps_args、find_added_deps の順に呼ぶ。どちらも、準備ができなければ 3 で終わる。
# 読み込めなければ何も調べられないので、呼び出し側は、source に失敗したら 3 で終わる。
# =====================================================================

usage() { echo "使い方: bash .claude/scripts/ship/${0##*/} [--base <コミット>]" >&2; exit 3; }
fail_setup() { echo "準備ができませんでした: $*" >&2; exit 3; }

# Windows では、docker(Windows のプログラム)に C:/ の形のパスを渡す
host_path() { (cd "$1" && { pwd -W 2>/dev/null || pwd; }); }

# 使い方: read_deps_args [--base <コミット>]
# 作業フォルダの最上位を TOP に、比べる元の指定を BASE_ARG に入れる
read_deps_args() {
    BASE_ARG=""
    while [ $# -gt 0 ]; do
        case "$1" in
        --base) [ $# -ge 2 ] || usage; BASE_ARG="$2"; shift 2 ;;
        *) usage ;;
        esac
    done
    TOP=$(git rev-parse --show-toplevel 2>/dev/null) || fail_setup "git の作業フォルダの中で動かしてください"
    TOP=$(host_path "$TOP") || fail_setup "作業フォルダの場所を求められない"
}

# 使い方: find_added_deps <結果の文の始めに書く、判定の名前>
# 一時のフォルダを作って TMP に入れ、増えた部品(種類、名前、版のタブ区切り)を $TMP/w/added.tsv に書く。
# 一時のフォルダは、終わるときに消す。増えた部品が無ければ、通ったと書いて 0 で終わる
find_added_deps() {
    local base f name added_count
    if [ -n "$BASE_ARG" ]; then
        base=$(git -C "$TOP" rev-parse --verify --quiet "${BASE_ARG}^{commit}") || fail_setup "比べる元のコミット $BASE_ARG が無い"
    else
        base=$(git -C "$TOP" merge-base origin/main HEAD) || fail_setup "origin/main との分かれ目を求められない"
    fi

    TMP_RAW=$(mktemp -d) || fail_setup "一時のフォルダを作れない"
    trap 'rm -rf "$TMP_RAW"' EXIT
    TMP=$(host_path "$TMP_RAW") || fail_setup "一時のフォルダの場所を求められない"
    mkdir -p "$TMP/base" "$TMP/head" "$TMP/w"

    for f in backend/go.mod frontend/pnpm-lock.yaml; do
        name=$(basename "$f")
        git -C "$TOP" show "${base}:${f}" >"$TMP/base/$name" 2>/dev/null || rm -f "$TMP/base/$name"
        if [ -f "$TOP/$f" ]; then
            cp "$TOP/$f" "$TMP/head/$name" || fail_setup "$f を読めない"
        fi
    done

    echo "比べる元: ${base}"
    echo "調べる側: 作業フォルダのファイル(まだ commit していない変更を含む)"

    perl "$(dirname "${BASH_SOURCE[0]}")/pre-push-deps.pl" "$TMP/base" "$TMP/head" >"$TMP/w/added.tsv" || fail_setup "増えた部品を求められない"
    added_count=$(grep -c . "$TMP/w/added.tsv" || true)
    echo "増えた部品: ${added_count} 組"
    if [ "$added_count" -eq 0 ]; then
        echo "$1: 通った(増えた部品が無い)"
        exit 0
    fi
}
