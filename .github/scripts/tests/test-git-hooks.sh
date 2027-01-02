#!/usr/bin/env bash
# =====================================================================
# .github/git-hooks/ の Git のフックの自動テスト
#
# 一時のリポジトリにフックをコピーして core.hooksPath を設定し、実際に git commit と git merge と git push を実行する。
# push する先は、一時のフォルダの bare リポジトリである。実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前(main encoding merge push worktree broken files)を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$TESTS_DIR/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
# Git for Windows の git は、/tmp で始まるパスを、bash と別の場所として読む
WORK=$(cd "$WORK" && { pwd -W 2>/dev/null || pwd; })
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main
git config --global core.autocrlf false

HOOKS=.github/git-hooks
N=0
# 使い方: fresh   フックを含むコミットが main にあるリポジトリを作って移る。作業のブランチ feat/x を取り出しておく
fresh() {
    N=$((N + 1))
    R="$WORK/repo-$N"
    git init -q --bare "$WORK/origin-$N.git"
    git init -q "$R"
    cd "$R" || exit 1
    mkdir -p .github
    cp -R "$ROOT/$HOOKS" .github/
    chmod +x "$HOOKS"/pre*
    echo 本文 >base.txt
    # 置換文字を含むファイルが、変更の前からある
    printf 'a\xef\xbf\xbdb\n' >old.txt
    git add -A
    git commit -qm base
    git remote add origin "$WORK/origin-$N.git"
    git push -q -u origin main 2>/dev/null
    git config core.hooksPath "$HOOKS"
    git switch -q -c feat/x
}
# 使い方: try <git の引数…>   RC に終了コード、OUT に出力を入れる
try() {
    RC=0
    OUT=$(git "$@" 2>&1) || RC=$?
}
# 使い方: blocked <名前> <理由の一部>
blocked() {
    if [ "$RC" -ne 0 ] && grep -qF -- "$2" <<<"$OUT" && grep -qF '[git-hooks]' <<<"$OUT"; then
        ok "$1"
    else
        ng "$1(終了コード $RC、出力 $OUT)"
    fi
}
passed() { if [ "$RC" -eq 0 ]; then ok "$1"; else ng "$1(終了コード $RC、出力 $OUT)"; fi; }

