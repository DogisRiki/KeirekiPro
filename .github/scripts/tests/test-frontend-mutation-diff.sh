#!/usr/bin/env bash
# =====================================================================
# frontend-mutation-diff.sh(frontend の PR ごとの変異テストの検査のスクリプト)の自動テスト
#
# 一時の git のリポジトリを作り、サブコマンドの出力を確かめる。
# 除外の一覧の確かめでは、frontend/stryker.config.json の mutate を読む。
# lib-frontend-mutation-diff.sh を読み込み、一覧を書く関数と結果を確かめる関数も確かめる。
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
LIB="$(cd "$TESTS_DIR/.." && pwd)/lib-frontend-mutation-diff.sh"
STRYKER_CONFIG="$(cd "$TESTS_DIR/../../.." && pwd)/frontend/stryker.config.json"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case
# shellcheck source=.github/scripts/lib-frontend-mutation-diff.sh
. "$LIB"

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

# --- 一覧を書く関数と、結果を確かめる関数(lib-frontend-mutation-diff.sh) ---------

SHA40=0123456789abcdef0123456789abcdef01234567

# 使い方: survivors_result <出力> <survivors の JSON の配列>。survivors だけを決めた result.json を書く
survivors_result() {
    jq -n --arg sha "$SHA40" --argjson s "$2" '{
        schema_version: 1, pr: 1234, head_sha: $sha, measured_sha: $sha, status: "measured",
        counts: {measured: ($s | length), detected: 0, survived: ($s | length), excluded: 0, ignored: 0},
        survivors_omitted: 0, survivors: $s
    }' >"$1"
}

# 使い方: valid_result <出力>。データの形に合う result.json を書く
valid_result() {
    jq -n --arg sha "$SHA40" '{
        schema_version: 1, pr: 1234, head_sha: $sha, measured_sha: $sha, status: "measured",
        counts: {measured: 5, detected: 3, survived: 2, excluded: 1, ignored: 40},
        survivors_omitted: 0,
        survivors: [
            {file: "src/features/x/y.ts", line: 10, end_line: 12, mutator: "ConditionalExpression",
             status: "Survived", original: "a > b", replacement: "true"},
            {file: "src/lib/[id]/(group)/@a+b-c_d.v2.tsx", line: 3, end_line: 3, mutator: "StringLiteral",
             status: "NoCoverage", original: "\"x\"", replacement: "\"\""}
        ]
    }' >"$1"
}

# 使い方: validate_with <jq の式>。正しい result.json を式で書き換えて fmd_validate_result に渡し、
# 「rc=<終了コード>」の1行と、標準エラーを出す
validate_with() {
    local err rc
    valid_result "$WORK/v-base.json"
    jq "$1" "$WORK/v-base.json" >"$WORK/v.json"
    err=$(fmd_validate_result "$WORK/v.json" 1234 "$SHA40" 2>&1 >/dev/null)
    rc=$?
    printf 'rc=%s\n%s' "$rc" "$err"
}

# 使い方: expect_rejected <名前> <jq の式> <理由の一部>。書き換えた result.json が、その理由で落ちることを確かめる
expect_rejected() {
    local got
    got=$(validate_with "$2")
    if [[ $got == rc=1* && $got == *"$3"* ]]; then ok "$1"; else ng "$1(理由: [$3] 実際: [$got])"; fi
}

if want "markdown: 変異ごとに見出しとコードを書く"; then
    valid_result "$WORK/md1.json"
    expected=$(cat <<'EOF'
### 1. frontend/src/features/x/y.ts:10

- 書き換えの種類: ConditionalExpression
- 生き残り方: テストがすべて通った

書き換える前のコード:

```
a > b
```

書き換えたあとのコード:

```
true
```

### 2. frontend/src/lib/[id]/(group)/@a+b-c_d.v2.tsx:3

- 書き換えの種類: StringLiteral
- 生き残り方: この行を通るテストが無い

書き換える前のコード:

```
"x"
```

書き換えたあとのコード:

```
""
```
EOF
)
    expect_eq "2件の一覧" "$(fmd_survivor_markdown "$WORK/md1.json")" "$expected"
    survivors_result "$WORK/md1-empty.json" '[]'
    expect_eq "生き残った変異が無ければ何も書かない" "$(fmd_survivor_markdown "$WORK/md1-empty.json")" ""
fi

