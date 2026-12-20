#!/usr/bin/env bash
# =====================================================================
# frontend-mutation-diff.sh(frontend の PR ごとの変異テストの検査のスクリプト)の自動テスト
#
# 一時の git のリポジトリを作り、サブコマンドの出力を確かめる。
# 除外の一覧の確かめでは、frontend/stryker.config.json の mutate を読む。
#
# コンテナで流すコマンド(作業フォルダの最上位で打つ):
#   docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq coreutils git >/dev/null 2>&1 && mkdir -p /t/frontend && cp -r /w/.github /t/ && cp /w/frontend/stryker.config.json /t/frontend/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-frontend-mutation-diff.sh'
# apk add の git は、テストが一時の git のリポジトリを作るために入れる。
# stryker.config.json を /t/frontend/ に写すのは、テストが mutate を読むためである。
# 場合を1つだけ流すときは、docker run のあとに -e KP_TEST_CASE='<場合の名前>' を足す。
# =====================================================================
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(cd "$TESTS_DIR/.." && pwd)/frontend-mutation-diff.sh"
STRYKER_CONFIG="$(cd "$TESTS_DIR/../../.." && pwd)/frontend/stryker.config.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

# --- 一時の git のリポジトリ ---------------------------------------------------
REPO=""
REPO_COUNT=0
g() { git -C "$REPO" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false "$@"; }

# 新しいリポジトリを $REPO に作る
new_repo() {
    REPO_COUNT=$((REPO_COUNT + 1))
    REPO="$WORK/repo-$REPO_COUNT"
    mkdir -p "$REPO"
    git -c init.defaultBranch=main init -q "$REPO"
}

# 使い方: put <frontend からの相対パス> <中身>
put() {
    mkdir -p "$(dirname "$REPO/frontend/$1")"
    printf '%s' "$2" >"$REPO/frontend/$1"
}

# 使い方: numbered <行の数> [<接頭辞>]。1行に1つの式を書いた中身を出す
numbered() {
    local i
    for ((i = 1; i <= $1; i++)); do
        printf 'export const %s%d = %d;\n' "${2:-v}" "$i" "$i"
    done
}

commit_all() {
    g add -A
    g commit -q -m "$1"
}

# 使い方: run_lines <base> <head>。$RC と $OUT と $ERR に結果を入れる
run_lines() {
    OUT="$WORK/out-$REPO_COUNT/changed-lines.json"
    rm -rf "$WORK/out-$REPO_COUNT"
    (cd "$REPO" && bash "$SCRIPT" lines "$1" "$2" "$OUT") >"$WORK/stdout" 2>"$WORK/stderr"
    RC=$?
    ERR=$(cat "$WORK/stderr")
}

# 出力の JSON を、キーを並べた1行の形で返す。読めなければ「読めない」を返す
out_json() { jq -cS . "$OUT" 2>/dev/null || echo "読めない"; }

# --- lines ---------------------------------------------------------------------

if want "lines: 足した行を集める"; then
    new_repo
    put src/a.ts "$(numbered 5)
"
    commit_all base
    put src/a.ts "$(numbered 2)
export const added1 = 1;
export const added2 = 2;
$(numbered 5 | sed -n '3,5p')
export const added3 = 3;
"
    put src/new.tsx "$(numbered 3 n)
"
    # 空白を含むパスでは、git は +++ の行の末尾にタブを付ける
    put 'src/with space.ts' "$(numbered 2 s)
"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "足した行の範囲" "$(out_json)" '{"src/a.ts":[[3,4],[8,8]],"src/new.tsx":[[1,3]],"src/with space.ts":[[1,2]]}'
fi

if want "lines: 書き換えた行を集める"; then
    new_repo
    put src/a.ts "$(numbered 10)
"
    commit_all base
    put src/a.ts "$(numbered 10 | sed -e '4s/= 4/= 40/' -e '5s/= 5/= 50/' -e '9s/= 9/= 90/')
"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "書き換えた行の範囲" "$(out_json)" '{"src/a.ts":[[4,5],[9,9]]}'
fi

if want "lines: 消しただけの行を集めない"; then
    new_repo
    put src/a.ts "$(numbered 10)
"
    put src/gone.ts "$(numbered 3)
"
    commit_all base
    put src/a.ts "$(numbered 10 | sed -e '3,4d')
"
    rm "$REPO/frontend/src/gone.ts"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "消しただけの行は入らない" "$(out_json)" '{}'
fi

if want "lines: 名前だけを変えたファイルの行を集めない"; then
    new_repo
    put src/a.ts "$(numbered 10)
"
    put src/c.ts "$(numbered 10 c)
"
    commit_all base
    mkdir -p "$REPO/frontend/src/moved"
    g mv frontend/src/a.ts frontend/src/moved/a.ts
    commit_all "名前だけを変える"
    g mv frontend/src/c.ts frontend/src/c2.ts
    put src/c2.ts "$(numbered 10 c | sed -e '5s/= 5/= 50/')
