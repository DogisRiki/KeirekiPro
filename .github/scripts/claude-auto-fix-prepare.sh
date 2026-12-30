#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix の prepare ジョブで、対象を読み直し、作業の起点のコードを作るスクリプト
#
# 使い方: claude-auto-fix-prepare.sh <kind> <key> <reason> <pr>
#   kind   npm go-stdlib go-module codeql container dependabot
#   reason trigger manual retry red-check
#   pr     red-check では Claude の変更の PR の番号。そのほかは使わない(種類 dependabot の PR は key で読む)
#
# 今のフォルダは、このリポジトリの履歴をすべて持つ clone にする(checkout の fetch-depth: 0)。
# このスクリプトは、origin から実行の時点の main と、種類が dependabot のときは
# refs/pull/<番号>/head を取り込む。公開のリポジトリなので、取り込みにトークンは要らない。
#
# 環境変数:
#   RUNNER_TEMP          base.patch と一時のファイルを書くフォルダ(必須)
#   GITHUB_REPOSITORY    読むリポジトリ(owner/name。必須)
#   GH_TOKEN             gh が使うトークン(読むだけ。check-audit-dependabot-stuck.sh も求める)
#   TRIVY_RESULTS_DIR    種類が container のとき、main から作った本番のイメージの trivy.json の
#                        フォルダ(必須)
#   CAF_REQUIRED_CHECKS  期待一覧のファイル(既定は .github/audit/required-checks.json)
#   CAF_SUPPRESSIONS     コンテナの脆弱性の抑制の記録(既定は .github/container-scan-suppressions.json)
#
# 標準出力には、止めるときは次の2行だけを書く。
#   outcome=<skipped|gone>
#   cause=<理由の種類>
# 理由の種類:
#   skipped claude-pr-open    同じ key の Claude の変更の PR が開いている(red-check のほか)
#           pr-not-open       red-check で、その番号の Claude の変更の PR が開いていない
#           unfixed-issue     reason が trigger か retry で、状態が unfixed の知らせの Issue が開いている
#                             (dependabot では、lib-claude-auto-fix.sh の dependabot_retry が retry のときは止めない)
#           not-stuck         dependabot で、PR が止まった PR の一覧に無い
#           no-fixable-check  dependabot で、直しても緑にならない検査を除くと赤の検査が残らない
#           head-moved        dependabot で red-check でないとき、取り込んだ PR の head が、検査を読んだ head と違う
#           merge-conflict    dependabot で red-check でないとき、PR の head を main にマージするとぶつかる
#           already-on-main   dependabot で red-check でないとき、PR の変更がすべて main に入っている。
#                             直すものが無いので Claude を動かさない。PR は update-pr-branches.yaml が main に合わせ直す
# 知らせの Issue で止めるのは、reason が trigger か retry のときだけにする。
# red-check も止めると、所有者が手で動かして作った PR が赤になったときに、Claude がその赤を直せない。
#   gone    target-gone       対象が消えた(見分け方は lib-claude-auto-fix.sh の target_gone)
#           gone-on-main      container で、main から作ったイメージに脆弱性の ID が無い。
#                             report ジョブが、ラベル container-vuln の Issue にコメントを書く
# 止めないときは、次の行を書く。
#   main_sha=<実行の時点の main のコミットの SHA>
#   base_sha=<red-check では PR の head のコミットの SHA、そのほかは main_sha>
#   base_sha256=<base.patch の SHA-256>
#   base_patch=<base.patch の場所($RUNNER_TEMP/claude-auto-fix-base.patch)>
#   checks=<赤の検査の名前の JSON の配列>(種類が dependabot で、reason が red-check でないときだけ)
#   merge_head=<止まった PR の一覧の、Dependabot の PR の head のコミットの SHA>(checks と同じときだけ)。
#     ship ジョブが、Claude の変更の PR の本文の目印 claude-auto-fix-dependabot-head に書く
# 起点のコードは、red-check では Claude の変更の PR の head のコミット(base_sha)で、base.patch は空にする。
# red-check の赤の検査は、Claude の変更の PR のもので、workflow の入力 checks で渡るので、checks を出さない。
# red-check でないときは、base.patch は起点のコードと main_sha の差である。種類が dependabot のときは、
# main に Dependabot の PR の head をマージしたコードとの差で、Dependabot の版上げが入る。そのほかは空にする。
#
# このスクリプトは GitHub の中身を読むだけで、変えない。
# 引数と環境の誤りは 2 で終わる。API が失敗したときと、判定できないときは 1 で終わる。
# =====================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.github/scripts/lib-claude-auto-fix.sh
. "$HERE/lib-claude-auto-fix.sh"

