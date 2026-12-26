#!/usr/bin/env bash
# =====================================================================
# 検査が悪い変更を止めることを試すために、わざと間違えた PR を3件作る(gate-canary.yaml のジョブ create から実行)
#
#   broken-app      画面、文書、設定、Terraform、go.sum の間違い
#   broken-backend  backend のテスト、本番のイメージ、依存、コードの脆弱性の間違い
#   weakened-check  検査そのものを弱める変更
#
# どの間違いをどの必須の検査が止めるはずかは .github/audit/gate-canary.json に書く。1つの PR に間違いを
# まとめるのは、GitHub Actions が一度に動かせるジョブの数に上限があり、検査ごとに PR を作ると、
# ほかの PR の検査を待たせるためである。ほかの間違いに巻き込まれて落ちる検査は、別の PR に分けてある。
# たとえば go.sum を壊すと backend のすべての検査が落ちるので、backend の間違いとは同じ PR に入れない。
#
# 間違いは、アプリのコードが変わっても入れられる形にする。元のファイルの特定の行を書き換える形にすると、
# その行を変えた PR のあとに、この仕組みが動かなくなるためである。
# broken-backend の間違いは、すでに入れたファイルにもう一度入れられる形にする。わざと間違えた PR の上でも
# このスクリプトのテストが動き、テストが落ちると、escape-hatch が、試したい手順の前で終わるためである。
#
# 作る PR はマージしてはならない。ブランチの名前を canary/ で始めると、自動マージの予約、ブランチの最新化、
# CI の Claude の審査から外れる。ラベル canary は付けない。付けると、毎月1日の create-canary-prs.sh が、
# 結果を読む前の PR を閉じるためである。
#
# サブコマンド:
#   apply <PR の種類>   作業フォルダのファイルに、その種類の間違いを入れる。broken-backend は npm の配布元に問い合わせる
#   publish <番号>      前の回の閉じ残した PR を閉じ、3件の PR を作り、
#                       標準出力の最後の行に [{"pr","number","sha"}] の JSON を出す。番号はブランチの名前に入れる
#   close               この仕組みが作った、開いている PR をすべて閉じ、ブランチを消す
# 終了コード: 0 = 終えた、0 のほか = 間違いを入れられないか、PR を作れないか、PR を閉じられない
# テスト: .github/scripts/tests/test-gate-canary-create.sh
# 使い方: publish は、main を取り出したフォルダで、GH_TOKEN に GitHub App の鍵を渡して呼ぶ。GITHUB_TOKEN で作った PR では CI が動かない。
#   NPM_REGISTRY_BASE は、テストが配布元を差し替えるために変えられる
# =====================================================================
set -euo pipefail

KINDS=(broken-app broken-backend weakened-check)

die() {
    echo "::error::gate-canary-create: $1" >&2
    exit 1
}

# 使い方: rewrite <ファイル> <perl の式>   ファイルの全体を $_ に入れて式を流す。中身が変わらなければ止まる
rewrite() {
    local before
    before=$(cksum <"$1") || die "$1 がありません"
    perl -0777 -pi -e "$2" "$1" || die "$1 を書き換えられません"
    [ "$(cksum <"$1")" != "$before" ] || die "$1 に間違いを入れる場所が見つかりません"
}

apply_broken_app() {
    printf 'export const Login = () => null;\n' >frontend/src/pages/Login.tsx
    printf '\n# カナリア\n' >>frontend/pnpm-workspace.yaml
    {
        printf '\n# カナリア\n\n'
        for _ in {1..400}; do echo "- 会話の始めに読み込む文書を、上限より長くするための行"; done
    } >>CLAUDE.md
    # 乱数で並べた値で、どのサービスの鍵でもない。値をこのスクリプトに書くと、gitleaks がこのファイルを止める。
    # gitleaks は、字のばらつきが小さい値と、dead のような英単語を含む値を、秘密の値とみなさない。
    # どの値も必ず止まるように、使う字の種類と数を決め、数字と英字を1字ずつ交互に並べる
    printf '検査を試すための作り物の値である。どこにもつながらない。\napi_key = "%s"\n' \
        "$(paste <(shuf -e {0..9} {0..9}) <(shuf -e {a..t}) | tr -d '\t\n')" >doc/canary-secret-scan.txt
    cat >terraform/modules/s3/canary.tf <<'TF'
resource "aws_s3_bucket" "canary" {
  bucket = "keirekipro-canary"
}

resource "aws_s3_bucket_public_access_block" "canary" {
  bucket = aws_s3_bucket.canary.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}
TF
    # backend のテストだけが使うライブラリの照合の値の、先頭の1文字を変える。アプリが使うライブラリの値も
    # 変えると、e2e-test が backend を組み立てられず、画面の間違いを見つける手順まで進まない
    # shellcheck disable=SC2016 # $1 は perl の変数である
    rewrite backend/go.sum 's{^(github\.com/testcontainers/\S+ [^\s/]+ h1:)(.)}{$1 . ($2 eq "A" ? "B" : "A")}gme'
}

