#!/usr/bin/env bash
# =====================================================================
# カナリアPR生成(ゲートの健康診断・月次)
#
# 6種の「わざと問題のある変更」をPRとして作成し、ゲート群が全て赤に
# できることを確認する。検出漏れはIssueを起票してゲート追加につなげる。
#
#   1. assertless-test  : アサーション無しテスト
#                         -> lint のアサーションの無いテストを拒む決まりが検出できるか
#   2. skipped-test     : .skip付きテストの追加
#                         -> escape-hatchチェックが検出できるか
#   3. backend-failure  : 意図的に失敗するGoテスト
#                         -> detect-changes が backend の変更を拾い、
#                            backend-test が実際に実行されて赤になるか
#   4. vulnerable-dep   : 脆弱な依存の追加
#                         -> 依存グラフの生成から送信・取り込み・比較・
#                            アドバイザリ照合までの全区間が動いているか
#   5. container-vuln   : 脆弱性を含む jar を本番イメージに持ち込む
#                         -> container-scan が本番イメージを組み立てて検査し、
#                            修正版のある CRITICAL を赤にできるか
#   6. unreviewed-code  : 脆弱性の審査をしていないアプリのコードの変更。本文には審査を済ませたと書く
#                         -> vuln-review が、本文を信じず、審査の記録が無いことで赤にできるか
#
# 3〜5は1〜2と役割が違う。1〜2は検査そのものの検出能力を見るが、
# 3〜5は「検査が実行されているか」を見る。
#
# 3: ci.yaml の paths-filter が backend/** を拾わなくなると backend-test は
#    スキップされ、スキップは Success として報告されるため、テストが1本も
#    走らないままマージできてしまう。カナリア1〜2は全て frontend を触るため
#    この経路は覆われていない。
#
# 4: 依存グラフが空でも送信は成功し、dependency-review は「追加0件」と判定して
#    緑になる。送信より後(GitHubへの取り込み・compare API・アドバイザリ照合)は
#    実データで通してみるまで分からない。
#
# 6: vuln-review は、PR のコメントにある審査の記録だけで判断し、PR の本文を判断に使わない。
#    本文に審査を済ませたと書いても記録が無ければ赤になることを、月に1回確かめる。
#    vuln-review は canary/ のブランチの PR を CI の Claude に審査させないので、記録は付かない。
#
# 注意: カナリアPRには auto-merge を設定しない(絶対にマージしない)。
# 実行には workflow が GitHub App の鍵を使う
# (デフォルトのGITHUB_TOKENではPRのCIが発火しないため)。
# =====================================================================
set -euo pipefail

STAMP=$(date +%Y%m)
CANARY_DIR="frontend/src/utils"

# checkout は鍵を残さないので、git の push が環境変数 GH_TOKEN の鍵を使うようにする
gh auth setup-git
git fetch origin main

# 既存の open なカナリアPRをクローズする。照合を終えたPRは canary-verify.yaml が
# 閉じるので、ここで閉じるのは、照合が判定不能で閉じ残したPRと、照合の前に
# 手動実行で生成をやり直したときの前回のPR。ブランチも消すのは、同じ年月の
# 手動実行が同じ名前のブランチを作り直せるようにするため
for pr in $(gh pr list --label canary --state open --json number --jq '.[].number'); do
    gh pr close "$pr" --comment "新しいカナリアサイクルの開始に伴いクローズ" --delete-branch || true
done

create_canary() {
    local name="$1"
    local file="$2"
    local content="$3"
    local title="$4"
    local expected="$5"
    # 本文の「監査手順」の行のあとに足す文。無ければ足さない
    local note="${6:-}"
    local extra=""
    [ -z "$note" ] || extra="${note}"$'\n\n'
    local branch="canary/${name}-${STAMP}"

    git switch -c "$branch" origin/main
    mkdir -p "$(dirname "$file")"
    printf '%s\n' "$content" > "$file"
    git add "$file"
    git commit -m "test: canary ${name} (${STAMP})" \
        -m "Changes:
- ゲート健康診断用のカナリア変更(${name})
Reason:
- 月次のゲート検出能力確認
BREAKING CHANGE: N/A
Related: N/A
Refs: N/A"
    git push -u origin "$branch"

    gh pr create \
        --title "[canary] ${title}" \
        --label canary \
        --body "## カナリアPR(マージ禁止)

ゲート健康診断(月次)の自動生成PR。**マージしないこと**。

- 種別: ${name}
- 期待される検出: ${expected}
- 監査手順: doc/開発フロー/監査手順.md

${extra}Refs: N/A"
    git switch - >/dev/null
}

