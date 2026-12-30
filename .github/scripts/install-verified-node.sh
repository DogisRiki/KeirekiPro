#!/usr/bin/env bash
# =====================================================================
# Node.js を nodejs.org から取り、配布元の署名を確かめてから PATH に足す
# (.github/actions/verified-node から呼ぶ)
#
# なぜ要るのか:
#   actions/setup-node は actions/node-versions が詰め直した tarball を入れ、配布元の署名を
#   確かめない。CI は本番に配る frontend のファイルを組み立て、秘密の値を扱うので、
#   Node.js の配布元が署名した物だけを使う。
#
# 署名者の一覧と公開鍵:
#   信頼する署名者の指紋は、ci-tool-fast-update のスキルと同じ一覧
#   (.claude/scripts/ci-tool-signature/trusted-signers.json の node.fingerprints)である。
#   公開鍵をリポジトリに置くのは、ジョブごとにダウンロードすると、鍵を配るサーバーの障害で、
#   すべてのジョブが失敗するため。鍵の中身が違っていても、署名した主鍵の指紋を一覧と比べるので、
#   一覧に無い者の署名は通らない
#
# テスト: .github/scripts/tests/test-install-verified-node.sh
# 使い方: install-verified-node.sh <版>
#   環境変数 NODE_DIST_BASE NODE_KEYS_BASE TRUSTED_SIGNERS_FILE NODE_INSTALL_DIR は、
#   テストで取り先と置き場を差し替えるためのもの
# =====================================================================
set -euo pipefail

INSTALL_NAME=Node.js
# shellcheck source=.github/scripts/lib-install-verified.sh
source "$(cd "$(dirname "$0")" && pwd)/lib-install-verified.sh" || exit 1

[ "$#" -eq 1 ] || fail "使い方: install-verified-node.sh <版>"
VERSION="$1"
check_install_env "$VERSION"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIGNERS="${TRUSTED_SIGNERS_FILE:-$ROOT/.claude/scripts/ci-tool-signature/trusted-signers.json}"
# 鍵は https://github.com/nodejs/release-keys の keys/ からコピーしたもの。一覧に署名者を足すときと、
# 署名者が鍵の期限を延ばしたときは、同じ場所の「<指紋>.asc」をコピーする
KEYS_BASE="${NODE_KEYS_BASE:-file://$ROOT/.claude/scripts/ci-tool-signature/node-keys}"
DIST="${NODE_DIST_BASE:-https://nodejs.org/dist}/v${VERSION}"
TARBALL="node-v${VERSION}-linux-x64.tar.gz"
DEST="${NODE_INSTALL_DIR:-${RUNNER_TEMP:-/tmp}/verified-node}/v${VERSION}"

make_work
read_trusted "$SIGNERS" node
for fpr in $TRUSTED; do
    get "${KEYS_BASE}/${fpr}.asc" "$WORK/${fpr}.asc"
    gpg --batch --quiet --import "$WORK/${fpr}.asc" >/dev/null 2>&1 || fail "公開鍵を取り込めませんでした: ${fpr}"
done

# 署名された範囲の文だけを SHASUMS256.txt に書く。範囲の外に足された行は読まない
get "${DIST}/SHASUMS256.txt.asc" "$WORK/SHASUMS256.txt.asc"
gpg --batch --status-file "$WORK/status" --output "$WORK/SHASUMS256.txt" \
    --decrypt "$WORK/SHASUMS256.txt.asc" >/dev/null 2>&1 || fail "SHASUMS256.txt.asc の署名が正しくありません。"
check_signers SHASUMS256.txt.asc

want=$(awk -v n="$TARBALL" '$2 == n && $1 ~ /^[0-9a-f]{64}$/ { print $1; exit }' "$WORK/SHASUMS256.txt")
[ -n "$want" ] || fail "署名された SHASUMS256.txt に、${TARBALL} のハッシュがありません。"
get "${DIST}/${TARBALL}" "$WORK/${TARBALL}"
got=$(sha256sum "$WORK/${TARBALL}" | awk '{ print $1 }')
[ "$got" = "$want" ] || fail "${TARBALL} のハッシュが、署名された SHASUMS256.txt の値と違います。"

mkdir -p "$DEST"
tar -xzf "$WORK/${TARBALL}" -C "$DEST" --strip-components=1 --no-same-owner
[ -x "$DEST/bin/node" ] || fail "${TARBALL} の中に bin/node がありません。"
echo "$DEST/bin" >>"$GITHUB_PATH"
echo "Node.js ${VERSION} を、署名した者 ${SIGNERS_FOUND} の署名で確かめてから入れました。"