"
    commit_all "名前を変えて中身も変える"
    run_lines HEAD~2 HEAD~1
    expect_eq "名前だけを変えたときの終了コードが0" "$RC" 0
    expect_eq "名前だけを変えたファイルの行は入らない" "$(out_json)" '{}'
    run_lines HEAD~1 HEAD
    expect_eq "名前と中身を変えたときの終了コードが0" "$RC" 0
    expect_eq "名前と中身を変えたファイルは中身を変えた行だけが入る" "$(out_json)" '{"src/c2.ts":[[5,5]]}'
fi

if want "lines: テストのファイルと生成したファイルと src の外のファイルを除く"; then
    new_repo
    put src/keep.ts "$(numbered 1)
"
    commit_all base
    put src/x.test.ts "$(numbered 2)
"
    put src/x.test.tsx "$(numbered 2)
"
    put src/__tests__/y.ts "$(numbered 2)
"
    put src/deep/__tests__/z.tsx "$(numbered 2)
"
    put src/test/setup.ts "$(numbered 2)
"
    put src/lib/api/generated/api.ts "$(numbered 2)
"
    put vite.config.ts "$(numbered 2)
"
    put src/style.css "a { color: red; }
"
    mkdir -p "$REPO/other/src"
    numbered 2 >"$REPO/other/src/a.ts"
    put src/ok.ts "$(numbered 2)
"
    put src/lib/api/client.ts "$(numbered 3)
"
    put src/deep/view.tsx "$(numbered 1)
"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "測る対象のファイルだけが入る" "$(out_json)" '{"src/deep/view.tsx":[[1,1]],"src/lib/api/client.ts":[[1,3]],"src/ok.ts":[[1,2]]}'
fi

if want "lines: 除外の一覧が stryker.config.json の mutate と同じ"; then
    if [ ! -f "$STRYKER_CONFIG" ]; then
        ng "stryker.config.json が無い($STRYKER_CONFIG)"
    else
        script_globs=$(
            # shellcheck source=.github/scripts/frontend-mutation-diff.sh
            . "$SCRIPT" && printf '%s\n' "${FMD_MUTATE_GLOBS[@]}"
        )
        config_globs=$(jq -r '.mutate[]' "$STRYKER_CONFIG")
        expect_eq "スクリプトの一覧と mutate の文字列" "$script_globs" "$config_globs"
        regex_count=$(
            # shellcheck source=.github/scripts/frontend-mutation-diff.sh
            . "$SCRIPT" && echo "${#FMD_MUTATE_REGEXES[@]}"
        )
        expect_eq "正規表現の数が mutate の文字列の数と同じ" "$regex_count" "$(jq '.mutate | length' "$STRYKER_CONFIG")"
    fi
fi

if want "lines: 変えた行が無ければ空の JSON を書く"; then
    new_repo
    put src/a.ts "$(numbered 3)
"
    commit_all base
    put src/a.test.ts "$(numbered 3)
"
    put src/style.css "a { color: red; }
"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "空の JSON" "$(cat "$OUT" 2>/dev/null | jq -c . 2>/dev/null)" '{}'
fi

if want "lines: 隣り合う範囲と重なる範囲をまとめる"; then
    # 本物の git は、同じファイルの hunk を重ねて出さない。範囲をまとめる処理を確かめるため、
    # 決めた diff を出す偽の git を使う
    new_repo
    mkdir -p "$WORK/fakegit"
    cat >"$WORK/fakegit/diff.txt" <<'DIFF'
diff --git a/frontend/src/m.ts b/frontend/src/m.ts
index 1111111..2222222 100644
--- a/frontend/src/m.ts
+++ b/frontend/src/m.ts
@@ -30 +30 @@ export const z = 1;
-old
+new
@@ -1,0 +3,3 @@
+a
+b
+c
@@ -5 +6,2 @@
-x
+y
+z
@@ -9,0 +7,2 @@
+p
+q
@@ -20,0 +12 @@
+r
DIFF
    cat >"$WORK/fakegit/git" <<'FAKE'
#!/usr/bin/env bash
cat "$(dirname "$0")/diff.txt"
FAKE
    chmod +x "$WORK/fakegit/git"
    OUT="$WORK/out-merge/changed-lines.json"
    (cd "$REPO" && PATH="$WORK/fakegit:$PATH" bash "$SCRIPT" lines base head "$OUT") >"$WORK/stdout" 2>"$WORK/stderr"
    RC=$?
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "範囲を昇順に並べてまとめる" "$(out_json)" '{"src/m.ts":[[3,8],[12,12],[30,30]]}'
fi

