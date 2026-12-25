#!/usr/bin/env bash
# =====================================================================
# ワークフローが使うアクションの lockfile(.github/workflows/actions.lock)を作り直し、
# 変わったときは、中身を次のジョブに渡す(.github/workflows/relock-actions.yaml から呼ぶ)
#
# 道具の確かめ方:
#   lockfile を作る道具 gh-actions-lock の版と SHA-256 は、guardrails.yaml の「Check workflow lockfile」が
#   使うアクション github/gh-actions-lock の、SHA で固定したコミットの verify/checksums.json から読む。
#   ここに版を書かないので、Dependabot がアクションの版を上げると、作り直す道具の版も同じ版になる。
#   SHA-256 が違えば、道具を動かさずに失敗で終わる。
#
# 出力:
#   変わったときは、差分をログに出し、base64 で1行にした中身を、ジョブの出力 lockfile に書く。
#   変わらないときは、出力に何も書かない。
#   uses: の行など、lockfile のほかのファイルを道具が書き換えたときは、失敗で終わる。
#
# テスト: .github/scripts/tests/test-relock-actions.sh
#   環境変数 ACTIONS_LOCK_RAW_BASE ACTIONS_LOCK_RELEASE_BASE は、テストで取り先を差し替えるためのもの
# =====================================================================
set -euo pipefail

LOCKFILE=.github/workflows/actions.lock
RAW_BASE="${ACTIONS_LOCK_RAW_BASE:-https://raw.githubusercontent.com/github/gh-actions-lock}"
RELEASE_BASE="${ACTIONS_LOCK_RELEASE_BASE:-https://github.com/github/gh-actions-lock/releases/download}"

fail() {
    echo "::error::lockfile を作り直せませんでした: $1" >&2
    exit 1
}

PINNED=$(sed -nE 's|^ *uses: github/gh-actions-lock@([0-9a-f]{40}) .*|\1|p' .github/workflows/guardrails.yaml)
[[ "$PINNED" =~ ^[0-9a-f]{40}$ ]] || fail "guardrails.yaml から github/gh-actions-lock のコミットを1つに決められませんでした"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
get() {
    curl -fsSL --retry 6 --retry-max-time 120 --max-time 300 -o "$2" "$1" || fail "取れませんでした: $1"
}

get "$RAW_BASE/$PINNED/verify/checksums.json" "$WORK/checksums.json"
VERSION=$(jq -r '.default' "$WORK/checksums.json")
[[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "道具の版の形が違います: ${VERSION}"
EXPECTED=$(jq -r --arg v "$VERSION" '.versions[$v]["linux-amd64"]' "$WORK/checksums.json")
[[ "$EXPECTED" =~ ^[0-9a-f]{64}$ ]] || fail "道具の SHA-256 を読めませんでした: ${VERSION}"

get "$RELEASE_BASE/$VERSION/linux-amd64" "$WORK/gh-actions-lock"
echo "$EXPECTED  $WORK/gh-actions-lock" | sha256sum -c - >/dev/null 2>&1 || fail "道具の SHA-256 が違います: ${VERSION}"
chmod +x "$WORK/gh-actions-lock"

# --no-narrow を外すと、uses: の SHA がタグに書き換わる。--accept-moved は、記録したコミットが
# 配布元から消えたときに、調べないまま受け入れてしまうので付けない
"$WORK/gh-actions-lock" --no-narrow --no-interactive || fail "gh-actions-lock が失敗しました"

# 新しくできた lockfile も差分に出す
git add -N -- "$LOCKFILE"
others=$(git diff --name-only -- . ":(exclude)$LOCKFILE")
[ -z "$others" ] || fail "道具が lockfile のほかのファイルを書き換えました: ${others}"

if git diff --quiet -- "$LOCKFILE"; then
    echo "lockfile は変わりません。"
    exit 0
fi
git --no-pager diff -- "$LOCKFILE"
echo "lockfile=$(base64 -w0 "$LOCKFILE")" >>"$GITHUB_OUTPUT"
echo "lockfile が変わりました。次のジョブが PR にコミットします。"
