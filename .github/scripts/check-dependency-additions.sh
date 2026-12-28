#!/usr/bin/env bash
# =====================================================================
# 依存追加の人間ゲート(dependency-gate CI から実行)
#
# 判定: 対象の変更あり かつ 所有者のApproveなし -> exit 1(赤)。それ以外は exit 0(緑)
#
# 判定対象(上の2つは「変更されたこと自体」を見る。中身は解析しない):
#   - frontend の取得元と防御設定
#     (pnpm-workspace.yaml / .npmrc / .pnpmfile.cjs / .pnpmfile.mjs)
#   - backend の Go 版の品質チェックとコード生成の設定
#     (backend/ の直下の Makefile / .golangci.yml / .testcoverage.yml / .gremlins.yaml /
#      sqlc.yaml と、backend/api/oapi-codegen.yaml と、make と go がこれらや go.mod の代わりに読む
#      GNUmakefile / makefile / go.work / vendor / 下のフォルダの go.mod。品質チェックの合格の基準と
#      コード生成の指定を、所有者の承認なしに緩められないようにするため。
#      go.mod / go.sum は依存のバージョン宣言として、下の「判定対象から外したもの」と同じく扱う)
#   - 開発環境の Node.js と Terraform の版
#     (head の .github/ci-tool-versions.json の dev に書いた Dockerfile の FROM の行の
#      タグの版。digest だけの変更は見ない。開発環境の版だけを変える PR は .github/ を
#      変えないので、CODEOWNERS では所有者の承認が要らない。この検知が承認を求める)
#
# 判定対象から外したもの:
#   - frontend/package.json / frontend/pnpm-lock.yaml
#
#   これらは依存のバージョン宣言であり、次の2つが承認の代わりを務める。
#     - dependency-review: このPRで新しく増えた脆弱性を落とす
#     - dependency-cooldown: 公開から72時間を経過していないパッケージを落とす
#
#   残した対象にはこれらの関門が効かない。dependency-review はレジストリを検証せず、
#   pnpm-workspace.yaml は overrides と供給網対策の設定そのものを含む。
#
# なぜ中身を解析しないのか:
#   frontend で package.json の dependencies / devDependencies のキー集合だけを
#   比較すると、次の3つが素通りする。
#     - バージョン更新
#     - 推移的依存の変化(pnpm-lock.yaml にしか現れない)
#     - overrides による差し替え(pnpm-workspace.yaml。npm alias 構文を使えば
#       任意の依存を別のパッケージに置き換えられる)
#   2026-03-31 の axios 改ざんは、悪意あるコードが推移的依存として入った事例であり、
#   キー集合の比較では検知できない。このため取りこぼしの生じない「変更されたかどうか」で
#   判定する。
#
# テスト: .github/scripts/tests/test-check-dependency-additions.sh
# 環境変数: OWNER_APPROVED が "true" ならリポジトリ所有者のApprove済み
# 使い方: check-dependency-additions.sh <base_sha> <head_sha>
# =====================================================================
set -euo pipefail

BASE_SHA="${1:?base sha required}"
HEAD_SHA="${2:?head sha required}"
OWNER_APPROVED="${OWNER_APPROVED:-false}"

MERGE_BASE=$(git merge-base "$BASE_SHA" "$HEAD_SHA")

detected=""

# 変更されたファイルの名前の一覧を、1行に1つずつ取る。
#   --no-renames: 名前を変えて移したファイルを、消したファイルと足したファイルの2つとして出す。
#     これが無いと、移したあとの名前だけが出て、対象のファイルを対象の外の名前に移す変更
#     (設定を消すのと同じ)を見逃す
#   -z: ファイルの名前を、core.quotePath の設定に依らず、記号に置き換えずにそのまま出す。
#     置き換えられると、日本語などを含む名前が "backend/\346..." の形になり、下の照合に当たらない。
#     -z の区切りの NUL を改行に変え、名前の中の改行は \001 に変えて、1つの名前を1行に保つ
changed_paths=$(git diff --no-renames --name-only -z "$MERGE_BASE" "$HEAD_SHA" | tr '\n\0' '\001\n')

# 一覧から、照合に当たる名前だけを出す(grep は -q 無しで全入力を読む)。
# LC_ALL=C と -a で、UTF-8 として正しくないバイトを含む名前も、. で照合し、行のまま出す
pick_changed() { # <照合の式>
    printf '%s\n' "$changed_paths" | LC_ALL=C grep -a -E "$1" || true
}