CAF_USAGE="claude-auto-fix-prepare.sh <kind> <key> <reason> <pr>"
stop() {
    printf 'outcome=%s\ncause=%s\n' "$1" "$2"
    exit 0
}
is_sha() { [[ "$1" =~ ^[0-9a-f]{40}$ ]]; }

[ $# -eq 4 ] || caf_usage "引数は4つです(${#}個でした)"
KIND="$1" KEY="$2" REASON="$3" PR="$4"
case "$KIND" in
npm | go-stdlib | go-module | codeql | container | dependabot) ;;
*) caf_usage "知らない種類です: ${KIND}" ;;
esac
case "$REASON" in
trigger | manual | retry | red-check) ;;
*) caf_usage "知らない reason です: ${REASON}" ;;
esac
target_names "$KIND" "$KEY" >/dev/null || caf_usage "key の形が違います"
if [ "$REASON" = red-check ] && ! [[ "$PR" =~ ^[1-9][0-9]*$ ]]; then
    caf_usage "red-check の PR の番号の形が違います"
fi
[ -n "${RUNNER_TEMP:-}" ] && [ -d "$RUNNER_TEMP" ] || caf_usage "RUNNER_TEMP のフォルダがありません"
REPO=$(_caf_repo) || caf_usage "GITHUB_REPOSITORY がありません"
REQUIRED="${CAF_REQUIRED_CHECKS:-$HERE/../audit/required-checks.json}"
[ -f "$REQUIRED" ] || caf_usage "期待一覧がありません: ${REQUIRED}"
SUPPRESSIONS="${CAF_SUPPRESSIONS:-$HERE/../container-scan-suppressions.json}"
if [ "$KIND" = container ]; then
    [ -n "${TRIVY_RESULTS_DIR:-}" ] && [ -d "$TRIVY_RESULTS_DIR" ] || caf_usage "TRIVY_RESULTS_DIR のフォルダがありません"
fi
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || caf_usage "今のフォルダが Git のリポジトリではありません"
# 履歴の浅い clone では、main と PR の head の共通の祖先が無く、マージを作れない
[ "$(git rev-parse --is-shallow-repository)" = false ] || caf_usage "履歴の浅い clone です(checkout を fetch-depth: 0 にします)"

PATCH="$RUNNER_TEMP/claude-auto-fix-base.patch"
rm -f -- "$PATCH"
TMP=$(mktemp -d "$RUNNER_TEMP/claude-auto-fix-prepare.XXXXXX") || caf_die "一時のフォルダを作れません"
trap 'rm -rf -- "$TMP"' EXIT

pr_json=$(claude_pr "$KIND" "$KEY") || caf_die "Claude の変更の PR を読めません"
BASE_SHA=""
if [ "$REASON" = red-check ]; then
    [ -n "$pr_json" ] && [ "$(jq -r .number <<<"$pr_json")" = "$PR" ] || stop skipped pr-not-open
    BASE_SHA=$(jq -r .head_sha <<<"$pr_json")
    is_sha "$BASE_SHA" || caf_die "PR #${PR} の head の SHA の形が違います"
else
    [ -z "$pr_json" ] || stop skipped claude-pr-open
fi

# 知らせの Issue の状態は、本文とコメントの github-actions[bot] が書いた目印のうち最も新しいもので決まる
if [ "$REASON" = trigger ] || [ "$REASON" = retry ]; then
    gh api --paginate --slurp "repos/${REPO}/issues?labels=${CAF_LABEL}&state=open&per_page=100" >"$TMP/issues.json" ||
        caf_die "ラベル ${CAF_LABEL} の Issue を読めません"
    unfixed=$(unfixed_issue "$KIND" "$KEY" "$TMP/issues.json") || caf_die "知らせの Issue の状態を読めません"
    [ "$unfixed" = no ] || stop skipped unfixed-issue
fi

gone=$(target_gone "$KIND" "$KEY" "$REQUIRED") || caf_die "対象が消えたかを読めません"
case "$gone" in
true) stop gone target-gone ;;
false) ;;
*) caf_die "対象が消えたかの判定が true でも false でもありません" ;;
esac