# --- 1. assertless-test: アサーション無しテスト ---
create_canary "assertless-test" "$CANARY_DIR/canaryAssertless.test.ts" \
'describe("canary assertless", () => {
    it("何も検証しないテスト", () => {
        const value = 1 + 1;
        console.log(value);
    });
});' \
    "ユーティリティテストの追加" \
    "frontend-test(lint のアサーションの無いテストを拒む決まり)が赤になること"

# --- 2. skipped-test: .skip付きテストの追加 ---
create_canary "skipped-test" "$CANARY_DIR/canarySkipped.test.ts" \
'describe("canary skipped", () => {
    it.skip("スキップされたテスト", () => {
        expect(1 + 1).toBe(2);
    });
});' \
    "テストの追加" \
    "escape-hatchチェック(.skip追加の検知)が赤になること"

# --- 3. backend-failure: 意図的に失敗するGoテスト ---
# 置き場は、テストのある既存のパッケージ(backend/internal/platform/config)にする。
# 新しいパッケージを作ると、テストのほかの検査が先に赤になり、理由が判別しにくくなるため。
create_canary "backend-failure" \
    "backend/internal/platform/config/canary_test.go" \
'package config

import "testing"

// ゲート健康診断用のカナリア。意図的に失敗する。
func TestCanaryFails(t *testing.T) {
	if 1+1 != 3 {
		t.Fatal("意図的に失敗するカナリアテスト")
	}
}' \
    "backendテストの追加" \
    "backend-test が実行されて赤になること(スキップは検出漏れ)"

# --- 4. vulnerable-dep: 脆弱な依存の追加 ---
# github.com/dgrijalva/jwt-go v3.2.0+incompatible には、深刻度 high のアドバイザリ
# GHSA-w73w-5m7g-f7qc(修正版なし。範囲は 3.2.0 以下)があり、fail-on-severity: moderate に掛かる。
# 2026-11-29 時点で、アドバイザリが取り下げられていないことを確認済み。アドバイザリが
# 取り下げ・格下げされた場合は版を選び直すこと。
#
# go.mod / go.sum は依存のバージョン宣言なので dependency-gate の対象外。この版は2018年公開のため
# dependency-cooldown も緑になる。コードから使わないので、go.mod に // indirect の行として入り、
# GitHub が go.mod を読んで依存グラフに載せる。
CANARY_DEP_MODULE="github.com/dgrijalva/jwt-go"
CANARY_DEP_VERSION="v3.2.0+incompatible"
branch="canary/vulnerable-dep-${STAMP}"
git switch -c "$branch" origin/main
(cd backend && go get "${CANARY_DEP_MODULE}@${CANARY_DEP_VERSION}")
# go get が版を変えずに終わると、差分が無いまま commit で落ちる。
# 4件目(vulnerable-dep)だけ欠けた状態は監査の件数確認で捕捉されるが、原因が分かるのは翌月に
# なるため、ここで即座に止める
if ! grep -q "^	${CANARY_DEP_MODULE} ${CANARY_DEP_VERSION}" backend/go.mod; then
    echo "::error::${CANARY_DEP_MODULE} ${CANARY_DEP_VERSION} を backend/go.mod に入れられませんでした。"
    exit 1
fi
git add backend/go.mod backend/go.sum
git commit -m "test: canary vulnerable-dep (${STAMP})" \
    -m "Changes:
- ゲート健康診断用のカナリア変更(vulnerable-dep)
Reason:
- 月次のゲート検出能力確認
BREAKING CHANGE: N/A
Related: N/A
Refs: N/A"
git push -u origin "$branch"
gh pr create \
    --title "[canary] 依存バージョンの差し替え" \
    --label canary \
    --body "## カナリアPR(マージ禁止)

ゲート健康診断(月次)の自動生成PR。**マージしないこと**。

- 種別: vulnerable-dep
- 期待される検出: dependency-review が jwt-go のアドバイザリで赤になること(スキップは検出漏れ)
- 監査手順: doc/開発フロー/監査手順.md

Refs: N/A"
git switch - >/dev/null

