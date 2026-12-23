#!/usr/bin/env bash
# =====================================================================
# シェルのテストを、組に分けて流す(guardrails.yaml のジョブ script-tests から実行)
#
# 流すテスト:
#   .github/ か .claude/ を変えた PR では、2つのフォルダの下の test-*.sh をすべて流す。
#   どちらも変えていない PR では、下の ALWAYS の一覧のテストだけを流す。
#   差を読めないときは、すべて流す。
#
# 組の分け方:
#   1つの実行環境ですべて流すと、テストが増えるにつれて escape-hatch の結果が遅くなり、マージを待たせる。
#   そのため、同じジョブを組の数だけ並べ、テストをどれか1つの組に入れる。
#   ファイルの大きい順に並べ、1番の組から順に1本ずつ配り、最後の組まで配ったら逆の順に配る。
#   大きいファイルほど長くかかることが多く、長いテストが1つの組に集まりにくいためである。
#   テストごとの時間や組を手で書いた一覧は持たない。持つと、テストを足したときに書き漏れて、
#   そのテストが PR で動かなくなるためである。
#
# 組の中では、CPU の数だけ並べて流す。テストは、それぞれ自分の一時のフォルダだけに書くので、
# 並べても互いの結果を変えない。出力は全部が終わってから、通ったテスト、失敗したテストの順に表示する。
# 失敗したテストを最後に出すのは、escape-hatch が記録の終わりだけを写すためである。
#
# テスト: .github/scripts/tests/test-run-script-tests.sh
# 使い方: run-script-tests.sh <組の番号> <組の数> <base_sha> <head_sha>
#   リポジトリの最上位で動かす。組の番号は 1 から始まる。
#   失敗したテストがあれば 1、呼び方の誤りと、流すテストを決められないときは 2 で終わる。
# =====================================================================
set -uo pipefail

# .github/ も .claude/ も変えていない PR でも流すテスト。
# PR を作ったあとかマージのあとに動くスクリプトのテストと、必須の検査の合否を決めるスクリプトのテストである
ALWAYS=(
    .github/scripts/tests/test-backend-test-verdict.sh
    .github/scripts/tests/test-check-action-pinning.sh
    .github/scripts/tests/test-check-checks-ran.sh
    .github/scripts/tests/test-check-ci-tool-placement.sh
    .github/scripts/tests/test-check-escape-hatches.sh
    .github/scripts/tests/test-check-gate-weakening.sh
    .github/scripts/tests/test-check-screen-files.sh
    .github/scripts/tests/test-ci-tool-version-update.sh
    .github/scripts/tests/test-close-linked-issues.sh
    .github/scripts/tests/test-dependabot-skip-commits.sh
    .github/scripts/tests/test-frontend-mutation-diff.sh
    .github/scripts/tests/test-frontend-mutation-issue.sh
    .github/scripts/tests/test-gate-canary-create.sh
    .github/scripts/tests/test-gate-canary.sh
    .github/scripts/tests/test-install-verified-node.sh
    .github/scripts/tests/test-install-verified-terraform.sh
    .github/scripts/tests/test-install-verified-trivy.sh
    .github/scripts/tests/test-lib-ci-tool-versions.sh
    .github/scripts/tests/test-lib-notice-comment.sh
    .github/scripts/tests/test-reserve-auto-merge.sh
    .github/scripts/tests/test-run-script-tests.sh
    .github/scripts/tests/test-select-prs-to-update.sh
    .github/scripts/tests/test-stryker-changed-lines-ignorer.sh
    .github/scripts/tests/test-sync-labels.sh
    .github/scripts/tests/test-wait-script-tests.sh
)

die() {
    echo "::error::run-script-tests: $1"
    exit 2
}

[ $# -eq 4 ] || die "引数は、組の番号、組の数、base、head の4つです"
shard="$1" count="$2" base="$3" head="$4"
[[ "$count" =~ ^[1-9][0-9]?$ ]] || die "組の数が1から99の数ではありません: ${count}"
[[ "$shard" =~ ^[1-9][0-9]?$ ]] && [ "$shard" -le "$count" ] || die "組の番号が1から${count}の数ではありません: ${shard}"

all=()
while IFS= read -r -d '' t; do
    case "${t##*/}" in
        test-*.sh) all+=("$t") ;;
    esac
done < <(git ls-files -z -- '.github/*.sh' '.claude/*.sh')
[ "${#all[@]}" -gt 0 ] || die "テストが1本も見つかりません"

if git diff --quiet "${base}...${head}" -- .github .claude; then
    echo ".github/ も .claude/ も変わっていないので、いつも流すテストだけを流します。"
    selected=("${ALWAYS[@]}")
else
    echo ".github/ か .claude/ が変わっているので、すべてのテストを流します。"
    selected=("${all[@]}")
fi

sizes=""
for t in "${selected[@]}"; do
    size=$(wc -c 2>/dev/null <"$t") || die "テストのファイルを読めません: ${t}"
    sizes+="$((size))"$'\t'"$t"$'\n'
done
mine=()
i=0
while IFS=$'\t' read -r _ t; do
    pos=$((i % count))
    if [ $((i / count % 2)) -eq 1 ]; then
        pos=$((count - 1 - pos))
    fi
    if [ "$pos" -eq $((shard - 1)) ]; then
        mine+=("$t")
    fi
    i=$((i + 1))
done < <(printf '%s' "$sizes" | LC_ALL=C sort -t $'\t' -k1,1nr -k2,2)

echo "流すテストは ${#selected[@]} 本で、${count} 組のうち ${shard} 番目の組は ${#mine[@]} 本を流します。"
[ "${#mine[@]}" -gt 0 ] || exit 0

logs=$(mktemp -d) || die "一時のフォルダを作れません"
trap 'rm -rf "$logs"' EXIT
# 1つのテストを流し、出力を <番号>.log に、かかった秒数を <番号>.sec に、終了コードを <番号>.rc に書く。
# 引数は、書く先のフォルダ、テストの番号、テストのパスの順である
cat >"$logs/run-one.sh" <<'EOF'
bash "$3" >"$1/$2.log" 2>&1 </dev/null
rc=$?
echo "$SECONDS" >"$1/$2.sec"
echo "$rc" >"$1/$2.rc"
EOF
for i in "${!mine[@]}"; do
    printf '%s\0%s\0' "$i" "${mine[$i]}"
done | xargs -0 -n 2 -P "$(nproc)" bash "$logs/run-one.sh" "$logs"

# 終了コードのファイルを書けなかったテストも、失敗として数える
passed=()
failed=()
for i in "${!mine[@]}"; do
    if [ "$(cat "$logs/$i.rc" 2>/dev/null)" = 0 ]; then
        passed+=("$i")
    else
        failed+=("$i")
    fi
done
for i in ${passed[@]+"${passed[@]}"} ${failed[@]+"${failed[@]}"}; do
    echo "::group::${mine[$i]}($(cat "$logs/$i.sec" 2>/dev/null || echo '?')秒)"
    cat "$logs/$i.log" 2>/dev/null
    echo "::endgroup::"
done
if [ "${#failed[@]}" -gt 0 ]; then
    for i in "${failed[@]}"; do
        echo "::error::${mine[$i]} が失敗しました"
    done
    exit 1
fi
echo "${#mine[@]} 本のテストがすべて通りました。"