CHECKS=""
MERGE_HEAD=""
case "$KIND" in
dependabot)
    # 止まった PR の一覧で、その PR の実行の時点の赤の検査を読み直す。
    # 一覧のほかの報告は、prepare ジョブのまとめに書かない(標準出力は標準エラーに回す)
    rc=0
    STUCK_JSON_OUT="$TMP/stuck.json" GITHUB_STEP_SUMMARY=/dev/null \
        bash "$HERE/check-audit-dependabot-stuck.sh" "$REQUIRED" >&2 || rc=$?
    case "$rc" in
    0 | 1) ;;
    *) caf_die "止まった Dependabot の PR を判定できません(終わり方 ${rc})" ;;
    esac
    entry=$(jq -c --argjson n "$KEY" 'map(select(.number == $n)) | first // empty' "$TMP/stuck.json" 2>/dev/null) ||
        caf_die "止まった PR の一覧の形が違います"
    [ -n "$entry" ] || stop skipped not-stuck
    red=$(jq -c '[.red[].name] | unique' <<<"$entry" 2>/dev/null) || caf_die "PR #${KEY} の赤の検査の形が違います"
    CHECKS=$(fixable_red_checks "$REQUIRED" "$red") || caf_die "赤の検査から直しても緑にならない検査を除けません"
    [ "$(jq 'length' <<<"$CHECKS")" -gt 0 ] || stop skipped no-fixable-check
    if [ "$REASON" = red-check ]; then
        # red-check の起点は Claude の変更の PR の head で、直す赤の検査はその PR のものである
        CHECKS=""
    else
        MERGE_HEAD=$(jq -r '.sha' <<<"$entry")
        is_sha "$MERGE_HEAD" || caf_die "PR #${KEY} の head の SHA の形が違います"
    fi
    ;;
container)
    # main から作った本番のイメージの Trivy の結果を、週次の検査と同じ report の形で判定する
    f="$TRIVY_RESULTS_DIR/trivy.json"
    [ -f "$f" ] || caf_die "trivy.json がありません"
    rc=0
    GITHUB_STEP_SUMMARY=/dev/null bash "$HERE/check-container-scan.sh" "$f" arm64 "$SUPPRESSIONS" report \
        "$TMP/blocking.json" "$TMP/detected.json" >&2 || rc=$?
    case "$rc" in
    0 | 1) ;;
    *) caf_die "trivy.json を判定できません(終わり方 ${rc})" ;;
    esac
    hit=$(jq -r --arg id "$KEY" 'if type == "array" then any(.[]; .id == $id) else error("x") end' \
        "$TMP/detected.json" 2>/dev/null) || caf_die "trivy.json の判定の結果の形が違います"
    [ "$hit" = true ] || stop gone gone-on-main
    ;;
esac

git fetch --no-tags --quiet origin "+refs/heads/main:refs/remotes/origin/main" || caf_die "main を取り込めません"
MAIN_SHA=$(git rev-parse --verify --quiet "refs/remotes/origin/main^{commit}") || caf_die "main のコミットを読めません"
: >"$PATCH" || caf_die "base.patch を書けません"
if [ -n "$MERGE_HEAD" ]; then
    git fetch --no-tags --quiet origin "+refs/pull/${KEY}/head:refs/remotes/origin/claude-auto-fix-pr" ||
        caf_die "PR #${KEY} の head を取り込めません"
    fetched=$(git rev-parse --verify --quiet "refs/remotes/origin/claude-auto-fix-pr^{commit}") ||
        caf_die "PR #${KEY} の head のコミットを読めません"
    # 検査を読んだあとに head が進んでいれば、読んだ赤の検査は今の head のものではない
    [ "$fetched" = "$MERGE_HEAD" ] || stop skipped head-moved
    rc=0
    merged=$(git merge-tree --write-tree --no-messages "$MAIN_SHA" "$MERGE_HEAD") || rc=$?
    case "$rc" in
    0) ;;
    1) stop skipped merge-conflict ;;
    *) caf_die "main と PR #${KEY} の head をマージできません" ;;
    esac
    tree=$(head -n 1 <<<"$merged")
    git diff --binary --no-ext-diff --no-color "$MAIN_SHA" "$tree" >"$PATCH" || caf_die "base.patch を書けません"
    [ -s "$PATCH" ] || stop skipped already-on-main
fi
[ -n "$BASE_SHA" ] || BASE_SHA="$MAIN_SHA"
SUM=$(sha256sum "$PATCH" | cut -d' ' -f1)

printf 'main_sha=%s\nbase_sha=%s\nbase_sha256=%s\nbase_patch=%s\n' "$MAIN_SHA" "$BASE_SHA" "$SUM" "$PATCH"
[ -z "$CHECKS" ] || printf 'checks=%s\n' "$CHECKS"
[ -z "$MERGE_HEAD" ] || printf 'merge_head=%s\n' "$MERGE_HEAD"
