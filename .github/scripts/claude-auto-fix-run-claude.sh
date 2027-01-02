#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix、weekly-mutation-tests、weekly-ci-speedup のジョブで、Claude を1回動かし、結果を見分け、
# 変更を差分に書き出すスクリプト
#
# 使い方: claude-auto-fix-run-claude.sh <材料のファイル> <差分の出力先>
#
# 環境変数:
#   CLAUDE_CODE_OAUTH_TOKEN  Claude の鍵(secrets.CLAUDE_CODE_OAUTH_TOKEN)。空なら Claude を動かさずに key にする
#   RUNNER_TEMP              AI に渡す文と結果を置く一時のフォルダを作るフォルダ(必須)
#   CAF_PROMPT               指示の文のファイル(既定は .github/claude-auto-fix/prompt.md)
#   CAF_TARGET_DIR           Claude に直させる作業のフォルダ(既定は今のフォルダの target)。
#                            Git のリポジトリで、起点のコードの差分は index に入れておく。
#                            このスクリプトは、index と作業のフォルダの違いだけを Claude の変更として書き出す
#   CAF_TIMEOUT              Claude を打ち切るまでの時間(timeout の書き方。既定は 30m)
#   CAF_MAX_TURNS            Claude の往復の数の上限(既定は 60)
#
# 標準出力には、次の2行だけを書く。
#   outcome=<ok|key|unavailable|unfixed>
#   reason=<理由の種類>
# 理由の種類:
#   ok          changed            変更があり、差分を書き出した
#   key         key-missing        鍵が空だった
#               auth-failed        鍵が使えなかった
#   unavailable usage-limit        使用量の上限に届いた
#               timeout            CAF_TIMEOUT の時間で打ち切った
#               unreadable-result  CLI の出力を読めなかった
#               execution-error    そのほかの失敗
#   unfixed     max-turns          CAF_MAX_TURNS の往復で終えられなかった
#               no-change          変更が空だった
#               secret-in-diff     差分に鍵の値か sk-ant- で始まる文字列があった
# ok のときだけ差分の出力先にファイルを書き、そのほかのときは差分を捨てる。
#
# CLI の起動と出力の読み取りは、同じフォルダの run-ai.sh が行う。
#
# 引数と環境の誤りは 2 で終わる。差分を書き出せないなどの、このスクリプトの中の失敗は 1 で終わる。
# =====================================================================
set -euo pipefail

usage() {
    echo "::error::claude-auto-fix-run-claude: $1" >&2
    echo "使い方: claude-auto-fix-run-claude.sh <材料のファイル> <差分の出力先>" >&2
    exit 2
}
fail() {
    echo "::error::claude-auto-fix-run-claude: $1" >&2
    exit 1
}
result() {
    printf 'outcome=%s\nreason=%s\n' "$1" "$2"
    exit 0
}

[ $# -eq 2 ] || usage "引数は2つです(${#}個でした)"
MATERIALS="$1"
PATCH_OUT="$2"
[ -f "$MATERIALS" ] && [ -r "$MATERIALS" ] || usage "材料のファイルを読めません: ${MATERIALS}"
[ -n "$PATCH_OUT" ] || usage "差分の出力先が空です"
[ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ] || usage "RUNNER_TEMP のフォルダがありません"
PROMPT="${CAF_PROMPT:-$(dirname "${BASH_SOURCE[0]}")/../claude-auto-fix/prompt.md}"
[ -f "$PROMPT" ] && [ -r "$PROMPT" ] || usage "指示の文のファイルを読めません: ${PROMPT}"
TARGET="${CAF_TARGET_DIR:-target}"
[ -d "$TARGET" ] || usage "作業のフォルダがありません: ${TARGET}"
TARGET=$(cd "$TARGET" && pwd)
git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1 || usage "作業のフォルダが Git のリポジトリではありません: ${TARGET}"
RT=$(cd "$RUNNER_TEMP" && pwd)
KEY="${CLAUDE_CODE_OAUTH_TOKEN:-}"

# 差分の出力先には、ok のときだけファイルを置く
rm -f -- "$PATCH_OUT"

W=$(mktemp -d "$RT/caf-claude.XXXXXX") || fail "一時のフォルダを作れません"
trap 'rm -rf -- "$W"' EXIT

cat -- "$PROMPT" "$MATERIALS" >"$W/input.txt" || fail "Claude に渡す文を作れません"

bash "$(dirname "${BASH_SOURCE[0]}")/run-ai.sh" --mode edit --dir "$TARGET" --work "$W" --input "$W/input.txt" --output "$W/result.json" \
    --timeout "${CAF_TIMEOUT:-30m}" --max-turns "${CAF_MAX_TURNS:-60}" || fail "Claude を動かせませんでした"
status=$(jq -r .status "$W/result.json") || fail "Claude の結果を読めません"
case "$status" in
ok) ;;
no-key) result key key-missing ;;
auth-failed) result key auth-failed ;;
usage-limit) result unavailable usage-limit ;;
timeout) result unavailable timeout ;;
unreadable) result unavailable unreadable-result ;;
error) result unavailable execution-error ;;
max-turns) result unfixed max-turns ;;
*) fail "$(jq -r '.detail // "知らない結果です: \(.status)"' "$W/result.json")" ;;
esac

# Claude が新しく作ったファイルも差分に入るよう、まだ追っていないファイルを intent-to-add で index に載せる
git -C "$TARGET" ls-files -z --others --exclude-standard >"$W/untracked" || fail "追っていないファイルを読めません"
if [ -s "$W/untracked" ]; then
    git -C "$TARGET" add --intent-to-add --pathspec-from-file="$W/untracked" --pathspec-file-nul ||
        fail "新しいファイルを index に載せられません"
fi
git -C "$TARGET" diff --binary >"$W/claude.patch" || fail "差分を書き出せません"

[ -s "$W/claude.patch" ] || result unfixed no-change
if grep -qF -- "$KEY" "$W/claude.patch" || grep -q 'sk-ant-' "$W/claude.patch"; then
    result unfixed secret-in-diff
fi

mv -- "$W/claude.patch" "$PATCH_OUT" || fail "差分を出力先に置けません: ${PATCH_OUT}"
result ok changed
