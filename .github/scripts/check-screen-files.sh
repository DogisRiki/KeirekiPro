#!/usr/bin/env bash
# =====================================================================
# PR が画面のファイルを変えたかを確かめる(pre-merge-check.yaml から実行)
#
# 画面のファイルを変えた PR は、Issue と PR に pre-merge-check ラベルが無くても、
# 所有者が、操作を録画した動画か開発サーバの画面で確認し、承認するまでマージしない。
# ラベルの付け忘れで、所有者の画面確認を通らずに画面がマージされないようにするためである。
#
# 画面のファイル:
#   frontend/src/pages/ の下のファイル
#   frontend/src/components/ の下のファイル
#   frontend/src/routes/ の下のファイル
#   frontend/src/features/<機能>/components/ の下のファイル
#   ただし、__tests__/ の下のファイルと、名前に .test. か .stories. を含むファイルは数えない。
#   テストだけを変えた PR では、画面が変わらないためである。
#   名前を変えたファイルと消したファイルも、変える前の名前で数える。
#
# 一覧の読み方:
#   gh api の --paginate には --slurp を併せ、すべてのページを1つの配列として jq で読む。
#
# 出力:
#   標準出力に、画面のファイルを変えたなら true、変えていないなら false を1行だけ書く。
#   標準エラーに、数えた画面のファイルを「Screen file: <パス>」の形で1行ずつ書く。
#
# 終了コード:
#   0 = 判定できた(標準出力に true か false を書いた)
#   2 = 判定不能(引数か環境変数の欠落、API の失敗、応答を解釈できない)。
#       呼ぶ側の手順を失敗にし、確かめられないまま緑にしない
#
# テスト: .github/scripts/tests/test-check-screen-files.sh
# 使い方: check-screen-files.sh <PR の番号>
#   環境変数 GITHUB_REPOSITORY(必須。ランナーが既定で渡す)。gh は GH_TOKEN で認証する
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

PR="${1:-}"
if ! [[ "$PR" =~ ^[1-9][0-9]*$ ]]; then
    echo "使い方: check-screen-files.sh <PR の番号>" >&2
    exit 2
fi
REPO="${GITHUB_REPOSITORY:-}"
if [ -z "$REPO" ]; then
    echo "環境変数 GITHUB_REPOSITORY が要ります" >&2
    exit 2
fi

files=$(gh api "repos/${REPO}/pulls/${PR}/files" --paginate --slurp |
    jq -r '.[][] | .filename, (.previous_filename // empty)')

# grep は当たる行が無いと 1 で終わるので、|| true で判定を続ける
screen=$(grep -E '^frontend/src/((pages|components|routes)/|features/[^/]+/components/)' <<<"$files" |
    grep -Ev '/__tests__/|\.(test|stories)\.[^/]*$' || true)

if [ -n "$screen" ]; then
    while IFS= read -r f; do
        echo "Screen file: $f" >&2
    done <<<"$screen"
    echo true
else
    echo false
fi
