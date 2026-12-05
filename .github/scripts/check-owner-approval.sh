#!/usr/bin/env bash
# =====================================================================
# 所有者が PR の今の head を承認したかを確かめる
# (dependency-gate.yaml、dependency-review.yaml、guardrails.yaml の escape-hatch と
#  size-check、pre-merge-check.yaml から実行)
#
# 判定: PR のレビューの一覧を読み、次の3つにすべて当てはまるレビューのうち、
#   submitted_at が最も新しいものの state を、所有者の判定とする。
#   1. user.login が所有者(環境変数 GITHUB_REPOSITORY_OWNER)である
#   2. commit_id が、引数で渡した head の SHA と同じである。承認のあとにコミットを
#      足してゲートを通り抜けられないようにする。ブランチ保護の
#      Dismiss stale approvals には頼らない
#   3. state が APPROVED、CHANGES_REQUESTED、DISMISSED のどれかである。
#      COMMENTED は判定に数えない
#   当てはまるレビューが無ければ、判定は NONE とする。
#   判定が APPROVED のときだけ、承認したとみなす。
#
# 一覧の読み方:
#   gh api の --paginate には --slurp を併せる。併せないと、jq の式がページごとに当たり、
#   判定を誤る。gh の --jq は --slurp と併せられないので、jq へパイプして評価する。
#
# 出力:
#   標準出力に、承認したなら true、承認していないなら false を1行だけ書く。
#   標準エラーに、所有者の判定を「Owner review verdict: <判定>」の形で書く。
#
# 終了コード:
#   0 = 判定できた(標準出力に true か false を書いた)
#   2 = 判定不能(引数か環境変数の欠落、API の失敗、応答を解釈できない)。
#       呼ぶ側の手順を失敗にし、承認を確かめられないまま緑にしない
#
# テスト: .github/scripts/tests/test-check-owner-approval.sh
# 使い方: check-owner-approval.sh <PR の番号> <head の SHA>
#   環境変数 GITHUB_REPOSITORY と GITHUB_REPOSITORY_OWNER(どちらも必須。ランナーが既定で渡す)。
#   gh は GH_TOKEN で認証する
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

PR="${1:-}"
HEAD_SHA="${2:-}"
if ! [[ "$PR" =~ ^[1-9][0-9]*$ ]] || ! [[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]]; then
    echo "使い方: check-owner-approval.sh <PR の番号> <head の SHA>" >&2
    exit 2
fi
REPO="${GITHUB_REPOSITORY:-}"
OWNER="${GITHUB_REPOSITORY_OWNER:-}"
if [ -z "$REPO" ] || [ -z "$OWNER" ]; then
    echo "環境変数 GITHUB_REPOSITORY と GITHUB_REPOSITORY_OWNER が要ります" >&2
    exit 2
fi

verdict=$(gh api "repos/${REPO}/pulls/${PR}/reviews" --paginate --slurp |
    jq -r --arg owner "$OWNER" --arg head "$HEAD_SHA" '[.[][] | select(.user.login == $owner) | select(.commit_id == $head) | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED")] | sort_by(.submitted_at) | last | .state // "NONE"')
echo "Owner review verdict: $verdict" >&2
if [ "$verdict" = "APPROVED" ]; then
    echo true
else
    echo false
fi
