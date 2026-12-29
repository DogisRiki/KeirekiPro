#!/usr/bin/env bash
# =====================================================================
# Node.js の署名を確認する公開鍵の期限の確認(audit-weekly CI から実行)
#
# なぜ必要か:
#   CI は、リポジトリに保存した公開鍵で Node.js の署名を確認する(install-verified-node.sh)。
#   保存した公開鍵は、署名者が配布元で期限を延長しても自動では更新されない。期限が切れると、
#   gpg がその鍵の署名を有効と認めなくなり、その鍵で署名された Node.js を使うすべての CI が失敗する。
#   期限が切れる前に、公開鍵を更新する時間を確保する。
#
# 判定: 信頼する署名者の一覧の node.fingerprints の指紋ごとに、<公開鍵のフォルダ>/<指紋>.asc を
#       gpg で読み、次のどちらかに当たる公開鍵を報告する。
#   主鍵:         期限が、判定の時刻から <日数> 日以内に切れるか、すでに切れている
#   署名用の副鍵: 失効していない署名用の副鍵のうち、期限が最も遅いものの期限が、
#                 判定の時刻から <日数> 日以内に切れる
#   当たる公開鍵が無い → exit 0(逸脱なし)
#   1つでもある → 報告を書いて exit 1(逸脱あり)
#   一覧か公開鍵を読めない、ファイルの主鍵の指紋が一覧と違う → exit 2(判定不能。fail closed)
#
# 副鍵の判定の理由:
#   - 期限が最も遅い副鍵だけを判定するのは、署名者が新しい副鍵を追加したあとも、古い副鍵が
#     公開鍵に残るためである。gpg は、署名した副鍵の期限が切れていても署名を有効と認めない
#   - すでに期限が切れた副鍵を報告しないのは、署名者が主鍵で署名するようになった公開鍵を、
#     毎週報告し続けないためである。期限が切れる前の <日数> 日の間は報告される
#
# 終了コード:
#   0 = 逸脱なし / 1 = 逸脱あり / 2 = 判定不能
#   1 は報告を書いたうえでの明示的な exit 1 だけが返す。引数の間違いと、
#   ガードしていないコマンドの想定外の失敗もすべて 2 にする。
#
# テスト: .github/scripts/tests/test-check-audit-node-key-expiry.sh
# 使い方: check-audit-node-key-expiry.sh <信頼する署名者の一覧の JSON> <公開鍵のフォルダ> <日数>
#   環境変数 NOW_EPOCH(テスト用の時刻の固定)
#   GitHub にも外部のサービスにも問い合わせない。gpg と jq と GNU の date が必要である
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

if [ "$#" -ne 3 ]; then
    echo "::error::引数は3個で指定してください: <信頼する署名者の一覧の JSON> <公開鍵のフォルダ> <日数>"
    exit 2
fi
SIGNERS="$1"
KEYS_DIR="$2"
DAYS="$3"
# 算術展開に入るため、形を確認する
if ! [[ "$DAYS" =~ ^[1-9][0-9]{0,3}$ ]]; then
    echo "::error::日数は1〜9999の整数(先頭0なし)で指定してください: ${DAYS}"
    exit 2
fi
NOW_EPOCH="${NOW_EPOCH:-$(date -u +%s)}"
if ! [[ "$NOW_EPOCH" =~ ^[1-9][0-9]{0,11}$ ]]; then
    echo "::error::NOW_EPOCH はエポック秒(先頭0なし・12桁まで)で指定してください: ${NOW_EPOCH}"
    exit 2
fi
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
LIMIT=$((NOW_EPOCH + DAYS * 86400))

report_undecidable() {
    local reason="$1"
    {
        echo "### :warning: Node.js の署名を確認する公開鍵の期限を確認できませんでした(判定不能)"
        echo ""
        echo "$reason"
        echo ""
        echo "**成功に倒さず赤にしています。**"
        echo "原因がリポジトリのファイルにあるときは、同じ実行を再実行しても解消しません。"
        echo "ファイルを修正してマージしてから、週次監査を新しく実行する必要があります。"
        echo ""
    } >>"$SUMMARY"
    echo "Node.js の署名を確認する公開鍵の期限を確認できませんでした(判定不能): ${reason}" >&2
    exit 2
}

for tool in gpg jq; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        report_undecidable "実行環境に ${tool} がありません。"
    fi
done
if ! date -u -d @0 +%F >/dev/null 2>&1; then
    report_undecidable "実行環境の date が、エポック秒を日付に変換できません(GNU の date が必要です)。"
fi

if ! fingerprints=$(jq -r '.node.fingerprints | if type == "array" and length > 0 then .[] else error("no fingerprints") end' \
    "$SIGNERS" 2>/dev/null); then
    report_undecidable "信頼する署名者の一覧から、Node.js の署名者の指紋を読めませんでした。"
fi
while IFS= read -r fpr; do
    # 指紋はファイルの名前と報告に入るため、形を確認する
    if ! [[ "$fpr" =~ ^[0-9A-F]{40}$ ]]; then
        report_undecidable "信頼する署名者の一覧に、指紋の形でない値があります。"
    fi
done <<<"$fingerprints"

# 実行したユーザーの鍵束を読み書きしないよう、空のフォルダを gpg のホームにする
GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'gpgconf --kill all >/dev/null 2>&1 || true; rm -rf "$GNUPGHOME"' EXIT