if want "markdown: バッククォートを含むコードのフェンスを長くする"; then
    survivors_result "$WORK/md2.json" '[{"file":"src/a.ts","line":1,"end_line":2,"mutator":"StringLiteral","status":"Survived","original":"md(\u0060x\u0060)\n\u0060\u0060\u0060ts\ny\n\u0060\u0060\u0060","replacement":"\u0060\u0060\u0060\u0060"}]'
    out=$(fmd_survivor_markdown "$WORK/md2.json")
    # バッククォートで囲んだ部分を一重引用符の中に書くと shellcheck が式と読むので、8進数で作る
    bt=$(printf '\140')
    expected_before=$(printf '%s\n' '````' "md(${bt}x${bt})" '```ts' 'y' '```' '````')
    expected_after=$(printf '%s\n' '`````' '````' '`````')
    before=$(awk '/^書き換える前のコード:$/{f=1;next} /^書き換えたあとのコード:$/{f=0} f && NF' <<<"$out")
    after=$(awk '/^書き換えたあとのコード:$/{f=1;next} f && NF' <<<"$out")
    expect_eq "3つ続くバッククォートを含むコードは4つのフェンス" "$before" "$expected_before"
    expect_eq "4つ続くバッククォートのコードは5つのフェンス" "$after" "$expected_after"
    survivors_result "$WORK/md2b.json" '[{"file":"src/a.ts","line":1,"end_line":1,"mutator":"StringLiteral","status":"Survived","original":"\u0060a\u0060","replacement":"\u0060\u0060"}]'
    expect_eq "1つか2つ続くバッククォートのコードは3つのフェンス" \
        "$(fmd_survivor_markdown "$WORK/md2b.json" | grep -c '^```$')" 4
fi

if want "markdown: 生き残り方を書き分ける"; then
    survivors_result "$WORK/md3.json" '[
        {"file":"src/a.ts","line":1,"end_line":1,"mutator":"BooleanLiteral","status":"NoCoverage","original":"true","replacement":"false"},
        {"file":"src/a.ts","line":2,"end_line":2,"mutator":"BooleanLiteral","status":"Survived","original":"true","replacement":"false"}]'
    expect_eq "生き残り方の行" "$(fmd_survivor_markdown "$WORK/md3.json" | grep '^- 生き残り方: ')" \
        "$(printf '%s\n' '- 生き残り方: この行を通るテストが無い' '- 生き残り方: テストがすべて通った')"
fi

if want "markdown: 20行で切ったコードを、省いた行の1行も含めてフェンスの中に書く"; then
    code=$(seq -f 'line%g' 1 20; echo '(以下 5 行を省いた)')
    survivors_result "$WORK/md4.json" "$(jq -n --arg c "$code" '[{file:"src/a.ts",line:1,end_line:25,mutator:"BlockStatement",status:"Survived",original:$c,replacement:"{}"}]')"
    before=$(awk '/^書き換える前のコード:$/{f=1;next} /^書き換えたあとのコード:$/{f=0} f && NF' <<<"$(fmd_survivor_markdown "$WORK/md4.json")")
    expect_eq "省いた行がフェンスの中にある" "$before" "$(printf '%s\n' '```' "$code" '```')"
fi

if want "validate: データの形に合う result.json を通す"; then
    expect_eq "測った結果" "$(validate_with '.')" "rc=0"
    expect_eq "測る行が無い結果" \
        "$(validate_with '.status = "no-lines" | .counts = {measured: 0, detected: 0, survived: 0, excluded: 0, ignored: 0} | .survivors = []')" "rc=0"
    expect_eq "失敗した結果" \
        "$(validate_with '.status = "failed" | .failure_reason = "x" | .counts = {measured: 0, detected: 0, survived: 0, excluded: 0, ignored: 0} | .survivors = []')" "rc=0"
    expect_eq "5000件の一覧と書かなかった1件" \
        "$(validate_with '.survivors = [limit(5000; .survivors[0] | repeat(.))] | .survivors_omitted = 1 | .counts.survived = 5001 | .counts.measured = 5004')" "rc=0"
    expect_eq "4000文字の日本語のコード" \
        "$(validate_with '.survivors[0].original = ([range(4000)] | map("あ") | join("")) | .survivors[0].replacement = ([range(4000)] | map("い") | join(""))')" "rc=0"
fi

