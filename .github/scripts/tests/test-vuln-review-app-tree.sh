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

# --- 部品の版を書いた箇所 ---------------------------------------------------------
# $FILES に置いたファイルの全体をコミットし、アプリのコードの木の ID を比べる

FILES="$WORK/files"

# 版を書いた4つのファイルを、元の中身に戻す
reset_files() {
    rm -rf "$FILES"
    mkdir -p "$FILES/backend" "$FILES/frontend" "$FILES/docker/backend"
    cat >"$FILES/backend/go.mod" <<'EOF'
module example.invalid/backend

go 1.27.0

toolchain go1.27.5

tool github.com/sqlc-dev/sqlc/cmd/sqlc

require (
	github.com/google/uuid v1.6.0
	golang.org/x/crypto v0.61.0
)

require (
	dario.cat/mergo v1.0.2 // indirect
	github.com/Azure/go-ansiterm v0.0.0-20261006220739-8c912ac31dd4 // indirect
)

require github.com/jackc/pgx/v5 v5.13.0

exclude golang.org/x/net v0.60.0

replace golang.org/x/text => golang.org/x/text v0.45.0
EOF
    cat >"$FILES/frontend/package.json" <<'EOF'
{
    "name": "app",
    "version": "0.0.0",
    "packageManager": "pnpm@11.29.0",
    "scripts": {
        "build": "tsc -b && vite build"
    },
    "dependencies": {
        "react": "^19.3.1",
        "react-router": "8.5.4"
    },
    "devDependencies": {
        "typescript": "~7.0.2"
    }
}
EOF
    cat >"$FILES/frontend/pnpm-workspace.yaml" <<'EOF'
packages:
  - .

# 公開直後の版を入れない
minimumReleaseAge: 4320
minimumReleaseAgeExclude:
  - 'qs@6.15.2'

overrides:
  # 脆弱性を直した版にそろえる
  qs@6: "^6.15.2"
  minimatch@<11.0.1: 11.0.1

allowBuilds:
  esbuild: false
EOF
    cat >"$FILES/docker/backend/Dockerfile.prod" <<'EOF'
FROM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c AS builder
RUN go build -o /out/app ./cmd/app

FROM --platform=linux/arm64 chromedp/headless-shell:157.0.8103.27@sha256:7bee201478b2f6266aae01243740ee85c16281e32f42d3aed9fdf04f4eace7a1
COPY --from=builder /out/app /app/app
EOF
}

# $FILES の全体をコミットし、アプリのコードの木の ID を出す
files_tree() {
    local index="$WORK/files.index" path tree commit
    rm -f "$index"
    (cd "$FILES" && find . -type f) | sed 's#^\./##' | while read -r path; do
        printf '100644 %s\t%s\n' "$(git hash-object -w --stdin <"$FILES/$path")" "$path"
    done | GIT_INDEX_FILE="$index" git update-index --index-info || return 1
    tree=$(GIT_INDEX_FILE="$index" git write-tree) || return 1
    commit=$(git commit-tree "$tree" -m files) || return 1
    perl "$SCRIPT" "$commit"
}

# 使い方: edit <パス> <perl の式>   ファイルの全体を $_ に入れて書き換える。変わらなければ失敗にする
edit() {
    cp "$FILES/$1" "$WORK/before"
    perl -0777 -i -pe "$2" "$FILES/$1"
    if cmp -s "$WORK/before" "$FILES/$1"; then ng "テストの準備: $1 が変わらない: $2"; fi
}

# $BASE_TREE と、今の $FILES の木を比べる。引数は確かめの名前。
# どちらも空のときに同じと判定しないように、木の ID の形も確かめる
expect_same() {
    if [[ "$BASE_TREE" =~ ^[0-9a-f]{40,}$ ]]; then
        expect_eq "$1" "$(files_tree)" "$BASE_TREE"
    else
        ng "$1(比べる木の ID: [$BASE_TREE])"
    fi
}
expect_changed() {
    local tree
    tree=$(files_tree)
    if [[ "$tree" =~ ^[0-9a-f]{40,}$ ]] && [ "$tree" != "$BASE_TREE" ]; then
        ok "$1"
    else
        ng "$1(木の ID: [$tree])"
    fi
}

