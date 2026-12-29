#!/usr/bin/env bash
# =====================================================================
# check-audit-node-key-expiry.sh の自動テスト(audit-weekly CI の自己テストから実行)
#
# テスト用の公開鍵を本物の gpg で作り、終了コードと、GITHUB_STEP_SUMMARY に書いた報告を確認する。
#   0 = 逸脱なし / 1 = 逸脱あり / 2 = 判定不能
#
# 判定の時刻(NOW_EPOCH)は、作った公開鍵の期限を gpg から読み、その期限からの秒数で指定する。
# 公開鍵を作った時刻によって期限が変わるので、決まった時刻を書くと、期限の境の確認ができないためである。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 実行には gpg と jq と GNU の date が必要である(Linux のコンテナか CI で実行する)。
# 環境変数 KP_TEST_CASE にケースの名前を入れると、そのケースだけを実行する。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-audit-node-key-expiry.sh"
REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
export GNUPGHOME="$WORK/signer-gnupg"
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
mkdir -m 700 "$GNUPGHOME"
mkdir -p "$WORK/keys"

DAY=86400
HEAD_SOON="### :rotating_light: Node.js の署名を確認する公開鍵の期限が近づいています"
HEAD_UNDECIDABLE="### :warning: Node.js の署名を確認する公開鍵の期限を確認できませんでした(判定不能)"

# 使い方: new_key <名前> <主鍵の期限>。主鍵だけの鍵を作り、指紋を出力する
new_key() {
    gpg --batch --quiet --passphrase '' --quick-gen-key "$1 <$1@example.invalid>" ed25519 cert "$2" 2>/dev/null
    gpg --batch --with-colons --list-keys "$1@example.invalid" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }'
}
# 使い方: add_sub <主鍵の指紋> <sign か encr> <期限>
add_sub() {
    local algo=ed25519
    [ "$2" = encr ] && algo=cv25519
    gpg --batch --quiet --passphrase '' --quick-add-key "$1" "$algo" "$2" "$3" 2>/dev/null
}
# 使い方: export_key <主鍵の指紋> [<ファイルの名前にする指紋>]
export_key() {
    gpg --batch --armor --export "$1" >"$WORK/keys/${2:-$1}.asc"
}
# 使い方: primary_exp <主鍵の指紋>。主鍵の期限のエポック秒を出力する
primary_exp() {
    gpg --batch --with-colons --list-keys "$1" 2>/dev/null | awk -F: '$1 == "pub" { print $7; exit }'
}
# 使い方: sub_exp <主鍵の指紋> <何番目の副鍵か>。副鍵の期限のエポック秒を出力する
sub_exp() {
    gpg --batch --with-colons --list-keys "$1" 2>/dev/null | awk -F: -v n="$2" '$1 == "sub" && ++i == n { print $7; exit }'
}
# 使い方: gpg_day <主鍵の指紋>。gpg が表示する主鍵の期限の日付(UTC)を出力する。
# スクリプトと同じ date の計算で期待する日付を作ると、計算の間違いに気づけないためである
gpg_day() {
    TZ=UTC gpg --batch --list-keys "$1" 2>/dev/null | sed -n 's/^pub .*\[expires: \([0-9-]*\)\].*/\1/p' | head -n 1
}
# 使い方: signers <指紋>...。信頼する署名者の一覧を $WORK/signers.json に書く
signers() {
    local list
    list=$(printf '"%s",' "$@")
    printf '{"node":{"fingerprints":[%s]}}\n' "${list%,}" >"$WORK/signers.json"
}