if want "validate: schema_version の決まりに外れた result.json を落とす"; then
    expect_rejected "schema_version が2" '.schema_version = 2' "schema_version が1でない"
    expect_rejected "schema_version が無い" 'del(.schema_version)' "schema_version が1でない"
    expect_rejected "オブジェクトでない" '[.]' "オブジェクトでない"
    # 書き込みが途中で止まった result.json と、値を2つ続けた result.json を通さない
    valid_result "$WORK/v-one.json"
    : >"$WORK/v-empty.json"
    printf ' \n\t\n' >"$WORK/v-space.json"
    cat "$WORK/v-one.json" "$WORK/v-one.json" >"$WORK/v-two.json"
    for kind in empty space two; do
        if fmd_validate_result "$WORK/v-$kind.json" 1234 "$SHA40" 2>"$WORK/v-$kind.err"; then
            ng "1つの値でない result.json($kind)(通した)"
        elif grep -q 'result.json が1つの JSON の値でない' "$WORK/v-$kind.err"; then
            ok "1つの値でない result.json($kind)"
        else
            ng "1つの値でない result.json($kind)(理由: [$(cat "$WORK/v-$kind.err")])"
        fi
    done
    printf '%s\n' '{"schema_version":' >"$WORK/v-broken.json"
    if fmd_validate_result "$WORK/v-broken.json" 1234 "$SHA40" 2>"$WORK/v-broken.err"; then
        ng "JSON として読めない(通した)"
    elif grep -q 'result.json を読めません' "$WORK/v-broken.err"; then
        ok "JSON として読めない"
    else
        ng "JSON として読めない(理由: [$(cat "$WORK/v-broken.err")])"
    fi
fi

if want "validate: pr と head_sha の決まりに外れた result.json を落とす"; then
    expect_rejected "pr が違う" '.pr = 1235' "pr が 1234 でない"
    expect_rejected "pr が文字列" '.pr = "1234"' "pr が 1234 でない"
    expect_rejected "head_sha が違う" '.head_sha = "fedcba9876543210fedcba9876543210fedcba98"' "head_sha が $SHA40 でない"
    expect_rejected "head_sha が無い" 'del(.head_sha)' "head_sha が $SHA40 でない"
fi

if want "validate: status の決まりに外れた result.json を落とす"; then
    expect_rejected "知らない値" '.status = "passed"' "status が measured no-lines failed のどれでもない"
    expect_rejected "値の一部" '.status = "measure"' "status が measured no-lines failed のどれでもない"
    expect_rejected "無い" 'del(.status)' "status が measured no-lines failed のどれでもない"
fi

if want "validate: counts の決まりに外れた result.json を落とす"; then
    expect_rejected "負の数" '.counts.excluded = -1' "counts の値が0以上の整数でない"
    expect_rejected "小数" '.counts.ignored = 1.5' "counts の値が0以上の整数でない"
    expect_rejected "文字列" '.counts.detected = "3"' "counts の値が0以上の整数でない"
    expect_rejected "値が無い" 'del(.counts.ignored)' "counts の値が0以上の整数でない"
    expect_rejected "counts が無い" 'del(.counts)' "counts の値が0以上の整数でない"
    expect_rejected "measured が和でない" '.counts.measured = 6' "counts の measured が detected と survived の和でない"
fi

if want "validate: survivors_omitted と survivors の数の決まりに外れた result.json を落とす"; then
    expect_rejected "survivors_omitted が負の数" '.survivors_omitted = -1' "survivors_omitted が0以上の整数でない"
    expect_rejected "survivors_omitted が無い" 'del(.survivors_omitted)' "survivors_omitted が0以上の整数でない"
    expect_rejected "和が survived と違う" '.survivors_omitted = 1' "survivors の数と survivors_omitted の和が counts の survived と同じでない"
    expect_rejected "一覧が survived より少ない" '.survivors = [.survivors[0]]' "survivors の数と survivors_omitted の和が counts の survived と同じでない"
    expect_rejected "survivors が配列でない" '.survivors = {}' "survivors が配列でない"
    expect_rejected "5001件の一覧" \
        '.survivors = [limit(5001; .survivors[0] | repeat(.))] | .counts.survived = 5001 | .counts.measured = 5004' "survivors が5000件を超える"
fi

if want "validate: file の決まりに外れた result.json を落とす"; then
    expect_rejected "js のファイル" '.survivors[1].file = "src/a.js"' "survivors の 2 件目の file の形が違う"
    expect_rejected "frontend/ から始まる" '.survivors[0].file = "frontend/src/a.ts"' "survivors の 1 件目の file の形が違う"
    expect_rejected "空白を含む" '.survivors[0].file = "src/a b.ts"' "survivors の 1 件目の file の形が違う"
    expect_rejected "改行のあとに続く" '.survivors[0].file = "src/a.ts\n## x"' "survivors の 1 件目の file の形が違う"
    expect_rejected "改行で終わる" '.survivors[0].file = "src/a.ts\n"' "survivors の 1 件目の file の形が違う"
    expect_rejected "数" '.survivors[0].file = 1' "survivors の 1 件目の file の形が違う"
