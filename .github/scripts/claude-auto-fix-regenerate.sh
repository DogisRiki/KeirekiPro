#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix で、Claude に直させる前に、API の呼び出しのコード
# (frontend/src/lib/api/generated/)を orval で作り直すスクリプト
#
# 使い方:
#   claude-auto-fix-regenerate.sh make <差分の出力先>
#   claude-auto-fix-regenerate.sh apply <差分> <差分の SHA-256>
#
# make の形(regenerate ジョブが呼ぶ):
#   作業のフォルダ(起点のコード。base.patch を index にも当てたもの)の frontend で、CI の frontend-test と同じく
#   pnpm install --frozen-lockfile と pnpm run generate:api を動かし、作り直したフォルダの、index との差を
#   差分の出力先に書く。差分は、作り直したフォルダの中のファイルだけにする。
#   標準出力には、次の2行を書く。
#     sha256=<差分の SHA-256>
#     state=<changed|unchanged>
#   道具が失敗したときは 1 で終わる。regenerate ジョブが失敗し、edit ジョブは動かず、report ジョブが
#   直せなかったことを知らせる Issue を出す。作り直せないまま Claude に直させても、作り直しの要る変更は
#   verify ジョブの品質チェックと PR の CI で止まるためである。
#
# apply の形(edit ジョブが呼ぶ):
#   差分の SHA-256 を確かめ、差分が作り直したフォルダの中のファイルだけを変えることを確かめてから、
#   作業のフォルダに当てる。index には当てない。claude-auto-fix-run-claude.sh は index と作業のフォルダの差を
#   Claude の変更として書き出すので、作り直したコードは Claude の変更と一緒に verify ジョブのガードと品質チェックを通る。
#   差分が空なら何もしない。
#
# make の形は、版を上げた部品のコードを動かす。そのため regenerate ジョブは秘密の値と書き込みの権限を持たず、
# Claude の鍵を持つ edit ジョブとは別のジョブにする。
#
# 環境変数:
#   CAF_TARGET_DIR  作業のフォルダ(既定は今のフォルダの target)。Git のリポジトリであること
#
# 道具の出力は標準エラーに出す。
# 引数と環境の誤りは 2 で終わる。道具の失敗と、apply で差分を当てられないときなどの失敗は 1 で終わる。
#
# テスト: .github/scripts/tests/test-claude-auto-fix-regenerate.sh
# =====================================================================
set -euo pipefail

# 作り直すフォルダ。frontend/orval.config.ts の出力先と同じにする
GENERATED="frontend/src/lib/api/generated"

usage() {
    echo "::error::claude-auto-fix-regenerate: $1" >&2
    echo "使い方: claude-auto-fix-regenerate.sh make <差分の出力先> | apply <差分> <差分の SHA-256>" >&2
    exit 2
}
fail() {
    echo "::error::claude-auto-fix-regenerate: $1" >&2
    exit 1
}

TARGET="${CAF_TARGET_DIR:-target}"
[ -d "$TARGET" ] || usage "作業のフォルダがありません: ${TARGET}"
TARGET=$(cd "$TARGET" && pwd)
git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 || usage "作業のフォルダが Git のリポジトリではありません: ${TARGET}"

# 使い方: run_tool <説明> <コマンド...>
# 道具を、GitHub のトークンを外し、標準入力を閉じて、作業のフォルダの frontend で動かす。出力は標準エラーに出す
run_tool() {
    local what="$1"
    shift
    echo "::group::${what}" >&2
    local rc=0
    (cd "$TARGET/frontend" && env -u GH_TOKEN -u GITHUB_TOKEN "$@" </dev/null >&2) || rc=$?
    echo "::endgroup::" >&2
    return "$rc"
}

# 使い方: finish <差分> <state>
finish() {
    printf 'sha256=%s\nstate=%s\n' "$(sha256sum <"$1" | cut -d' ' -f1)" "$2"
    exit 0
}

