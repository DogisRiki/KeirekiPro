#!/usr/bin/env bash
# =====================================================================
# 非公開のリポジトリに保存した、PR の脆弱性の審査の状態を読む
#
# 使い方: bash read-vuln-state.sh <PR の番号> <出力のファイル>
#   prs/<番号>.md の状態の JSON を、出力のファイルに書く。まだ保存していなければ {} を書く。
#   CI が最後に書いた中身だと確かめられなければ、invalid の入った JSON を書く。
#   理由が、push の記録がまだ見えないことなら、unseen も入れる。
#   環境変数: FINDINGS_TOKEN(非公開のリポジトリを読むトークン) FINDINGS_REPO STATE_KEY
#     VULN_STATE_WAIT(push の記録を読み直すまでの秒数。省くと5)
#
# 署名だけでは、CI が前に書いた中身に戻されても気づけない。そのため、GitHub の push の記録も読む。
#
# 終了コード: 0 は成功。1 は、読めなかった
#
# テスト: .github/scripts/tests/test-vuln-review-ci.sh と test-recheck-vuln-review.sh
# =====================================================================
set -uo pipefail
export LC_ALL=C

FINDINGS="$(cd "$(dirname "$0")" && pwd)/vuln-findings.pl"
pr="$1"
out="$2"
repo="repos/$FINDINGS_REPO"
path="prs/$pr.md"

api() { GH_TOKEN="$FINDINGS_TOKEN" gh api "$@" 2>"$out.err"; }

api "$repo/commits?sha=main&path=$path&per_page=1" >"$out.commits" || exit 1
commit=$(perl "$FINDINGS" commit <"$out.commits") || exit 1

pushed=unknown
# push の記録は、コミットより遅れて見えることがある
for wait in 0 "${VULN_STATE_WAIT:-5}" "${VULN_STATE_WAIT:-5}" "${VULN_STATE_WAIT:-5}"; do
    sleep "$wait"
    api --paginate "$repo/activity?ref=refs/heads/main&per_page=100" >"$out.activity" || exit 1
    pushed=$(perl "$FINDINGS" pushed --commit="$commit" <"$out.activity") || exit 1
    [ "$pushed" = unknown ] || break
done

if [ -z "$commit" ]; then
    if [ "$pushed" = ci ]; then echo '{}'; else echo '{"invalid":1}'; fi >"$out"
    exit 0
fi
if ! api "$repo/contents/$path?ref=$commit" >"$out.raw"; then
    grep -q 'HTTP 404' "$out.err" || exit 1
    echo '{"invalid":1}' >"$out"
    exit 0
fi
perl "$FINDINGS" state --path="$path" --pushed="$pushed" <"$out.raw" >"$out" || exit 1
