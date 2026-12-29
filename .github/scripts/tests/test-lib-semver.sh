#!/usr/bin/env bash
# =====================================================================
# lib-semver.sh の自動テスト
#
# semver_cmp と semver_max を、SemVer 2.0.0 の 11 の例と、読める形の境の入力で呼んで確かめる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# =====================================================================
set -uo pipefail

LIB="$(cd "$(dirname "$0")/.." && pwd)/lib-semver.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
# shellcheck source=.github/scripts/lib-semver.sh
. "$LIB"

# 使い方: sc <A> <B>。semver_cmp の出力と終了コードを「出力:終了コード」の形で出す
sc() {
    local out rc=0
    out=$(semver_cmp "$1" "$2") || rc=$?
    printf '%s:%s' "$out" "$rc"
}

# 使い方: expect_chain <名前> <小さい順のバージョン>...
# 隣どうしと離れた組のすべてで、前が後ろより小さく、後ろが前より大きく、自分とは同じになることを確かめる
expect_chain() {
    local name="$1" i j bad=""
    shift
    local -a v=("$@")
    for ((i = 0; i < ${#v[@]}; i++)); do
        [ "$(sc "${v[i]}" "${v[i]}")" = 0:0 ] || bad+=" ${v[i]}=${v[i]}"
        for ((j = i + 1; j < ${#v[@]}; j++)); do
            [ "$(sc "${v[i]}" "${v[j]}")" = -1:0 ] || bad+=" ${v[i]}<${v[j]}"
            [ "$(sc "${v[j]}" "${v[i]}")" = 1:0 ] || bad+=" ${v[j]}>${v[i]}"
        done
    done
    expect_eq "$name" "$bad" ""
}

# 使い方: sorted_by_semver <バージョン>...
# semver_cmp だけを使って小さい順に並べ、1つごとに後ろに空白を付けて出す
sorted_by_semver() {
    local -a rest=("$@") next
    local v min
    while [ "${#rest[@]}" -gt 0 ]; do
        min="${rest[0]}"
        for v in "${rest[@]}"; do
            [ "$(semver_cmp "$v" "$min")" != -1 ] || min="$v"
        done
        printf '%s ' "$min"
        next=()
        for v in "${rest[@]}"; do
            [ "$v" = "$min" ] || next+=("$v")
        done
        rest=(${next[@]+"${next[@]}"})
    done
}

echo "semver_cmp: 順序"
expect_chain "SemVer 2.0.0 の 11.4 の例の順になる" \
    1.0.0-alpha 1.0.0-alpha.1 1.0.0-alpha.beta 1.0.0-beta 1.0.0-beta.2 1.0.0-beta.11 1.0.0-rc.1 1.0.0
expect_chain "数の部分は桁ごとに数として比べる" 0.9.9 1.0.0 1.2.9 1.2.10 1.10.0 2.0.0 10.0.0
expect_chain "プレリリース版は、1つ前のリリース版より大きく、同じ数のリリース版より小さい" 0.9.9 1.0.0-0 1.0.0-beta.2 1.0.0 1.0.1-alpha 1.0.1
expect_chain "英字を含む識別子は ASCII の順で比べる(大文字が小文字より前、beta11 が beta2 より前)" \
    1.0.0-1 1.0.0-Beta 1.0.0-alpha 1.0.0-beta-1 1.0.0-beta11 1.0.0-beta2
expect_chain "64ビットに収まらない桁の数も数として比べる" \
    1.0.0-9007199254740993 1.0.0-99999999999999999999 1.0.0-100000000000000000000 99999999999999999999.0.0 100000000000000000000.0.0
expect_chain "Go の擬似バージョンは、同じ数のリリース版より小さく、日時の順になる" \
    0.0.0-20240101000000-abcdef123456 0.0.0-20240102000000-000000000000 0.0.0 0.0.1
expect_eq "数の先頭の 0 は大きさを変えない" "$(sc 1.02.0 1.2.0) $(sc 1.0.0-rc.01 1.0.0-rc.1)" "0:0 0:0"
expect_chain "桁の数が違い、共通の桁が同じなら、桁の少ないほうが小さい(sort -V と同じ並び)" 6.16 6.16.0 6.16.1 7 7.0 7.0.0-beta 7.0.0 7.0.0.0 7.0.1 7.1
PLAIN=(7.0.0 10.2.5 7 3.1.5 6.16.0 6.16 7.0 6.15.3 1.2.3.4 1.2.3 1.2.10 0.9 10)
expect_eq "プレリリース版でないバージョンの並びは sort -V と同じになる" \
    "$(sorted_by_semver "${PLAIN[@]}")" "$(printf '%s\n' "${PLAIN[@]}" | sort -V | tr '\n' ' ')"
expect_eq "先頭の v と、+ より後ろを比べない" "$(sc v1.2.3 1.2.3) $(sc 1.2.3+build.5 1.2.3+build.9) $(sc 2.0.0+incompatible 2.0.0-rc.1+x)" "0:0 0:0 1:0"
expect_eq "- の無い英字の続きもプレリリースの部分として読む" "$(sc 2.0.0beta 2.0.0) $(sc 2.0.0beta 2.0.0-beta)" "-1:0 0:0"

echo "semver_cmp: 読める形でない入力"
for bad in "" "https" "1..2" "1.0." ".1" "1.0.0-" "1.0.0-beta..2" "1.0.0-beta_2" "^1.0.0" "1.x" "-1.0.0"; do
    expect_eq "読める形でなければ、何も書かずに 2 を返す(1つ目が [$bad])" "$(sc "$bad" 1.0.0)" ":2"
    expect_eq "読める形でなければ、何も書かずに 2 を返す(2つ目が [$bad])" "$(sc 1.0.0 "$bad")" ":2"
done

echo "semver_max"
expect_eq "最も大きいバージョンを書く(プレリリース版より、同じ数のリリース版が大きい)" \
    "$(printf '%s\n' 1.0.0-beta.2 1.0.0 0.9.0 1.0.0-rc.1 | semver_max)" 1.0.0
expect_eq "リリース版が無ければ、最も大きいプレリリース版を書く" \
    "$(printf '%s\n' 1.0.0-beta.2 1.0.0-beta.11 1.0.0-alpha | semver_max)" 1.0.0-beta.11
expect_eq "読める形でない行を読み飛ばす" "$(printf '%s\n' '^9.0.0' 1.9.0 '' 1.12.0 latest 1.10.0 | semver_max)" 1.12.0
expect_eq "読める形の行が無ければ、何も書かずに 0 で終わる" "$(printf '%s\n' '^9.0.0' latest | semver_max; echo ":$?")" ":0"
expect_eq "入力が空なら、何も書かずに 0 で終わる" "$(semver_max </dev/null; echo ":$?")" ":0"

echo "呼ぶ側の設定"
expect_eq "set -eu の下でも、比べた結果を書く" \
    "$(bash -c 'set -euo pipefail; . "$1"; semver_cmp 1.0.0-beta.2 1.0.0; printf "%s\n" 1.0.0-beta.2 1.0.0 | semver_max' _ "$LIB" 2>&1 | tr '\n' ' ')" "-1 1.0.0 "
expect_eq "呼ぶ側のロケールを変えない" "$(LC_ALL=C.UTF-8 bash -c '. "$1"; semver_cmp 1.0.0-a 1.0.0-B >/dev/null; printf "%s" "$LC_ALL"' _ "$LIB" 2>&1)" "C.UTF-8"

finish_tests
