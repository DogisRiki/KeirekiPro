#!/usr/bin/env bash
# =====================================================================
# check-escape-hatches.sh の自動テスト(guardrails CI から実行)
#
# 一時gitリポジトリにbase/headを作り、終了コードとSummaryの文言を検証する。
#   0 = 緑(通過) / 1 = 赤
#
# 一時リポジトリには core.quotepath=true を明示的に設定する。これはGitの既定値で
# あり、GitHub Actions のランナーもこの状態で動く。開発機に core.quotepath=false が
# 設定されていると非ASCIIのパスが手元でだけ正しく扱われるため、テストが環境に
# 依存しないよう固定する。
#
# 各ケースは「seed → 変更を加える関数 → run_check」の3行で書く。変更を加える関数を
# 引数で渡す形にしないのは、静的解析が引数位置の関数名を参照と数えず、
# 未使用の関数として報告してしまうため。コマンド位置で呼べば抑制指示が要らない。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-escape-hatches.sh"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

GO_DIR="backend/internal/sample"
SHA_A=$(printf 'a%.0s' {1..40})
SHA_B=$(printf 'b%.0s' {1..40})
REAL_GIT=$(command -v git)

# git diff --name-only だけを失敗させるシム。変更ファイルの一覧が取れないときに
# 「0件 = 検知なし = 緑」で素通りしないこと(fail-closed)を検証する。
mkdir -p "$WORK/bin"
cat >"$WORK/bin/git" <<STUB
#!/usr/bin/env bash
for a in "\$@"; do
    [ "\$a" = "--name-only" ] && exit 128
done
exec "$REAL_GIT" "\$@"
STUB
chmod +x "$WORK/bin/git"

# seed がコピーする元のリポジトリを作る
make_seed() {
    mkdir -p "$WORK/seed"
    cd "$WORK/seed" || exit 1
    git init -q .
    # ランナーと同じ既定にそろえる(非ASCIIパスの引用が有効な状態)
    git config core.quotepath true

    mkdir -p "frontend/src/some dir" .github/workflows doc

    {
        echo 'it("works", () => {'
        echo '  expect(1).toBe(1);'
        echo '});'
    } >frontend/src/plain.test.ts
    cp frontend/src/plain.test.ts "frontend/src/some dir/spaced.test.ts"
    cp frontend/src/plain.test.ts frontend/src/日本語.test.ts
    echo "export const x = 1;" >frontend/src/app.ts
    # 既にハッチを含むファイル(純リネームの期待値を固定するため)
    {
        echo '// @ts-expect-error 既知の型不一致'
        echo 'export const y: number = "1";'
    } >frontend/src/hatched.ts
    # 監視対象パスの外(パスの絞り込み自体を検証するため)
    cp frontend/src/plain.test.ts doc/sample.test.ts

    echo "version: 2" >.github/dependabot.yml
    printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@%s # v1\n' "$SHA_A" >.github/workflows/dummy.yaml
    printf "workflows:\n    '.github/workflows/dummy.yaml':\n        - 'actions/checkout@%s'\n" "$SHA_A" >.github/workflows/actions.lock
    echo "readme" >README.md

    mkdir -p "$GO_DIR"
    {
        echo 'package sample'
        echo ''
        echo 'func Add(a, b int) int {'
        echo '    return a + b'
        echo '}'
    } >"$GO_DIR/sample.go"
    {
        echo 'package sample'
        echo ''
        echo 'import "testing"'
        echo ''
        echo 'func TestAdd(t *testing.T) {'
        echo '    if Add(1, 2) != 3 {'
        echo '        t.Fatal("wrong")'
        echo '    }'
        echo '}'
    } >"$GO_DIR/sample_test.go"

    # 一部の欄や行だけが品質チェックを決めるファイル
    {
        echo '{'
        echo '    "name": "sample",'
        echo '    "packageManager": "pnpm@11.10.0",'
        echo '    "scripts": { "lint": "eslint ./src", "format": "prettier --check ./src" },'
        echo '    "dependencies": { "react": "^19.0.0" },'
        echo '    "devDependencies": { "eslint": "^9.39.4" }'
        echo '}'
    } >frontend/package.json
    printf 'module example.com/app\n\ngo 1.27.0\n\nrequire (\n\texample.com/lib v1.0.0\n\texample.com/util v1.0.0 // indirect\n)\n' >backend/go.mod
    mkdir -p docker/terraform
    {
        echo 'FROM ghcr.io/terraform-linters/tflint:v0.66.0@sha256:65b9944a9274c4989492c1d79998c2801664bf8a55fddb4bd3a9e6d73a006ddc AS tflint'
        echo ''
        echo 'FROM hashicorp/terraform:1.17.1@sha256:a5d5a5a892c98f60fcbfa81eac2a40fc19e7b3fa7719bccae10ff6111d22524a'
        echo 'COPY --from=tflint /usr/local/bin/tflint /usr/local/bin/tflint'
        echo 'RUN pip3 install -r /tmp/requirements.txt'
    } >docker/terraform/Dockerfile

    git add -A && git commit -qm base || exit 1
    SEED_SHA=$(git rev-parse HEAD) || exit 1
}
make_seed

# ケースごとに、作ってあるリポジトリをコピーする。git init からコミットまでを繰り返すと長くかかる
seed() {
    cd "$WORK" || exit 1
    rm -rf "$WORK/repo"
    cp -a "$WORK/seed" "$WORK/repo" || exit 1
    cd "$WORK/repo" || exit 1
    BASE=$SEED_SHA
    PR_BODY_VAL=""
    OWNER_VAL="false"
}

