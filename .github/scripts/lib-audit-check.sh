# shellcheck shell=bash
# =====================================================================
# 監査の判定スクリプト(check-audit-*.sh と check-canary-results.sh)が共通に使う関数
#
# 関数を定義するだけで、シェルの設定(set -e など)と trap は呼び出し側が決める。
# 呼び出し側は set -Eeuo pipefail と trap 'exit 2' ERR を設定してから source する。
# 関数の中の、ガードしていないコマンドの失敗(Summary に書けないなど)も、
# 呼び出し側の trap で判定不能(2)になる。
# 関数は、判定できないときに戻り値を返さず、終了コード 2 で終わる。1 に混ぜると、
# 判定が一度も完了していないのに「逸脱あり」として扱われる。
#
# 使い方: source .github/scripts/lib-audit-check.sh
# テスト: source する6本の判定スクリプトのテスト(.github/scripts/tests/test-check-audit-*.sh と
#   test-check-canary-results.sh)。判定不能の報告の全文と、Summary に書けないときの終了コードは
#   test-check-audit-scan-freshness.sh が確かめる
# =====================================================================

# 使い方: audit_require_env <環境変数の名前>...
# 渡した順に確かめ、空か無いものがあれば ::error:: の行を出して 2 で終わる。
# 欠落を ${n:?} に任せると、終了コード1(逸脱あり)になる。
audit_require_env() {
    local v
    for v in "$@"; do
        if [ -z "${!v:-}" ]; then
            echo "::error::環境変数 ${v} が必要です"
            exit 2
        fi
    done
}

# NOW_EPOCH が無ければ今の時刻を入れる。形が違えば ::error:: の行を出して 2 で終わる。
# 算術展開に入る値なので、API に問い合わせる前に形を確かめる。英字は未定義の変数、
# 先頭の 0 は8進数として扱われ、算術展開の誤りになるか(010 のように)別の値として
# 黙って通る。桁数が多すぎると64ビットを溢れて折り返す。先頭0なし・12桁までに限る。
audit_now_epoch() {
    NOW_EPOCH="${NOW_EPOCH:-$(date -u +%s)}"
    if ! [[ "$NOW_EPOCH" =~ ^[1-9][0-9]{0,11}$ ]]; then
        echo "::error::NOW_EPOCH はエポック秒(先頭0なし・12桁まで)で指定してください: ${NOW_EPOCH}"
        exit 2
    fi
}

# 使い方: audit_undecidable <見出しの文> <理由> <再実行の案内の行>...
# 判定できなかったことを、呼び出し側が決めた SUMMARY のファイルと標準エラーに書き、2 で終わる。
# 見出しの文には「(判定不能)」を付けて書く。案内の行は1行以上渡す。
# AUDIT_UNDECIDABLE_DETAIL が空でなければ、理由の次の行に書く(標準エラーには書かない)。
audit_undecidable() {
    local title="$1" reason="$2"
    shift 2
    {
        echo "### :warning: ${title}(判定不能)"
        echo ""
        echo "$reason"
        if [ -n "${AUDIT_UNDECIDABLE_DETAIL:-}" ]; then
            echo "$AUDIT_UNDECIDABLE_DETAIL"
        fi
        echo ""
        echo "**成功に倒さず赤にしています。**"
        printf '%s\n' "$@"
        echo ""
    } >>"$SUMMARY"
    echo "${title}(判定不能): ${reason}" >&2
    exit 2
}

# 使い方: audit_check_expected_list <期待一覧(required-checks.json)のパス>
# 期待一覧があること、JSON として読めること、形が合うことを確かめる。合わなければ、
# 呼び出し側が定義した report_undecidable <理由> を呼ぶ(判定不能で終わる)。
# 欠落や未知の値を黙って読み飛ばすと、期待一覧の書き誤りが「検査されない context」として
# 静かに素通りするため、fail closed にする。
audit_check_expected_list() {
    local file="$1"
    if [ ! -f "$file" ]; then
        report_undecidable "期待一覧が見つかりません: ${file}"
    fi

    if ! jq -e '.' "$file" >/dev/null 2>&1; then
        report_undecidable "期待一覧(${file})をJSONとして解釈できませんでした。"
    fi

    # checks配列であること・context/mode/state/approval_gated の必須と値域・
    # state: paused のときのみ reason/issue 必須・未知フィールドの拒否。
    if ! jq -e '
        (.checks | type) == "array"
        and ([.checks[]
            | (type == "object")
              and ((keys - ["approval_gated", "context", "issue", "mode", "reason", "state"]) == [])
              and has("context") and has("mode") and has("state") and has("approval_gated")
              and ((.context | type) == "string")
              and (.mode == "always" or .mode == "conditional")
              and (.state == "active" or .state == "paused")
              and ((.approval_gated | type) == "boolean")
              and (if .state == "paused" then has("reason") and has("issue") else true end)
        ] | all)
    ' "$file" >/dev/null 2>&1; then
        report_undecidable "期待一覧(${file})がスキーマに適合しません(必須フィールドの欠落・未知の値・未知のフィールド)。"
    fi
}
