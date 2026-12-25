#!/usr/bin/env bash
# =====================================================================
# PR で足したか変えたコメントを一覧にし、レビュー担当の AI に渡す資料のファイルを作る(/ship-it の「コメントのレビュー」が呼ぶ)
#
# 使い方: bash .claude/scripts/ship/list-comments.sh --out <フォルダ> [--base <コミット>]
#             [--after <前の --out のフォルダ> [--fixed <番号>[,<番号>]...]]
#   作業フォルダの中で動かす。比べるのは、基準のコミットと、まだ commit していない変更も含めた作業フォルダのファイルである。
#   --out    材料を書くフォルダ。無ければ作る。comments-<連番>.md と、次の回の --after が読む list.json を書く
#   --base   基準のコミット。既定は git merge-base origin/main HEAD(PR の比べる先に当たる)
#   --after  前の回に一覧に出したコメントを除き、直したあとに新しくできたコメントだけを一覧に出す
#   --fixed  前の回に「消す」と判定されたコメントの番号。直していないコメントが残っていれば、終了コード1で終わる
#
# 終了コード: 0 = 一覧を作った(コメントが0件のときも含む) / 1 = 「消す」と判定されたコメントが残っている
#             3 = 使い方の誤りか、一覧を作れなかった
# 前提: bash・git・perl(JSON::PP)
# =====================================================================
set -uo pipefail

# Windows の Git Bash が git に渡す引数のパスを書き換えないようにする
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

HERE="$(cd "$(dirname "$0")" && pwd)"
exec perl "$HERE/list-comments.pl" "$@"