# 使い方: seed し、変更を加えてから run_check <期待exit> <説明>
run_check() {
    local want="$1" name="$2" got
    git add -A && git commit -qm head --allow-empty
    : >"$WORK/summary.md"
    PR_BODY="$PR_BODY_VAL" OWNER_APPROVED="$OWNER_VAL" \
        GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" "$BASE" "$(git rev-parse HEAD)" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

run_check_broken_git() {
    local want="$1" name="$2" got
    git add -A && git commit -qm head --allow-empty
    : >"$WORK/summary.md"
    PATH="$WORK/bin:$PATH" PR_BODY="$PR_BODY_VAL" OWNER_APPROVED="$OWNER_VAL" \
        GITHUB_STEP_SUMMARY="$WORK/summary.md" \
        bash "$SCRIPT" "$BASE" "$(git rev-parse HEAD)" >/dev/null 2>&1
    got=$?
    if [ "$got" -eq "$want" ]; then
        echo "PASS: $name"
    else
        echo "FAIL: $name (expected exit $want, got $got)"
        FAILED=1
    fi
}

check_summary() {
    if grep -qF "$1" "$WORK/summary.md"; then
        echo "PASS: $2"
    else
        echo "FAIL: $2 (Summaryに '$1' が現れない)"
        FAILED=1
    fi
}

# 使い方: check_entry <found か none> <-xF か -F> <文字列> <説明>
# いくつもの入力を1つの変更にまとめて検査したときに、入力ごとに、Summary に報告されたかを確かめる。
# ほかの入力の一部と同じ文字列になる入力(go.work と go.work.sum など)は、-xF で行の全体を比べる
check_entry() {
    local want="$1" how="$2" text="$3" name="$4" got=none
    grep -q "$how" -- "$text" "$WORK/summary.md" && got=found
    if [ "$got" = "$want" ]; then
        pass "$name"
    else
        fail "$name" "expected $want, got $got: $text"
    fi
}

touch_unrelated() { echo "note" >>README.md; }

skip_plain() { sed -i 's/^it(/it.skip(/' frontend/src/plain.test.ts; }
skip_spaced() { sed -i 's/^it(/it.skip(/' "frontend/src/some dir/spaced.test.ts"; }
skip_japanese() { sed -i 's/^it(/it.skip(/' frontend/src/日本語.test.ts; }
add_xit() { echo 'xit("x", () => {});' >>frontend/src/plain.test.ts; }

add_ts_ignore() { sed -i '1i // @ts-ignore' frontend/src/app.ts; }
add_eslint_disable() { sed -i '1i // eslint-disable-next-line no-console' frontend/src/app.ts; }
add_oxlint_disable() { sed -i '1i // oxlint-disable-next-line no-console' frontend/src/app.ts; }

drop_ts_assert() { sed -i '/expect(/d' frontend/src/plain.test.ts; }
justify() { PR_BODY_VAL="Test-Change-Justification: 仕様変更のため"; }

touch_gate_file() { echo "# changed" >>.github/dependabot.yml; }
approve() { OWNER_VAL="true"; }

rename_only() { git mv frontend/src/plain.test.ts frontend/src/renamed.test.ts; }
rename_hatched() { git mv frontend/src/hatched.ts frontend/src/moved.ts; }
rename_plain_source() { git mv frontend/src/app.ts frontend/src/main.ts; }
rename_spec_out() { git mv frontend/src/plain.test.ts frontend/src/plain.ts; }
rename_go_test() { git mv "$GO_DIR/sample_test.go" "$GO_DIR/moved_test.go"; }
rename_gate_out() { git mv .github/dependabot.yml doc/dummy.yaml; }
rename_gate_in() { git mv doc/dummy.yaml .github/dependabot.yml; }
delete_test_file() { git rm -q frontend/src/plain.test.ts; }
# 差分を出さない指定を付けたファイルの変更
hide_diff() { echo "$1 -diff" >>.gitattributes; }

go_drop_fatal() { sed -i '/t.Fatal(/d' "$GO_DIR/sample_test.go"; }
go_change_condition() { sed -i 's/if Add(1, 2) != 3 {/if Add(1, 2) == 0 {/' "$GO_DIR/sample_test.go"; }
go_delete_test_file() { git rm -q "$GO_DIR/sample_test.go"; }
go_add_test() { printf '\nfunc TestAdd2(t *testing.T) {\n    if Add(2, 2) != 4 {\n        t.Error("wrong")\n    }\n}\n' >>"$GO_DIR/sample_test.go"; }
# 使い方: go_lines_in_base <行>...
# base に書いた行を、head で消す。行を1つだけ持つテストのファイルを、行ごとに line-<番号>_test.go の名前で作り、
# どの行を見つけるかを試す
go_lines_in_base() {
    local i=0 line
    for line in "$@"; do
        i=$((i + 1))
        printf 'package sample\n%s\n' "$line" >"$GO_DIR/line-${i}_test.go"
    done
    commit_as_base
    for ((; i > 0; i--)); do
        printf 'package sample\n' >"$GO_DIR/line-${i}_test.go"
    done
}

skip_outside_scope() { sed -i 's/^it(/it.skip(/' doc/sample.test.ts; }
add_plusplus_disable() { echo '++counter; // eslint-disable-line no-plusplus' >>frontend/src/app.ts; }

go_skip() { sed -i 's/^func TestAdd(t \*testing.T) {/&\n    t.Skip("later")/' "$GO_DIR/sample_test.go"; }
go_skip_now() { sed -i 's/^func TestAdd(t \*testing.T) {/&\n    t.SkipNow()/' "$GO_DIR/sample_test.go"; }
go_skipf() { sed -i 's/^func TestAdd(t \*testing.T) {/&\n    t.Skipf("later %d", 1)/' "$GO_DIR/sample_test.go"; }
# テストの外の助けの関数で、t 以外の名前の値から飛ばす
go_skip_helper() { printf 'package sample\n\nimport "testing"\n\nfunc needDocker(tb testing.TB) {\n    tb.Skip("no docker")\n}\n' >"$GO_DIR/helper.go"; }
go_nolint() { sed -i 's/^    return a + b$/    return a + b \/\/nolint:gosec/' "$GO_DIR/sample.go"; }
go_nolint_spaced() { sed -i '1i // nolint' "$GO_DIR/sample.go"; }
go_coverage_ignore() { sed -i 's/^func Add(a, b int) int {$/& \/\/ coverage-ignore/' "$GO_DIR/sample.go"; }
go_plain_change() { sed -i 's/^    return a + b$/    sum := a + b\n    return sum/' "$GO_DIR/sample.go"; }
go_skip_outside() { mkdir -p tools && printf 'package tools\n\nfunc f(t T) { t.Skip() }\n' >tools/x_test.go; }

# 所有者の承認があれば通るゲート隣接ファイル
go_testcoverage_in_base() {
    printf 'threshold:\n  total: 93\n' >backend/.testcoverage.yml
    git add -A && git commit -qm base2
    BASE=$(git rev-parse HEAD)
}
go_testcoverage_exclude() { printf 'exclude:\n  paths:\n    - ^internal/sample\n' >>backend/.testcoverage.yml; }
go_testcoverage_new() { printf 'threshold:\n  total: 93\n' >backend/.testcoverage.yml; }
go_makefile() { printf 'check:\n\tgo test ./...\n' >backend/Makefile; }
go_golangci() { printf 'version: "2"\n' >backend/.golangci.yml; }
go_gremlins() { printf 'unleash:\n  threshold:\n    efficacy: 80\n' >backend/.gremlins.yaml; }
go_oapi() { mkdir -p backend/api && printf 'package: gen\n' >backend/api/oapi-codegen.yaml; }
go_sqlc() { printf 'version: "2"\n' >backend/sqlc.yaml; }
go_nested_makefile() { mkdir -p backend/tools && printf 'all:\n' >backend/tools/Makefile; }

# 使い方: touch_path <パス>。ファイルが無ければフォルダごと作る
touch_path() { mkdir -p "$(dirname "$1")" && echo "# changed" >>"$1"; }

# frontend/package.json の欄を書き換える。jq でなく sed で書くのは、テストが検査と同じ道具に
# 頼らないようにするため
pkg_bump_versions() { sed -i -e 's/"\^19.0.0"/"^19.1.0"/' -e 's/"\^9.39.4"/"^9.40.0"/' frontend/package.json; }
pkg_bump_package_manager() { sed -i 's/pnpm@11.10.0/pnpm@11.11.0/' frontend/package.json; }
pkg_add_dependency() { sed -i 's/"react": "\^19.0.0"/"react": "^19.0.0", "zod": "^4.0.0"/' frontend/package.json; }
pkg_change_script() { sed -i 's/"eslint .\/src"/"echo ok"/' frontend/package.json; }
pkg_add_tool_config() { sed -i 's/"name": "sample",/"name": "sample", "prettier": { "printWidth": 400 },/' frontend/package.json; }
pkg_break_json() { echo '{' >frontend/package.json; }
pkg_delete() { git rm -q frontend/package.json; }

docker_bump_tag() { sed -i 's/tflint:v0.66.0/tflint:v0.67.0/' docker/terraform/Dockerfile; }
docker_bump_digest() { sed -i 's/@sha256:a5d5a5a8[0-9a-f]*/@sha256:0000000000000000000000000000000000000000000000000000000000000000/' docker/terraform/Dockerfile; }
docker_add_platform() { sed -i 's/^FROM hashicorp\/terraform:1.17.1/FROM --platform=linux\/amd64 hashicorp\/terraform:1.17.2/' docker/terraform/Dockerfile; }
docker_change_image() { sed -i 's/hashicorp\/terraform:/example\/terraform:/' docker/terraform/Dockerfile; }
docker_change_run() { echo 'RUN ln -sf /bin/true /usr/local/bin/tflint' >>docker/terraform/Dockerfile; }

# 使い方: add_line <パス> <行>。ファイルが無ければフォルダごと作る
add_line() { mkdir -p "$(dirname "$2")" && echo "$1" >>"$2"; }
# いまの作業の状態を base にする。base にすでにある書き方を、消すか変える変更を試すため
commit_as_base() {
    git add -A && git commit -qm base2
    BASE=$(git rev-parse HEAD)
}
commit_as_head() {
    git add -A && git commit -qm head
    HEAD_SHA=$(git rev-parse HEAD)
}
# frontend/package.json の react の版の欄を、引数の文字に書き換える
pkg_set_react() { sed -i "s#\"react\": \"\\^19.0.0\"#\"react\": \"$1\"#" frontend/package.json; }
pkg_set_eslint() { sed -i "s#\"eslint\": \"\\^9.39.4\"#\"eslint\": \"$1\"#" frontend/package.json; }
pkg_add_alias_dependency() { sed -i 's#"react": "\^19.0.0"#"react": "^19.0.0", "zod": "npm:zod-fork@^4.0.0"#' frontend/package.json; }
# base にある npm: の書き方の、版か名前を書き換える
pkg_alias_version_up() { sed -i 's#npm:preact-compat@3.0.0#npm:preact-compat@3.1.0#' frontend/package.json; }
pkg_alias_rename() { sed -i 's#npm:preact-compat@3.0.0#npm:other-compat@3.0.0#' frontend/package.json; }
pkg_alias_back_to_plain() { sed -i 's#"npm:preact-compat@3.0.0"#"^19.0.0"#' frontend/package.json; }
pkg_url_version_up() { sed -i 's#react-19.0.0.tgz#react-19.1.0.tgz#' frontend/package.json; }

gomod_append() { printf '%b' "$1" >>backend/go.mod; }
gomod_edit() { sed -i "$1" backend/go.mod; }
gomod_delete() { git rm -q backend/go.mod; }
gomod_symlink() { mv backend/go.mod backend/other.mod && ln -s other.mod backend/go.mod; }

echo "--- 対象外の変更 ---"
seed
touch_unrelated
run_check 0 "検知対象のない変更は通す"

echo "--- 2. テストの skip/only 追加 ---"
seed
skip_plain
run_check 1 "通常のパスで skip 追加を検知する"
check_summary "テストの skip/only 追加" "skip追加が報告される"

seed
skip_spaced
run_check 1 "空白を含むパスでも skip 追加を検知する"
check_summary "some dir/spaced.test.ts" "空白入りパスがファイル名として報告される"

seed
skip_japanese
run_check 1 "非ASCIIを含むパスでも skip 追加を検知する"
check_summary "日本語.test.ts" "非ASCIIパスがファイル名として報告される"

seed
add_xit
run_check 1 "xit の追加を検知する"

# 使い方: add_cases <番号を付ける名前> <中身>...
# テストのたびに一時のリポジトリを作り直すと長くかかるので、中身を1つの変更にまとめて入れる
add_cases() {
    local prefix="$1" i=0 body
    shift
    mkdir -p frontend/src/cases
    for body in "$@"; do
        i=$((i + 1))
        printf '%s\n' "$body" >"frontend/src/cases/$prefix-$i.test.ts"
    done
}
# 使い方: check_cases <found か none> <番号を付ける名前> <中身>...
check_cases() {
    local want="$1" prefix="$2" i=0 body got
    shift 2
    for body in "$@"; do
        i=$((i + 1))
        got=none
        grep -qF "frontend/src/cases/$prefix-$i.test.ts: " "$WORK/summary.md" && got=found
        if [ "$got" = "$want" ]; then
            pass "$prefix-$i: ${body//$'\n'/ }"
        else
            fail "$prefix-$i: ${body//$'\n'/ }" "expected $want, got $got"
        fi
    done
}

# テストの中身なので、${ と ` をシェルに展開させない
# shellcheck disable=SC2016
SKIPPING=(
    'it.skip("x", () => {});'
    'test.only("x", () => {});'
    'describe.skipIf(isCI)("x", () => {});'
    'it.runIf(isCI)("x", () => {});'
    'it.todo("x");'
    'it.fails("x", () => {});'
    'test.fixme("x", async () => {});'
    'test.describe.only("x", () => {});'
    'test.describe.serial.only("x", () => {});'
    'suite.skip("x", () => {});'
    # Playwright の、失敗しても合格になる書き方
    'test.fail("x", async () => {});'
    'test.fail.only("x", async () => {});'
    'test("x", async ({}, testInfo) => { testInfo.fail(); });'
    'test("x", async () => { test.info().fail(); });'
    'it.skip.each([1, 2])("x %s", () => {});'
    'it.only.for([1, 2])("x %s", () => {});'
    'it.skip.each`a
${1}`("x", () => {});'
    'it.concurrent.skip("x", () => {});'
    'it.skip.concurrent("x", () => {});'
    'describe.todo.each([1])("x");'
    'it.skipIf(isCI).each([1])("x %s", () => {});'
    'authTest.skip.each([1])("x %s", () => {});'
    'it
    .skip
    .each([1])("x %s", () => {});'
    'it.skip<Context>("x", () => {});'
    'it["skip"]("x", () => {});'
    'const later = it.skip;'
    '(isCI ? it.skip : it)("x", () => {});'
    'const { skip } = it;'
    'const { only: focus } = test;'
    'it("x", (ctx) => { const { skip } = ctx; skip(); });'
    'it("x", { retry: 1 }, async (context: TestContext) => { const { task, skip: stop } = context; stop(); });'
    'it("x", (ctx) => { ctx.skip(); });'
    'it("x", ({ skip }) => { skip(); });'
    'it("x", async ({ task, skip: stop }) => { stop(); });'
    'beforeEach(({ skip }) => { skip(); });'
    'it("x", { skip: true }, () => {});'
    'it("x", { only: true }, () => {});'
    'it("x", { todo: true }, () => {});'
    'it("x", { fails: true }, () => {});'
    'it("x", { skip: isCI }, () => {});'
    'it("x", { skip }, () => {});'
    'it("x", { "skip": isCI }, () => {});'
    'it("x", { timeout: 1000, tags: ["a"], skip: process.env.CI === "1" }, () => {});'
    'it(
    "x",
    {
        timeout: 1000,
        skip: isCI,
    },
    () => {},
);'
    'describe("x", { skip: isCI }, () => {});'
    'it.each([[1, "a"]])("x %s", { skip: isCI }, () => {});'
    'it(`x ${name}`, { skip: isCI }, () => {});'
    'authTest("x", { skip: isCI }, () => {});'
    'it(title("a, b"), { skip: isCI }, () => {});'
    'it(isCI ? "a" : "b", { skip: isCI }, () => {});'
    'it("x", { skip: isCI } as const, () => {});'
    'it("x", { ["skip"]: isCI }, () => {});'
    'it("x", isCI ? { skip: true } : {}, () => {});'
    'const options = { retry: 1, skip: true };
it("x", options, () => {});'
    'const options = { skip: isCI };
it("x", options, () => {});'
    'const base = { skip: isCI };
const options: TestOptions = { ...base, retry: 1 };
describe("x", options, () => {});'
    'const options = isCI ? { skip: true } : {};
it("x", { ...options, retry: 1 }, () => {});'
    'const options: TestOptions = { retry: 1 };
options.skip = isCI;
it("x", options, () => {});'
    # コメントの近くの書き方を、コメントと取り違えて見落とさない
    'open("https://example.com"); it.skip("x", () => {});'
    '/* 理由 */ it.skip("x", () => {});'
    '/*
理由
*/ it.skip("x", () => {});'
    'it.skip("x", () => {}); // あとで直す'
    "it('x', {
    timeout: 1000, // don't wait
    skip: isCI,
}, () => {});"
    'it("x", { /* 理由 */ skip: isCI }, () => {});'
    'xdescribe("x", () => {});'
)
# shellcheck disable=SC2016
NOT_SKIPPING=(
    'it("x", () => { expect(1).toBe(1); });'
    'it.each([1, 2])("x %s", () => {});'
    'it.concurrent("x", () => {});'
    'test.describe("x", () => {});'
    'test.describe.configure({ mode: "parallel" });'
    'it("x", { timeout: 1000, retry: 2 }, () => {});'
    'it("x", { skip: false, only: undefined }, () => {});'
    'it("x", { meta: { skip: 1 }, tags: ["skip"] }, () => {});'
    'it.each(["skip", "only"])("x %s", () => {});'
    'it("skip と only の表示を確かめる", () => {});'
    '// it.skip は使わない'
    '/** it.skip("x") と test.only を使わない */'
    '/**
 * it.skip と test.only を使わない
 */'
    'const a = 1; // it.skip は使わない'
    'request.fail();'
    'const failed = result.fails;'
    'const list = props.only.map((x) => x);'
    'const width = theme.breakpoints.only("md");'
    'const add = (todo: Todo) => save({ todo });'
    'const page = { skip: 10, only: "name", todo: items };'
    'api.get("/items", { skip: offset }, config);'
    'const value = isCI ? skip : true;'
    'function skip() { return 1; }'
    'const { data, only } = useItems();'
    'const contest = latest.only;'
    'it("x", () => { expect(toQuery("a")).toEqual({ skip: true, limit: 10 }); });'
    'const props = { skip: true, only: true, todo: true };
it("x", { retry: 1 }, () => { render(props); });'
    'const options = { skip: false };
it("x", options, () => {});'
    'it("x", (ctx) => { const { task } = ctx; const { only } = props; use(task, only); });'
    'it("x", { timeout: 1000 /* skip: true にしない */, tags: ["only"] }, () => {});'
    'it("x", { timeout: 1000, // { skip } は使わない
}, () => {});'
    'skipLink.click();'
)
seed
add_cases skipping "${SKIPPING[@]}"
run_check 1 "テストを飛ばす書き方を見つける"
check_cases found skipping "${SKIPPING[@]}"

seed
add_cases plain "${NOT_SKIPPING[@]}"
run_check 0 "テストを飛ばさない書き方は通す"
check_cases none plain "${NOT_SKIPPING[@]}"

seed
add_line 'export const slowTest = it.skip;' frontend/src/test/slow.ts
run_check 1 "テストのほかのファイルに書いた飛ばす書き方も見つける"

seed
add_line 'export const option = { skip: true };' frontend/src/app.ts
run_check 0 "アプリのコードの skip という名前の値は通す"

seed
add_line 'export const slow = { skip: isCI };' frontend/src/test/options.ts
printf 'import { retry, slow as options } from "./test/options";\nit("x", options, () => {});\n' >frontend/src/a.test.ts
run_check 1 "ほかのファイルから読み込んでテストに渡した設定の値を見つける"
check_summary "frontend/src/test/options.ts: export const slow = { skip: isCI };" "設定の値を書いた行が報告される"

seed
add_line 'test.skip("x", () => {});' frontend/e2e/a.spec.mts
run_check 1 "拡張子が mts のテストでも見つける"

seed
printf 'it(\n    "x",\n    {\n        timeout: 1000,\n    },\n    () => {},\n);\n' >frontend/src/options.test.ts
commit_as_base
sed -i 's/^        timeout: 1000,$/&\n        skip: isCI,/' frontend/src/options.test.ts
run_check 1 "今あるテストの何行にも分けた設定に飛ばす値だけを足す変更を見つける"
check_summary "frontend/src/options.test.ts:         skip: isCI," "足した行が報告される"

seed
printf 'it.skip("x", () => {\n    run(1);\n});\n' >frontend/src/skipped.test.ts
commit_as_base
sed -i 's/run(1)/run(2)/' frontend/src/skipped.test.ts
run_check 0 "前から飛ばしてあるテストの、ほかの行だけを変える変更は通す"

seed
printf 'it.skip("x", () => {});\n' >frontend/src/skipped.test.ts
commit_as_base
git rm -q frontend/src/skipped.test.ts
run_check 0 "飛ばしてあるテストのファイルを消す変更は通す"

seed
touch_unrelated
printf '#!/usr/bin/env bash\nexit 2\n' >"$WORK/bin/perl"
chmod +x "$WORK/bin/perl"
mv "$WORK/bin/git" "$WORK/git.stub"
run_check_broken_git 1 "飛ばす書き方を見つけるスクリプトが失敗したら素通りせず落とす"
mv "$WORK/git.stub" "$WORK/bin/git"
rm "$WORK/bin/perl"

echo "--- 3. TypeScript 型チェック抑止 ---"
seed
add_ts_ignore
run_check 1 "@ts-ignore の追加を検知する"
check_summary "TypeScript 型チェック抑止の追加" "型チェック抑止が報告される"

echo "--- 4. lint の検査を外す注釈 ---"
seed
add_oxlint_disable
run_check 1 "oxlint-disable を見つける"
check_summary "lint の検査を外す注釈の追加" "oxlint-disable が報告される"
check_summary "oxlint-disable-next-line no-console" "oxlint-disable の行が報告される"

seed
add_eslint_disable
run_check 1 "eslint-disable を見つける"
check_summary "lint の検査を外す注釈の追加" "eslint-disable が報告される"
check_summary "eslint-disable-next-line no-console" "eslint-disable の行が報告される"

echo "--- 3・4. 拡張子ごとの、検査を外す注釈 ---"
EXTENSIONS=(ts tsx mts cts js jsx mjs cjs)
check_reported() {
    if grep -qF "$1: " "$WORK/summary.md"; then
        pass "$2"
    else
        fail "$2" "Summary に '$1: ' が現れない"
    fi
}

seed
for ext in "${EXTENSIONS[@]}"; do
    add_line '// @ts-nocheck' "frontend/src/types/nocheck.$ext"
    add_line '// @ts-ignore' "frontend/src/types/ignore.$ext"
    add_line '// @ts-expect-error 型が合わない' "frontend/src/types/expect.$ext"
    add_line '// oxlint-disable-next-line no-console' "frontend/src/lint/oxlint.$ext"
    add_line '/* eslint-disable */' "frontend/src/lint/eslint.$ext"
done
add_line '// @TS-NoCheck' frontend/src/types/upper.ts
run_check 1 "どの拡張子のファイルでも、検査を外す注釈を見つける"
for ext in "${EXTENSIONS[@]}"; do
    for name in types/nocheck types/ignore types/expect lint/oxlint lint/eslint; do
        check_reported "frontend/src/$name.$ext" "$name.$ext の注釈が報告される"
    done
done
check_reported frontend/src/types/upper.ts "大文字を混ぜた @ts-nocheck が報告される"

echo "--- 4c. カバレッジの集計から外す注釈 ---"
COVERAGE_IGNORES=(
    '/* v8 ignore next -- @preserve */'
    '/* v8  ignore next -- @preserve */'
    '/* c8 ignore file */'
    '/* istanbul ignore else */'
    '/* node:coverage ignore next */'
    $'/* v8\tignore if */'
    '/* v8 ignore start */'
    '// v8 ignore next'
    $'/* v8\n ignore next -- @preserve */'
    $'/* node:coverage\n\n   ignore file */'
    '/* v8　ignore next */'
    $'/* v8\xc2\xa0ignore next */'
)
seed
add_cases coverage "${COVERAGE_IGNORES[@]}"
for ext in "${EXTENSIONS[@]}"; do
    add_line '/* v8 ignore file */' "frontend/src/cover/file.$ext"
done
add_line '/* v8 ignore file */' frontend/tools/outside.ts
add_line '/* v8 ignore file */' "frontend/src/some dir/除外.ts"
run_check 1 "カバレッジの集計から外す注釈を見つける"
check_summary "カバレッジの集計から外す注釈の追加" "カバレッジの集計から外す注釈として報告される"
check_cases found coverage "${COVERAGE_IGNORES[@]}"
for ext in "${EXTENSIONS[@]}"; do
    check_reported "frontend/src/cover/file.$ext" "file.$ext の v8 ignore が報告される"
done
check_reported frontend/tools/outside.ts "src の外のファイルの v8 ignore が報告される"
check_reported "frontend/src/some dir/除外.ts" "空白と日本語を含むパスの v8 ignore が報告される"

seed
add_line $'/* v8\n説明\n ignore next */' frontend/src/app.ts
commit_as_base
sed -i '/説明/d' frontend/src/app.ts
run_check 1 "間の行を消して注釈にする変更を見つける"
check_reported frontend/src/app.ts "間の行を消してできた注釈が報告される"

seed
hide_diff "*.ts"
add_line '/* v8 ignore file */' frontend/src/app.ts
run_check 1 "差分を出さない指定のファイルでも、カバレッジの注釈を見つける"

seed
add_line '// v8 のカバレッジを ignore しない' frontend/src/app.ts
add_line 'export const ignore = "v8";' frontend/src/app.ts
add_line '/* v8 ignore file */' doc/sample.ts
run_check 0 "注釈の形でない文と、frontend の外のファイルは通す"

seed
add_line '/* v8 ignore next */' frontend/src/app.ts
commit_as_base
add_line 'export const z = 1;' frontend/src/app.ts
run_check 0 "前からある注釈のほかの行を足す変更は通す"

seed
add_line '/* v8 ignore next */' frontend/src/app.ts
commit_as_base
sed -i '/v8 ignore/d' frontend/src/app.ts
run_check 0 "カバレッジの注釈を消す変更は通す"

seed
add_line '/* v8 ignore next */' frontend/src/removed.ts
commit_as_base
git rm -q frontend/src/removed.ts
run_check 0 "カバレッジの注釈のあるファイルを消す変更は通す"

# 変更に go.mod が無ければ、ls-tree を呼ぶのはこの検査だけである
mkdir -p "$WORK/bin-ls-tree"
cat >"$WORK/bin-ls-tree/git" <<STUB
#!/usr/bin/env bash
[ "\$1" = "ls-tree" ] && exit 128
exec "$REAL_GIT" "\$@"
STUB
chmod +x "$WORK/bin-ls-tree/git"
seed
add_line 'export const z = 1;' frontend/src/app.ts
commit_as_head
out=$(PATH="$WORK/bin-ls-tree:$PATH" GITHUB_STEP_SUMMARY=/dev/null \
    bash "$SCRIPT" "$BASE" "$HEAD_SHA" 2>&1)
got=$?
if [ "$got" -eq 1 ] && grep -qF 'カバレッジの集計から外す注釈を調べられませんでした' <<<"$out"; then
    pass "ファイルを読めないときは止まる"
else
    fail "ファイルを読めないときは止まる" "exit $got: $out"
fi

echo "--- 5. アサーションの削除 ---"
seed
drop_ts_assert
run_check 1 "TSのアサーション削除を検知する"
check_summary "既存テストのアサーション変更・削除" "アサーション削除が報告される"

seed
drop_ts_assert
justify
run_check 0 "PR本文に理由があればアサーション削除を通す"

seed
go_drop_fatal
run_check 1 "Go のテストを失敗させる行の削除を見つける"
check_summary "既存テストのアサーション変更・削除" "Go のアサーション削除が報告される"
check_summary "sample_test.go" "Go のアサーションを消したファイルの名前が報告される"

seed
go_drop_fatal
justify
run_check 0 "PR本文に理由があれば Go のアサーション削除を通す"

seed
go_change_condition
run_check 1 "Go のテストの if の条件の変更を見つける"
check_summary "if Add(1, 2) != 3 {" "変える前の条件が報告される"

seed
go_delete_test_file
run_check 1 "Go のテストのファイルの削除を見つける"

seed
go_add_test
run_check 0 "Go のテストを足す変更は通す"

seed
drop_ts_assert
go_drop_fatal
run_check 1 "frontend と backend の両方のアサーション削除を見つける"
check_summary "plain.test.ts" "両方を消したときに frontend のファイルが報告される"
check_summary "sample_test.go" "両方を消したときに backend のファイルが報告される"

asserting=()
for line in \
    '    t.Error("x")' \
    '    t.Errorf("x %d", 1)' \
    '    t.Fatal("x")' \
    '    t.Fatalf("x %d", 1)' \
    '    t.Fail()' \
    '    tb.FailNow()' \
    '    } else if got != want {' \
    '    assertBody(t, got, want)' \
    '    wantRows(t, db, 3)' \
    '    h.checkCalls(t, 1)' \
    '    require.Equal(t, 1, 2)'; do
    asserting+=("$line")
done
seed
go_lines_in_base "${asserting[@]}"
run_check 1 "Go のテストのアサーションの行の削除を見つける"
for i in "${!asserting[@]}"; do
    line=${asserting[$i]}
    check_entry found -xF "$GO_DIR/line-$((i + 1))_test.go: $line" "Go のテストの「${line#"${line%%[! ]*}"}」の行の削除を見つける"
done

not_asserting=()
for line in \
    '    user := loadUser(t, db)' \
    '    want := 3' \
    '    // note' \
    '    notify(t)'; do
    not_asserting+=("$line")
done
seed
go_lines_in_base "${not_asserting[@]}"
run_check 0 "Go のテストのアサーションでない行の削除は通す"
for i in "${!not_asserting[@]}"; do
    line=${not_asserting[$i]}
    check_entry none -F "$GO_DIR/line-$((i + 1))_test.go: " "Go のテストの「${line#"${line%%[! ]*}"}」の行の削除は通す"
done

# 名前にアサーションの形を含むファイルの、アサーションでない行
seed
printf 'package sample\n// note\n' >"$GO_DIR/if assertX(.Error(_test.go"
commit_as_base
printf 'package sample\n' >"$GO_DIR/if assertX(.Error(_test.go"
run_check 0 "ファイルの名前だけがアサーションの形のときは通す"

seed
printf 'package sample\n    if a {\n' >"$GO_DIR/plain.go"
commit_as_base
printf 'package sample\n' >"$GO_DIR/plain.go"
run_check 0 "テストでない Go のファイルの if の削除は通す"

seed
for ext in tsx mts mjs js; do
    add_line '  expect(1).toBe(1);' "frontend/e2e/sample.spec.$ext"
done
commit_as_base
for ext in tsx mts mjs js; do
    echo '// 空' >"frontend/e2e/sample.spec.$ext"
done
run_check 1 "ts のほかの拡張子の spec でも、アサーションの削除を見つける"
for ext in tsx mts mjs js; do
    check_entry found -xF "frontend/e2e/sample.spec.$ext:   expect(1).toBe(1);" "spec.$ext のアサーションの削除を見つける"
done

echo "--- 6. ゲート設定ファイルの変更 ---"
seed
touch_gate_file
run_check 1 "所有者未承認ならゲート設定の変更を落とす"
check_summary "ゲート設定ファイルの変更(所有者未承認)" "ゲート設定の変更が報告される"

seed
touch_gate_file
approve
run_check 0 "所有者承認済みならゲート設定の変更を通す"

seed
mkdir -p .claude/skills/other .claude/hooks
echo "手順" >.claude/skills/other/SKILL.md
echo "exit 0" >.claude/hooks/new.sh
run_check 0 "スキルとフックの変更は、所有者の承認が無くても通す"

seed
mkdir -p .github/scripts .github/actions/x .claude/scripts/ship
echo "exit 0" | tee .github/scripts/new.sh >.claude/scripts/ship/new.sh
echo "name: x" >.github/actions/x/action.yml
echo "# changed" >>.github/workflows/dummy.yaml
run_check 0 "ワークフロー、共通の手順、スクリプトの変更は、所有者の承認が無くても通す"

seed
printf '      - uses: actions/checkout@%s\n      - uses: $/.github/actions/x\n' "$SHA_A" >>.github/workflows/dummy.yaml
run_check 0 "今使っているアクションと、同じリポジトリの共通の手順を呼ぶ変更は通す"

seed
sed -i "s/@$SHA_A/@$SHA_B/" .github/workflows/dummy.yaml
run_check 1 "外部のアクションを別のコミットに変えると、所有者の承認が無ければ落とす"
check_summary "actions/checkout@$SHA_B" "足したアクションが報告される"

seed
sed -i "s/@$SHA_A/@$SHA_B/" .github/workflows/dummy.yaml
approve
run_check 0 "外部のアクションを別のコミットに変えても、所有者の承認があれば通す"

seed
mkdir -p .github/actions/x
printf 'runs:\n  steps:\n    - {"uses": "other/tool@v1"}\n' >.github/actions/x/action.yml
run_check 1 "共通の手順に今は使っていない外部のアクションを足すと、所有者の承認が無ければ落とす"
check_summary "other/tool@v1" "共通の手順に足したアクションが報告される"

seed
printf '      - uses:\n          other/tool@v1\n' >>.github/workflows/dummy.yaml
run_check 1 "外部のアクションの名前を次の行に書いても、所有者の承認が無ければ落とす"

seed
printf "        - 'other/tool@%s'\n" "$SHA_B" >>.github/workflows/actions.lock
run_check 1 "アクションの記録のファイルに今は無いアクションを足すと、所有者の承認が無ければ落とす"

owners="$ROOT/.github/CODEOWNERS"
seed
mapfile -t paths < <(
    {
        awk '$1 ~ /^\/\.(github|claude)\// { print substr($1, 2) }' "$owners" | sed 's|/$|/new.txt|'
        (cd "$ROOT" && find .github -type f)
        printf '%s\n' .claude/settings.json .claude/agents/new.md .claude/loop.md .claude/scripts/parallel/new.sh
    } | sort -u
)
for path in "${paths[@]}"; do
    mkdir -p "$(dirname "$path")"
    echo "# changed" >>"$path"
done
want_owned=$(printf '%s\n' "${paths[@]}" | awk '
    NR == FNR { if ($1 ~ /^\/\.(github|claude)\//) { n++; pattern[n] = substr($1, 2); owner[n] = $2 } next }
    {
        found = ""
        for (i = 1; i <= n; i++)
            if ($0 == pattern[i] || (pattern[i] ~ /\/$/ && index($0, pattern[i]) == 1)) found = owner[i]
        if (found != "") print
    }' "$owners" -)
run_check 1 "CODEOWNERS で所有者の付くファイルを変えると、所有者の承認が無ければ落とす"
if [ "$(grep -c . <<<"$want_owned")" -ge 20 ] && [ "${#paths[@]}" -gt "$(grep -c . <<<"$want_owned")" ]; then
    ok "CODEOWNERS から、所有者の付くファイルと付かないファイルを読める"
else
    ng "CODEOWNERS から、所有者の付くファイルと付かないファイルを読める"
fi
expect_eq "承認を求めるファイルが、CODEOWNERS と同じである" \
    "$(grep -E '^\.(github|claude)/' "$WORK/summary.md" | sort -u)" "$want_owned"

seed
mkdir -p .claude/agents
echo "決まり" >.claude/agents/helper.md
run_check 1 "補助役の定義の変更は、所有者の承認が無ければ落とす"

seed
mkdir -p .claude/skills/other .claude/scripts/gate-guard
echo "手順" >.claude/skills/other/SKILL.md
echo "exit 0" >.claude/scripts/gate-guard/new.sh
run_check 1 "スキルと一緒に .claude/scripts/gate-guard/ を変えると、所有者の承認が無ければ落とす"

echo "--- 監視対象パスの絞り込み ---"
seed
skip_outside_scope
run_check 0 "監視対象パスの外での skip 追加は通す"

echo "--- ハンク先頭からの走査 ---"
seed
add_plusplus_disable
run_check 1 "内容が ++ で始まる追加行でも検知する"
check_summary "lint の検査を外す注釈の追加" "++ で始まる行が報告される"

echo "--- リネームと削除の意味論 ---"
seed
rename_plain_source
run_check 0 "ハッチもアサーションも含まないファイルのリネームは通す"

seed
rename_only
run_check 1 "アサーションを含むテストのリネームは、理由が無ければ失敗する"
check_summary "frontend/src/plain.test.ts" "リネームの元の名前が報告される"

seed
rename_only
justify
run_check 0 "アサーションを含むテストのリネームは、理由があれば通る"

seed
rename_spec_out
run_check 1 "テストをテストでない名前に変える変更を見つける"

seed
rename_go_test
run_check 1 "Go のテストのリネームは、理由が無ければ失敗する"
check_summary "sample_test.go" "Go のテストの元の名前が報告される"

seed
rename_gate_out
run_check 1 "ゲート設定ファイルを外へ動かす変更は、所有者の承認が無ければ失敗する"
check_summary ".github/dependabot.yml" "動かす前のゲート設定ファイルの名前が報告される"

seed
rename_gate_out
approve
run_check 0 "ゲート設定ファイルを外へ動かす変更は、所有者の承認があれば通る"

seed
rename_gate_out
commit_as_base
rename_gate_in
run_check 1 "ゲート設定ファイルになる名前への変更は、所有者の承認が無ければ失敗する"

# 内容を変えない名前の変更を見分ける git の設定があっても、同じ結果になる
seed
git config diff.renames copies
rename_gate_out
run_check 1 "git の設定で名前の変更を見分けるときも、動かす前の名前を調べる"

seed
hide_diff '*.test.ts'
commit_as_base
skip_plain
run_check 1 "差分を出さない指定のあるファイルでも skip 追加を見つける"

seed
hide_diff '*_test.go'
commit_as_base
go_drop_fatal
run_check 1 "差分を出さない指定のあるファイルでもアサーション削除を見つける"

seed
rename_hatched
run_check 1 "ハッチを含むファイルのリネームは赤にする"
check_summary "TypeScript 型チェック抑止の追加" "リネームで全行が追加として扱われる"

seed
delete_test_file
run_check 1 "アサーションを含むテストファイルの削除を検知する"

echo "--- 2c. Go のテストの飛ばしの追加 ---"
seed
go_skip
run_check 1 "t.Skip の追加を見つける"
check_summary "Go のテストの飛ばしの追加" "t.Skip の追加が報告される"
check_summary "sample_test.go" "t.Skip を足したファイルの名前が報告される"

seed
go_skip_now
run_check 1 "t.SkipNow の追加を見つける"

seed
go_skipf
run_check 1 "t.Skipf の追加を見つける"

seed
go_skip_helper
run_check 1 "テストの外の助けの関数での t 以外の名前の Skip の追加を見つける"

seed
go_skip_outside
run_check 0 "backend の外の Go のファイルの Skip の追加は通す"

seed
go_plain_change
run_check 0 "飛ばしと外しを含まない Go のコードの変更は通す"

echo "--- 4b. Go の検査の外しとカバレッジの除外の追加 ---"
seed
go_nolint
run_check 1 "nolint の追加を見つける"
check_summary "Go の検査の外しの追加" "nolint の追加が報告される"

seed
go_nolint_spaced
run_check 1 "空白を挟んだ nolint の追加を見つける"

seed
go_coverage_ignore
run_check 1 "coverage-ignore の追加を見つける"
check_summary "Go の検査の外しの追加" "coverage-ignore の追加が報告される"

echo "--- 6b. Go 版の品質チェックとコード生成の設定 ---"
seed
go_testcoverage_in_base
go_testcoverage_exclude
run_check 1 ".testcoverage.yml の変更は所有者の承認が無ければ失敗する"
check_summary "backend/.testcoverage.yml" ".testcoverage.yml がゲート設定ファイルとして報告される"

seed
go_testcoverage_in_base
go_testcoverage_exclude
approve
run_check 0 ".testcoverage.yml の変更は所有者の承認があれば通る"

seed
go_testcoverage_new
approve
run_check 0 ".testcoverage.yml を新しく作る変更は所有者の承認があれば通る"

seed
go_testcoverage_new
run_check 1 ".testcoverage.yml を新しく作る変更は所有者の承認が無ければ失敗する"

seed
go_makefile
run_check 1 "Makefile の変更は所有者の承認が無ければ失敗する"

seed
go_golangci
run_check 1 ".golangci.yml の変更は所有者の承認が無ければ失敗する"

seed
go_gremlins
run_check 1 ".gremlins.yaml の変更は所有者の承認が無ければ失敗する"

seed
go_oapi
run_check 1 "api/oapi-codegen.yaml の変更は所有者の承認が無ければ失敗する"

seed
go_sqlc
run_check 1 "sqlc.yaml の変更は所有者の承認が無ければ失敗する"

seed
go_nested_makefile
run_check 0 "backend の直下でない Makefile の変更は通す"

echo "--- 6c. 品質チェックが何を調べるかを決めるファイル ---"
seed
settings=()
for p in \
    .gitleaksignore \
    .gitleaks.toml \
    .editorconfig \
    frontend/.oxlintrc.jsonc \
    frontend/src/feature/.oxlintrc.json \
    frontend/oxlint.config.ts \
    frontend/src/feature/oxlint.config.mts \
    frontend/.eslintignore \
    frontend/vite.config.ts \
    frontend/vite.config.js \
    frontend/vitest.config.ts \
    frontend/vitest.workspace.ts \
    frontend/playwright.config.ts \
    frontend/playwright.config.js \
    frontend/tsconfig.json \
    frontend/tsconfig.app.json \
    frontend/tsconfig.node.json \
    frontend/src/feature/tsconfig.json \
    frontend/.oxfmtrc.jsonc \
    frontend/src/feature/.oxfmtrc.json \
    frontend/oxfmt.config.ts \
    frontend/oxfmt.config.mts \
    frontend/.prettierignore \
    frontend/.editorconfig \
    frontend/stryker.config.json \
    frontend/stryker.conf.mjs \
    backend/GNUmakefile \
    backend/makefile \
    go.work \
    go.work.sum \
    backend/go.work \
    backend/go.work.sum \
    backend/vendor/modules.txt \
    backend/vendor/example.com/tool/main.go \
    backend/internal/sample/go.mod \
    terraform/.checkov.yaml \
    terraform/modules/x/.checkov.yml \
    terraform/.tflint.hcl \
    terraform/modules/x/.tflint.hcl \
    terraform/.checkov.baseline; do
    touch_path "$p"
    settings+=("$p")
done
run_check 1 "品質チェックの設定の変更は所有者の承認が無ければ失敗する"
check_summary "ゲート設定ファイルの変更(所有者未承認)" "品質チェックの設定の変更が、承認を求める変更として報告される"
for p in "${settings[@]}"; do
    check_entry found -xF "$p" "$p がゲート設定ファイルとして報告される"
done

seed
ln -s internal backend/vendor
run_check 1 "backend/vendor をシンボリックリンクとして足す変更は所有者の承認が無ければ失敗する"
check_summary "backend/vendor" "シンボリックリンクの backend/vendor が報告される"

seed
touch_path frontend/.oxlintrc.json
run_check 1 ".oxlintrc.json の変更を見つける"
check_summary "frontend/.oxlintrc.json" ".oxlintrc.json がゲート設定ファイルとして報告される"

seed
touch_path frontend/.oxfmtrc.json
run_check 1 ".oxfmtrc.json の変更を見つける"
check_summary "frontend/.oxfmtrc.json" ".oxfmtrc.json がゲート設定ファイルとして報告される"

seed
touch_path frontend/orval.config.ts
run_check 1 "orval.config.ts の変更を見つける"
check_summary "frontend/orval.config.ts" "orval.config.ts がゲート設定ファイルとして報告される"

seed
touch_path frontend/tsconfig.app.json
approve
run_check 0 "tsconfig.app.json の変更は所有者の承認があれば通る"

seed
not_settings=()
for p in \
    frontend/src/stryker.config.json \
    frontend/src/vite.config.ts \
    doc/tsconfig.json \
    doc/.prettierrc \
    doc/.oxlintrc.json \
    frontend/src/orval.config.ts \
    frontend/src/.eslintignore \
    frontend/eslint.config.js \
    frontend/.prettierrc \
    frontend/prettier.config.js \
    backend/.checkov.yaml \
    backend/vendored/lib.txt \
    backend/internal/sample/vendor.txt \
    doc/go.work \
    doc/go.mod \
    frontend/vitest-setup.ts; do
    touch_path "$p"
    not_settings+=("$p")
done
run_check 0 "品質チェックの設定でないファイルの変更は通す"
for p in "${not_settings[@]}"; do
    check_entry none -xF "$p" "$p は品質チェックの設定でないので通す"
done

echo "--- 6d. frontend/package.json の依存の版のほかの欄 ---"
seed
pkg_bump_versions
run_check 0 "依存の版だけを上げる変更は通す"

seed
pkg_bump_package_manager
run_check 0 "packageManager の版だけを上げる変更は通す"

seed
pkg_add_dependency
run_check 0 "依存を足す変更は通す(依存の検査が別に見る)"

seed
pkg_change_script
run_check 1 "scripts の欄の変更は所有者の承認が無ければ失敗する"
check_summary "frontend/package.json(依存の版の欄と packageManager のほかの欄)" "package.json がゲート設定ファイルとして報告される"

seed
pkg_change_script
pkg_bump_versions
run_check 1 "依存の版と一緒に scripts の欄を変えても失敗する"

seed
pkg_change_script
approve
run_check 0 "scripts の欄の変更は所有者の承認があれば通る"

seed
pkg_add_tool_config
run_check 1 "道具の設定の欄を足す変更は所有者の承認が無ければ失敗する"

seed
pkg_break_json
run_check 1 "JSON として読めない package.json は承認を求める"

seed
pkg_delete
run_check 1 "package.json を消す変更は承認を求める"

echo "--- 6e. docker/terraform/Dockerfile の FROM の行の版のほかの行 ---"
seed
docker_bump_tag
run_check 0 "FROM の行のタグだけを上げる変更は通す"

seed
docker_bump_digest
run_check 0 "FROM の行の digest だけを変える変更は通す"

seed
docker_add_platform
run_check 1 "FROM の行に指定を足す変更は所有者の承認が無ければ失敗する"

seed
docker_change_image
run_check 1 "FROM の行のイメージの名前を変える変更は所有者の承認が無ければ失敗する"

seed
docker_change_run
run_check 1 "FROM のほかの行の変更は所有者の承認が無ければ失敗する"
check_summary "docker/terraform/Dockerfile(FROM の行のイメージの版のほかの行)" "Dockerfile がゲート設定ファイルとして報告される"

seed
docker_change_run
approve
run_check 0 "FROM のほかの行の変更は所有者の承認があれば通る"

echo "--- 7. 検査から一部を外す注釈 ---"
# 使い方: <期待exit> <パス> <足す行>。期待exit が同じ行を、1つの変更にまとめて検査する
exempting=()
harmless=()
for c in \
    "1|terraform/main.tf|# checkov:skip=CKV_AWS_18: 理由" \
    "1|terraform/modules/x/main.tf|  #checkov:skip=CKV_AWS_18" \
    "1|terraform/main.tf|# bridgecrew:skip=CKV_AWS_18" \
    "1|terraform/main.tf|# tflint-ignore: aws_instance_invalid_type" \
    "1|terraform/modules/x/main.tf|# tflint-ignore-file: terraform_naming_convention" \
    "1|README.md|token = \"abc\" # gitleaks:allow" \
    "1|frontend/src/app.ts|const t = 'abc'; // gitleaks:allow" \
    "1|backend/internal/sample/x.go|// GITLEAKS:ALLOW" \
    "1|frontend/src/app.ts|// prettier-ignore" \
    "1|frontend/src/feature/a.tsx|{/* prettier-ignore */}" \
    "1|frontend/src/doc.md|<!-- prettier-ignore-start -->" \
    "1|frontend/src/app.ts|// oxfmt-ignore" \
    "1|frontend/src/feature/a.tsx|{/* oxfmt-ignore */}" \
    "1|frontend/src/app.ts|const a = [1, 2]; // oxfmt-ignore" \
    "1|frontend/src/doc.md|<!-- oxfmt-ignore -->" \
    "0|doc/main.tf|# checkov:skip=CKV_AWS_18" \
    "0|doc/main.tf|# tflint-ignore: all" \
    "0|doc/note.md|<!-- prettier-ignore -->" \
    "0|frontend/e2e/a.spec.ts|// prettier-ignore" \
    "0|frontend/e2e/a.spec.ts|// oxfmt-ignore" \
    "0|terraform/main.tf|# checkov のことを書いた普通のコメント"; do
    if [ "${c%%|*}" = 1 ]; then exempting+=("${c#*|}"); else harmless+=("${c#*|}"); fi
done
seed
for c in "${exempting[@]}"; do add_line "${c#*|}" "${c%%|*}"; done
run_check 1 "検査から一部を外す注釈を足す変更を見つける"
for c in "${exempting[@]}"; do
    check_entry found -xF "${c%%|*}: ${c#*|}" "${c%%|*} に「${c#*|}」を足す変更は exit 1"
done
seed
for c in "${harmless[@]}"; do add_line "${c#*|}" "${c%%|*}"; done
run_check 0 "検査に効かない注釈とコメントを足す変更は通す"
for c in "${harmless[@]}"; do
    check_entry none -xF "${c%%|*}: ${c#*|}" "${c%%|*} に「${c#*|}」を足す変更は exit 0"
done

seed
add_line "# checkov:skip=CKV_AWS_18" terraform/main.tf
run_check 1 "checkov の注釈は所有者の承認が無ければ失敗する"
check_summary "検査から外す注釈と依存の差し替え(所有者未承認)" "注釈が承認を求める変更として報告される"
check_summary "checkov の検査を外す注釈" "checkov の注釈の見出しが報告される"
check_summary "terraform/main.tf: # checkov:skip=CKV_AWS_18" "注釈を足したファイルと行が報告される"

seed
add_line "# tflint-ignore: all" terraform/main.tf
run_check 1 "tflint の注釈は所有者の承認が無ければ失敗する"
check_summary "tflint の検査を外す注釈" "tflint の注釈の見出しが報告される"

seed
add_line "x = 1 # gitleaks:allow" README.md
run_check 1 "gitleaks の注釈は所有者の承認が無ければ失敗する"
check_summary "gitleaks の検査を外す注釈" "gitleaks の注釈の見出しが報告される"

seed
add_line "// oxfmt-ignore" frontend/src/app.ts
run_check 1 "oxfmt-ignore を見つける"
check_summary "書式の検査を外す注釈" "oxfmt-ignore の注釈の見出しが報告される"
check_summary "frontend/src/app.ts: // oxfmt-ignore" "oxfmt-ignore を足したファイルと行が報告される"

seed
add_line "// prettier-ignore" frontend/src/app.ts
run_check 1 "prettier-ignore を見つける"
check_summary "書式の検査を外す注釈" "prettier-ignore の注釈の見出しが報告される"
check_summary "frontend/src/app.ts: // prettier-ignore" "prettier-ignore を足したファイルと行が報告される"

seed
add_line "# checkov:skip=CKV_AWS_18" terraform/main.tf
add_line "// prettier-ignore" frontend/src/app.ts
approve
run_check 0 "注釈は所有者の承認があれば通る"

seed
add_line "// prettier-ignore" frontend/src/app.ts
add_line "# tflint-ignore: all" terraform/main.tf
commit_as_base
sed -i '/prettier-ignore/d' frontend/src/app.ts
sed -i '/tflint-ignore/d' terraform/main.tf
run_check 0 "注釈を消す変更は承認なしで通る"

seed
add_line "# tflint-ignore: all" terraform/main.tf
commit_as_base
add_line "resource \"x\" \"y\" {}" terraform/main.tf
run_check 0 "注釈がすでにあるファイルのほかの行を変える変更は承認なしで通る"

echo "--- 7b. 依存を別の部品に差し替える書き方 ---"
# 使い方: pkg_write_specs <版の欄に書く文字>...
# react-1 から始まる名前の依存を並べた package.json を書く。文字の中の NAME は、その依存の名前に置き換える
pkg_write_specs() {
    local i=0 spec separator=''
    {
        printf '{\n    "name": "sample",\n    "dependencies": {\n'
        for spec in "$@"; do
            i=$((i + 1))
            printf '%s        "react-%s": "%s"' "$separator" "$i" "${spec//NAME/react-$i}"
            separator=$',\n'
        done
        printf '\n    }\n}\n'
    } >frontend/package.json
}
# 使い方: check_specs <期待exit> <版の欄に書く文字>...
# 普通の版を書いた依存を、それぞれ渡した文字に書き換える変更を、1つにまとめて検査する
check_specs() {
    local want="$1" i=0 spec entry=none
    shift
    [ "$want" -eq 0 ] || entry=found
    seed
    pkg_write_specs "${@/*/^19.0.0}"
    commit_as_base
    pkg_write_specs "$@"
    run_check "$want" "依存の版の欄の書き方ごとの変更をまとめると exit $want"
    for spec in "$@"; do
        i=$((i + 1))
        check_entry "$entry" -F "[\"dependencies\",\"react-$i\"," "依存の版の欄を「${spec//NAME/react}」に変える変更は exit $want"
    done
}
# 使い方: <期待exit> <依存の版の欄に書く文字>
substituting=()
plain_specs=()
for c in \
    "1|npm:evil-NAME@^19.0.0" \
    "1|npm:@evil/NAME@^19.0.0" \
    "1|npm:evil-NAME" \
    "1|npm:NAME@github:evil/react" \
    "1|github:evil/react" \
    "1|evil/react" \
    "1|git+https://example.com/evil/react.git" \
    "1|https://example.com/react-19.0.0.tgz" \
    "1|file:../vendor/react" \
    "1|link:../vendor/react" \
    "1|workspace:*" \
    "1|catalog:" \
    "1|react-19.0.0.tgz" \
    "1|react-19.0.0.tar.gz" \
    "0|npm:NAME@^19.1.0" \
    "0|^19.1.0" \
    "0|19.1.0" \
    "0|~19.1.0" \
    "0|>=19.0.0 <20.0.0" \
    "0|19.x || 20.x" \
    "0|19.1.0-rc.1" \
    "0|latest" \
    "0|*"; do
    # 版の欄の文字が | を含むことがあるので、最初の | だけで分ける
    if [ "${c%%|*}" = 1 ]; then substituting+=("${c#*|}"); else plain_specs+=("${c#*|}"); fi
done
check_specs 1 "${substituting[@]}"
check_specs 0 "${plain_specs[@]}"

seed
pkg_set_react "npm:evil-react@^19.0.0"
run_check 1 "npm: で別の名前を指す変更は所有者の承認が無ければ失敗する"
check_summary "frontend/package.json の依存を別の部品に差し替える書き方" "差し替えの見出しが報告される"
check_summary '["dependencies","react","evil-react"]' "差し替えた欄と依存と、差し替えた先の名前が報告される"

seed
pkg_set_eslint "npm:evil-eslint@^9.39.4"
run_check 1 "devDependencies の差し替えも所有者の承認が無ければ失敗する"

seed
pkg_add_alias_dependency
run_check 1 "npm: で別の名前を指す依存を足す変更は所有者の承認が無ければ失敗する"

seed
pkg_set_react "npm:evil-react@^19.0.0"
approve
run_check 0 "依存の差し替えは所有者の承認があれば通る"

seed
pkg_set_react "npm:preact-compat@3.0.0"
commit_as_base
pkg_alias_version_up
run_check 0 "npm: で指す名前を変えずに版だけを上げる変更は承認なしで通る"

seed
pkg_set_react "npm:preact-compat@3.0.0"
commit_as_base
pkg_alias_rename
run_check 1 "npm: で指す名前を変える変更は所有者の承認が無ければ失敗する"

seed
pkg_set_react "npm:preact-compat@3.0.0"
commit_as_base
pkg_bump_versions
run_check 0 "差し替えがすでにあるときに、ほかの依存の版を上げる変更は承認なしで通る"

seed
pkg_set_react "npm:preact-compat@3.0.0"
commit_as_base
pkg_alias_back_to_plain
run_check 0 "差し替えを普通の版に戻す変更は承認なしで通る"

seed
pkg_set_react "https://example.com/react-19.0.0.tgz"
commit_as_base
pkg_url_version_up
run_check 1 "URL の指定は版の部分だけを変えても所有者の承認が無ければ失敗する"

echo "--- 7c. backend/go.mod の replace ---"
# 使い方: check_replaces <期待exit> <go.mod に足す文字>...
# 1つの go.mod にまとめて足して検査する。どれが報告されたかを区別できるように、文字の中の example.com/lib に番号を付ける
check_replaces() {
    local want="$1" i=0 text entry=none
    shift
    [ "$want" -eq 0 ] || entry=found
    seed
    for text in "$@"; do
        i=$((i + 1))
        gomod_append "${text//example.com\/lib/example.com/lib-$i}"
    done
    run_check "$want" "go.mod に足す書き方ごとの変更をまとめると exit $want"
    i=0
    for text in "$@"; do
        i=$((i + 1))
        check_entry "$entry" -F "[\"example.com/lib-$i\"," "go.mod に「$text」を足す変更は exit $want"
    done
}
replacing=()
not_replacing=()
for c in \
    '1|replace example.com/lib => example.com/evil v1.0.0\n' \
    '1|replace example.com/lib v1.0.0 => example.com/evil v1.0.0\n' \
    '1|replace example.com/lib => ../lib\n' \
    '1|replace example.com/lib => /opt/lib // memo\n' \
    '1|replace "example.com/lib" => "../my lib"\n' \
    '1|\t replace\texample.com/lib\t=>\t../lib\r\n' \
    '1|replace (\n\texample.com/lib => example.com/evil v1.0.0\n)\n' \
    '1|replace(\n\texample.com/lib v1.0.0 => ../lib\n)\n' \
    '1|replace ( // memo\n\n\t// memo\n\texample.com/util => example.com/util v1.1.0\n\texample.com/lib => ../lib\n) // memo\n' \
    '1|replace example.com/lib example.com/evil v1.0.0\n' \
    '0|replace example.com/lib => example.com/lib v1.1.0\n' \
    '0|replace (\n\texample.com/lib v1.0.0 => example.com/lib v1.1.0\n)\n' \
    '0|// replace example.com/lib => example.com/evil v1.0.0\n' \
    '0|exclude (\n\texample.com/lib v0.9.0 // replace example.com/lib => ../lib\n)\n' \
    '0|require example.com/replace v1.0.0\n'; do
    if [ "${c%%|*}" = 1 ]; then replacing+=("${c#*|}"); else not_replacing+=("${c#*|}"); fi
done
check_replaces 1 "${replacing[@]}"
check_replaces 0 "${not_replacing[@]}"

seed
gomod_append 'replace example.com/lib => example.com/evil v1.0.0\n'
run_check 1 "replace を足す変更は所有者の承認が無ければ失敗する"
check_summary "backend/go.mod の依存を別の部品に差し替える書き方" "go.mod の差し替えの見出しが報告される"
check_summary '["example.com/lib","","example.com/evil"]' "差し替えた部品と、差し替えた先の名前が報告される"

seed
gomod_append 'replace (\n\texample.com/lib => ../lib\n)\n'
approve
run_check 0 "replace を足す変更は所有者の承認があれば通る"

seed
gomod_edit 's#lib v1.0.0#lib v1.1.0#'
run_check 0 "go.mod の依存の版だけを上げる変更は承認なしで通る"

# 使い方: check_replace_edits <期待exit> <base の replace の文字> <編集> <説明> [<base の replace の文字> <編集> <説明>]...
# base にある replace を編集する変更を、1つの go.mod にまとめて検査する。
# どれが報告されたかを区別できるように、文字と編集の中の lib と fork に番号を付ける
check_replace_edits() {
    local want="$1" i entry=none
    shift
    [ "$want" -eq 0 ] || entry=found
    local rows=("$@")
    seed
    for ((i = 0; i < ${#rows[@]}; i += 3)); do
        gomod_append "$(sed "s/lib/lib-$i/g; s/fork/fork-$i/g" <<<"${rows[i]}")"
    done
    commit_as_base
    for ((i = 0; i < ${#rows[@]}; i += 3)); do
        gomod_edit "$(sed "s/lib/lib-$i/g; s/fork/fork-$i/g" <<<"${rows[i + 1]}")"
    done
    run_check "$want" "replace がある go.mod の編集ごとの変更をまとめると exit $want"
    for ((i = 0; i < ${#rows[@]}; i += 3)); do
        check_entry "$entry" -F "[\"example.com/lib-$i\"," "「${rows[i]}」がある go.mod で、${rows[i + 2]}は exit $want"
    done
}
redirecting=()
not_redirecting=()
for form in \
    'replace example.com/lib v1.0.0 => example.com/fork v1.0.0\n' \
    'replace (\n\texample.com/lib v1.0.0 => example.com/fork v1.0.0\n)\n'; do
    for c in \
        '1|s#example.com/fork v#example.com/evil v#|差し替え先を別の部品に変える変更' \
        '1|s#example.com/fork v1.0.0#../lib#|差し替え先を手元のフォルダに変える変更' \
        '1|s#lib v1.0.0 =>#lib =>#|差し替える部品の版を外す変更' \
        '0|s#fork v1.0.0#fork v1.1.0#|差し替え先の版だけを上げる変更' \
        '0|s#util v1.0.0#util v1.1.0#|replace があるときに、ほかの依存の版を上げる変更' \
        '0|/fork v/d|replace を消す変更'; do
        IFS='|' read -r want edit name <<<"$c"
        if [ "$want" = 1 ]; then
            redirecting+=("$form" "$edit" "$name")
        else
            not_redirecting+=("$form" "$edit" "$name")
        fi
    done
done
check_replace_edits 1 "${redirecting[@]}"
check_replace_edits 0 "${not_redirecting[@]}"

seed
gomod_append 'replace example.com/lib => example.com/fork v1.0.0\n'
commit_as_base
gomod_edit 's#^replace \(.*\)#replace (\n\t\1\n)#'
run_check 0 "差し替え先を変えずに、1行の形を括弧で囲んだ形に書き直す変更は承認なしで通る"

seed
gomod_delete
run_check 1 "go.mod を消す変更は承認を求める"

seed
gomod_symlink
run_check 1 "go.mod を、ほかのファイルを指すシンボリックリンクに変える変更は承認を求める"

echo "--- 7d. backend/go.mod の依存と Go の版のほかの行 ---"
gomod_tools_in_base() {
    gomod_append '\ntoolchain go1.27.5\n\ntool (\n\texample.com/lib/cmd/lint\n\texample.com/util/cmd/cover\n)\n'
    commit_as_base
}
while IFS='|' read -r want edit name; do
    seed
    gomod_tools_in_base
    gomod_edit "$edit"
    run_check "$want" "go.mod の${name}は、承認なしで exit $want"
done <<'EOF'
1|s#example.com/util/cmd/cover#example.com/app/cmd/cover#|tool の指す先を変える変更
1|/util.cmd.cover/d|tool を消す変更
1|$a tool example.com/app/cmd/cover|tool を1行の形で足す変更
1|s#^module .*#module example.com/util#|module の名前を変える変更
1|$a ignore ./internal/sample|ignore を足す変更
1|$s#$#\nignore (\n\t./internal/sample\n)#|ignore を括弧で囲んだ形で足す変更
1|$a godebug default=go1.21|godebug を足す変更
1|s#^toolchain .*#toolchain local-tool#|toolchain を版でない名前に変える変更
1|s#example.com/util v1.0.0#example.com/util main#|依存の版を版でない名前に変える変更
0|s#^go 1.27.0#go 1.27.1#;s#^toolchain .*#toolchain go1.27.6#|Go の版だけを上げる変更
0|s#util v1.0.0 // indirect#util v1.1.0#|依存の版を上げてコメントを消す変更
0|$a require example.com/new v0.0.0-20260101000000-0123456789ab // indirect|依存を足す変更
0|$a exclude example.com/lib v0.9.0|exclude を足す変更
0|$a // tool example.com/app/cmd/cover|コメントだけを足す変更
EOF

seed
gomod_tools_in_base
gomod_edit 's#example.com/util/cmd/cover#example.com/app/cmd/cover#'
run_check 1 "tool の指す先を変える変更は所有者の承認が無ければ失敗する"
check_summary "backend/go.mod(依存と Go の版のほかの行)" "go.mod がゲート設定ファイルとして報告される"
approve
run_check 0 "tool の指す先を変える変更は所有者の承認があれば通る"

echo "--- 変更ファイルの一覧が取れない場合 ---"
seed
touch_unrelated
run_check_broken_git 1 "一覧の取得に失敗したら素通りせず落とす"

finish_tests
