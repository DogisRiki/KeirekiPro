#!/usr/bin/env bash
# =====================================================================
# check-agents-md.sh の自動テスト
#
# 一時のリポジトリに指示のファイルを置き、検査の終了コードと出力を確認する。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-agents-md.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

REPO="$WORK/repo"

# 使い方: bytes <ファイル> <バイトの数>
bytes() { head -c "$2" /dev/zero | tr '\0' x >"$REPO/$1"; }

# ルートと backend/ に、検査に成功する指示のファイルを置く
seed() {
    rm -rf "$REPO"
    mkdir -p "$REPO/backend/api" "$REPO/doc"
    git init -q "$REPO"
    bytes AGENTS.md 20000
    printf '@AGENTS.md\n\n# Claude だけに必要なルール\n' >"$REPO/CLAUDE.md"
    bytes backend/AGENTS.md 12766
    printf '@AGENTS.md\n' >"$REPO/backend/CLAUDE.md"
}

run() {
    git -C "$REPO" add -A
    OUT=$(cd "$REPO" && bash "$SCRIPT" 2>&1)
    RC=$?
}

seed
run
expect_rc "合計がちょうど上限なら成功する" 0
expect_has "フォルダごとの合計を出力する" "$OUT" "32768 バイト / 上限 32768 バイト: ルートから backend/AGENTS.md まで"

seed
bytes backend/AGENTS.md 12767
run
expect_rc "合計が上限を1バイト超えると失敗する" 1
expect_has "超えたフォルダを出力する" "$OUT" "ルートから backend/AGENTS.md までの合計が 32769 バイト"

seed
bytes backend/AGENTS.md 6000
bytes backend/api/AGENTS.md 7000
printf '@AGENTS.md\n' >"$REPO/backend/api/CLAUDE.md"
run
expect_rc "2つ下のフォルダは、途中のフォルダの分も合計する" 1
expect_has "途中のフォルダを含む合計を出力する" "$OUT" "ルートから backend/api/AGENTS.md までの合計が 33004 バイト"

seed
bytes AGENTS.md 32769
rm "$REPO/backend/AGENTS.md" "$REPO/backend/CLAUDE.md"
run
expect_rc "ルートだけで上限を超えても失敗する" 1

seed
rm "$REPO/backend/CLAUDE.md"
run
expect_rc "下のフォルダに CLAUDE.md が無ければ失敗する" 1
expect_has "無いファイルを出力する" "$OUT" "backend/CLAUDE.md がありません"

seed
rm "$REPO/CLAUDE.md"
run
expect_rc "ルートに CLAUDE.md が無ければ失敗する" 1

seed
printf '# ルール\n\n@AGENTS.md\n' >"$REPO/CLAUDE.md"
run
expect_rc "1行目が @AGENTS.md でなければ失敗する" 1

seed
printf '@AGENTS.md\n\n- Claude だけが読む指示\n' >"$REPO/backend/CLAUDE.md"
run
expect_rc "下のフォルダの CLAUDE.md に指示があれば失敗する" 1

seed
printf '@AGENTS.md\r\n' >"$REPO/backend/CLAUDE.md"
run
expect_rc "改行が CRLF でも成功する" 0

seed
printf '# 指示\n' >"$REPO/doc/CLAUDE.md"
run
expect_rc "AGENTS.md の無いフォルダに CLAUDE.md があれば失敗する" 1
expect_has "AGENTS.md が無いことを出力する" "$OUT" "doc/AGENTS.md がありません"

seed
mkdir -p "$REPO/node_modules/pkg"
printf 'node_modules/\n' >"$REPO/.gitignore"
bytes node_modules/pkg/AGENTS.md 40000
run
expect_rc "git が管理していないファイルは確認しない" 0

seed
rm "$REPO/AGENTS.md"
run
expect_rc "ルートの AGENTS.md が無ければ判定不能にする" 2

seed
OUT=$(mkdir -p "$WORK/plain" && cd "$WORK/plain" && cp "$REPO/AGENTS.md" . && GIT_CEILING_DIRECTORIES="$WORK" bash "$SCRIPT" 2>&1)
RC=$?
expect_rc "git のリポジトリの外では判定不能にする" 2

exit "$FAILED"
