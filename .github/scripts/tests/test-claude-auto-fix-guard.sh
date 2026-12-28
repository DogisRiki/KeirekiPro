#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix-guard.sh の自動テスト
#
# 一時のフォルダに Git のリポジトリを作り、base のコミットと、変更を足した head のコミットの
# 差でガードを呼ぶ。終了コードと、標準エラーに出た行と、標準出力が空であることを確かめる。
#
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す(例: KP_TEST_CASE=plain)。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/claude-auto-fix-guard.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

GO_DIR="backend/internal/sample"

# base のコミットを作り、BASE に SHA を入れる。今のフォルダはリポジトリの最上位になる
seed() {
    rm -rf "$WORK/repo"
    mkdir -p "$WORK/repo"
    cd "$WORK/repo" || exit 1
    git init -q .
    git config core.quotepath true

    mkdir -p "$GO_DIR" \
        "frontend/src/some dir" .github/workflows doc
    echo "version: \"2\"" >backend/.golangci.yml
    echo "export const x = 1;" >frontend/src/app.ts
    echo "export const y = 1;" >"frontend/src/some dir/日本語.ts"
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
        echo 'func TestAdd(t *testing.T) {'
        echo '    // 足し算を確かめる'
        echo '    got := Add(1, 2)'
        echo '    require.NotZero(t, got)'
        echo '    assert.Equal(t, 3, got)'
        echo '    if got != 3 {'
        echo '        t.Errorf("got %d", got)'
        echo '        t.Fatalf("got %d", got)'
        echo '    }'
        echo '}'
    } >"$GO_DIR/sample_test.go"
    echo '{"suppressions": []}' >.github/container-scan-suppressions.json
    echo "name: dummy" >.github/workflows/dummy.yaml
    echo "node_modules/" >.gitignore
    echo "readme" >README.md

    git add -A
    git commit -qm base
    BASE=$(git rev-parse HEAD)
}

# 今のフォルダの変更をすべてコミットし、HEAD_SHA に SHA を入れる
commit_head() {
    git add -A
    git commit -qm head --allow-empty
    HEAD_SHA=$(git rev-parse HEAD)
}

# 使い方: run_guard <種類>(- なら CAF_KIND を渡さない)
# RC に終了コード、OUT に標準出力、ERR に標準エラー、SUMMARY に GITHUB_STEP_SUMMARY の中身を入れる
run_guard() {
    : >"$WORK/summary"
    if [ "$1" = "-" ]; then
        OUT=$(env -u CAF_KIND GITHUB_STEP_SUMMARY="$WORK/summary" \
            bash "$SCRIPT" "$BASE" "$HEAD_SHA" 2>"$WORK/err")
    else
        OUT=$(CAF_KIND="$1" GITHUB_STEP_SUMMARY="$WORK/summary" \
            bash "$SCRIPT" "$BASE" "$HEAD_SHA" 2>"$WORK/err")
    fi
    RC=$?
    ERR=$(cat "$WORK/err")
    SUMMARY=$(cat "$WORK/summary")
}

# 使い方: expect_reject <説明> [標準エラーに含まれるはずの文字列...]
# 直前の run_guard の結果が、0以外で終わり、標準出力が空で、文字列をすべて標準エラーに含むことを確かめる
expect_reject() {
    local desc="$1" want
    shift
    if [ "$RC" -eq 0 ]; then
        ng "$desc(0で終わった。標準エラー: '$ERR')"
        return
    fi
    if [ -n "$OUT" ]; then
        ng "$desc(標準出力が空でない: '$OUT')"
        return
    fi
    for want in "$@"; do
        if ! grep -qF -- "$want" <<<"$ERR"; then
            ng "$desc(標準エラーに '$want' が無い: '$ERR')"
            return
        fi
    done
    ok "$desc"
}

# 使い方: expect_pass <説明>
expect_pass() {
    if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then
        ok "$1"
    else
        ng "$1(終了コード $RC、標準出力 '$OUT'、標準エラー '$ERR')"
    fi
}

if want gate_github; then
    seed
    echo "name: changed" >.github/workflows/dummy.yaml
    commit_head
    run_guard npm
    expect_reject ".github/ のファイルの変更で0以外になる" ".github/workflows/dummy.yaml"
fi

if want gate_claude; then
    seed
    mkdir -p .claude/skills/other
    echo "手順" >.claude/skills/other/SKILL.md
    commit_head
    run_guard npm
    expect_reject ".claude/ のファイルの変更で0以外になる" ".claude/skills/other/SKILL.md"
fi

if want gate_github_scripts; then
    for f in .github/scripts/new.sh .github/actions/x/action.yml .github/workflows/new.yaml .github/dependabot.yml; do
        seed
        mkdir -p "$(dirname "$f")"
        echo "x: 1" >"$f"
        commit_head
        run_guard dependabot
        expect_reject "$f を足す変更で0以外になる" "$f"
    done