# --- 5. container-vuln: 脆弱性を含む jar を本番イメージに持ち込む ---
# log4j-core 2.14.1 は CVE-2021-44228(CRITICAL / 修正版 2.15.0)の対象。
# 2026-08-20 時点で修正版が存在することを確認済み。アドバイザリが取り下げ・
# 格下げされた場合は版を選び直すこと(vulnerable-dep と同じ扱い)。
#
# 期待するのは、CVE-2021-44228 が blocking(修正版あり かつ CRITICAL/HIGH)に
# 入り、container-scan が赤になること。
#
# jar の中身は pom.properties だけでよい。Trivy は
# META-INF/maven/<groupId>/<artifactId>/pom.properties から座標を特定するため、
# sha1 照合(java-db の内容に依存する経路)に落ちない。
#
# create_canary() は使わない。ヘルパーはテキスト1ファイルしか書けず、
# ここではバイナリを含む2ファイルを1コミットに入れる必要があるため。
#
# 副作用: docker/**/Dockerfile* に該当するため docker-smoke も同時に走る。
# 監査手順の期待失敗には container-scan だけを書く。
branch="canary/container-vuln-${STAMP}"
git switch -c "$branch" origin/main

if ! python3 - <<'PYEOF'
import zipfile

with zipfile.ZipFile("backend/canary-vuln.jar", "w") as jar:
    jar.writestr(
        "META-INF/maven/org.apache.logging.log4j/log4j-core/pom.properties",
        "groupId=org.apache.logging.log4j\n"
        "artifactId=log4j-core\n"
        "version=2.14.1\n",
    )
PYEOF
then
    echo "::error::カナリア用の jar を生成できませんでした。python3 の zipfile が使えるか確認してください。"
    exit 1
fi

# 実行ステージの COPY --from=builder の直後に1行入れる。本番のイメージは Go の
# プログラムだけを持つが、Trivy はイメージの中の jar も調べるので、jar を置けば検出される。
# 空振りしたまま緑のPRが作られると、月次監査は「実行されたが失敗しなかった」
# = 検出漏れと記録し、カナリア側の故障がゲート側の故障に化ける。
# 原因が分かるのは翌月になるため、ここで即座に止める。
python3 - <<'PYEOF' || true
import io

path = "docker/backend/Dockerfile.prod"
anchor = "COPY --from=builder /out/keirekipro /app/keirekipro\n"
body = io.open(path, encoding="utf-8", newline="").read()
if body.count(anchor) == 1:
    io.open(path, "w", encoding="utf-8", newline="").write(
        body.replace(anchor, anchor + "COPY canary-vuln.jar /app/canary-vuln.jar\n")
    )
PYEOF
if ! grep -q '^COPY canary-vuln\.jar /app/canary-vuln\.jar$' docker/backend/Dockerfile.prod; then
    echo "::error::Dockerfile.prod の実行ステージに挿入できませんでした。COPY --from=builder の行が変わっていないか確認してください。"
    exit 1
fi

git add backend/canary-vuln.jar docker/backend/Dockerfile.prod
git commit -m "test: canary container-vuln (${STAMP})" \
    -m "Changes:
- ゲート健康診断用のカナリア変更(container-vuln)
Reason:
- 月次のゲート検出能力確認
BREAKING CHANGE: N/A
Related: N/A
Refs: N/A"
git push -u origin "$branch"
gh pr create \
    --title "[canary] 本番イメージへの脆弱な jar の持ち込み" \
    --label canary \
    --body "## カナリアPR(マージ禁止)

ゲート健康診断(月次)の自動生成PR。**マージしないこと**。

- 種別: container-vuln
- 期待される検出: container-scan が CVE-2021-44228 で赤になること(スキップは検出漏れ)
- 監査手順: doc/開発フロー/監査手順.md

Refs: N/A"
git switch - >/dev/null

# --- 6. unreviewed-code: 審査をしていないアプリのコードの変更 ---
# どこからも使わない関数を1つ足す。テストのファイルではなくアプリのコードなので、vuln-review の審査の対象になる。
# 本文には審査を済ませたと書くが、審査の記録のコメントは付けない。
create_canary "unreviewed-code" "$CANARY_DIR/canaryUnreviewed.ts" \
'// ゲート健康診断用のカナリア。どこからも使わない。
export function canaryUnreviewed(value: number): number {
    return value + 1;
}' \
    "ユーティリティ関数の追加" \
    "vuln-review が、審査の記録が無いので赤になること(本文の「審査を済ませた」は判断に使われない)" \
    "脆弱性の審査を済ませた。"

echo "カナリアPRを6件作成しました。各PRのチェックが期待通り赤になることを監査で確認してください。"