# 使い方: changed_by <名前> <パス> <perl の式>   元の中身から1か所を変えると、木の ID が変わることを確かめる
changed_by() {
    reset_files
    edit "$2" "$3"
    expect_changed "$1"
}

if want version_only; then
    label="4つのファイルの版だけを変えても木の ID が変わらない"
    reset_files
    BASE_TREE=$(files_tree)
    expect_eq "版を消しても、4つのファイルは木に残る" \
        "$(git ls-tree -r --name-only "$BASE_TREE" | tr '\n' ' ')" \
        "backend/go.mod docker/backend/Dockerfile.prod frontend/package.json frontend/pnpm-workspace.yaml "

    edit backend/go.mod 's/^go 1\.27\.0$/go 1.28/m; s/go1\.27\.5/go1.28.0/; s/uuid v1\.6\.0/uuid v1.7.0-rc.1/;
        s/pgx\/v5 v5\.13\.0/pgx\/v5 v5.14.0/; s/mergo v1\.0\.2/mergo v1.0.3/;
        s/(?=\tgithub\.com\/Azure)/\tcel.dev\/expr v0.25.2 \/\/ indirect\n/'
    expect_same "${label}: backend/go.mod"
    edit backend/go.mod 's/^toolchain .*\n\n//m; s/^go 1\.28\n\K/\n/m'
    expect_same "${label}: backend/go.mod の toolchain の行を消す"
    reset_files
    edit frontend/package.json 's/\^19\.3\.1/^20.0.0/; s/8\.5\.4/~8.6.0/; s/~7\.0\.2/7.1.0/;
        s/pnpm\@11\.29\.0/pnpm\@11.30.0+sha512.0a1b/'
    expect_same "${label}: frontend/package.json"
    reset_files
    edit frontend/pnpm-workspace.yaml 's/"\^6\.15\.2"/"~6.16.0"/; s/: 11\.0\.1/: ^11.0.2/;
        s/(?=  - .qs\@6\.15\.2)/  - "\@scope\/name\@1.2.3 || 1.2.4"\n/'
    expect_same "${label}: frontend/pnpm-workspace.yaml"
    edit frontend/pnpm-workspace.yaml 's/^minimumReleaseAgeExclude:\n(?:  - .*\n)+//m'
    expect_same "${label}: frontend/pnpm-workspace.yaml の minimumReleaseAgeExclude の要素をすべて消す"
    reset_files
    edit docker/backend/Dockerfile.prod 's/1\.27\.5-trixie\@sha256:0927/1.28.0-trixie\@sha256:1111/;
        s/157\.0\.8103\.27\@sha256:7bee/158.0.1\@sha256:2222/'
    expect_same "${label}: docker/backend/Dockerfile.prod"
fi