fi

if want "validate: line と end_line の決まりに外れた result.json を落とす"; then
    expect_rejected "line が0" '.survivors[0].line = 0' "survivors の 1 件目の line と end_line"
    expect_rejected "end_line が小数" '.survivors[0].end_line = 12.5' "survivors の 1 件目の line と end_line"
    expect_rejected "line が文字列" '.survivors[0].line = "10"' "survivors の 1 件目の line と end_line"
    expect_rejected "line が end_line より大きい" '.survivors[1].line = 4' "survivors の 2 件目の line と end_line"
fi

if want "validate: mutator の決まりに外れた result.json を落とす"; then
    expect_rejected "空白を含む" '.survivors[0].mutator = "Conditional Expression"' "survivors の 1 件目の mutator の形が違う"
    expect_rejected "65文字" '.survivors[0].mutator = ([range(65)] | map("a") | join(""))' "survivors の 1 件目の mutator の形が違う"
    expect_rejected "空" '.survivors[0].mutator = ""' "survivors の 1 件目の mutator の形が違う"
    expect_rejected "改行のあとに続く" '.survivors[0].mutator = "Foo\nbar"' "survivors の 1 件目の mutator の形が違う"
    expect_eq "64文字は通す" "$(validate_with '.survivors[0].mutator = ([range(64)] | map("a") | join(""))')" "rc=0"
fi

if want "validate: survivors の status の決まりに外れた result.json を落とす"; then
    expect_rejected "Killed" '.survivors[0].status = "Killed"' "survivors の 1 件目の status が Survived と NoCoverage のどちらでもない"
    expect_rejected "値の一部" '.survivors[1].status = "Coverage"' "survivors の 2 件目の status が Survived と NoCoverage のどちらでもない"
    expect_rejected "無い" 'del(.survivors[0].status)' "survivors の 1 件目の status が Survived と NoCoverage のどちらでもない"
fi

if want "validate: original と replacement の決まりに外れた result.json を落とす"; then
    expect_rejected "original が4001文字" '.survivors[0].original = ([range(4001)] | map("あ") | join(""))' "survivors の 1 件目の original か replacement が4000文字以下の文字列でない"
    expect_rejected "replacement が4001文字" '.survivors[1].replacement = ([range(4001)] | map("a") | join(""))' "survivors の 2 件目の original か replacement が4000文字以下の文字列でない"
    expect_rejected "replacement が無い" 'del(.survivors[0].replacement)' "survivors の 1 件目の original か replacement が4000文字以下の文字列でない"
fi

# --- report --------------------------------------------------------------------

SHA40B=89abcdef0123456789abcdef0123456789abcdef
REP="$WORK/rep"
mkdir -p "$REP"

# 使い方: run_report [<名前>=<値>...]。決まった値の環境変数に、引数の代入を上書きして report を動かす。
# $RC と $RESULT(result.json のパス)に結果を入れる
run_report() {
    rm -rf "$WORK/rep-out"
    env FMD_LINES="$REP/lines.json" FMD_MUTATION="$REP/mutation.json" FMD_OUT="$WORK/rep-out" \
        FMD_PR=1234 FMD_HEAD_SHA="$SHA40" FMD_MEASURED_SHA="$SHA40B" FMD_LINES_OUTCOME=success \
        FMD_SETUP_OUTCOME=success FMD_CONFIG_OUTCOME=success FMD_STRYKER_EXIT=0 "$@" \
        bash "$SCRIPT" report >"$WORK/stdout" 2>"$WORK/stderr"
    RC=$?
    RESULT="$WORK/rep-out/result.json"
}

# 使い方: set_lines <変えた行の JSON>
set_lines() { printf '%s\n' "$1" >"$REP/lines.json"; }

# 使い方: make_mutation <jq の式>。式は m(ファイル; 始めの行; 終わりの行; 状態) で変異を並べた配列の中身を書く。
# どのファイルの source も「const v<行> = 1;」の40行で、変異は始めの行の1列目から終わりの行の6列目の前までを書き換える
make_mutation() {
    jq -n --arg src "$(seq -f 'const v%g = 1;' 1 40)" '
        def m($f; $l; $e; $s): {file: $f, mutatorName: "BooleanLiteral", replacement: "false", status: $s,
            location: {start: {line: $l, column: 1}, end: {line: $e, column: 6}}};
        ['"$1"'] | to_entries | map(.value + {id: (.key | tostring)})
        | group_by(.file)
        | map({key: .[0].file, value: {language: "typescript", source: $src, mutants: map(del(.file))}})
        | {schemaVersion: "1", thresholds: {high: 80, low: 60}, files: from_entries}
    ' >"$REP/mutation.json"
}