# 使い方: run <判定の時刻> [<一覧>] [<公開鍵のフォルダ>] [<日数>]
run() {
    : >"$WORK/summary"
    NOW_EPOCH="$1" GITHUB_STEP_SUMMARY="$WORK/summary" \
        bash "$SCRIPT" "${2:-$WORK/signers.json}" "${3:-$WORK/keys}" "${4:-30}" >"$WORK/out" 2>"$WORK/err"
    RC=$?
}
# 使い方: check <期待する終了コード> <説明> <run の引数>...
check() {
    local want_rc="$1" name="$2"
    shift 2
    run "$@"
    if [ "$RC" -eq "$want_rc" ]; then
        pass "$name"
    else
        fail "$name" "終了コード: 期待 ${want_rc} / 実際 ${RC}"
        sed 's/^/    stderr: /' "$WORK/err"
    fi
}
check_summary() {
    if grep -qxF -- "$1" "$WORK/summary"; then
        pass "$2"
    else
        fail "$2" "報告に「$1」の行がありません"
        sed 's/^/    summary: /' "$WORK/summary"
    fi
}
check_summary_lacks() {
    if grep -qF -- "$1" "$WORK/summary"; then
        fail "$2" "報告に「$1」があります"
    else
        pass "$2"
    fi
}
check_summary_empty() {
    if [ -s "$WORK/summary" ]; then
        fail "$1" "報告が空ではありません"
        sed 's/^/    summary: /' "$WORK/summary"
    else
        pass "$1"
    fi
}
# 使い方: check_undecidable <説明> <報告に含まれるはずの理由>
check_undecidable() {
    check_summary "$HEAD_UNDECIDABLE" "$1: 判定不能の見出しを書く"
    if grep -qF -- "$2" "$WORK/summary"; then
        pass "$1: 理由を書く"
    else
        fail "$1: 理由を書く" "報告に「$2」がありません"
        sed 's/^/    summary: /' "$WORK/summary"
    fi
    check_summary_lacks "$HEAD_SOON" "$1: 逸脱ありの見出しを書かない"
}

start_case() { echo "--- $1 ---"; }
CASE_HOOK=start_case

# 期限の無い鍵、主鍵に期限のある鍵2つ
NEVER=$(new_key never never)
P60=$(new_key p60 60d)
P200=$(new_key p200 200d)
# 主鍵に期限が無く、署名用の副鍵が1つの鍵
S1=$(new_key s1 never)
add_sub "$S1" sign 60d
# 主鍵に期限が無く、古い署名用の副鍵と新しい署名用の副鍵がある鍵
S2=$(new_key s2 never)
add_sub "$S2" sign 10d
add_sub "$S2" sign 400d
# 主鍵に期限が無く、暗号化用の副鍵だけに期限がある鍵
ENC=$(new_key enc never)
add_sub "$ENC" encr 10d
# 主鍵に期限が無く、期限のある署名用の副鍵と、期限の無い署名用の副鍵がある鍵
S3=$(new_key s3 never)
add_sub "$S3" sign 10d
add_sub "$S3" sign never
# S3 と同じ2つの副鍵を、逆の順に持つ鍵
S4=$(new_key s4 never)
add_sub "$S4" sign never
add_sub "$S4" sign 10d
for k in "$NEVER" "$P60" "$P200" "$S1" "$S2" "$ENC" "$S3" "$S4"; do
    [[ "$k" =~ ^[0-9A-F]{40}$ ]] || { echo "FAIL テスト用の鍵を作れませんでした"; exit 1; }
    export_key "$k"
done
E60=$(primary_exp "$P60")
E200=$(primary_exp "$P200")
ES1=$(sub_exp "$S1" 1)
ES2_OLD=$(sub_exp "$S2" 1)
ES2_NEW=$(sub_exp "$S2" 2)
EENC=$(sub_exp "$ENC" 1)
ES3=$(sub_exp "$S3" 1)
ES4=$(sub_exp "$S4" 2)
for e in "$E60" "$E200" "$ES1" "$ES2_OLD" "$ES2_NEW" "$EENC" "$ES3" "$ES4"; do
    [[ "$e" =~ ^[0-9]+$ ]] || { echo "FAIL テスト用の鍵の期限を読めませんでした"; exit 1; }
