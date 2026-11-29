#!/usr/bin/env bash
# =====================================================================
# backend-test-verdict.sh の自動テスト(guardrails CI の escape-hatch から実行)
#
# 見分け backend_go と仕事 backend-go の結果を環境変数で渡して判定を流し、終了コードと
# ::error の行を確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/backend-test-verdict.sh"
FAILED=0
CASE="${KP_TEST_CASE:-}"
OUT=""
RC=0

pass() { echo "PASS: $1"; }
fail() {
    echo "FAIL: $1 ($2)"
    FAILED=1
}

RAN=0
want() {
    if [ -z "$CASE" ] || [ "$CASE" = "$1" ]; then
        RAN=$((RAN + 1))
        return 0
    fi
    return 1
}

# 使い方: verdict <go の見分け> <go の結果>
verdict() {
    OUT=$(BACKEND_GO="$1" GO_RESULT="$2" bash "$SCRIPT" 2>&1)
    RC=$?
}

# 使い方: expect <場合の説明> <期待する終了コード> <::error の行の数> [<出力に含まれるはずの文字列>...]
expect() {
    local name="$1" want_rc="$2" want_errors="$3" errors s
    shift 3
    errors=$(printf '%s\n' "$OUT" | grep -c '^::error::')
    if [ "$RC" != "$want_rc" ]; then
        fail "$name" "終了コード: 期待 $want_rc / 実際 $RC。出力: $OUT"
        return
    fi
    if [ "$errors" != "$want_errors" ]; then
        fail "$name" "::error の行の数: 期待 $want_errors / 実際 $errors。出力: $OUT"
        return
    fi
    for s in "$@"; do
        case "$OUT" in
            *"$s"*) ;;
            *)
                fail "$name" "出力に「$s」がありません。出力: $OUT"
                return
                ;;
        esac
    done
    pass "$name"
}

if want hit_success; then
    verdict true success
    expect "見分けが当たり、backend-go が success なら成功する" 0 0 \
        "backend-test の判定: 見分けが当たった仕事は通りました。"
fi

if want hit_skipped; then
    verdict true skipped
    expect "見分けが当たったのに backend-go が skipped なら失敗する" 1 1 \
        "::error::見分け backend_go が当たったのに、仕事 backend-go が飛ばされました。" \
        "backend-test の判定: 1 件の問題があります。"
fi

if want hit_not_success; then
    verdict true failure
    expect "見分けが当たった backend-go が failure なら失敗する" 1 1 \
        "::error::見分け backend_go が当たったのに、仕事 backend-go の結果が success ではありません(結果: failure)。"
    verdict true cancelled
    expect "見分けが当たった backend-go が cancelled なら失敗する" 1 1 \
        "::error::見分け backend_go が当たったのに、仕事 backend-go の結果が success ではありません(結果: cancelled)。"
    verdict true ""
    expect "見分けが当たった仕事の結果が空なら失敗する" 1 1 "(結果: 空)"
fi

if want not_hit; then
    verdict false skipped
    expect "見分けが当たらず、backend-go が飛ばされたなら成功する" 0 0
    verdict false success
    expect "見分けが当たらない backend-go が success でも成功する" 0 0
    verdict false failure
    expect "見分けが当たらないのに動いて failure になったなら失敗する" 1 1 \
        "::error::見分け backend_go が当たらないのに、仕事 backend-go が動いて success ではない結果になりました(結果: failure)。"
fi

if want go_only; then
    # 消した Java 版の仕事と比べる検査の仕事の結果を渡しても、判定に使わない
    OUT=$(BACKEND_JAVA=true BACKEND_COMPAT=true JAVA_RESULT=failure COMPAT_RESULT=failure \
        BACKEND_GO=true GO_RESULT=success bash "$SCRIPT" 2>&1)
    RC=$?
    expect "backend-go だけを見て、ほかの仕事の結果では失敗しない" 0 0
    OUT=$(BACKEND_JAVA=true JAVA_RESULT=success bash "$SCRIPT" 2>&1)
    RC=$?
    expect "backend_go の値が無ければ、ほかの見分けがあっても終了コード 2 で失敗する" 2 1 \
        "::error::見分け backend_go の値が true でも false でもありません(値: 空)。"
fi

if want bad_flag; then
    verdict "" skipped
    expect "見分けの値が空なら終了コード 2 で失敗する" 2 1 \
        "::error::見分け backend_go の値が true でも false でもありません(値: 空)。" \
        "backend-test の判定: 見分けの値を読めないため、判定できませんでした。"
    verdict TRUE success
    expect "見分けの値が true と false のどちらでもなければ終了コード 2 で失敗する" 2 1 \
        "::error::見分け backend_go の値が true でも false でもありません(値: TRUE)。"
fi

if [ "$RAN" -eq 0 ]; then
    echo "FAIL: 場合 ${CASE} がありません"
    exit 1
fi

exit "$FAILED"