# 使い方: result_of <jq の式>。result.json を式で読む
result_of() { jq -c "$1" "$RESULT" 2>/dev/null || echo "読めない"; }

# 使い方: expect_valid <名前>。result.json が fmd_validate_result に通ることを確かめる
expect_valid() {
    local err
    if err=$(fmd_validate_result "$RESULT" 1234 "$SHA40" 2>&1); then ok "$1"; else ng "$1($err)"; fi
}

# 使い方: expect_failed <名前> <理由>。report が終了コード0で、理由の文を持つ failed の result.json を書いたことを確かめる
expect_failed() {
    expect_eq "$1: 終了コードが0" "$RC" 0
    expect_eq "$1: status" "$(result_of .status)" '"failed"'
    expect_eq "$1: 理由" "$(result_of .failure_reason)" "\"$2\""
    expect_valid "$1: 確かめに通る"
}

if want "report: 状態ごとに数える"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Killed"), m("src/a.ts";2;2;"Killed"), m("src/a.ts";3;3;"Timeout"),
        m("src/a.ts";4;4;"Survived"), m("src/a.ts";5;5;"NoCoverage"), m("src/a.ts";6;6;"NoCoverage"),
        m("src/a.ts";7;7;"CompileError"), m("src/a.ts";8;8;"RuntimeError"),
        m("src/a.ts";9;9;"Ignored"), m("src/a.ts";15;15;"Ignored"), m("src/a.ts";30;32;"Ignored")'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "status" "$(result_of .status)" '"measured"'
    expect_eq "数" "$(result_of '.counts | to_entries | map("\(.key)=\(.value)") | join(" ")')" \
        '"measured=6 detected=3 survived=3 excluded=2 ignored=3"'
    expect_eq "生き残った変異の数" "$(result_of '[.survivors_omitted, (.survivors | length)]')" '[0,3]'
    expect_valid "確かめに通る"
fi

if want "report: 生き残った変異があっても measured にする"; then
    set_lines '{"src/a.ts":[[1,10]],"src/b.ts":[[20,30]]}'
    make_mutation 'm("src/b.ts";25;25;"Survived"), m("src/a.ts";5;5;"NoCoverage"), m("src/a.ts";2;2;"Survived"),
        m("src/a.ts";8;12;"Survived"), m("src/b.ts";21;21;"Killed")'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "status" "$(result_of .status)" '"measured"'
    expect_eq "理由を書かない" "$(result_of 'has("failure_reason")')" false
    expect_eq "PR とコミット" "$(result_of '[.schema_version, .pr, .head_sha, .measured_sha]')" \
        "[1,1234,\"$SHA40\",\"$SHA40B\"]"
    expect_eq "ファイルの名前と行の順の一覧" \
        "$(result_of '[.survivors[] | "\(.file):\(.line)-\(.end_line) \(.status) \(.mutator) [\(.original)] [\(.replacement)]"]')" \
        "$(jq -cn '["src/a.ts:2-2 Survived BooleanLiteral [const] [false]",
            "src/a.ts:5-5 NoCoverage BooleanLiteral [const] [false]",
            "src/a.ts:8-12 Survived BooleanLiteral [const v8 = 1;\nconst v9 = 1;\nconst v10 = 1;\nconst v11 = 1;\nconst] [false]",
            "src/b.ts:25-25 Survived BooleanLiteral [const] [false]"]')"
    expect_valid "確かめに通る"
    if cmp -s "$REP/mutation.json" "$WORK/rep-out/mutation.json"; then ok "mutation.json を写す"; else ng "mutation.json を写す"; fi
fi

if want "report: 変えた行を求めるステップの失敗で failed にする"; then
    rm -f "$REP/lines.json" "$REP/mutation.json"
    run_report FMD_LINES_OUTCOME=failure FMD_SETUP_OUTCOME=skipped FMD_CONFIG_OUTCOME=skipped FMD_STRYKER_EXIT=
    expect_failed "変えた行を求めるステップの失敗" "変えた行を求めるステップが失敗した(failure)"
    expect_eq "数は0" "$(result_of '[.counts[]] | add')" 0
