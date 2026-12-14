#!/usr/bin/env bash
# =====================================================================
# vuln-review-app-tree.pl の自動テスト
#
# 一時のリポジトリにコミットを作り、スクリプトが書いた木の中身を、期待する一覧と比べる。
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。空ならすべてを流す。
#
# 分け方の見本は vuln-review-app-tree-files.tsv にある。1行に「app か other<TAB>パス」を書く。
# 見本の一覧は作ったときのまま固定してあり、main にファイルが増えても書き足さない。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(dirname "$TESTS_DIR")/vuln-review-app-tree.pl"
SAMPLE="$TESTS_DIR/vuln-review-app-tree-files.tsv"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$TESTS_DIR/lib-test.sh"
# shellcheck disable=SC2034  # lib-test.sh の want が読む
CASE_HOOK=show_case

# パスの並び順を、どの環境でも同じにする
export LC_ALL=C
# 呼び出し元の git のフックの中で流しても、一時のリポジトリだけを使う
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

mkdir "$WORK/repo" && cd "$WORK/repo" || exit 1
git init -q -b main . || exit 1
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false

# --- 共通の処理 ------------------------------------------------------------------

BLOB=$(echo 'same content' | git hash-object -w --stdin) || exit 1

# 標準入力の「<モード> <パス>」の並びを、すべて同じ中身のファイルとして持つコミットを作り、ID を出す
commit_list() {
    local index="$WORK/list.index" tree
    rm -f "$index"
    sed "s/^\([0-9]*\) /\1 ${BLOB}	/" | GIT_INDEX_FILE="$index" git update-index --index-info || return 1
    tree=$(GIT_INDEX_FILE="$index" git write-tree) || return 1
    git commit-tree "$tree" -m list
}

# 引数のパスを、通常のファイルとして持つコミットを作る
commit_paths() { printf '100644 %s\n' "$@" | commit_list; }

# コミットから作った木のファイルを「<モード> <パス>」の形で出す。スクリプトが失敗したら、その終了コードを出す
app_files() {
    local tree rc
    tree=$(perl "$SCRIPT" "$1" 2>"$WORK/err")
    rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "終了コード ${rc}: $(cat "$WORK/err")"
        return 0
    fi
    git -c core.quotePath=false ls-tree -r "$tree" | sed 's/^\([0-9]*\) [a-z]* [0-9a-f]*	/\1 /'
}

# 使い方: expect_in <名前> <パス>...   すべてのパスが木に入ることを確かめる
expect_in() {
    local name="$1"
    shift
    expect_eq "$name" "$(app_files "$(commit_paths "$@")")" "$(printf '100644 %s\n' "$@" | sort -k2)"
}

# 使い方: expect_out <名前> <パス>...   どのパスも木に入らないことを確かめる。
# スクリプトが何も入れないだけで通らないように、木に入るファイルを1つ混ぜる
expect_out() {
    local name="$1"
    shift
    expect_eq "$name" "$(app_files "$(commit_paths backend/main.go "$@")")" "100644 backend/main.go"
}

# --- 分け方 ----------------------------------------------------------------------

if want code_in_tree; then
    expect_in "backend と frontend のコード、terraform の .js、本番の Dockerfile が木に入る" \
        backend/internal/auth/login.go \
        backend/db/migrations/V1__create_tables.sql \
        backend/api/openapi.yaml \
        backend/go.mod \
        docker/backend/Dockerfile.prod \
        docker/backend/Dockerfile.prod.dockerignore \
        frontend/index.html \
        frontend/package.json \
        frontend/pnpm-workspace.yaml \
        frontend/src/features/auth/api/login.ts \
        frontend/src/pages/Login.tsx \
        terraform/modules/cloudfront/spa-rewrite.js
    expect_in "組み立てとコードの生成で読む設定のファイルが木に入る" \
        backend/.dockerignore \
        backend/Makefile \
        backend/api/oapi-codegen.yaml \
        backend/sqlc.yaml \
        frontend/.env.development \
        frontend/.env.production \
        frontend/orval.config.ts \
        frontend/tsconfig.app.json \
        frontend/tsconfig.json \
        frontend/vite.config.ts
    expect_in "CLAUDE.md と README.md のほかの .md が木に入る" \
        backend/internal/resume/templates/guide.md \
        frontend/src/assets/terms.md \
        terraform/modules/cloudfront/note.md
    commit=$(printf '%s\n' '120000 backend/link.go' '120000 backend/link_test.go' \
        '100755 backend/run.sh' '100755 doc/run.sh' | commit_list)
    expect_eq "シンボリックリンクと実行できるファイルを、種類を変えずに場所の決まりで分ける" \
        "$(app_files "$commit")" "$(printf '%s\n' '120000 backend/link.go' '100755 backend/run.sh')"
fi

