# shellcheck shell=bash
# =====================================================================
# install-verified-*.sh のテストが共通に使う処理
#
# test-install-verified-claude.sh、test-install-verified-node.sh、test-install-verified-terraform.sh、
# test-install-verified-trivy.sh が、lib-test.sh のあとに読み込む。
# 読み込むと、expect_fail と make_signing_keys が定義される。gpg は、make_signing_keys を呼ぶまで使わない。
# スタブの gpg か docker を使うテストが、本物の gpg を必要としないようにするためである。
# =====================================================================

# 使い方: expect_fail <名前> <説明> <理由の文に含まれるはずの文字列>
# 直前の実行が終了コード 1 で終わり、$WORK/<名前>/err に理由の文があり、$WORK/<名前>/github_path が空なら成功にする。
# 理由の文を見るのは、配布物を取れなかったことや gpg が無いことでも終了コードは同じ 1 になり、
# 終了コードだけでは、どの確認で停止したのかを区別できないためである
expect_fail() {
    if [ "$RC" -eq 1 ] && grep -qF -- "$3" "$WORK/$1/err" && [ ! -s "$WORK/$1/github_path" ]; then
        ok "$2"
    else
        ng "$2 (exit=${RC} / 標準エラー: $(cat "$WORK/$1/err"))"
    fi
}

# 使い捨ての鍵を2つ、本物の gpg で作り、指紋を TRUSTED_FPR と OTHER_FPR に入れる。
# gpg の鍵の置き場 GNUPGHOME を $WORK の下に変え、テストの終わりに gpg-agent を停止する。
# 停止しないと、gpg-agent がテストのあとも動き続けるためである
make_signing_keys() {
    export GNUPGHOME="$WORK/signer-gnupg"
    trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
    mkdir -m 700 "$GNUPGHOME"
    TRUSTED_FPR=$(new_signing_key trusted)
    OTHER_FPR=$(new_signing_key other)
    [ -n "$TRUSTED_FPR" ] && [ -n "$OTHER_FPR" ] || { echo "FAIL: テスト用の鍵を作れませんでした"; exit 1; }
}
# 使い方: new_signing_key <名前>。署名用の鍵を作り、指紋を出力する
new_signing_key() {
    gpg --batch --quiet --passphrase '' --quick-gen-key "$1 <$1@example.invalid>" ed25519 sign never 2>/dev/null
    gpg --batch --with-colons --list-keys "$1@example.invalid" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }'
}
