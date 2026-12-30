# shellcheck shell=bash
# =====================================================================
# test-lib.sh、test-run-check.sh、test-session.sh、test-ui.sh が共通に使う、リポジトリの準備と、記録を置く関数
#
# 各テストは、次の2行で読み込む。
#   # shellcheck source=.claude/scripts/parallel/tests/lib-parallel-test.sh
#   . "$(dirname "$0")/lib-parallel-test.sh"
# 名前が test- で始まらないので、CI はこのファイルを1本のテストとして実行しない。
#
# テストは、一時フォルダのパスを WORK に入れてから、次の順で準備する。
#   init_main_repo       : 元のリポジトリのフォルダ MAIN_DIR を作る。テストは、このあとに必要なファイルを置く
#   commit_and_branch_wt : 置いたファイルをコミットし、worktree WT_DIR をブランチ feat/wt で作る。
#                          git が返す形のパス MAIN と WT、記録の置き場所 STATE も設定する
#
# 期待する値と記録は、lib.sh の関数を呼ばずに求める。
# 呼ぶと、lib.sh に誤りがあるときに期待する値も同じように誤り、テストが誤りを検出できない。
# =====================================================================

init_main_repo() {
    # 大文字を含む名前にして、core.ignorecase の値で動作が変わる処理も確認する
    MAIN_DIR="$WORK/RepoMain"
    WT_DIR="$WORK/RepoWT"
    git init -q "$MAIN_DIR"
    git -C "$MAIN_DIR" checkout -q -B main
}

commit_and_branch_wt() {
    git -C "$MAIN_DIR" add -A
    git -C "$MAIN_DIR" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m seed
    git -C "$MAIN_DIR" worktree add -q "$WT_DIR" -b feat/wt
    MAIN=$(git -C "$MAIN_DIR" rev-parse --show-toplevel)
    WT=$(git -C "$WT_DIR" rev-parse --show-toplevel)
    STATE="$(git -C "$MAIN_DIR" rev-parse --path-format=absolute --git-common-dir)/keirekipro-parallel"
    if [ -z "$MAIN" ] || [ -z "$WT" ]; then
        echo "テスト用のリポジトリか worktree を作れない" >&2
        exit 2
    fi
}

# worktree の識別子(ボリュームの名前とコンテナのラベルに使う値)を出力する
fkey() { # <作業フォルダ>
    local f
    f=$(git -C "$1" rev-parse --show-toplevel)
    if [ "$(git -C "$1" config --get core.ignorecase)" = true ]; then
        f=$(printf '%s' "$f" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz')
    fi
    printf '%s' "$f" | git hash-object --stdin | cut -c1-12
}
lock_hash() { cat "$1/frontend/pnpm-lock.yaml" "$1/frontend/package.json" | git hash-object --stdin; }
now() { date +%s; }
slots() { git -C "$MAIN_DIR" config keirekipro.parallelSlots "$1"; }

put_owner() { # <スロットの番号> <folder> <folder_key> <kind> <started_at> [<session_id>]
    mkdir -p "$STATE/slots/$1"
    printf '{"command":"x","folder":"%s","folder_key":"%s","kind":"%s","session_id":"%s","started_at":%s}\n' \
        "$2" "$3" "$4" "${6:-s-x}" "$5" >"$STATE/slots/$1/owner.json"
}
put_session() { # <session_id> <folder> <folder_key> [<started_at と last_seen>]
    mkdir -p "$STATE/sessions"
    printf '{"folder":"%s","folder_key":"%s","last_seen":%s,"session_id":"%s","started_at":%s}\n' \
        "$2" "$3" "${4:-1}" "$1" "${4:-1}" >"$STATE/sessions/$1.json"
}
put_issue() { # <Issue の番号> <folder> <branch> [<session_id> [<handed_over_from の JSON>]]
    mkdir -p "$STATE/issues"
    printf '{"branch":"%s","folder":"%s","handed_over_from":%s,"issue":%s,"session_id":"%s","updated_at":1}\n' \
        "$3" "$2" "${5:-[]}" "$1" "${4:-}" >"$STATE/issues/$1.json"
}