if want exceptions_not_in_tree; then
    label="分け方の一覧の項目ごとに、例外のファイルが木に入らない"
    expect_out "${label}: backend のテスト" backend/internal/auth/login_test.go
    expect_out "${label}: backend の testdata" \
        backend/testdata/fixtures/users/basic.sql backend/internal/auth/testdata/mail/app.json
    expect_out "${label}: backend の文書" backend/CLAUDE.md backend/internal/auth/README.md
    expect_out "${label}: backend の品質チェックの設定" \
        backend/.gitignore backend/.golangci.yml backend/.gremlins.yaml backend/.testcoverage.yml
    expect_out "${label}: backend の部品の版を固定するファイル" backend/go.sum
    expect_out "${label}: frontend のテスト" \
        frontend/src/utils/date.test.ts frontend/src/pages/Login.test.tsx
    expect_out "${label}: frontend のテストと見本のフォルダ" \
        frontend/e2e/smoke.spec.ts \
        frontend/lint-samples/src/utils/consoleUsage.ts \
        frontend/src/routes/__tests__/routeStubs.tsx \
        frontend/src/test/testUtils.tsx
    expect_out "${label}: frontend のテストの設定" \
        frontend/playwright.config.ts frontend/stryker.config.json frontend/vitest-setup.ts
    expect_out "${label}: frontend の品質チェックの設定" \
        frontend/.gitignore frontend/.oxfmtrc.json frontend/.oxlintrc.json \
        frontend/.prettierignore frontend/knip.json
    expect_out "${label}: frontend の文書" frontend/CLAUDE.md frontend/src/features/README.md
    expect_out "${label}: frontend の部品の版を固定するファイル" frontend/pnpm-lock.yaml
    expect_out "${label}: terraform の設定" \
        terraform/main.tf terraform/modules/waf/rules.tf.json \
        terraform/environments/prod/terraform.tfvars terraform/extra.tfvars.json \
        terraform/tests/waf.tftest.hcl
    expect_out "${label}: terraform の品質チェックの設定と版を固定するファイル" \
        terraform/.checkov.baseline terraform/.checkov.yaml terraform/.gitignore \
        terraform/.terraform.lock.hcl terraform/.tflint.hcl
    expect_out "${label}: terraform の文書" terraform/CLAUDE.md terraform/modules/waf/README.md
    expect_out "${label}: 本番の Dockerfile のほかの docker のファイル" \
        docker/README.md docker/backend/Dockerfile docker/db/Dockerfile docker/frontend/Dockerfile.prod
    expect_out "${label}: そのほかの場所" \
        .github/scripts/run.sh CLAUDE.md compose.yaml doc/backend/main.go scripts/app.ts
fi

if want unknown_in_tree; then
    expect_in "知らない拡張子のファイルは、backend と frontend と terraform の下なら木に入る" \
        backend/internal/auth/rules.rego \
        frontend/src/worker.wasm \
        terraform/modules/lambda/handler.py
    expect_out "知らない拡張子のファイルは、ほかの場所なら木に入らない" docker/backend/rules.rego tools/rules.rego
    # 名前の一部だけが例外と同じファイルを、例外として落とさない
    expect_in "例外と似た名前のファイルは、木に入る" \
        backend/internal/auth/.gitignore \
        backend/internal/auth/login_test.go.tmpl \
        backend/testdata.go \
        frontend/src/e2e/flow.ts \
        frontend/src/features/auth/knip.json \
        terraform/modules/waf/main.tf.js
fi

if want sample_list; then
    commit=$(sed 's/^[a-z]*	/100644 /' "$SAMPLE" | commit_list)
    app_files "$commit" | sed 's/^100644 //' | sort >"$WORK/actual"
    sed -n 's/^app	//p' "$SAMPLE" | sort >"$WORK/expected"
    if [ -s "$WORK/expected" ] && diff "$WORK/expected" "$WORK/actual" >"$WORK/diff"; then
        ok "保存した一覧を分けた結果が見本と同じになる"
    else
        ng "保存した一覧を分けた結果が見本と同じになる: $(head -20 "$WORK/diff")"
    fi
fi

# --- 呼び出し元への影響と失敗 -----------------------------------------------------

if want worktree_untouched; then
    mkdir -p backend
    echo committed >backend/main.go
    git add backend/main.go
    git commit -q -m base
    echo staged >backend/staged.go
    git add backend/staged.go
    echo changed >backend/main.go
    echo untracked >backend/untracked.go
    before="$(cksum <.git/index) $(find . -path ./.git -prune -o -type f -exec cksum {} + | sort)"
    files=$(app_files HEAD)
    after="$(cksum <.git/index) $(find . -path ./.git -prune -o -type f -exec cksum {} + | sort)"
    expect_eq "コミットしたファイルだけを木に入れる" "$files" "100644 backend/main.go"
    expect_eq "作業フォルダとインデックスが、動かす前と変わらない" "$after" "$before"
fi

if want failure_exit_2; then
    out=$(perl "$SCRIPT" 0000000000000000000000000000000000000001 2>"$WORK/err")
    expect_eq "読めないコミットでは終了コード2で終わる" "$?" 2
    expect_eq "読めないコミットでは標準出力に何も出さない" "$out" ""
    if [ -s "$WORK/err" ]; then ok "読めない理由を標準エラーに出す"; else ng "読めない理由を標準エラーに出す"; fi
    perl "$SCRIPT" >/dev/null 2>&1
    expect_eq "コミットを渡さないと終了コード2で終わる" "$?" 2
fi

finish_tests
