#!/usr/bin/env bash
# =====================================================================
# AI への指示のファイル AGENTS.md を、どの AI も全文読めるかの検査
# (guardrails CI の claude-md-size から実行)
#
# 確認すること:
#   - AGENTS.md のあるフォルダの CLAUDE.md が、AGENTS.md を読み込む行 @AGENTS.md で始まる。
#     Claude Code は、CLAUDE.md のあるフォルダの AGENTS.md を自動では読まないためである
#   - 下のフォルダの CLAUDE.md には、@AGENTS.md のほかの行が無い。ほかの AI が読まない指示を作らないためである。
#     Claude だけに必要な指示は、ルートの CLAUDE.md に書く
#   - リポジトリのルートからそのフォルダまでの AGENTS.md の合計が、32768 バイト以下である。
#     Codex は、この順に読み、合計が上限に達すると続きを読まない(project_doc_max_bytes の初期値。
#     https://learn.chatgpt.com/docs/agent-configuration/agents-md )。ファイルの間に入る空行の分として、1つにつき2バイトを加える
#
# 終了コード: 0 = すべて満たす / 1 = 満たさないものがある / 2 = 判定不能
# 使い方: check-agents-md.sh   リポジトリの最上位で実行する
# テスト: .github/scripts/tests/test-check-agents-md.sh
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

LIMIT=32768
FAILED=0
bad() {
    echo "::error::[AI への指示のファイル] $1"
    FAILED=1
}

if [ ! -f AGENTS.md ]; then
    echo "::error::[AI への指示のファイル] ルートの AGENTS.md がありません(判定不能)"
    exit 2
fi

list=$(git -c core.quotePath=false ls-files -- AGENTS.md ':(glob)**/AGENTS.md' CLAUDE.md ':(glob)**/CLAUDE.md')
dirs=$(sed -E 's#(^|/)(AGENTS|CLAUDE)\.md$##' <<<"$list" | sort -u)

while IFS= read -r dir; do
    at="${dir:+$dir/}"
    if [ ! -f "${at}AGENTS.md" ]; then
        bad "${at}CLAUDE.md があるのに、${at}AGENTS.md がありません。指示は AGENTS.md に書いてください"
        continue
    fi
    if [ ! -f "${at}CLAUDE.md" ]; then
        bad "${at}CLAUDE.md がありません。@AGENTS.md の1行だけを書いて追加してください"
    else
        first=$(head -n 1 "${at}CLAUDE.md" | tr -d '\r')
        rest=$(tail -n +2 "${at}CLAUDE.md" | tr -d '[:space:]')
        if [ "$first" != "@AGENTS.md" ]; then
            bad "${at}CLAUDE.md の1行目を @AGENTS.md にしてください"
        elif [ -n "$dir" ] && [ -n "$rest" ]; then
            bad "${at}CLAUDE.md に @AGENTS.md のほかの行があります。指示は ${at}AGENTS.md に書いてください"
        fi
    fi

    total=$(($(wc -c <AGENTS.md)))
    path=""
    IFS=/ read -r -a parts <<<"$dir"
    for part in ${parts[@]+"${parts[@]}"}; do
        path+="$part/"
        if [ -f "${path}AGENTS.md" ]; then
            total=$((total + 2 + $(wc -c <"${path}AGENTS.md")))
        fi
    done
    echo "${total} バイト / 上限 ${LIMIT} バイト: ルートから ${at}AGENTS.md まで"
    if [ "$total" -gt "$LIMIT" ]; then
        bad "ルートから ${at}AGENTS.md までの合計が ${total} バイトで、Codex が読む上限の ${LIMIT} バイトを超えています。特定の作業だけで使う指示を、別の文書かスキルに移してください"
    fi
done <<<"$dirs"

exit "$FAILED"