fi

if want "report: 準備の失敗で failed にする"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    rm -f "$REP/mutation.json"
    run_report FMD_SETUP_OUTCOME=failure FMD_CONFIG_OUTCOME=skipped FMD_STRYKER_EXIT=
    expect_failed "準備の失敗" "準備のステップが失敗した(failure)"
fi

if want "report: 設定の失敗で failed にする"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    rm -f "$REP/mutation.json"
    run_report FMD_CONFIG_OUTCOME=failure FMD_STRYKER_EXIT=
    expect_failed "設定の失敗" "設定を作るステップが失敗した(failure)"
fi

if want "report: 終了コード124で時間の上限の理由を書く"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Survived")'
    run_report FMD_STRYKER_EXIT=124
    expect_failed "時間の上限" "時間の上限(105分)に達した"
    expect_eq "生き残った変異を書かない" "$(result_of '[.counts.survived, (.survivors | length)]')" '[0,0]'
fi

if want "report: 0でない終了コードで理由を書く"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Survived")'
    run_report FMD_STRYKER_EXIT=1
    expect_failed "終了コード1" "Stryker がエラーで止まった(終了コード 1)"
    run_report FMD_STRYKER_EXIT=
    expect_failed "終了コードが無い" "Stryker がエラーで止まった(終了コード 不明)"
fi

if want "report: mutation.json が無ければ failed にする"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    rm -f "$REP/mutation.json"
    run_report
    expect_failed "mutation.json が無い" "mutation.json が無いか読めない"
    printf '%s\n' '{"files":' >"$REP/mutation.json"
    run_report
    expect_failed "mutation.json を読めない" "mutation.json が無いか読めない"
fi

if want "report: Pending の変異で failed にする"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Killed"), m("src/a.ts";2;2;"Pending")'
    run_report
    expect_failed "Pending" "測り終えていない変異(Pending)がある"
fi

if want "report: 変えた行に重ならない変異で failed にする"; then
    set_lines '{"src/a.ts":[[3,5],[10,10]]}'
    make_mutation 'm("src/a.ts";1;3;"Killed"), m("src/a.ts";5;9;"Survived"), m("src/a.ts";9;11;"Killed"),
        m("src/a.ts";7;7;"Ignored"), m("src/a.ts";6;9;"Killed")'
    run_report
    expect_failed "重ならない変異" "変えた行に重ならない変異がある(frontend/src/a.ts:6)"
    make_mutation 'm("src/a.ts";1;3;"Killed"), m("src/a.ts";5;9;"Survived"), m("src/a.ts";9;11;"Killed"), m("src/a.ts";7;7;"Ignored")'
    run_report
    expect_eq "端の行で重なる変異と Ignored の変異だけなら measured" "$(result_of .status)" '"measured"'
fi

if want "report: 変えた行の一覧に無いファイルで failed にする"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Killed"), m("src/c.ts";1;1;"Ignored")'
    run_report
    expect_failed "一覧に無いファイル" "変えた行の一覧に無いファイルが mutation.json にある(frontend/src/c.ts)"
fi

if want "report: 変えた行が無ければ no-lines にする"; then
    set_lines '{}'
    rm -f "$REP/mutation.json"
    run_report FMD_SETUP_OUTCOME=skipped FMD_CONFIG_OUTCOME=skipped FMD_STRYKER_EXIT=
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "status" "$(result_of .status)" '"no-lines"'
    expect_eq "理由を書かない" "$(result_of 'has("failure_reason")')" false
    expect_eq "数は0で一覧は空" "$(result_of '[([.counts[]] | add), .survivors_omitted, (.survivors | length)]')" '[0,0,0]'
    expect_valid "確かめに通る"
fi

if want "report: 20行を超えるコードを切る"; then
    set_lines '{"src/a.ts":[[1,40]]}'
    make_mutation '(m("src/a.ts";1;25;"Survived") | .replacement = ([range(1; 23)] | map("r\(.)") | join("\n"))),
        (m("src/a.ts";2;21;"Survived") | .replacement = ([range(1; 21)] | map("r\(.)") | join("\n")))'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "25行のコードを20行と省いた行に切る" "$(result_of '.survivors[0].original')" \
        "$(jq -cn '[range(1; 20) | "const v\(.) = 1;"] + ["const v20 = 1;", "(以下 5 行を省いた)"] | join("\n")')"
    expect_eq "22行の書き換えを20行と省いた行に切る" "$(result_of '.survivors[0].replacement')" \
        "$(jq -cn '[range(1; 21) | "r\(.)"] + ["(以下 2 行を省いた)"] | join("\n")')"
    expect_eq "20行の書き換えは切らない" "$(result_of '.survivors[1].replacement')" \
        "$(jq -cn '[range(1; 21) | "r\(.)"] | join("\n")')"
    expect_valid "確かめに通る"
