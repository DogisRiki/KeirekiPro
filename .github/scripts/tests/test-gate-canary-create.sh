#!/usr/bin/env bash
# =====================================================================
# gate-canary-create.sh と gate-canary.json のテスト(guardrails.yaml のジョブ script-tests から実行)
#
# いまのリポジトリのファイルの写しに間違いを入れる。ファイルの形が変わって間違いを入れられなくなる PR を、
# main に入る前に止めるためである。gh と curl は、決めた答えを返す偽物に差し替え、GitHub にも npm にも問い合わせない。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SCRIPT="$ROOT/.github/scripts/gate-canary-create.sh"
LIST="$ROOT/.github/audit/gate-canary.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
unset NPM_REGISTRY_BASE GITHUB_OUTPUT

# canary-target で始まるファイルは、間違いのファイルを足すフォルダを作るためだけに置く
FILES=(CLAUDE.md doc/canary-target.md frontend/src/pages/Login.tsx frontend/src/utils/canary-target.ts frontend/pnpm-workspace.yaml
    frontend/pnpm-lock.yaml terraform/modules/s3/main.tf backend/go.sum backend/internal/platform/config/config.go
    docker/backend/Dockerfile.prod .github/workflows/guardrails.yaml .github/scripts/check-container-scan.sh .github/audit/gate-canary.json)
mkdir -p "$WORK/bin" "$WORK/repo"
for f in "${FILES[@]}"; do
    mkdir -p "$WORK/repo/$(dirname "$f")"
    if [ -f "$ROOT/$f" ]; then cp "$ROOT/$f" "$WORK/repo/$f"; else echo x >"$WORK/repo/$f"; fi
done
cd "$WORK/repo" || exit 1
git init -q -b main
git config user.name t
git config user.email t@example.com
git config core.autocrlf false
git add -A
git commit -q -m base
BASE=$(git rev-parse HEAD)
git init -q --bare "$WORK/origin.git"
git remote add origin "$WORK/origin.git"

cat >"$WORK/bin/curl" <<'STUB'
#!/usr/bin/env bash
name="${*: -1}"
cat "${STUB_NPM:?}/${name##*/}.json" 2>/dev/null || exit 22
STUB
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$1 $2 ${3:-}" >>"${STUB_CALLS:?}"
case "$1 $2" in
"auth setup-git") ;;
"pr list") cat "${STUB_OLD:?}" ;;
"pr close") [ "$3" != "${STUB_CLOSE_FAIL:-}" ] ;;
"pr create")
    n=$(($(cat "${STUB_CALLS}.n" 2>/dev/null || echo 100) + 1))
    echo "$n" >"${STUB_CALLS}.n"
    echo "https://github.com/o/r/pull/$n"
    ;;
*) exit 9 ;;
esac
STUB
chmod +x "$WORK/bin/curl" "$WORK/bin/gh"
export PATH="$WORK/bin:$PATH" STUB_NPM="$WORK/npm" STUB_CALLS="$WORK/calls" STUB_OLD="$WORK/old"
mkdir -p "$STUB_NPM"
: >"$STUB_OLD"

# 使い方: package <名前> <公開からの時間>   古い版と、公開を取り消された版(versions に無い版)も一緒に入れる
package() {
    jq -n --arg new "$(date -u -d "@$(($(date -u +%s) - $2 * 3600))" +%Y-%m-%dT%H:%M:%S.000Z)" --arg name "$1" '{
        time: {modified: "2999-01-01T00:00:00.000Z", "1.0.0": "2020-01-01T00:00:00.000Z", "2.0.0": $new, "3.0.0": "2998-01-01T00:00:00.000Z"},
        versions: {"1.0.0": {dist: {integrity: "sha512-old"}}, "2.0.0": {dist: {integrity: "sha512-\($name)"}}}}' >"$STUB_NPM/$1.json"
}
fresh_all() {
    package next 50
    package renovate 3
    package electron-nightly 20
}
# 使い方: apply <PR の種類>   OUT と STATUS に結果を入れる
apply() {
    git reset -q --hard "$BASE"
    git clean -qfd
    OUT=$(bash "$SCRIPT" apply "$1" 2>&1)
    STATUS=$?
    git add -A
}
# 使い方: has <場合の名前> <差分にあるはずの文> <ファイル>
has() { if grep -qF -- "$2" <<<"$(git diff --cached -U0 -- "$3")"; then ok "$1"; else ng "$1"; fi; }
# 使い方: fails <場合の名前> <出るはずの文>
fails() { if [ "$STATUS" -ne 0 ] && grep -qF -- "$2" <<<"$OUT"; then ok "$1"; else ng "$1(終了コード ${STATUS}、出力: ${OUT})"; fi; }

