#!/usr/bin/env bash
# =====================================================================
# Claude Code の CLI を配布元から取り、配布元の署名を確かめてから PATH に足す
# (.github/actions/verified-claude から呼ぶ)
#
# なぜ要るのか:
#   claude-auto-fix-target.yaml の edit ジョブは、Claude を動かす鍵(CLAUDE_CODE_OAUTH_TOKEN)を扱う。
#   そのため、Claude Code の配布元が署名した物だけを使う。
#
# 確かめられなければ、CLI を PATH に足さずに失敗で終わる。
#
# テスト: .github/scripts/tests/test-install-verified-claude.sh
# 使い方: install-verified-claude.sh [--quiet] <版>
#   --quiet を渡すと、入れられなくてもログに出さずに 0 で終わり、理由を RUNNER_TEMP の verified-claude-failed に残す。
#   入れられたときは、このファイルを残さない
#   環境変数 CLAUDE_DIST_BASE CLAUDE_INSTALL_DIR は、テストで取り先と置き場を差し替えるためのもの
# =====================================================================
set -euo pipefail

# Claude Code の公式の文書が示す、配布元の署名の鍵の指紋
CLAUDE_KEY_FPR=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE

if [ "${1:-}" = --quiet ]; then
    shift
    FAILED="${RUNNER_TEMP:?}/verified-claude-failed"
    # 途中で止められても残るように、入れる前に作る
    : >"$FAILED"
    if bash "$0" "$@" >"$FAILED" 2>&1; then rm -f "$FAILED"; fi
    exit 0
fi

# --quiet では、読み込めなかった理由もファイルに残すように、上の --quiet の処理より後で読み込む
INSTALL_NAME='Claude Code の CLI'
# shellcheck source=.github/scripts/lib-install-verified.sh
source "$(cd "$(dirname "$0")" && pwd)/lib-install-verified.sh" || exit 1
GET_MAX_TIME=600

[ "$#" -eq 1 ] || fail "使い方: install-verified-claude.sh <版>"
VERSION="$1"
check_install_env "$VERSION"

BASE="${CLAUDE_DIST_BASE:-https://downloads.claude.ai}"
KEY_URL="${BASE}/keys/claude-code.asc"
DIST="${BASE}/claude-code-releases/${VERSION}"
PLATFORM=linux-x64
DEST="${CLAUDE_INSTALL_DIR:-${RUNNER_TEMP:-/tmp}/verified-claude}/${VERSION}"

make_work
get "$KEY_URL" "$WORK/key.asc"
gpg --batch --quiet --import "$WORK/key.asc" >/dev/null 2>&1 || fail "公開鍵を取り込めませんでした: ${KEY_URL}"
KEYS=$(gpg --batch --with-colons --list-keys 2>/dev/null |
    awk -F: '$1 == "pub" { p = 1; next } $1 == "fpr" && p { print $10; p = 0 }')
[ "$KEYS" = "$CLAUDE_KEY_FPR" ] ||
    fail "公開鍵の指紋が、配布元の鍵の指紋(${CLAUDE_KEY_FPR})と違います: $(printf '%s' "$KEYS" | tr '\n' ' ')"

get "${DIST}/manifest.json" "$WORK/manifest.json"
get "${DIST}/manifest.json.sig" "$WORK/manifest.json.sig"
gpg --batch --status-file "$WORK/status" --verify "$WORK/manifest.json.sig" "$WORK/manifest.json" >/dev/null 2>&1 ||
    fail "manifest.json の署名が正しくありません。"
TRUSTED="$CLAUDE_KEY_FPR"
check_signers manifest.json "manifest.json の署名した者" "配布元の鍵ではありません。"

got_version=$(jq -r '.version | strings' "$WORK/manifest.json" 2>/dev/null) || got_version=""
[ "$got_version" = "$VERSION" ] || fail "署名された manifest.json の版(${got_version})が、入れる版(${VERSION})と違います。"
want=$(jq -r --arg p "$PLATFORM" '.platforms[$p].checksum | strings' "$WORK/manifest.json" 2>/dev/null) || want=""
[[ "$want" =~ ^[0-9a-f]{64}$ ]] || fail "署名された manifest.json に、${PLATFORM} の SHA-256 がありません。"

get "${DIST}/${PLATFORM}/claude" "$WORK/claude"
got=$(sha256sum "$WORK/claude" | awk '{ print $1 }')
[ "$got" = "$want" ] || fail "${PLATFORM}/claude の SHA-256 が、署名された manifest.json の値と違います。"

rm -rf "$DEST"
mkdir -p "$DEST"
mv "$WORK/claude" "$DEST/claude"
chmod +x "$DEST/claude"
echo "$DEST" >>"$GITHUB_PATH"
echo "Claude Code の CLI ${VERSION} を、配布元の鍵 ${CLAUDE_KEY_FPR} の署名で確かめてから入れました。"