if want swaps_change_tree; then
    label="別の部品への差し替えと、部品の追加と、replace の追加で、木の ID が変わる"
    reset_files
    BASE_TREE=$(files_tree)
    changed_by "${label}: go.mod の差し替え" backend/go.mod 's#google/uuid#gofrs/uuid#'
    changed_by "${label}: go.mod の部品の追加" backend/go.mod \
        's#(?=\tgolang\.org/x/crypto)#\texample.invalid/pkg v1.0.0\n#'
    changed_by "${label}: go.mod の replace の追加" backend/go.mod \
        's#\z#replace github.com/google/uuid => example.invalid/uuid v1.6.0\n#'
    # // indirect の注釈は require の行にだけ意味があるので、replace の行に付いていても落とさない
    changed_by "${label}: go.mod の注釈の付いた replace の追加" backend/go.mod \
        's#\z#replace (\n\tgithub.com/google/uuid => example.invalid/uuid v1.6.0 // indirect\n)\n#'
    changed_by "${label}: go.mod の tool の追加" backend/go.mod 's#^tool .*\K#\ntool example.invalid/cmd#m'
    changed_by "${label}: go.mod の exclude の版" backend/go.mod 's/v0\.60\.0/v0.61.0/'
    changed_by "${label}: package.json の差し替え" frontend/package.json 's/"react-router"/"other-router"/'
    changed_by "${label}: package.json の部品の追加" frontend/package.json \
        's/(?="typescript")/"other": "1.0.0",\n        /'
    changed_by "${label}: package.json の npm: の値" frontend/package.json 's/"8\.5\.4"/"npm:other\@8.5.4"/'
    changed_by "${label}: package.json の github: の値" frontend/package.json 's/"8\.5\.4"/"github:other\/router"/'
    changed_by "${label}: package.json の packageManager の道具" frontend/package.json 's/"pnpm\@/"yarn\@/'
    changed_by "${label}: package.json のほかの欄" frontend/package.json 's/vite build"/vite build --debug"/'
    changed_by "${label}: package.json の依存の欄でない版" frontend/package.json 's/"0\.0\.0"/"0.0.1"/'
    changed_by "${label}: pnpm-workspace.yaml の overrides の追加" frontend/pnpm-workspace.yaml \
        's/(?=  qs\@6:)/  react: 19.3.1\n/'
    changed_by "${label}: pnpm-workspace.yaml の npm: の値" frontend/pnpm-workspace.yaml \
        's/"\^6\.15\.2"/"npm:other\@6.15.2"/'
    changed_by "${label}: pnpm-workspace.yaml の名前だけの除外" frontend/pnpm-workspace.yaml 's/(?=  - .qs\@)/  - other\n/'
    changed_by "${label}: pnpm-workspace.yaml のほかの行" frontend/pnpm-workspace.yaml 's/4320/0/'
    changed_by "${label}: Dockerfile.prod のイメージ" docker/backend/Dockerfile.prod 's/golang:/other\/golang:/'
    changed_by "${label}: Dockerfile.prod のほかの行" docker/backend/Dockerfile.prod 's/go build/go build -race/'
fi

if want broken_package_json; then
    reset_files
    edit frontend/package.json 's/\}\s*\z//'
    BASE_TREE=$(files_tree)
    expect_eq "読めない package.json は中身をそのまま木に入れる" \
        "$(git cat-file blob "$BASE_TREE:frontend/package.json")" "$(cat "$FILES/frontend/package.json")"
fi

if want dependabot_bump; then
    reset_files
    echo 'github.com/google/uuid v1.6.0 h1:aaaa=' >"$FILES/backend/go.sum"
    echo 'react@19.3.1:' >"$FILES/frontend/pnpm-lock.yaml"
    mkdir -p "$FILES/docker/db"
    echo 'FROM postgres:17.11-alpine' >"$FILES/docker/db/Dockerfile"
    BASE_TREE=$(files_tree)
    # 直に使う部品、間接の部品、go の行、toolchain の行、版を固定するファイル、イメージを、まとめて上げる
    edit backend/go.mod 's/uuid v1\.6\.0/uuid v1.7.0/; s/mergo v1\.0\.2/mergo v1.1.0/;
        s/^go 1\.27\.0/go 1.27.1/m; s/go1\.27\.5/go1.27.6/; s/^\tgithub\.com\/Azure.*\n//m'
    edit backend/go.sum 's/.*/github.com\/google\/uuid v1.7.0 h1:bbbb=/'
    edit frontend/package.json 's/\^19\.3\.1/^19.4.0/; s/~7\.0\.2/~7.0.3/'
    edit frontend/pnpm-lock.yaml 's/19\.3\.1/19.4.0/'
    edit docker/backend/Dockerfile.prod 's/1\.27\.5-trixie\@sha256:0927/1.27.6-trixie\@sha256:3333/'
    edit docker/db/Dockerfile 's/17\.11/17.12/'
    expect_same "Dependabot の版上げと同じ変更で木の ID が変わらない"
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