fi

if want "report: 3900文字を超えるコードを切って validate に通る"; then
    set_lines '{"src/a.ts":[[1,40]]}'
    make_mutation '(m("src/a.ts";1;1;"Survived") | .replacement = ([range(5000)] | map("あ") | join(""))),
        (m("src/a.ts";2;2;"Survived") | .replacement = ([range(20)] | map([range(300)] | map("x") | join("")) | join("\n"))),
        (m("src/a.ts";3;3;"Survived") | .replacement = ([range(3900)] | map("y") | join("")))'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "5000文字を3900文字と省いた行に切る" "$(result_of '.survivors[0].replacement')" \
        "$(jq -cn '([range(3900)] | map("あ") | join("")) + "\n(以下 1100 文字を省いた)"')"
    expect_eq "20行で6019文字のコードを3900文字と省いた行に切る" "$(result_of '.survivors[1].replacement | split("\n") | last')" \
        '"(以下 2119 文字を省いた)"'
    expect_eq "3900文字は切らない" "$(result_of '.survivors[2].replacement | length')" 3900
    expect_valid "確かめに通る"
fi

if want "report: 5001件の生き残った変異を5000件にして validate に通る"; then
    set_lines '{"src/a.ts":[[1,40]]}'
    make_mutation '(range(5001) | m("src/a.ts"; (. % 40) + 1; (. % 40) + 1; "Survived"))'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "数と一覧の件数" "$(result_of '[.counts.survived, (.survivors | length), .survivors_omitted]')" '[5001,5000,1]'
    expect_eq "最後の行の1件を書かない" "$(result_of '[.survivors[] | select(.line == 40)] | length')" 124
    expect_valid "確かめに通る"
fi


# --- 要約(summary.md) ----------------------------------------------------------

SUMMARY="$WORK/rep-out/summary.md"

# 使い方: summary_has <名前> <行>。summary.md に、その行がそのままあることを確かめる
summary_has() {
    if grep -qxF -- "$2" "$SUMMARY" 2>/dev/null; then ok "$1"; else ng "$1(行: [$2] 要約: [$(head -c 600 "$SUMMARY" 2>/dev/null)])"; fi
}

if want "summary: 数の表を書く"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Killed"), m("src/a.ts";2;2;"Timeout"), m("src/a.ts";3;3;"Survived"),
        m("src/a.ts";4;4;"CompileError"), m("src/a.ts";5;5;"Ignored"), m("src/a.ts";6;6;"RuntimeError")'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "1行目は見出し" "$(head -n 1 "$SUMMARY" 2>/dev/null)" "## Frontend Mutation Diff"
    summary_has "状態の1文" "PR の変えた行に重なる変異を測りました(測ったコミット: $SHA40B)。生き残った変異があっても、この検査は失敗にしません。"
    expect_eq "数の表" "$(grep '^|' "$SUMMARY" 2>/dev/null)" "$(printf '%s\n' '| 数えたもの | 数 |' '|---|---:|' \
        '| 測った変異 | 3 |' '| テストが気づいた変異 | 2 |' '| 生き残った変異 | 1 |' \
        '| 測った数に入れない変異(CompileError と RuntimeError) | 2 |')"
fi

if want "summary: 生き残った変異の一覧を書く"; then
    set_lines '{"src/a.ts":[[1,10]],"src/b.ts":[[20,30]]}'
    make_mutation 'm("src/b.ts";25;25;"Survived"), m("src/a.ts";5;5;"NoCoverage"), m("src/a.ts";3;4;"Survived")'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    summary_has "一覧の見出し" "### 生き残った変異"
    expect_eq "見出しのあとに一覧の関数の出力をそのまま書く" \
        "$(awk 'f; /^### 生き残った変異$/{f=1}' "$SUMMARY" 2>/dev/null)" "$(printf '\n%s' "$(fmd_survivor_markdown "$RESULT")")"
    if [ ! -s "$SUMMARY" ] || grep -q '件目までです\|mutation.json にあります' "$SUMMARY"; then ng "切っていないときに残りの件数を書かない"; else ok "切っていないときに残りの件数を書かない"; fi
fi