changed_frontend=$(pick_changed '^frontend/(pnpm-workspace\.yaml|\.npmrc|\.pnpmfile\.(c|m)?js)$')
if [ -n "$changed_frontend" ]; then
    detected+="[変更された frontend の取得元・防御設定]"$'\n'"$changed_frontend"$'\n'
fi

changed_go_config=$(pick_changed '^(backend/(GNUmakefile|[Mm]akefile|\.golangci\.yml|\.testcoverage\.yml|\.gremlins\.yaml|api/oapi-codegen\.yaml|sqlc\.yaml|vendor|vendor/.*|.+/go\.mod)|(backend/)?go\.work(\.sum)?)$')
if [ -n "$changed_go_config" ]; then
    detected+="[変更された backend の Go 版の品質チェックとコード生成の設定]"$'\n'"$changed_go_config"$'\n'
fi

# 開発環境の Node.js と Terraform の版の書き場所は head のデータのファイルの dev から読み、分かれ目のデータのファイルは読まない。
# データのファイルを足す PR では、分かれ目にデータのファイルが無いためである。
# head にデータのファイルが無ければ、この検知をしない。データのファイルを消す PR は
# .github/ を変えるので、CODEOWNERS が所有者の承認を求める
if git cat-file -e "${HEAD_SHA}:.github/ci-tool-versions.json" 2>/dev/null; then
    # shellcheck source=.github/scripts/lib-ci-tool-versions.sh
    source "$(cd "$(dirname "$0")" && pwd)/lib-ci-tool-versions.sh"
    DEV_TMP=$(mktemp -d) || exit 1
    [ -n "$DEV_TMP" ] && [ -d "$DEV_TMP" ] || exit 1
    trap 'rm -rf "$DEV_TMP"' EXIT
    mkdir -p "$DEV_TMP/base/.github" "$DEV_TMP/head/.github"
    git show "${HEAD_SHA}:.github/ci-tool-versions.json" >"$DEV_TMP/head/.github/ci-tool-versions.json"
    cp "$DEV_TMP/head/.github/ci-tool-versions.json" "$DEV_TMP/base/.github/ci-tool-versions.json"
    changed_dev=""
    # 読めないときは、承認を求める側に倒す
    if ! dev_tools=$(jq -r '.tools | to_entries[] | select(.value.dev) | [.key, .value.dev.file, (.value.name // .key)] | @tsv' \
        "$DEV_TMP/head/.github/ci-tool-versions.json" 2>/dev/null); then
        changed_dev=".github/ci-tool-versions.json: データのファイルを読めませんでした"$'\n'
        dev_tools=""
    fi
    while IFS=$'\t' read -r tool file name; do
        [ -n "$tool" ] || continue
        for side in base head; do
            sha="$MERGE_BASE"
            [ "$side" = head ] && sha="$HEAD_SHA"
            mkdir -p "$DEV_TMP/$side/$(dirname "$file")"
            # 分かれ目に無いファイルは、空のファイルとして読む
            git show "${sha}:${file}" >"$DEV_TMP/$side/$file" 2>/dev/null || : >"$DEV_TMP/$side/$file"
        done
        if ! head_dev=$(civ_dev_from "$DEV_TMP/head" "$tool" 2>/dev/null); then
            changed_dev+="${file}: ${name} の版を読めませんでした"$'\n'
            continue
        fi
        base_dev=$(civ_dev_from "$DEV_TMP/base" "$tool" 2>/dev/null) || base_dev=""
        hv=$(printf '%s\n' "$head_dev" | cut -f1)
        bv=$(printf '%s\n' "$base_dev" | cut -f1)
        # digest だけの変更は検知しない。Dependabot が中身だけを新しくする PR は承認を待たない
        if [ "$hv" != "$bv" ]; then
            changed_dev+="${file}: ${name} の版 ${bv:-(無し)} を ${hv} に変更"$'\n'
        fi
    done <<<"$dev_tools"
    if [ -n "$changed_dev" ]; then
        detected+="[変更された開発環境の Node.js か Terraform の版]"$'\n'"$changed_dev"
    fi
fi

if [ -z "$detected" ]; then
    echo "承認が必要な変更なし。"
    exit 0
fi

{
    echo "### :package: 承認が必要な変更を検出"
    echo ""
    echo '```'
    echo "$detected"
    echo '```'
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ "$OWNER_APPROVED" = "true" ]; then
    echo "変更を検出しましたが、リポジトリ所有者のApprove済みのため通過します。"
    echo "$detected"
    exit 0
fi

echo "::error::依存定義ファイルの変更が検出されました。リポジトリ所有者のApproveレビュー後にこのチェックは緑になります。"
echo "$detected"
exit 1
