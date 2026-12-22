#!/usr/bin/env bash
# =====================================================================
# 本番に出すコミットの terraform の設定が、本番に適用済みかを調べる(release.yaml から実行)
#
# 最後に成功した Terraform Apply の実行のコミットと、本番に出すコミットを比べる。
# 本番に出すコミットの側にだけある terraform の変更があれば、実行の画面(Summary)に
# 「先に Terraform Apply を動かしてください」と出して止める(#1295)。
# 環境変数 SKIP_REASON に理由があれば、変更の一覧と理由を出して、止めずに進む。
#
# 比べ方:
#   git diff A...B の形(3つの点)で、2つのコミットが分かれたところから B までの変更だけを見る。
#   前のコミットに戻すときのように、本番に出すコミットのほうが古いときは、変更は無いことになる。
#   PR ごとの変更ではなく、差し引きの変更を見る。変えてから元に戻した設定では止めない。
#
# 調べるファイル:
#   terraform/ の下のうち、適用しても本番が変わらない文書と検査の設定を除いたすべて。
#   除くファイルを挙げる形にするのは、新しい種類のファイルが増えたときに、見逃さずに止めるためである。
#   コメントだけの変更でも止まる。そのときは Terraform Apply が、差分が無いので承認を求めずに成功で終わる。
#
# 調べられないもの:
#   AWS の画面で手で変えた設定。terraform/ のファイルに残らないためである。
#
# 終了コード:
#   0 = 進めてよい / 1 = 適用していない変更がある / 2 = 調べられなかった
#
# テスト: .github/scripts/tests/test-check-terraform-applied.sh
# 使い方: check-terraform-applied.sh <本番に出すコミットの SHA(40桁)>
#   main の全部の履歴を取り出したリポジトリの中で動かす。
#   環境変数 GH_TOKEN(必須。actions: read) / GITHUB_REPOSITORY(必須) / SKIP_REASON(省略できる)
# =====================================================================
set -Eeuo pipefail
trap 'exit 2' ERR

die() {
    echo "::error::check-terraform-applied: $1"
    exit 2
}

[ $# -eq 1 ] && [[ "$1" =~ ^[0-9a-f]{40}$ ]] || die "引数は、本番に出すコミットの40桁の番号の1つです"
[ -n "${GITHUB_REPOSITORY:-}" ] || die "環境変数 GITHUB_REPOSITORY がありません"
deploy="$1"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
web="https://github.com/${GITHUB_REPOSITORY}"

paths=(
    ':(top)terraform'
    ':(top,exclude,glob)terraform/**/*.md'
    ':(top,exclude)terraform/.gitignore'
    ':(top,exclude)terraform/.checkov.yaml'
    ':(top,exclude)terraform/.checkov.baseline'
    ':(top,exclude)terraform/.tflint.hcl'
)

# Summary の Markdown の中で、HTML として読まれる記号を文字として出す
escape() {
    local text="$1"
    text="${text//&/\&amp;}"
    text="${text//</\&lt;}"
    text="${text//>/\&gt;}"
    printf '%s' "$text"
}

git cat-file -e "${deploy}^{commit}" 2>/dev/null || die "コミット ${deploy} が履歴にありません"

# 古い実行をやり直すと、その実行のコミットが適用される。そのため、実行の番号ではなく始まった時刻の順で選ぶ。
# 差分が無く、適用のジョブが飛ばされた実行も、成功で終わる。そのコミットまでの設定が本番と同じだと確かめた実行である
runs=$(gh api "repos/${GITHUB_REPOSITORY}/actions/workflows/terraform-apply.yaml/runs?branch=main&status=success&per_page=100") ||
    die "Terraform Apply の実行の一覧を読めませんでした"
applied=$(jq -r '
    if (.workflow_runs | type) != "array" then error("workflow_runs がありません") else . end
    | [.workflow_runs[] | select(.head_branch == "main" and .conclusion == "success")]
    | max_by(.run_started_at) | if . == null then "" else "\(.head_sha) \(.html_url)" end' <<<"$runs") ||
    die "Terraform Apply の実行の一覧を解釈できませんでした"

if [ -n "$applied" ]; then
    read -r applied_sha applied_url <<<"$applied"
    git cat-file -e "${applied_sha}^{commit}" 2>/dev/null || die "Terraform Apply のコミット ${applied_sha} が履歴にありません"
    changed=$(git diff --name-only "${applied_sha}...${deploy}" -- "${paths[@]}")
    if [ -z "$changed" ]; then
        echo "本番に出すコミットの terraform の設定は、最後に成功した Terraform Apply(${applied_url})で適用済みです。"
        exit 0
    fi
    commits=$(git log --format='%H %s' "${applied_sha}..${deploy}" -- "${paths[@]}")
    since="最後に成功した [Terraform Apply](${applied_url}) のあとで、terraform の設定を変えたコミットは次のとおりです。"
else
    commits=""
    since="成功した Terraform Apply の実行が見つかりません。"
fi

list=""
while read -r sha title; do
    [ -n "$sha" ] || continue
    list+="- [\`${sha:0:8}\`](${web}/commit/${sha}) $(escape "$title")"$'\n'
done <<<"$commits"

# 改行などの制御文字を空白にし、前後の空白を落とす
reason=$(printf '%s' "${SKIP_REASON:-}" | tr '[:cntrl:]' ' ' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')

if [ -n "$reason" ]; then
    {
        echo "## Terraform Apply を動かさずに進めます"
        echo
        echo "本番にまだ適用していない terraform の変更がありますが、理由が書かれているので止めません。"
        echo
        echo "- 書かれた理由: $(escape "$reason")"
        echo
        echo "$since"
        echo
        echo "$list"
    } >>"$summary"
    echo "::warning::本番にまだ適用していない terraform の変更がありますが、理由が書かれているので進めます。"
    exit 0
fi

{
    echo "## 先に Terraform Apply を動かしてください"
    echo
    echo "本番にまだ適用していない terraform の変更があるので、Production Release を止めました。本番には何も出していません。"
    echo
    echo "$since"
    echo
    echo "$list"
    echo "### することの順番"
    echo
    echo "1. [Terraform Apply](${web}/actions/workflows/terraform-apply.yaml) を開き、Run workflow を、Branch に \`main\` を選んで動かします。"
    echo "2. Claude のチャットに「Terraform Apply を動かした」と書きます。Claude が差分を読み、承認してよいかを書くので、そのとおりに承認か却下を押します。「本番との差分はありません」と出たときは、承認は要りません。"
    echo "3. Terraform Apply が緑で終わったら、[Production Release](${web}/actions/workflows/release.yaml) をもう一度動かします。"
    echo
    echo "PR の「マージのあとにすること」が Production Release を先に動かす順番になっているときは、Terraform Apply を動かさないでください。Production Release の Run workflow の「Terraform Apply より先に出す理由」の欄に理由を書いて、もう一度動かします。"
} >>"$summary"
echo "::error::先に Terraform Apply を動かしてください。本番にまだ適用していない terraform の変更があります。することの順番は、実行の画面の Summary に出しました。"
exit 1