if want main; then
    fresh
    git switch -q main
    echo x >>base.txt
    try commit -qam x
    blocked "main でのコミットを止める" "main ブランチではコミットできません"
    expect_eq "main にコミットが増えない" "$(git rev-list --count HEAD)" 1
    git switch -q feat/x
    try commit -qam x
    passed "作業のブランチではコミットできる"
    git switch -q -c feat/main
    echo y >>base.txt
    try commit -qam y
    passed "名前に main を含む別のブランチではコミットできる"
    git switch -q main
    try merge -q --no-ff feat/x -m m
    blocked "main でのマージのコミットを止める" "main ブランチではコミットできません"
    git merge --abort
    try merge -q --ff-only feat/x
    passed "main を新しいコミットまで進めるだけのマージは止めない"

    git switch -q feat/x
    echo z >pick.txt
    git add pick.txt
    git commit -qm pick
    pick=$(git rev-parse HEAD)
    git format-patch -q -1 -o "$WORK/patch-$N"
    git switch -q main
    before=$(git rev-parse main)
    try revert --no-edit HEAD
    blocked "main での git revert を止める" "main ブランチではコミットできません"
    git reset -q --hard "$before"
    try cherry-pick "$pick"
    blocked "main での git cherry-pick を止める" "main ブランチではコミットできません"
    git reset -q --hard "$before"
    try am -q "$WORK/patch-$N"/*.patch
    blocked "main での git am を止める" "main ブランチではコミットできません"
    git am --abort 2>/dev/null
    git reset -q --hard "$before"
    git switch -q -c feat/pick
    try cherry-pick "$pick"
    passed "作業のブランチでは git cherry-pick できる"
    try revert --no-edit HEAD
    passed "作業のブランチでは git revert できる"
    try am -q "$WORK/patch-$N"/*.patch
    passed "作業のブランチでは git am できる"
    git switch -q -c feat/rebase main
    echo r >rebase.txt
    git add rebase.txt
    git commit -qm r
    try rebase -q feat/pick
    passed "作業のブランチでは git rebase できる"
fi

if want encoding; then
    fresh
    # 「日本」を Shift_JIS で書いたバイト
    printf '\x93\xfa\x96\x7b\n' >sjis.txt
    git add sjis.txt
    try commit -qm x
    blocked "UTF-8 ではないファイルのコミットを止める" "UTF-8 ではない文字がある"
    expect_has "止めたファイルの名前を出す" "$OUT" "sjis.txt"
    echo 日本 >sjis.txt
    try commit -qm x
    blocked "修正しても git add していなければ、コミットする内容を見て止める" "UTF-8 ではない文字がある"
    git add sjis.txt
    try commit -qm x
    passed "修正して git add すればコミットできる"

    printf 'a\xef\xbf\xbd\n' >"日本 語.md"
    git add -A
    try commit -qm x
    blocked "置換文字を含む新しいファイルを止める" "置換文字(U+FFFD)が増えている"
    expect_has "空白と日本語を含む名前を、そのまま出す" "$OUT" "日本 語.md"
    git rm -qf "日本 語.md"

    printf '\xed\xa0\x80\n' >surrogate.txt
    git add -A
    try commit -qm x
    blocked "UTF-8 に無いサロゲートを止める" "UTF-8 ではない文字がある"
    git rm -qf surrogate.txt

    echo 追記 >>old.txt
    git add -A
    try commit -qm x
    passed "前からある置換文字は止めない"
    printf '\xef\xbf\xbd\n' >>old.txt
    git add -A
    try commit -qm x
    blocked "前からあるファイルに置換文字を増やすと止める" "置換文字(U+FFFD)が増えている"
    git checkout -q HEAD -- old.txt

    printf 'PNG\0\xff\xfe\xef\xbf\xbd' >image.png
    git add -A
    try commit -qm x
    passed "文字のファイルでないものは止めない"
    : >empty.txt
    printf '\xef\xbf\xbf\xf0\x9f\x98\x80\n' >valid.txt
    git add -A
    try commit -qm x
    passed "空のファイルと、正しい UTF-8 の4バイトの文字と非文字は止めない"
    git rm -q old.txt
    try commit -qm x
    passed "置換文字を含むファイルの削除は止めない"
fi

if want merge; then
    # 使い方: conflict   feat/x で、置換文字を含むファイルを足した other をマージし、base.txt を衝突させる
    conflict() {
        fresh
        echo feat >base.txt
        git commit -qam feat
        git switch -q -c other main
        echo other >base.txt
        printf '\xef\xbf\xbd\n' >theirs.txt
        git add -A
        git commit -q --no-verify -m other
        git switch -q feat/x
        try merge -q other -m m
        expect_eq "base.txt が衝突する" "$RC $(git diff --name-only --diff-filter=U)" "1 base.txt"
    }
    conflict
    echo both >base.txt
    git add base.txt
    try commit -qm m
    passed "衝突を解消したコミットで、相手のブランチから来た置換文字は止めない"
    conflict
    printf '\x93\xfa\n' >base.txt
    git add base.txt
    try commit -qm m
    blocked "衝突を解消した内容の文字化けを止める" "UTF-8 ではない文字がある"
fi

if want push; then
    fresh
    echo x >>base.txt
    git commit -qam x
    for target in HEAD:main feat/x:refs/heads/main +HEAD:main :main; do
        try push origin "$target"
        blocked "main への push と main の削除を止める: $target" "main に直接 push できません"
    done
    try push -u origin feat/x
    passed "作業のブランチを push できる"
    echo y >>base.txt
    git commit -qam y
    try push origin feat/x
    passed "コミットを追加して push できる"
    git commit -q --amend -m z
    for force in --force --force-with-lease -f; do
        try push "$force" origin feat/x
        blocked "強制 push を止める: $force" "履歴を書き換える push"
    done
    try push origin +feat/x
    blocked "強制 push を止める: +feat/x" "履歴を書き換える push"

    other="$WORK/other-$N"
    git clone -q -b feat/x "$WORK/origin-$N.git" "$other" 2>/dev/null
    echo z >"$other/new.txt"
    git -C "$other" add -A
    git -C "$other" commit -qm other
    git -C "$other" push -q origin feat/x 2>/dev/null
    try push --force origin feat/x
    blocked "取得していないコミットを消す強制 push を止める" "まだ取得していないコミットがあります"
    git tag v1
    try push origin v1
    passed "タグを push できる"
    git push -q origin HEAD:refs/heads/done 2>/dev/null
    try push origin :done
    passed "main のほかのブランチの削除は止めない"
fi

if want worktree; then
    fresh
    git worktree add -q "$WORK/wt-$N" main
    mkdir -p "$WORK/wt-$N/sub"
    cd "$WORK/wt-$N/sub" || exit 1
    echo x >a.txt
    git add a.txt
    try commit -qm x
    blocked "worktree の下のフォルダから実行しても止める" "main ブランチではコミットできません"
fi

if want broken; then
    fresh
    echo x >>base.txt
    git add -A
    mkdir "$WORK/nobin"
    printf '#!/bin/sh\nexit 3\n' >"$WORK/nobin/perl"
    chmod +x "$WORK/nobin/perl"
    OUT=$(PATH="$(cd "$WORK/nobin" && pwd):$PATH" bash "$HOOKS/check.sh" commit 2>&1)
    RC=$?
    expect_eq "文字化けを調べられなければ止める" "$RC" 2
    expect_has "調べられなかったことを出す" "$OUT" "調べられませんでした"
    try commit -qm x
    passed "同じ内容を、調べられればコミットできる"
fi

if want files; then
    # Linux と macOS の git は、実行権限の無いフックを実行しない
    if [ -e "$ROOT/.git" ]; then
        expect_eq "フックに実行権限がある" \
            "$(cd "$ROOT" && git ls-files -s -- "$HOOKS" | grep -v '/check.sh$' | grep -vc '^100755')" 0
    fi
    for hook in "$ROOT/$HOOKS"/*; do
        expect_eq "${hook##*/} の改行が LF である" "$(tr -dc '\r' <"$hook" | wc -c | tr -d ' ')" 0
    done
fi

cd "$WORK" || exit 1
finish_tests