# 使い方: day_of <エポック秒>。UTC の日付(YYYY-MM-DD)を出力する
day_of() {
    date -u -d "@$1" +%F
}

# 使い方: left_of <エポック秒>。判定の時刻から期限までの長さを、報告に書く言葉で出力する
left_of() {
    local days=$((($1 - NOW_EPOCH) / 86400))
    if [ "$days" -ge 1 ]; then
        echo "あと ${days} 日"
    else
        echo "あと1日未満"
    fi
}

# 使い方: key_rows。標準入力の gpg の --with-colons の出力から、鍵ごとに1行を出力する。
#   pub <指紋> <期限のエポック秒。無ければ ->
#   sub <有効性の1文字。空なら -> <期限のエポック秒。無ければ -> <用途。空なら ->
# pub と sub の行の2番目の項目は有効性(r は失効)、7番目は期限、12番目は用途(s は署名)で、
# 主鍵の指紋は、pub の行の直後の fpr の行の10番目の項目にある
key_rows() {
    awk -F: '
        $1 == "pub" { want = 1; pexp = ($7 == "" ? "-" : $7); next }
        $1 == "fpr" && want { print "pub", $10, pexp; want = 0; next }
        $1 == "sub" { print "sub", ($2 == "" ? "-" : $2), ($7 == "" ? "-" : $7), ($12 == "" ? "-" : $12) }
    '
}

findings=""
while IFS= read -r fpr; do
    file="${KEYS_DIR}/${fpr}.asc"
    if [ ! -r "$file" ]; then
        report_undecidable "指紋 \`${fpr}\` の公開鍵のファイルがありません。"
    fi
    if ! listing=$(gpg --batch --show-keys --with-colons "$file" 2>/dev/null); then
        report_undecidable "指紋 \`${fpr}\` の公開鍵のファイルを gpg で読めませんでした。"
    fi
    rows=$(key_rows <<<"$listing")
    # 別の人の公開鍵が同じ名前で保存されていると、期限を確認する相手を間違える。
    # 主鍵が2つ以上あるときは、指紋が2行になるので、同じ比較で一致しない
    if [ "$(awk '$1 == "pub" { print $2 }' <<<"$rows")" != "$fpr" ]; then
        report_undecidable "指紋 \`${fpr}\` の公開鍵のファイルの主鍵が、ファイルの名前の指紋と違うか、主鍵が1つではありません。"
    fi

    primary_exp=$(awk '$1 == "pub" { print $3 }' <<<"$rows")
    if [ "$primary_exp" != - ]; then
        if ! [[ "$primary_exp" =~ ^[0-9]{1,12}$ ]]; then
            report_undecidable "指紋 \`${fpr}\` の公開鍵の主鍵の期限を解釈できませんでした。"
        fi
        if [ "$primary_exp" -le "$NOW_EPOCH" ]; then
            findings+="- \`${fpr}\`: 主鍵の期限は $(day_of "$primary_exp") で、すでに切れています"$'\n'
        elif [ "$primary_exp" -le "$LIMIT" ]; then
            findings+="- \`${fpr}\`: 主鍵の期限は $(day_of "$primary_exp") です($(left_of "$primary_exp"))"$'\n'
        fi
    fi

    # 失効していない署名用の副鍵のうち、期限が最も遅いもの。
    # 署名用の副鍵が無いときと、期限の無い署名用の副鍵があるときは、空にして報告しない
    latest=""
    while read -r kind validity exp caps; do
        [ "$kind" = sub ] || continue
        [[ "$caps" == *s* ]] || continue
        [ "$validity" != r ] || continue
        if [ "$exp" = - ]; then
            latest=""
            break
        fi
        if ! [[ "$exp" =~ ^[0-9]{1,12}$ ]]; then
            report_undecidable "指紋 \`${fpr}\` の公開鍵の副鍵の期限を解釈できませんでした。"
        fi
        if [ -z "$latest" ] || [ "$exp" -gt "$latest" ]; then
            latest="$exp"
        fi
    done <<<"$rows"
    if [ -n "$latest" ] && [ "$latest" -gt "$NOW_EPOCH" ] && [ "$latest" -le "$LIMIT" ]; then
        findings+="- \`${fpr}\`: 署名用の副鍵の期限は $(day_of "$latest") です($(left_of "$latest"))"$'\n'
    fi
done <<<"$fingerprints"

if [ -z "$findings" ]; then
    echo "Node.js の署名を確認する公開鍵に、期限が ${DAYS} 日以内に切れるものと、すでに切れているものはありません。"
    exit 0
fi

{
    echo "### :rotating_light: Node.js の署名を確認する公開鍵の期限が近づいています"
    echo ""
    echo "リポジトリに保存した次の公開鍵は、期限が ${DAYS} 日以内に切れるか、すでに切れています。"
    echo "期限が切れると、CI は、その公開鍵で署名された Node.js を導入できずに失敗します。"
    echo ""
    printf '%s' "$findings"
    echo ""
    echo "対象: \`${KEYS_DIR}\`"
    echo ""
    echo "署名者が期限を延長した公開鍵が、配布元(https://github.com/nodejs/release-keys の \`keys/\`)にあれば、"
    echo "同じ名前のファイルをコピーして更新する必要があります。"
    echo ""
} >>"$SUMMARY"
echo "Node.js の署名を確認する公開鍵に、期限が ${DAYS} 日以内に切れるか、すでに切れているものがあります。" >&2
printf '%s' "$findings" >&2
exit 1
