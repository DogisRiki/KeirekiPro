#!/usr/bin/env bash
# =====================================================================
# trim-go-build-cache.sh の自動テスト(guardrails CI の script-tests から実行)
#
# 一時のフォルダにキャッシュの形のファイルを置き、更新時刻を touch -d で動かして、
# 削除されるファイルと残るファイルを確かめる。go は使わない。
# mutation-report.yaml が、このスクリプトを snapshot と trim の両方で呼ぶことも確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前(snapshot trim refreshed args workflow)を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/trim-go-build-cache.sh"
WORKFLOW="$(cd "$(dirname "$0")/../../workflows" && pwd)/mutation-report.yaml"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

CACHE="$WORK/cache"
LIST="$WORK/list.txt"
OUT=""
RC=0

# 使い方: put <キャッシュからの相対パス> <touch -d に渡す更新時刻>
put() {
    mkdir -p "$(dirname "$CACHE/$1")"
    echo x >"$CACHE/$1"
    touch -d "$2" "$CACHE/$1"
}
new_cache() {
    rm -rf "$CACHE" "$LIST"
    mkdir -p "$CACHE"
}
run() {
    OUT=$(bash "$SCRIPT" "$@" 2>&1)
    RC=$?
}
exists() { if [ -e "$CACHE/$2" ]; then ok "$1"; else ng "$1($2 が削除された)"; fi; }
gone() { if [ ! -e "$CACHE/$2" ]; then ok "$1"; else ng "$1($2 が残っている)"; fi; }

if want snapshot; then
    echo "[snapshot] キャッシュにあるファイルの名前を一覧に書く"
    new_cache
    put "ab/ab11-a" "2 hours ago"
    put "ab/ab11-d" "2 hours ago"
    put "README" "2 hours ago"
    mkdir -p "$CACHE/cd"
    run snapshot "$CACHE" "$LIST"
    expect_eq "終了コードは0" "$RC" 0
    expect_eq "ファイルの名前だけを、並べ替えて書く" "$(tr '\n' ' ' <"$LIST")" "./README ./ab/ab11-a ./ab/ab11-d "
fi

if want trim; then
    echo "[trim] 一覧に無く、3分を超えて更新されていないファイルだけを削除する"
    new_cache
    put "ab/ab11-a" "2 hours ago"
    put "ab/ab11-d" "2 hours ago"
    run snapshot "$CACHE" "$LIST"
    put "cd/cd22-a" "10 minutes ago"
    put "cd/cd22-d" "10 minutes ago"
    put "ef/ef33-d" "1 minute ago"
    put "with space/gh44-d" "10 minutes ago"
    run trim "$CACHE" "$LIST"
    expect_eq "終了コードは0" "$RC" 0
    expect_eq "削除した数を書く" "$OUT" 3
    gone "一覧に無い古いファイルを削除する" "cd/cd22-a"
    gone "一覧に無い古いファイルを削除する(2つ目)" "cd/cd22-d"
    gone "名前に空白のあるファイルも削除する" "with space/gh44-d"
    exists "一覧に無くても、3分以内に更新されたファイルは残す" "ef/ef33-d"
    exists "一覧にあるファイルは残す" "ab/ab11-a"
    exists "一覧にあるファイルは残す(2つ目)" "ab/ab11-d"

    run trim "$CACHE" "$LIST"
    expect_eq "削除するファイルが無いときも終了コードは0" "$RC" 0
    expect_eq "削除するファイルが無いときは0と書く" "$OUT" 0
    exists "2回目も、3分以内に更新されたファイルを残す" "ef/ef33-d"
fi

if want refreshed; then
    echo "[refreshed] go が更新時刻を書き換えたファイルも、一覧にあれば残す"
    new_cache
    put "ab/ab11-a" "2 hours ago"
    put "ab/ab11-d" "2 hours ago"
    run snapshot "$CACHE" "$LIST"
    # go は、1時間より古いファイルを使うと、更新時刻を現在の時刻に書き換える。その4分後の状態を作る
    touch -d "4 minutes ago" "$CACHE/ab/ab11-a" "$CACHE/ab/ab11-d"
    put "cd/cd22-d" "4 minutes ago"
    run trim "$CACHE" "$LIST"
    expect_eq "終了コードは0" "$RC" 0
    expect_eq "一覧に無いファイルだけを数える" "$OUT" 1
    exists "snapshot のあとに更新時刻が変わったファイルを残す" "ab/ab11-a"
    exists "snapshot のあとに更新時刻が変わったファイルを残す(2つ目)" "ab/ab11-d"
    gone "同じ更新時刻でも、一覧に無いファイルは削除する" "cd/cd22-d"
fi

if want args; then
    echo "[args] 引数とファイルの間違いは終了コード2"
    new_cache
    put "ab/ab11-a" "10 minutes ago"
    run snapshot "$CACHE"
    expect_eq "引数が足りない" "$RC" 2
    run delete "$CACHE" "$LIST"
    expect_eq "知らないモード" "$RC" 2
    run snapshot "$WORK/no-such-dir" "$LIST"
    expect_eq "キャッシュのフォルダが無い" "$RC" 2
    run trim "$CACHE" "$WORK/no-such-list.txt"
    expect_eq "一覧のファイルが無い" "$RC" 2
    exists "一覧を読めないときは何も削除しない" "ab/ab11-a"
fi

if want workflow; then
    echo "[workflow] mutation-report.yaml がスクリプトを呼ぶ"
    # shellcheck disable=SC2016 # ワークフローに書いてある文字列をそのまま探す
    if grep -qF 'trim="${GITHUB_WORKSPACE}/.github/scripts/trim-go-build-cache.sh"' "$WORKFLOW"; then
        ok "スクリプトの場所を変数 trim に入れる"
    else
        ng "スクリプトの場所を変数 trim に入れる行が mutation-report.yaml に無い"
    fi
    for mode in snapshot trim; do
        if grep -qF "bash \"\$trim\" ${mode} \"\$cache\" \"\$baseline\"" "$WORKFLOW"; then
            ok "${mode} を呼ぶ"
        else
            ng "${mode} を呼ぶ行が mutation-report.yaml に無い"
        fi
    done
    if grep -qE 'find .*-newer .*-delete' "$WORKFLOW"; then
        ng "更新時刻で見分けて削除する行が mutation-report.yaml に残っている"
    else
        ok "更新時刻で見分けて削除する行が無い"
    fi
fi

finish_tests