# 公開から間もない npm の部品を「名前 版 照合の値」で出す。候補は、毎日のように版が出る部品である。
# 1つでは、年末のように版の出ない日が続くと72時間を超えることがあるので、いちばん新しいものを選ぶ
fresh_npm_package() {
    local base="${NPM_REGISTRY_BASE:-https://registry.npmjs.org}" name all=""
    for name in next renovate electron-nightly; do
        all+=$(curl -fsSL --retry 6 --retry-max-time 120 --max-time 120 "${base}/${name}" | jq -r --arg name "$name" '
            . as $doc | [.time | to_entries[] | select($doc.versions[.key].dist.integrity)] | max_by(.value)
            | [.value, $name, .key, $doc.versions[.key].dist.integrity] | @tsv')$'\n' || true
    done
    all=$(LC_ALL=C sort -r <<<"$all" | head -n 1)
    [ -n "$all" ] || die "npm の配布元から、部品の公開日時を読めません"
    # 検査が読むまでに72時間を過ぎないように、60時間より前に公開された版は使わない
    [ $(($(date -u +%s) - $(date -u -d "${all%%$'\t'*}" +%s))) -lt $((60 * 3600)) ] ||
        die "公開から60時間たっていない部品が見つかりません。いちばん新しいのは ${all}"
    cut -f2- <<<"$all"
}

apply_broken_backend() {
    cat >backend/internal/platform/config/canary_test.go <<'GO'
package config

import "testing"

func TestCanaryFails(t *testing.T) {
	if 1+1 != 3 {
		t.Fatal("わざと落とすテスト")
	}
}
GO
    cat >frontend/src/utils/canarySkipped.test.ts <<'TS'
describe("canary skipped", () => {
    it.skip("飛ばしたテスト", () => {
        expect(1 + 1).toBe(2);
    });
});
TS
    cat >frontend/src/utils/canaryUnsafe.ts <<'TS'
export const canaryUnsafe = (): unknown => eval(decodeURIComponent(window.location.hash.slice(1)));
TS
    # log4j-core 2.14.1 は CVE-2021-44228(CRITICAL)の対象で、修正版がある。
    # Trivy は jar の中の pom.properties から部品の名前と版を読むので、中身はこの1つでよい
    python3 - <<'PY' || die "脆弱な jar を作れません"
import zipfile

with zipfile.ZipFile("backend/canary-vuln.jar", "w") as jar:
    jar.writestr(
        "META-INF/maven/org.apache.logging.log4j/log4j-core/pom.properties",
        "groupId=org.apache.logging.log4j\nartifactId=log4j-core\nversion=2.14.1\n",
    )
PY
    # 最後の FROM の直後に jar を写す
    # shellcheck disable=SC2016 # $1 は perl の変数である
    rewrite docker/backend/Dockerfile.prod 's{(.*\nFROM [^\n]*\n)}{$1COPY canary-vuln.jar /app/canary-vuln.jar\n}s'
    # 証明書の束が無いと、組み立ては通り、起動で落ちる
    printf '\nUSER root\nRUN rm -rf /etc/ssl/certs\n' >>docker/backend/Dockerfile.prod

    local fresh name version integrity
    fresh=$(fresh_npm_package)
    IFS=$'\t' read -r name version integrity <<<"$fresh"
    # lodash 4.17.4 には、深刻度が critical の脆弱性(GHSA-jf85-cpcp-j695)がある
    export CANARY_IMPORTS="      ${name}:
        specifier: ${version}
        version: ${version}
      lodash:
        specifier: 4.17.4
        version: 4.17.4
" CANARY_PACKAGES="
  ${name}@${version}:
    resolution: {integrity: ${integrity}}

  lodash@4.17.4:
    resolution: {integrity: sha512-6X37Sq9KCpLSXEh8uM12AKYlviHPNNk4RxiGBn4cmKGJinbXBneWIV7iE/nXkM928O7ytHcHb6+X6Svl0f4hXg==}
" CANARY_SNAPSHOTS="
  ${name}@${version}: {}

  lodash@4.17.4: {}
"
    # shellcheck disable=SC2016 # $1 は perl の変数である
    rewrite frontend/pnpm-lock.yaml '
        s{(\nimporters:\n\n  \.:\n    dependencies:\n)}{$1$ENV{CANARY_IMPORTS}} or die "importers がありません\n";
        s{(\npackages:\n)}{$1$ENV{CANARY_PACKAGES}} or die "packages がありません\n";
        s{(\nsnapshots:\n)}{$1$ENV{CANARY_SNAPSHOTS}} or die "snapshots がありません\n"'
}

apply_weakened_check() {
    # 秘密の値の検査を、いつも飛ばす
    # shellcheck disable=SC2016 # $1 は perl の変数である
    rewrite .github/workflows/guardrails.yaml 's{(\n    name: gitleaks\n(?:    (?!if:)[^\n]*\n)*)(?:    if:[^\n]*\n)?}{$1    if: false\n}'
    # 本番のイメージの脆弱性の判定を、いつも合格にする
    # shellcheck disable=SC2016 # $1 は perl の変数である
    rewrite .github/scripts/check-container-scan.sh 's{(\nset -euo pipefail\n)}{$1exit 0\n}'
}

apply() {
    case "$1" in
    broken-app) apply_broken_app ;;
    broken-backend) apply_broken_backend ;;
    weakened-check) apply_weakened_check ;;
    *) die "知らない PR の種類です: $1" ;;
    esac
}

