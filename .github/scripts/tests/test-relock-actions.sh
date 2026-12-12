#!/usr/bin/env bash
# =====================================================================
# relock-actions.sh の自動テスト
#
# 偽の道具と checksums.json を file:// の URL で読ませる。ネットワークも GitHub の権限も使わない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/relock-actions.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
PIN=5fa07d19c267d19e29f4341f10fdf7f516375038
FAILED=0

# 使い方: run <偽の道具の中身> [道具を差し替える中身]。終了コードを RC に、出力を OUT に置く
run() {
    rm -rf "$WORK/repo" "$WORK/raw" "$WORK/rel"
    mkdir -p "$WORK/repo/.github/workflows" "$WORK/raw/$PIN/verify" "$WORK/rel/v1.2.3"
    printf '#!/usr/bin/env bash\n%s\n' "$1" >"$WORK/rel/v1.2.3/linux-amd64"
    printf '{"default":"v1.2.3","versions":{"v1.2.3":{"linux-amd64":"%s"}}}\n' \
        "$(sha256sum "$WORK/rel/v1.2.3/linux-amd64" | cut -d' ' -f1)" >"$WORK/raw/$PIN/verify/checksums.json"
    [ $# -lt 2 ] || printf '#!/usr/bin/env bash\n%s\n' "$2" >"$WORK/rel/v1.2.3/linux-amd64"
    printf 'steps:\n  - name: x\n    uses: github/gh-actions-lock@%s # verify/v1.2.3\n' "$PIN" >"$WORK/repo/.github/workflows/guardrails.yaml"
    echo old >"$WORK/repo/.github/workflows/actions.lock"
    : >"$WORK/output"
    git -C "$WORK/repo" init -q
    git -C "$WORK/repo" add .
    OUT=$(cd "$WORK/repo" && GITHUB_OUTPUT="$WORK/output" ACTIONS_LOCK_RAW_BASE="file://$WORK/raw" ACTIONS_LOCK_RELEASE_BASE="file://$WORK/rel" bash "$SCRIPT" 2>&1)
    RC=$?
}

# 使い方: check <説明> <期待する終了コード> <出力にあるはずの文>
check() {
    if [ "$RC" -eq "$2" ] && grep -qF -- "$3" <<<"$OUT"; then
        echo "ok   $1"
    else
        echo "FAIL $1 (終了コード ${RC}): $OUT"
        FAILED=1
    fi
}

run 'exit 0'
check "変わらないとき、変わらないと出す" 0 "lockfile は変わりません"
if [ ! -s "$WORK/output" ]; then echo "ok   変わらないとき、出力に何も書かない"; else echo "FAIL 変わらないのに出力を書いた"; FAILED=1; fi

run '[ "$*" = "--no-narrow --no-interactive" ] || exit 9; echo new >.github/workflows/actions.lock'
check "変わったとき、成功で終わる" 0 "lockfile が変わりました"
got=$(sed -n 's/^lockfile=//p' "$WORK/output" | base64 -d)
if [ "$got" = new ]; then echo "ok   出力から、作り直した中身に戻せる"; else echo "FAIL 中身に戻せない: $got"; FAILED=1; fi

run 'exit 0' 'echo tampered >.github/workflows/actions.lock'
check "SHA-256 の違う道具を動かさない" 1 "SHA-256 が違います"
if [ "$(cat "$WORK/repo/.github/workflows/actions.lock")" = old ]; then echo "ok   lockfile は元のまま"; else echo "FAIL 違う道具が動いた"; FAILED=1; fi

run 'echo x >>.github/workflows/guardrails.yaml'
check "道具が uses: のファイルを書き換えたら失敗する" 1 "ほかのファイルを書き換えました"

run 'exit 1'
check "道具が失敗したら失敗する" 1 "gh-actions-lock が失敗しました"

exit "$FAILED"