fi

if want gate_backend_config; then
    seed
    echo "linters: {}" >>backend/.golangci.yml
    commit_head
    run_guard go-module
    expect_reject "backend の品質チェックの設定のファイルの変更で0以外になる" "backend/.golangci.yml"
fi

if want codeql_annotation; then
    seed
    echo "export const z = 1; // codeql[js/xss] 誤検知" >>frontend/src/app.ts
    commit_head
    run_guard npm
    expect_reject "足した codeql[ の行で0以外になる" "frontend/src/app.ts" "codeql[js/xss]"
fi

if want other_annotations; then
    for token in 'lgtm[js/xss]' 'istanbul ignore next' 'v8 ignore next' 'c8 ignore next' \
        'nosemgrep'; do
        seed
        echo "export const z = 1; // $token" >>frontend/src/app.ts
        commit_head
        run_guard npm
        expect_reject "足した '$token' の行で0以外になる" "frontend/src/app.ts" "$token"
    done
fi

# check-escape-hatches.sh が見ない frontend の外のファイルで試し、このスクリプトの検索だけで見つかることを確かめる
if want coverage_annotation_spacing; then
    for token in 'v8  ignore next' $'v8\tignore next' 'node:coverage ignore next'; do
        seed
        echo "export const z = 1; // $token" >doc/sample.mjs
        commit_head
        run_guard npm
        expect_reject "frontend の外のファイルに足した '$token' で0以外になる" "doc/sample.mjs" "$token"
    done
fi

if want annotation_unusual_path; then
    seed
    echo "export const z = 1; // nosemgrep" >>"frontend/src/some dir/日本語.ts"
    commit_head
    run_guard npm
    expect_reject "空白と日本語を含むパスのファイルに足した注釈で0以外になる" "nosemgrep"
fi

if want annotation_hidden_by_attributes; then
    seed
    echo "*.ts -diff" >.gitattributes
    echo "export const z = 1; // codeql[js/xss]" >>frontend/src/app.ts
    commit_head
    run_guard npm
    expect_reject ".gitattributes で差分を隠しても足した codeql[ の行で0以外になる" "codeql[js/xss]"
fi

# 注釈の言葉を消す変更は、検査を弱めない
if want annotation_removed_ok; then
    seed
    echo "export const z = 1; // nosemgrep" >>frontend/src/app.ts
    git add -A
    git commit -qm with-annotation
    BASE=$(git rev-parse HEAD)
    echo "export const x = 1;" >frontend/src/app.ts
    commit_head
    run_guard npm
    expect_pass "注釈の行を消す変更では0になる"
fi

if want container_suppressions; then
    seed
    echo '{"suppressions": [{"id": "CVE-2026-0001"}]}' >.github/container-scan-suppressions.json
    commit_head
    run_guard container
    expect_reject ".github/container-scan-suppressions.json の変更で0以外になる" \
        "コンテナの脆弱性の抑制の変更" ".github/container-scan-suppressions.json"
fi

if want ignore_files; then
    seed
    echo "dist/" >>.gitignore
    commit_head
    run_guard npm
    expect_reject "名前が ignore で終わるファイルの変更で0以外になる(.gitignore を変える)" \
        "名前が ignore で終わるファイルの変更" ".gitignore"

    seed
    echo "*.log" >backend/.dockerignore
    commit_head
    run_guard go-module
    expect_reject "名前が ignore で終わるファイルの変更で0以外になる(backend/.dockerignore を足す)" \
        "名前が ignore で終わるファイルの変更" "backend/.dockerignore"

    seed
    git rm -q .gitignore
    commit_head
    run_guard npm
    expect_reject "名前が ignore で終わるファイルの変更で0以外になる(.gitignore を消す)" \
        "名前が ignore で終わるファイルの変更" ".gitignore"
fi

if want command_config_files; then
    for f in backend/GNUmakefile backend/makefile go.work backend/go.work backend/go.work.sum \
        backend/vendor/modules.txt backend/vendor/example.com/tool/main.go; do
        seed
        mkdir -p "$(dirname "$f")"
        echo "x" >"$f"
        commit_head
        run_guard go-module
        expect_reject "$f を足すと0以外になる" "make か go が読む設定のファイルの変更" "$f"
    done
    seed
    mkdir -p backend/internal/x && echo x >backend/internal/x/modules.txt
    ln -s internal/x backend/vendor
    commit_head
    run_guard go-module
    expect_reject "backend/vendor をシンボリックリンクとして足すと0以外になる" "make か go が読む設定のファイルの変更" "backend/vendor"
    seed
    echo "go.work の説明" >doc/go.work.md
    echo 'package sample' >"$GO_DIR/vendor.go"
    commit_head
    run_guard go-module
    expect_pass "名前が似ているだけのファイルを足す変更では0になる"
