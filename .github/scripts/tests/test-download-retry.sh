#!/usr/bin/env bash
# =====================================================================
# .github/scripts/ のスクリプトの curl が、相手のサーバーの短い障害を待てるかを確かめるテスト
#
# 再試行の回数を1か所だけ減らすと、そのスクリプトを使うジョブだけが、数秒の障害で失敗する。
# そのため、--retry を付けた curl のすべての行で、回数と時間の上限を同じにそろえる。
#   --retry 6             : 待ちは 1、2、4、8、16、32 秒で、合わせて約1分になる
#   --retry-max-time 120  : 相手が応答しないとき、--max-time の7回分まで待ち続けるのを防ぐ
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを動かす。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

SCRIPTS="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

# 使い方: short_retries <フォルダ>
# フォルダの直下の .sh から、--retry を付けた curl の行のうち、決めた回数と上限でない行を出す
short_retries() {
    grep -HnE '^[^#]*\bcurl\b.*--retry ' "$1"/*.sh | grep -vE -- '--retry 6 --retry-max-time 120 '
}

if want すべての行がそろっている; then
    total=$(cat "$SCRIPTS"/*.sh | grep -cE '^[^#]*\bcurl\b.*--retry ')
    if [ "$total" -gt 0 ]; then pass "再試行を付けた curl の行が見つかる"; else fail "再試行を付けた curl の行が見つからない"; fi
    found=$(short_retries "$SCRIPTS")
    if [ -z "$found" ]; then pass "再試行の回数と上限がそろっている"; else fail "再試行の回数か上限が違う行がある" "$found"; fi
fi

if want 違う行を見つける; then
    mkdir -p "$WORK/bad"
    cat >"$WORK/bad/a.sh" <<'SH'
curl -fsSL --retry 2 --max-time 300 -o out "$1"
curl -fsSL --retry 6 --max-time 300 -o out "$1"
curl -fsSL --retry 6 --retry-max-time 120 --max-time 300 -o out "$1"
# curl --retry 2 の説明
SH
    expect_eq "回数が少ない行と、上限の無い行だけを見つける" "$(short_retries "$WORK/bad" | cut -d: -f2 | tr '\n' ' ')" "1 2 "
fi

finish_tests