if want "summary: 900000バイトを超える一覧を切り、残りの件数と続きの場所を書く"; then
    set_lines '{"src/a.ts":[[1,40]]}'
    make_mutation '(range(300) | m("src/a.ts"; (. % 40) + 1; (. % 40) + 1; "Survived")
        | .replacement = "### 1. fake\n" + ([range(3880)] | map("x") | join("")))'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    bytes=$(wc -c <"$SUMMARY")
    if [ "$bytes" -le 900000 ]; then ok "900000バイト以下($bytes)"; else ng "900000バイト以下(実際: $bytes)"; fi
    written=$(grep -c '^### [0-9]*\. frontend/' "$SUMMARY")
    if [ "$written" -gt 0 ] && [ "$written" -lt 300 ]; then ok "一覧を途中で切る($written 件)"; else ng "一覧を途中で切る(実際: $written 件)"; fi
    summary_has "残りの件数と続きの場所" "要約の大きさの上限のため、一覧は $written 件目までです。残りの $((300 - written)) 件は、成果物の result.json の survivors にあります。"
    expect_eq "変異の途中で切らない(フェンスの行が書いた件数の4倍)" "$(grep -c '^````*$' "$SUMMARY")" $((written * 4))
    # 1件の大きさは約4000バイトなので、切ったあとの余りは1件分より小さい
    if [ "$bytes" -gt $((900000 - 4200 - 2000)) ]; then ok "上限の近くまで書く"; else ng "上限の近くまで書く(実際: $bytes)"; fi
fi

if want "summary: 書かなかった変異の件数と mutation.json を書く"; then
    set_lines '{"src/a.ts":[[1,40]]}'
    make_mutation '(range(5001) | m("src/a.ts"; (. % 40) + 1; (. % 40) + 1; "Survived"))'
    run_report
    expect_eq "終了コードが0" "$RC" 0
    summary_has "書かなかった件数と mutation.json" "result.json には、生き残った変異のうち 5000 件だけを書きました。書かなかった 1 件は、成果物の mutation.json にあります。"
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Survived")'
    run_report
    if [ ! -s "$SUMMARY" ] || grep -q 'mutation.json にあります' "$SUMMARY"; then ng "書かなかった変異が無ければ書かない"; else ok "書かなかった変異が無ければ書かない"; fi
fi

if want "summary: no-lines で測る行が無いことを書く"; then
    set_lines '{}'
    rm -f "$REP/mutation.json"
    run_report FMD_SETUP_OUTCOME=skipped FMD_CONFIG_OUTCOME=skipped FMD_STRYKER_EXIT=
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "見出しと測る行が無いこと" "$(cat "$SUMMARY" 2>/dev/null)" "$(printf '%s\n' '## Frontend Mutation Diff' '' \
        '測る行がありません。この PR は、変異テストの対象のファイル(frontend/src の .ts と .tsx。テストと生成したファイルを除く)の行を足しも書き換えもしていません。')"
fi

if want "summary: failed で理由を書く"; then
    set_lines '{"src/a.ts":[[1,10]]}'
    make_mutation 'm("src/a.ts";1;1;"Survived")'
    run_report FMD_STRYKER_EXIT=124
    expect_eq "終了コードが0" "$RC" 0
    expect_eq "見出しと理由" "$(cat "$SUMMARY" 2>/dev/null)" "$(printf '%s\n' '## Frontend Mutation Diff' '' \
        '測り終えられませんでした。理由: 時間の上限(105分)に達した')"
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
    run_report FMD_OUT=
    expect_eq "report の環境変数が無い" "$RC" 2
    expect_eq "report の環境変数が無いときの理由" "$(cat "$WORK/stderr")" "frontend-mutation-diff.sh: report には環境変数 FMD_OUT が要ります"
    run_report FMD_PR=abc
    expect_eq "report の PR の番号が数でない" "$RC" 2
    expect_eq "report の PR の番号が数でないときの理由" "$(cat "$WORK/stderr")" "frontend-mutation-diff.sh: FMD_PR が PR の番号ではありません: abc"
    env FMD_LINES=a FMD_MUTATION=b FMD_OUT="$WORK/x" FMD_PR=1 FMD_HEAD_SHA=c FMD_MEASURED_SHA=d \
        FMD_LINES_OUTCOME=success FMD_SETUP_OUTCOME=success FMD_CONFIG_OUTCOME=success \
        bash "$SCRIPT" report extra >/dev/null 2>&1
    expect_eq "report に引数がある" "$?" 2
fi

finish_tests