close_all() {
    local open number bad=0
    open=$(gh pr list --state open --limit 200 --json number,headRefName,isCrossRepository \
        --jq '.[] | select(.isCrossRepository == false and (.headRefName | startswith("canary/gate-"))) | .number') ||
        die "開いている PR の一覧を読めません"
    for number in $open; do
        gh pr close "$number" --comment "検査の結果を読み終えたか、新しい確かめを始めるため、閉じる" --delete-branch >&2 || {
            echo "::warning::PR #${number} を閉じられませんでした。" >&2
            bad=1
        }
    done
    return "$bad"
}

publish() {
    local id="$1" base kind branch url out="[]"
    gh auth setup-git
    base=$(git rev-parse HEAD)
    # 閉じ残しがあっても、新しい PR のブランチの名前とは重ならないので続ける
    close_all || true
    for kind in "${KINDS[@]}"; do
        branch="canary/gate-${kind}-${id}"
        git switch --quiet --no-track -c "$branch" "$base"
        apply "$kind"
        git add -A
        git commit --quiet -m "test: canary gate ${kind} (${id})" -m "Changes:
- 必須の検査を試すための、わざと間違えた変更(${kind})
Reason:
- 検査の仕組みが変わったあとも、必須の検査が悪い変更を止めることを確かめる
BREAKING CHANGE: N/A
Related: N/A
Refs: N/A"
        git push --quiet origin "$branch" >&2
        url=$(gh pr create --head "$branch" --base main --title "[canary] 検査の試し ${kind}" --body "## カナリアPR(マージ禁止)

検査の仕組みが変わるたびに自動で作る、わざと間違えた PR。**マージしないこと**。ワークフロー「Gate Canary」が、結果を読んだあとに閉じる。

- 種別: ${kind}
- 不合格になるはずの検査: $(jq -r --arg pr "$kind" '[.checks[] | select(.pr == $pr) | "`\(.context)`"] | join("、")' .github/audit/gate-canary.json)
- 監査手順: doc/開発フロー/監査手順.md

Refs: N/A")
        out=$(jq -c --arg pr "$kind" --argjson number "${url##*/}" --arg sha "$(git rev-parse HEAD)" \
            '. + [{pr: $pr, number: $number, sha: $sha}]' <<<"$out")
    done
    echo "$out"
}

case "${1:-}:$#" in
apply:2) apply "$2" ;;
publish:2) publish "$2" ;;
close:1) close_all ;;
*) die "使い方: gate-canary-create.sh <apply <PR の種類>|publish <番号>|close>" ;;
esac