fi

seed_go_mod() {
    seed
    cat >backend/go.mod <<'EOF'
module example.com/app

go 1.27.0

toolchain go1.27.5

tool (
	example.com/lint/cmd/lint
	example.com/vuln/cmd/govulncheck
)

require example.com/one v1.0.0

require (
	example.com/lint v1.2.0
	example.com/vuln v1.1.0 // indirect
)
EOF
    git add -A
    git commit -qm go-mod
    BASE=$(git rev-parse HEAD)
}

if want go_mod_versions_ok; then
    seed_go_mod
    sed -i -e 's/^go 1.27.0$/go 1.27.1/' -e 's/^toolchain .*/toolchain go1.27.6/' -e 's/one v1.0.0/one v1.0.1/' \
        -e 's/lint v1.2.0/lint v1.3.0 \/\/ indirect/' backend/go.mod
    printf '\nrequire (\n\texample.com/new v0.0.0-20260101000000-0123456789ab // indirect\n)\n' >>backend/go.mod
    commit_head
    run_guard go-module
    expect_pass "backend/go.mod の依存と Go のバージョンだけを変える変更では0になる"
fi

if want go_mod_settings; then
    while IFS= read -r edit; do
        seed_go_mod
        case "$edit" in
        s/* | /*) sed -i "$edit" backend/go.mod ;;
        *) printf '%b' "$edit" >>backend/go.mod ;;
        esac
        if git diff --quiet; then ng "backend/go.mod が変わっていない: $edit"; continue; fi
        commit_head
        run_guard go-module
        expect_reject "backend/go.mod の依存と Go のバージョンのほかの行を変えると0以外になる($edit)" \
            "backend/go.mod の、依存と Go のバージョンのほかの行の変更"
    done <<'EOF'
s/example.com.vuln.cmd.govulncheck/example.com\/app\/internal\/govulncheck/
/govulncheck/d
tool example.com/app/internal/other\n
tool v1other\n
tool "example.com/app/internal/other"\n
tool(\nexample.com/app/internal/other\n)\n
tool (\n\texample.com/app/internal/other // indirect\n)\n
replace example.com/vuln => ./internal/vuln\n
godebug default=go1.21\n
EOF
    seed_go_mod
    rm backend/go.mod
    commit_head
    run_guard go-module
    expect_reject "backend/go.mod を消すと0以外になる" "backend/go.mod の、依存と Go のバージョンのほかの行の変更"
fi

if want ignore_in_middle_ok; then
    seed
    echo "export const ignored = 1;" >frontend/src/ignoreList.ts
    commit_head
    run_guard npm
    expect_pass "名前の途中に ignore があるファイルの変更では0になる"
fi

if want go_assert_removed; then
    for token in 'require.NotZero' 'assert.Equal' 't.Errorf' 't.Fatalf'; do
        seed
        grep -vF "$token" "$GO_DIR/sample_test.go" >"$WORK/tmp.go"
        cp "$WORK/tmp.go" "$GO_DIR/sample_test.go"
        commit_head
        run_guard go-module
        expect_reject "_test.go の '$token' の行の削除で0以外になる" \
            "Go のテストのアサーションの削除" "$GO_DIR/sample_test.go" "$token"
    done
fi

# ファイルの名前を変える変更でも、元のファイルで消した行を見落とさない。
# git diff は既定で名前の変更を見分け、新しい名前だけを一覧に出すので、ガードはそれを止めて読む
if want go_assert_removed_by_rename; then
    seed
    git mv "$GO_DIR/sample_test.go" "$GO_DIR/renamed_test.go"
    grep -vF 'require.NotZero' "$GO_DIR/renamed_test.go" >"$WORK/tmp.go"
    cp "$WORK/tmp.go" "$GO_DIR/renamed_test.go"
    commit_head
    run_guard go-module
    expect_reject "名前を変えた _test.go で require. の行を消すと0以外になる" \
        "Go のテストのアサーションの削除" "$GO_DIR/sample_test.go" "require.NotZero"

    seed
    git mv "$GO_DIR/sample_test.go" "$GO_DIR/sample_test.go.txt"
    commit_head
    run_guard go-module
    expect_reject "_test.go の名前を _test.go でない名前に変えると0以外になる" \
        "Go のテストのアサーションの削除" "$GO_DIR/sample_test.go"

    seed
    git mv .gitignore doc/gitignore.txt
    commit_head
    run_guard npm
    expect_reject "名前が ignore で終わるファイルの名前を変えると0以外になる" \
        "名前が ignore で終わるファイルの変更" ".gitignore"
fi

# _test.go でも、アサーションを足す変更と、アサーションでない行を消す変更は、検査を弱めない
if want go_assert_ok; then
    seed
    sed -i 's#^}$#    require.Equal(t, 3, Add(1, 2))\n}#' "$GO_DIR/sample_test.go"
    commit_head
    run_guard go-module
    expect_pass "_test.go にアサーションの行を足す変更では0になる"

    seed
    grep -vF '// 足し算を確かめる' "$GO_DIR/sample_test.go" >"$WORK/tmp.go"
    cp "$WORK/tmp.go" "$GO_DIR/sample_test.go"
    commit_head
    run_guard go-module
    expect_pass "_test.go のアサーションでない行を消す変更では0になる"
fi

# _test.go でないファイルの require. の行の削除は、テストのアサーションの削除ではない
if want go_non_test_ok; then
    seed
    echo '// require.X の説明' >>"$GO_DIR/sample.go"
    git add -A
    git commit -qm with-comment
    BASE=$(git rev-parse HEAD)
    grep -vF 'require.X' "$GO_DIR/sample.go" >"$WORK/tmp.go"
    cp "$WORK/tmp.go" "$GO_DIR/sample.go"
    commit_head
    run_guard go-module
    expect_pass "_test.go でないファイルの require. の行の削除では0になる"
fi

if want escape_hatch_detected; then
    seed
    sed -i 's#^    got := Add(1, 2)$#    t.Skip("あとで")\n    got := Add(1, 2)#' "$GO_DIR/sample_test.go"
    commit_head
    run_guard go-module
    expect_reject "check-escape-hatches.sh が見つける t.Skip の追加で0以外になる" "t.Skip"
fi

if want plain; then
    seed
    echo "export const x = 2;" >frontend/src/app.ts
    sed -i 's#return a + b#return b + a#' "$GO_DIR/sample.go"
    echo "readme 2" >README.md
    commit_head
    run_guard npm
    expect_pass "ふつうのコードの変更で0になる"
    if [ -z "$ERR" ]; then
        ok "ふつうのコードの変更では標準エラーに何も出さない"
    else
        ng "ふつうのコードの変更では標準エラーに何も出さない(標準エラー: '$ERR')"
    fi
fi

# 種類が codeql のときは、見つけた行もファイルの名前も出さず、件数だけを出す
if want codeql_count_only; then
    seed
    echo "export const z = 1; // codeql[js/sql-injection] HIDDEN-LINE-MARK" >>frontend/src/app.ts
    echo "name: changed" >.github/workflows/dummy.yaml
    commit_head
    run_guard codeql
    expect_reject "種類が codeql のとき見つけた行を出さずに件数だけを出す(0以外で終わる)" "2 件"
    leaked=""
    for secret in HIDDEN-LINE-MARK "codeql[" frontend/src/app.ts dummy.yaml; do
        if grep -qF -- "$secret" <<<"$ERR"$'\n'"$SUMMARY"; then
            leaked="$leaked $secret"
        fi
    done
    if [ -z "$leaked" ]; then
        ok "種類が codeql のとき見つけた行を出さずに件数だけを出す(行もパスも標準エラーと GITHUB_STEP_SUMMARY に出ない)"
    else
        ng "種類が codeql のとき見つけた行を出さずに件数だけを出す(出てしまったもの:$leaked)"
    fi
fi

# 種類が codeql でないときも、check-escape-hatches.sh に GITHUB_STEP_SUMMARY を書かせない
if want summary_untouched; then
    seed
    echo "name: changed" >.github/workflows/dummy.yaml
    commit_head
    run_guard npm
    if [ "$RC" -ne 0 ] && [ -z "$SUMMARY" ]; then
        ok "見つけた行を GITHUB_STEP_SUMMARY に書かない"
    else
        ng "見つけた行を GITHUB_STEP_SUMMARY に書かない(終了コード $RC、SUMMARY '$SUMMARY')"
    fi
fi

if want bad_usage; then
    seed
    echo "export const x = 2;" >frontend/src/app.ts
    commit_head
    run_guard -
    expect_reject "CAF_KIND が無ければ調べずに失敗する" "CAF_KIND"
    run_guard unknown
    expect_reject "知らない種類では調べずに失敗する" "unknown"

    OUT=$(CAF_KIND=npm bash "$SCRIPT" "$BASE" 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
    expect_reject "引数が足りなければ失敗する"

    OUT=$(CAF_KIND=npm bash "$SCRIPT" "$BASE" 0123456789abcdef0123456789abcdef01234567 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
    expect_reject "コミットを読めなければ失敗する"
fi

if [ "$RAN" -eq 0 ]; then
    echo "NG: KP_TEST_CASE='$CASE' に当たる場合がありません"
    exit 1
fi
finish_tests
