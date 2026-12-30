# shellcheck shell=bash
# =====================================================================
# 配布元の署名を確かめてから道具を入れるスクリプトの共通の処理
# (install-verified-node.sh / install-verified-terraform.sh / install-verified-claude.sh から source して使う)
#
# 呼び出し側の決まり:
#   - set -euo pipefail を設定し、INSTALL_NAME に、失敗の文に書く道具の名前を入れてから source する
#   - 署名を確かめないまま続けないよう、source の行に || exit 1 を付ける
#   - 関数を if や || や $(...) の中で呼ばない。中のコマンドが失敗しても止まらなくなるためである
#
# どの関数も、確かめられなければ、::error:: の行を標準エラーに出して 1 で終わる。
#
# テスト: .github/scripts/tests/test-install-verified-{node,terraform,claude}.sh
# =====================================================================

# ダウンロード1回の上限の秒数。大きいファイルを取るスクリプトは、source したあとに上書きする
GET_MAX_TIME=300

fail() {
    echo "::error::${INSTALL_NAME} の署名を確かめられませんでした: $1" >&2
    exit 1
}

# 使い方: check_install_env <版>。版の形と、ランナーの CPU と、GITHUB_PATH があることを確かめる
check_install_env() {
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "版の形が違います: $1"
    [ "$(uname -m)" = x86_64 ] || fail "x64 のランナーにだけ対応しています: $(uname -m)"
    [ -n "${GITHUB_PATH:-}" ] || fail "GITHUB_PATH がありません。"
}

# 終わるときに消す作業のフォルダを WORK に作り、gpg の鍵の置き場をその中の空のフォルダにする
make_work() {
    WORK=$(mktemp -d)
    GNUPGHOME="$WORK/gnupg"
    export GNUPGHOME
    trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
    mkdir -m 700 "$GNUPGHOME"
}

# 使い方: get <URL> <保存するファイル>
get() {
    curl -fsSL --retry 6 --retry-max-time 120 --max-time "$GET_MAX_TIME" -o "$2" "$1" || fail "取れませんでした: $1"
}

# 使い方: read_trusted <一覧のファイル> <道具>。信頼する署名者の指紋を、1行に1つの形で TRUSTED に入れる
read_trusted() {
    local fpr
    TRUSTED=$(jq -r --arg t "$2" '.[$t].fingerprints | if type == "array" and length > 0 then .[] else error("no fingerprints") end' \
        "$1" 2>/dev/null) || fail "信頼する署名者の指紋を読めませんでした: $1"
    for fpr in $TRUSTED; do
        [[ "$fpr" =~ ^[0-9A-F]{40}$ ]] || fail "信頼する署名者の指紋を読めませんでした: $1"
    done
}

# 使い方: check_signers <署名されたファイルの名前> [<一覧に無い者の呼び方> <一覧に無いことを表す文>]
# gpg が $WORK/status に書いた結果から、期限内で失効していない鍵の署名があり、署名した者の主鍵の指紋が
# すべて TRUSTED にあることを確かめる。署名した者の指紋を SIGNERS_FOUND に入れる
check_signers() {
    local signer
    grep -q '^\[GNUPG:\] GOODSIG ' "$WORK/status" ||
        fail "$1 に、期限内で失効していない鍵の署名がありません。"
    SIGNERS_FOUND=$(awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" { print $NF }' "$WORK/status")
    [ -n "$SIGNERS_FOUND" ] || fail "$1 の署名した者を読めませんでした。"
    for signer in $SIGNERS_FOUND; do
        grep -qxF -- "$signer" <<<"$TRUSTED" ||
            fail "${2:-署名した者}(${signer})が、${3:-信頼する署名者の一覧にありません。}"
    done
}