make_patch() {
    local out="$1"
    : >"$out" || fail "差分の出力先に書けません: ${out}"
    [ -f "$TARGET/frontend/package.json" ] || fail "frontend/package.json がありません"
    run_tool "pnpm install --frozen-lockfile" pnpm install --frozen-lockfile || fail "pnpm install が失敗しました"
    run_tool "pnpm run generate:api" pnpm run generate:api || fail "orval で API の呼び出しのコードを作り直せませんでした"
    # 新しくできたファイルも差分に入るよう、まだ追っていないファイルだけを intent-to-add で index に載せる。
    # フォルダごと git add に渡すと、消えたファイルの消去まで index に入り、差分から消去が抜けるためである。
    # 名前の変更も消したファイルと足したファイルとして書き、apply の形がパスを確かめやすいようにする
    local untracked
    untracked=$(mktemp) || fail "一時のファイルを作れません"
    git -C "$TARGET" ls-files -z --others --exclude-standard -- "$GENERATED" >"$untracked" ||
        fail "追っていないファイルを読めません"
    if [ -s "$untracked" ]; then
        git -C "$TARGET" add --intent-to-add --pathspec-from-file="$untracked" --pathspec-file-nul ||
            fail "作り直したファイルを index に載せられません"
    fi
    rm -f "$untracked"
    git -C "$TARGET" diff --binary --no-renames -- "$GENERATED" >"$out" || fail "差分を書き出せません"
    if [ -s "$out" ]; then
        finish "$out" changed
    fi
    finish "$out" unchanged
}

# 使い方: patch_paths <差分>。差分が変えるパスを1行に1つ書く(名前の変更は、元のパスと先のパスの両方)
# git apply --numstat は名前の変更の先のパスしか出さないので、index の写しに差分を当て、当てる前と後の木を
# 名前の変更を見分けずに比べる。差分を当てられなければ 1 で終わる
patch_paths() (
    index=$(git -C "$TARGET" rev-parse --absolute-git-dir)/index || exit 1
    tmp=$(mktemp -d) || exit 1
    trap 'rm -rf -- "$tmp"' EXIT
    cp -- "$index" "$tmp/index" || exit 1
    export GIT_INDEX_FILE="$tmp/index"
    before=$(git -C "$TARGET" write-tree) || exit 1
    git -C "$TARGET" apply --cached -- "$1" || exit 1
    after=$(git -C "$TARGET" write-tree) || exit 1
    git -C "$TARGET" diff --name-only --no-renames "$before" "$after"
)

apply_patch() {
    local patch="$1" want="$2" got paths bad
    [ -f "$patch" ] && [ -r "$patch" ] || usage "差分を読めません: ${patch}"
    [[ "$want" =~ ^[0-9a-f]{64}$ ]] || usage "差分の SHA-256 の形が違います: ${want}"
    got=$(sha256sum <"$patch" | cut -d' ' -f1)
    [ "$got" = "$want" ] || fail "差分の SHA-256 が regenerate ジョブの出力と違います"
    [ -s "$patch" ] || { echo "作り直したコードに変わりが無いので、何も当てません" >&2; exit 0; }
    paths=$(patch_paths "$patch") || fail "差分を起点のコードに当てられません"
    [ -n "$paths" ] || fail "差分に変えるファイルがありません"
    # 引用符で囲まれたパス(git が特別な文字を含むパスに付ける)と、. か .. の段を含むパスも外とみなす
    bad=$(grep -v -E "^${GENERATED}/[^\"]+$" <<<"$paths" || true)
    bad="${bad}$(grep -E '(^|/)\.\.?(/|$)' <<<"$paths" || true)"
    [ -z "$bad" ] || fail "差分が ${GENERATED}/ の外のファイルを変えます"
    git -C "$TARGET" apply -- "$patch" || fail "差分を作業のフォルダに当てられません"
    echo "作り直した API の呼び出しのコードを当てました($(wc -l <<<"$paths") ファイル)" >&2
}

[ $# -ge 1 ] || usage "形がありません"
case "$1" in
make)
    [ $# -eq 2 ] || usage "make の引数は1つです"
    [ -n "$2" ] || usage "差分の出力先が空です"
    make_patch "$2"
    ;;
apply)
    [ $# -eq 3 ] || usage "apply の引数は2つです"
    apply_patch "$2" "$3"
    ;;
*) usage "形は make か apply です: $1" ;;
esac