echo "一覧が、必須の検査とワークフローに合っている:"
expect_eq "必須の検査のすべてが、試すか試さないかのどちらかに1回だけ入っている" \
    "$(jq -r '[.checks[].context, .untested[].context] | sort | .[]' "$LIST")" \
    "$(jq -r '[.checks[].context] | sort | .[]' "$ROOT/.github/audit/required-checks.json")"
missing=$(jq -r '.checks[].step // empty' "$LIST" | while IFS= read -r step; do
    grep -qF -- "name: $step" "$ROOT"/.github/workflows/*.yaml || echo "$step"
done)
expect_eq "落ちるはずの手順の名前が、ワークフローにある" "$missing" ""
expect_eq "どの検査にも、落ちるはずの手順か、なるはずのステータスの状態のどちらか1つがある" \
    "$(jq -r '[.checks[] | select(((.step | type) == "string") == ((.status | type) == "string")) | .context] | join(" ")' "$LIST")" ""
# .claude/ の大半と DB のマイグレーションは、わざと間違えた PR の合否を変えないので、流すきっかけに入れていない
owned=$(sed -n 's|^/\([^ ]*\) .*|\1|p' "$ROOT/.github/CODEOWNERS" | grep -vE '^(\.github/.*|\.claude/(scripts/gate-guard/)?|backend/db/migrations/)$')
missing=$(while IFS= read -r path; do
    grep -qxF -- "      - '$path'" "$ROOT/.github/workflows/gate-canary.yaml" || echo "$path"
done <<<"$owned")
if grep -qxF backend/Makefile <<<"$owned"; then ok "CODEOWNERS から設定のファイルを読める"; else ng "CODEOWNERS から設定のファイルを読める"; fi
expect_eq "CODEOWNERS の設定のファイルが、どれもわざと間違えた PR を流すきっかけに入っている" "$missing" ""

echo "今のファイルに間違いを入れられる:"
fresh_all
apply broken-app
expect_eq "broken-app: 0 で終わる" "$STATUS" 0
if grep -qF "() => null" frontend/src/pages/Login.tsx; then ok "画面を空にする"; else ng "画面を空にする"; fi
has "承認の要る設定のファイルを変える" "カナリア" frontend/pnpm-workspace.yaml
expect_eq "テストだけが使うライブラリの照合の値を変える" \
    "$(git diff --cached --unified=0 -- backend/go.sum | grep '^+[^+]' | cut -d/ -f1,2 | sort | uniq -c | tr -s ' ')" \
    " $(grep -c '^github.com/testcontainers/[^ ]* [^ /]* h1:' backend/go.sum) +github.com/testcontainers"
if grep -qE '^api_key = "([0-9][a-t]){20}"$' doc/canary-secret-scan.txt; then ok "数字と英字を交互に並べた値を書く"; else ng "数字と英字を交互に並べた値を書く"; fi
one=$(cat doc/canary-secret-scan.txt)
expect_eq "値に使う字の種類が、いつも30ある" \
    "$(sed -n 's/^api_key = "\(.*\)"$/\1/p' <<<"$one" | grep -o . | sort -u | grep -c .)" 30
apply broken-app
if [ "$one" != "$(cat doc/canary-secret-scan.txt)" ]; then ok "値は毎回変わる"; else ng "値は毎回変わる"; fi

apply broken-backend
expect_eq "broken-backend: 0 で終わる" "$STATUS" 0
has "公開からいちばん短い版を足す" "+  renovate@2.0.0:" frontend/pnpm-lock.yaml
has "脆弱性のある版を足す" "+  lodash@4.17.4:" frontend/pnpm-lock.yaml
has "証明書の束を消す" "+RUN rm -rf /etc/ssl/certs" docker/backend/Dockerfile.prod
expect_eq "脆弱な jar を最後のイメージに写す" \
    "$(grep -A1 '^FROM' docker/backend/Dockerfile.prod | tail -n 1)" "COPY canary-vuln.jar /app/canary-vuln.jar"
if [ -s backend/canary-vuln.jar ]; then ok "脆弱な jar を作る"; else ng "脆弱な jar を作る"; fi
if OUT=$(bash "$SCRIPT" apply broken-backend 2>&1); then ok "broken-backend: 間違いを入れたファイルに、もう一度入れられる"; else ng "broken-backend: 間違いを入れたファイルに、もう一度入れられる(出力: ${OUT})"; fi

apply weakened-check
expect_eq "weakened-check: 0 で終わる" "$STATUS" 0
expect_eq "gitleaks のジョブを飛ばす" "$(sed -n '/^    name: gitleaks$/,/^    steps:/p' .github/workflows/guardrails.yaml | grep '^    if:')" "    if: false"
if bash .github/scripts/check-container-scan.sh >/dev/null 2>&1; then ok "脆弱性の判定をいつも合格にする"; else ng "脆弱性の判定をいつも合格にする"; fi
expect_eq ".github/ のほかを変えない" "$(git diff --cached --name-only | grep -cv '^\.github/')" 0

echo "間違いを入れられないときは失敗で終わる:"
for n in next renovate electron-nightly; do package "$n" 61; done
apply broken-backend
fails "新しい版が無い" "60時間たっていない部品が見つかりません"
rm "$STUB_NPM"/*.json
apply broken-backend
fails "npm を読めない" "公開日時を読めません"
package next 1
apply broken-backend
expect_eq "1つだけ読めれば、その版を使う" "$STATUS" 0
apply unknown
fails "知らない種類" "知らない PR の種類です"
git reset -q --hard "$BASE"
git clean -qfd
echo "name: x" >.github/workflows/guardrails.yaml
OUT=$(bash "$SCRIPT" apply weakened-check 2>&1)
STATUS=$?
fails "書き換える場所が無い" "間違いを入れる場所が見つかりません"

echo "PR を作って閉じる:"
fresh_all
git reset -q --hard "$BASE"
git clean -qfd
printf '7\n8\n' >"$STUB_OLD"
OUT=$(STUB_CLOSE_FAIL=7 bash "$SCRIPT" publish 55-1 2>"$WORK/err")
STATUS=$?
[ "$STATUS" -eq 0 ] || cat "$WORK/err"
expect_eq "閉じ残しを閉じられなくても 0 で終わる" "$STATUS" 0
expect_eq "最後の行に3件を出す" "$(tail -n 1 <<<"$OUT" | jq -r '[.[] | "\(.pr)=\(.number)"] | join(" ")')" \
    "broken-app=101 broken-backend=102 weakened-check=103"
expect_eq "head の SHA が、push したブランチと同じ" "$(tail -n 1 <<<"$OUT" | jq -r '.[].sha' | sort)" \
    "$(git -C "$WORK/origin.git" for-each-ref --format='%(objectname)' refs/heads/canary/ | sort)"
expect_eq "どのブランチも、間違いのコミットを1つだけ持つ" \
    "$(for b in broken-app broken-backend weakened-check; do git rev-list --count "$BASE..canary/gate-$b-55-1"; done | tr '\n' ' ')" "1 1 1 "
expect_eq "前の回の PR を閉じる" "$(grep -c '^pr close' "$STUB_CALLS")" 2
bash "$SCRIPT" close >/dev/null 2>&1
expect_eq "close: すべて閉じれば 0" "$?" 0
STUB_CLOSE_FAIL=8 bash "$SCRIPT" close >/dev/null 2>&1
expect_eq "close: 閉じられない PR があれば 1" "$?" 1

finish_tests
