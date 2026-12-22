#!/usr/bin/env bash
# =====================================================================
# frontend の全体の変異テストを、並列のジョブに分けて測り、結果を1つに合わせる
# (mutation-report.yaml のジョブ frontend-mutation と record-metrics から実行)
#
# サブコマンド:
#   config <組の番号> <組の数> <base-config> <out>
#     リポジトリの最上位で呼ぶ。変異テストの対象のファイルを <組の数> の組に分け、
#     <組の番号> の組だけを測る Stryker の設定を <out> に書く。
#     対象は frontend/stryker.config.json の mutate と同じファイル(frontend-mutation-diff.sh の fmd_is_target)。
#     分け方: ファイルを大きさ(バイト)の大きい順に並べ、1,2,3,4,4,3,2,1,1,2,… の順に組へ配る。
#     変異の数はファイルの大きさにおおむね比例するので、組ごとの時間がそろう。
#     同じコミットなら、どのジョブで動かしても同じ分け方になる。
#     mutate をその組のファイルの一覧に差し替え、incremental を消し、ほかの値は元のまま写す。
#   merge <組の数> <dir> <out>
#     <dir>/stryker-report-<組の番号>/mutation/mutation.json を1つに合わせて <out> に書く。
#     1つの組でも、報告が無いか、読めないか、測ったファイルが無いか、
#     ほかの組と同じファイルを測っているときは、<out> を書かずに失敗する。
#     一部だけを測った値を、全体の値として台帳に書かないためである。
#
# なぜ分けるか(#1316): 1つのジョブで全体を測ると3時間半から6時間かかり、ジョブの上限(6時間)で
#   打ち切られた回がある。前回の結果を使い回すと、時間は縮まらず、測らないコードが残る。
#
# 終了コード: 0 = 書けた / 1 = 失敗 / 2 = 引数の誤り
# テスト: .github/scripts/tests/test-stryker-shards.sh
# =====================================================================
set -euo pipefail

# shellcheck source=.github/scripts/frontend-mutation-diff.sh
. "$(dirname "${BASH_SOURCE[0]}")/frontend-mutation-diff.sh"

shards_usage() {
    echo "使い方: stryker-shards.sh config <組の番号> <組の数> <base-config> <out> | merge <組の数> <dir> <out>" >&2
    exit 2
}

shards_fail() {
    echo "::error::stryker-shards: $1" >&2
    exit 1
}

# 使い方: shards_number <値>。1から99の数でなければ、使い方を出して終わる
shards_number() { [[ "$1" =~ ^[1-9][0-9]?$ ]] || shards_usage; }

cmd_shard_config() {
    [ "$#" -eq 4 ] || shards_usage
    local shard=$1 count=$2 base=$3 out=$4 all path size sorted
    shards_number "$shard"
    shards_number "$count"
    [ "$shard" -le "$count" ] || shards_usage
    all=$(git -c core.quotePath=false ls-files -- frontend/src) || shards_fail "git ls-files が失敗しました"
    sorted=$(
        while IFS= read -r path; do
            fmd_is_target "${path#frontend/}" || continue
            size=$(wc -c <"$path") || exit 1
            printf '%d\t%s\n' "$size" "${path#frontend/}"
        done <<<"$all" | LC_ALL=C sort -t $'\t' -k1,1nr -k2,2
    ) || shards_fail "対象のファイルの大きさを読めません"
    # Stryker は mutate をグロブとして読む。グロブの記号を含むパスは、書いたままのファイルに当たらず、測られない
    if grep -q '[][(){}*?!\\]' < <(cut -f2 <<<"$sorted"); then
        shards_fail "グロブの記号を含むファイルがあるので、分けて測れません: $(cut -f2 <<<"$sorted" | grep '[][(){}*?!\\]' | paste -sd ' ' -)"
    fi
    mkdir -p "$(dirname "$out")"
    jq --arg files "$sorted" --argjson shard "$shard" --argjson count "$count" '
        [$files | split("\n")[] | select(. != "") | split("\t")[1]] as $all
        | [$all | to_entries[]
            | (.key % (2 * $count)) as $r
            | select((if $r < $count then $r + 1 else 2 * $count - $r end) == $shard)
            | .value] as $mine
        | if ($mine | length) == 0 then error("この組に入るファイルがありません") else . end
        | .mutate = $mine
        | del(.incremental)
    ' "$base" >"$out" || shards_fail "組 ${shard}/${count} の設定を作れません(${base})"
    echo "組 ${shard}/${count}: $(jq '.mutate | length' "$out") 個のファイルを測ります(全体は $(grep -c . <<<"$sorted") 個)。"
}

cmd_shard_merge() {
    [ "$#" -eq 3 ] || shards_usage
    local count=$1 dir=$2 out=$3 i file
    local -a files=()
    shards_number "$count"
    for ((i = 1; i <= count; i++)); do
        file="${dir}/stryker-report-${i}/mutation/mutation.json"
        jq -e '(.files | type) == "object" and (.files | length) > 0' "$file" >/dev/null 2>&1 ||
            shards_fail "組 ${i}/${count} の結果がありません(${file})。全体を測れていないので、合わせません"
        files+=("$file")
    done
    mkdir -p "$(dirname "$out")"
    if ! jq -s '
        ([.[].files | keys[]]) as $names
        | if ($names | length) != ($names | unique | length) then error("同じファイルが2つ以上の組にあります") else . end
        | .[0] + {files: (map(.files) | add)}' "${files[@]}" >"${out}.tmp"; then
        rm -f "${out}.tmp"
        shards_fail "${count} 組の結果を合わせられません"
    fi
    mv "${out}.tmp" "$out"
    echo "${count} 組の結果を合わせました(ファイル $(jq '.files | length' "$out") 個)。"
}

[ "$#" -ge 1 ] || shards_usage
sub=$1
shift
case $sub in
config) cmd_shard_config "$@" ;;
merge) cmd_shard_merge "$@" ;;
*) shards_usage ;;
esac