done
D60=$(gpg_day "$P60")
D200=$(gpg_day "$P200")
for d in "$D60" "$D200"; do
    [[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "FAIL テスト用の鍵の期限の日付を読めませんでした"; exit 1; }
done

if want primary-within; then
    signers "$NEVER" "$P60"
    check 1 "主鍵の期限がちょうど30日後なら逸脱あり" $((E60 - 30 * DAY))
    check_summary "$HEAD_SOON" "逸脱ありの見出しを書く"
    check_summary "- \`${P60}\`: 主鍵の期限は ${D60} です(あと 30 日)" "指紋と期限の日付と、期限までの日数を書く"
    check_summary_lacks "$NEVER" "期限の無い公開鍵は書かない"
    check_summary "対象: \`$WORK/keys\`" "公開鍵のフォルダを書く"
    check 1 "主鍵の期限まで1日未満でも逸脱あり" $((E60 - 3600))
    check_summary "- \`${P60}\`: 主鍵の期限は ${D60} です(あと1日未満)" "期限まで1日未満と書く"
fi

if want primary-outside; then
    signers "$NEVER" "$P60"
    check 0 "主鍵の期限が30日と1秒後なら逸脱なし" $((E60 - 30 * DAY - 1))
    check_summary_empty "逸脱なしのときは報告を書かない"
    check 1 "日数を60にすると、同じ時刻で逸脱あり" $((E60 - 30 * DAY - 1)) "" "" 60
    check_summary "リポジトリに保存した次の公開鍵は、期限が 60 日以内に切れるか、すでに切れています。" "指定した日数を報告に書く"
fi

if want primary-expired; then
    signers "$P60"
    check 1 "主鍵の期限と同じ時刻なら、期限切れとして逸脱あり" "$E60"
    check_summary "- \`${P60}\`: 主鍵の期限は ${D60} で、すでに切れています" "期限が切れたと書く"
    check 1 "主鍵の期限を過ぎたあとも逸脱あり" $((E60 + 100 * DAY))
    check_summary "- \`${P60}\`: 主鍵の期限は ${D60} で、すでに切れています" "期限を過ぎたあとも、期限が切れたと書く"
fi

if want no-expiry; then
    signers "$NEVER"
    check 0 "期限の無い公開鍵だけなら逸脱なし" $((E60 + 10000 * DAY))
    check_summary_empty "期限の無い公開鍵だけのときは報告を書かない"
fi

if want several-keys; then
    signers "$P200" "$NEVER" "$P60"
    check 1 "2つの公開鍵の期限が近ければ逸脱あり" $((E200 - 5 * DAY))
    check_summary "- \`${P200}\`: 主鍵の期限は ${D200} です(あと 5 日)" "期限が近い公開鍵を書く"
    check_summary "- \`${P60}\`: 主鍵の期限は ${D60} で、すでに切れています" "期限が切れた公開鍵も同じ報告に書く"
    expect_eq "一覧の順に書く" "$(grep -c '^- ' "$WORK/summary"):$(grep -n '^- ' "$WORK/summary" | head -n 1 | grep -c "$P200")" "2:1"
    check 1 "片方だけ期限が近ければ、その公開鍵だけを書く" $((E60 - 5 * DAY))
    check_summary_lacks "$P200" "期限まで30日より長い公開鍵は書かない"
fi

if want signing-subkey; then
    signers "$S1"
    check 1 "署名用の副鍵の期限がちょうど30日後なら逸脱あり" $((ES1 - 30 * DAY))
    check_summary "- \`${S1}\`: 署名用の副鍵の期限は $(date -u -d "@$ES1" +%F) です(あと 30 日)" "主鍵の指紋と副鍵の期限を書く"
    check 0 "署名用の副鍵の期限が30日と1秒後なら逸脱なし" $((ES1 - 30 * DAY - 1))
    check_summary_empty "副鍵の期限まで30日より長いときは報告を書かない"
    check 0 "署名用の副鍵の期限が切れたあとは報告しない" "$ES1"
    check_summary_empty "期限の切れた副鍵は報告を書かない"
fi

if want newer-subkey; then
    signers "$S2"
    check 0 "新しい署名用の副鍵があれば、古い副鍵の期限が近くても逸脱なし" $((ES2_OLD - 5 * DAY))
    check_summary_empty "古い副鍵の期限は報告を書かない"
    check 0 "古い副鍵の期限が切れたあとも逸脱なし" $((ES2_OLD + DAY))
    check 1 "最も期限の遅い署名用の副鍵の期限が近ければ逸脱あり" $((ES2_NEW - 5 * DAY))
    check_summary "- \`${S2}\`: 署名用の副鍵の期限は $(date -u -d "@$ES2_NEW" +%F) です(あと 5 日)" "最も期限の遅い副鍵の期限を書く"
    expect_eq "副鍵の報告は1行だけ書く" "$(grep -c '^- ' "$WORK/summary")" 1
fi

if want other-subkeys; then
    signers "$ENC"
    check 0 "暗号化用の副鍵の期限は判定しない" $((EENC - 5 * DAY))
    check_summary_empty "暗号化用の副鍵の期限は報告を書かない"
    signers "$S3"
    check 0 "期限の無い署名用の副鍵があれば逸脱なし" $((ES3 - 5 * DAY))
    check_summary_empty "期限の無い署名用の副鍵があるときは報告を書かない"
    signers "$S4"
    check 0 "期限の無い署名用の副鍵が先にあっても逸脱なし" $((ES4 - 5 * DAY))
    check_summary_empty "期限の無い署名用の副鍵が先にあるときも報告を書かない"
fi

if want revoked-subkey; then
    # 期限の遅い署名用の副鍵が失効していると、期限の近い副鍵が、署名に使える最後の副鍵になる
    RV=$(new_key rv never)
    add_sub "$RV" sign 10d
    add_sub "$RV" sign 400d
    printf 'key 2\nrevkey\ny\n0\n\ny\nsave\n' |
        gpg --batch --quiet --passphrase '' --pinentry-mode loopback --command-fd 0 --status-fd 1 --edit-key "$RV" >/dev/null 2>&1
    revoked=$(gpg --batch --with-colons --list-keys "$RV" 2>/dev/null | awk -F: '$1 == "sub" && ++i == 2 { print $2 }')
    if [ "$revoked" != r ]; then
        fail "テスト用の副鍵を失効させられませんでした" "有効性: ${revoked}"
    else
        export_key "$RV"
        signers "$RV"
        ERV=$(sub_exp "$RV" 1)
        check 1 "期限の遅い副鍵が失効していれば、残りの副鍵の期限で判定する" $((ERV - 5 * DAY))
        check_summary "- \`${RV}\`: 署名用の副鍵の期限は $(date -u -d "@$ERV" +%F) です(あと 5 日)" "失効していない副鍵の期限を書く"
    fi
fi

if want undecidable-keys; then
    signers "$NEVER" "0123456789ABCDEF0123456789ABCDEF01234567"
    check 2 "公開鍵のファイルが無ければ判定不能" $((E60 - 100 * DAY))
    check_undecidable "ファイルが無い" "指紋 \`0123456789ABCDEF0123456789ABCDEF01234567\` の公開鍵のファイルがありません。"

    mkdir -p "$WORK/wrong"
    gpg --batch --armor --export "$NEVER" >"$WORK/wrong/${P60}.asc"
    signers "$P60"
    check 2 "ファイルの内容が別の主鍵なら判定不能" $((E60 - 5 * DAY)) "" "$WORK/wrong"
    check_undecidable "別の主鍵" "の公開鍵のファイルの主鍵が、ファイルの名前の指紋と違うか、主鍵が1つではありません。"

    mkdir -p "$WORK/two"
    gpg --batch --armor --export "$P60" "$NEVER" >"$WORK/two/${P60}.asc"
    check 2 "ファイルに主鍵が2つあれば判定不能" $((E60 - 100 * DAY)) "" "$WORK/two"
    check_undecidable "主鍵が2つ" "の公開鍵のファイルの主鍵が、ファイルの名前の指紋と違うか、主鍵が1つではありません。"

    mkdir -p "$WORK/broken"
    echo "not a key" >"$WORK/broken/${P60}.asc"
    check 2 "公開鍵として読めないファイルなら判定不能" $((E60 - 100 * DAY)) "" "$WORK/broken"
    check_undecidable "読めないファイル" "の公開鍵のファイルを gpg で読めませんでした。"
fi

if want undecidable-signers; then
    check 2 "一覧のファイルが無ければ判定不能" $((E60 - 100 * DAY)) "$WORK/none.json"
    check_undecidable "一覧が無い" "信頼する署名者の一覧から、Node.js の署名者の指紋を読めませんでした。"
    echo '{"node":{"fingerprints":[]}}' >"$WORK/empty.json"
    check 2 "一覧が空なら判定不能" $((E60 - 100 * DAY)) "$WORK/empty.json"
    check_undecidable "一覧が空" "信頼する署名者の一覧から、Node.js の署名者の指紋を読めませんでした。"
    printf '{"node":{"fingerprints":["%s","../x"]}}\n' "$NEVER" >"$WORK/badfpr.json"
    check 2 "指紋の形が違えば判定不能" $((E60 - 100 * DAY)) "$WORK/badfpr.json"
    check_undecidable "指紋の形が違う" "信頼する署名者の一覧に、指紋の形でない値があります。"
fi

if want bad-arguments; then
    signers "$NEVER"
    : >"$WORK/summary"
    GITHUB_STEP_SUMMARY="$WORK/summary" bash "$SCRIPT" "$WORK/signers.json" "$WORK/keys" >"$WORK/out" 2>"$WORK/err"
    expect_eq "引数が足りなければ終了コード2" "$?" 2
    check 2 "日数が0なら終了コード2" $((E60 - 100 * DAY)) "" "" 0
    check 2 "日数が数でなければ終了コード2" $((E60 - 100 * DAY)) "" "" 30d
    check 2 "判定の時刻が数でなければ終了コード2" abc
fi

if want repository-keys; then
    REAL_SIGNERS="$REPO_ROOT/.claude/scripts/ci-tool-signature/trusted-signers.json"
    REAL_KEYS="$REPO_ROOT/.claude/scripts/ci-tool-signature/node-keys"
    # 2026-12-29T00:00:00Z。この時刻では、どの公開鍵の期限も30日より先にある
    check 0 "リポジトリの公開鍵は、2026-12-29 の時刻で逸脱なし" 1798540800 "$REAL_SIGNERS" "$REAL_KEYS"
    check_summary_empty "リポジトリの公開鍵の報告を書かない"
    # 2096年の時刻では、主鍵に期限のある公開鍵がすべて期限切れになる
    with_expiry=$(for f in "$REAL_KEYS"/*.asc; do
        gpg --batch --show-keys --with-colons "$f" 2>/dev/null |
            awk -F: '$1 == "pub" { e = $7; next } $1 == "fpr" && e != "" { print $10; exit } $1 == "fpr" { exit }'
    done | sort)
    check 1 "リポジトリの公開鍵は、すべての期限のあとの時刻で逸脱あり" 4000000000 "$REAL_SIGNERS" "$REAL_KEYS"
    expect_eq "主鍵に期限のある公開鍵を、すべて期限切れとして書く" \
        "$(grep '主鍵の期限は [0-9-]* で、すでに切れています$' "$WORK/summary" | grep -oE '[0-9A-F]{40}' | sort)" "$with_expiry"
    [ -n "$with_expiry" ] || fail "リポジトリの公開鍵に、主鍵に期限のあるものが1つもありません"
fi

finish_tests