if want "lines: 引用符で囲まれたパスで失敗する"; then
    new_repo
    put src/a.ts "$(numbered 1)
"
    commit_all base
    put 'src/q"x.ts' "$(numbered 2)
"
    commit_all head
    run_lines HEAD^1 HEAD
    expect_eq "終了コードが1" "$RC" 1
    if grep -q '引用符' <<<"$ERR"; then
        ok "引用符で囲まれたパスの理由を書く"
    else
        ng "引用符で囲まれたパスの理由を書く(標準エラー: [$ERR])"
    fi
fi

# --- config --------------------------------------------------------------------

# 使い方: run_config <元の設定> <変えた行の JSON> <Ignorer のパス>。$RC と $OUT に結果を入れる
run_config() {
    OUT="$WORK/config-out/stryker.config.json"
    rm -rf "$WORK/config-out"
    bash "$SCRIPT" config "$1" "$2" "$3" "$OUT" >"$WORK/stdout" 2>"$WORK/stderr"
    RC=$?
}

if want "config: 4つの値だけを差し替える"; then
    mkdir -p "$WORK/cfg/plugin"
    printf '%s\n' '{"src/b.ts":[[1,2]],"src/a/x.tsx":[[3,3]]}' >"$WORK/cfg/changed-lines.json"
    printf '%s\n' 'export const strykerPlugins = [];' >"$WORK/cfg/plugin/ignorer.mjs"
    # Ignorer のパスを相対で渡し、設定には絶対パスで入ることを確かめる
    RC=$(cd "$WORK/cfg" && run_config "$STRYKER_CONFIG" "$WORK/cfg/changed-lines.json" plugin/ignorer.mjs && echo "$RC")
    OUT="$WORK/config-out/stryker.config.json"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "mutate は変えたファイルと元の除外" "$(jq -c .mutate "$OUT" 2>/dev/null)" \
        "$(jq -c '["src/a/x.tsx","src/b.ts"] + [.mutate[] | select(startswith("!"))]' "$STRYKER_CONFIG")"
    expect_eq "plugins は元の一覧と Ignorer の絶対パス" "$(jq -c .plugins "$OUT" 2>/dev/null)" \
        "$(jq -c --arg p "$WORK/cfg/plugin/ignorer.mjs" '.plugins + [$p]' "$STRYKER_CONFIG")"
    expect_eq "ignorers" "$(jq -c .ignorers "$OUT" 2>/dev/null)" '["kp-changed-lines"]'
    expect_eq "reporters" "$(jq -c .reporters "$OUT" 2>/dev/null)" '["clear-text","json"]'
fi

if want "config: ほかの値を元のまま写し、incremental を書かない"; then
    mkdir -p "$WORK/cfg2"
    printf '%s\n' '{"src/b.ts":[[1,2]]}' >"$WORK/cfg2/changed-lines.json"
    printf '%s\n' 'export const strykerPlugins = [];' >"$WORK/cfg2/ignorer.mjs"
    jq '. + {incremental: true, incrementalFile: "reports/stryker-incremental.json"}' "$STRYKER_CONFIG" >"$WORK/cfg2/base.json"
    run_config "$WORK/cfg2/base.json" "$WORK/cfg2/changed-lines.json" "$WORK/cfg2/ignorer.mjs"
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "差し替えない値が元のまま" \
        "$(jq -cS 'del(.mutate, .plugins, .ignorers, .reporters)' "$OUT" 2>/dev/null)" \
        "$(jq -cS 'del(.mutate, .plugins, .ignorers, .reporters, .incremental)' "$WORK/cfg2/base.json")"
    expect_eq "incremental を書かない" "$(jq 'has("incremental")' "$OUT" 2>/dev/null)" false
    for key in testRunner coverageAnalysis ignoreStatic tsconfigFile thresholds tempDirName cleanTempDir; do
        expect_eq "$key を写す" "$(jq -c --arg k "$key" '.[$k]' "$OUT" 2>/dev/null)" "$(jq -c --arg k "$key" '.[$k]' "$STRYKER_CONFIG")"
    done
fi

# --- 入口 -----------------------------------------------------------------------

if want "引数の誤りで終了コード2を返す"; then
    bash "$SCRIPT" >/dev/null 2>&1
    expect_eq "サブコマンドが無い" "$?" 2
    bash "$SCRIPT" unknown >/dev/null 2>&1
    expect_eq "知らないサブコマンド" "$?" 2
    bash "$SCRIPT" lines HEAD^1 HEAD >/dev/null 2>&1
    expect_eq "lines の引数が足りない" "$?" 2
    bash "$SCRIPT" lines a b c d >/dev/null 2>&1
    expect_eq "lines の引数が多い" "$?" 2
    bash "$SCRIPT" config a b c >/dev/null 2>&1
    expect_eq "config の引数が足りない" "$?" 2
fi

finish_tests
