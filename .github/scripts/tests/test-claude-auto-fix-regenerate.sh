#!/usr/bin/env bash
# =====================================================================
# claude-auto-fix-regenerate.sh の自動テスト
#
# pnpm を、PATH の先頭に置いた偽の CLI に替える。偽の CLI は、受け取った引数・作業のフォルダ・環境・標準入力を
# CAP に写し、動き方は CAP の中の mode のファイルで選ぶ。
# 作業のフォルダは、edit ジョブと同じく、起点のコミットに base.patch の分を index にも当てた Git のリポジトリにする。
#
# 場合の名前を KP_TEST_CASE に入れると、その場合だけを流す(例: KP_TEST_CASE=make_changed)。
# 名前は make_changed make_unchanged make_outside make_tool_fail make_no_frontend make_env
# apply_ok apply_rename apply_empty apply_sha apply_outside apply_rename_outside usage。
# =====================================================================
set -uo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$HERE/claude-auto-fix-regenerate.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

# このテストが確かめない、GitHub Actions のジョブの環境変数を消す
unset GITHUB_OUTPUT GITHUB_STEP_SUMMARY GITHUB_ENV GITHUB_PATH
unset CAF_TARGET_DIR

BIN="$WORK/bin"
CAP="$WORK/cap"
mkdir -p "$BIN" "$CAP"
export CAP
GEN=frontend/src/lib/api/generated
EMPTY_SHA=$(printf '' | sha256sum | cut -d' ' -f1)

cat >"$BIN/pnpm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CAP/calls"
pwd >"$CAP/pwd"
env | sort >"$CAP/env"
if read -r -t 1 line; then printf 'stdin:%s\n' "$line" >"$CAP/stdin"; else : >"$CAP/stdin"; fi
mode=$(cat "$CAP/mode")
case "$*" in
"install --frozen-lockfile")
    [ "$mode" = install-fail ] && { echo "install failed" >&2; exit 1; }
    mkdir -p node_modules && echo x >node_modules/dep.js
    ;;
"run generate:api")
    [ "$mode" = generate-fail ] && { echo "orval failed" >&2; exit 1; }
    g=src/lib/api/generated
    case "$mode" in
    changed | outside)
        echo "export const a = 2;" >"$g/a.ts"
        rm -f "$g/b.ts"
        mkdir -p "$g/users"
        echo "export const c = 1;" >"$g/users/c.ts"
        [ "$mode" = outside ] && echo "export const o = 2;" >src/other.ts
        ;;
    unchanged)
        echo "export const a = 1;" >"$g/a.ts"
        ;;
    esac
    ;;
*) echo "unexpected: $*" >&2; exit 9 ;;
esac
exit 0
EOF
chmod +x "$BIN/pnpm"

# 使い方: new_target <フォルダ>
# 起点のコミットを作り、base.patch の分(frontend/src/base.ts の変更)を index にも当てたリポジトリを作る
new_target() {
    local t="$1"
    rm -rf "$t" "$CAP"
    mkdir -p "$t/$GEN" "$CAP"
    git -C "$t" init -q
    git -C "$t" config user.email t@example.com
    git -C "$t" config user.name t
    printf 'node_modules/\n' >"$t/.gitignore"
    echo '{"name":"f"}' >"$t/frontend/package.json"
    echo "export const a = 1;" >"$t/$GEN/a.ts"
    echo "export const b = 1;" >"$t/$GEN/b.ts"
    echo "export const o = 1;" >"$t/frontend/src/other.ts"
    echo "base 1" >"$t/frontend/src/base.ts"
    git -C "$t" add -A
    git -C "$t" commit -qm base
    echo "base 2" >"$t/frontend/src/base.ts"
    git -C "$t" add frontend/src/base.ts
}

# 使い方: run_make <フォルダ> <mode> [<差分の出力先>]。RC OUT ERR に結果を入れる
run_make() {
    local t="$1" out="${3:-$WORK/gen.patch}"
    new_target "$t"
    echo "$2" >"$CAP/mode"
    rm -f "$out"
    OUT=$(cd "$WORK" && echo "stdin-data" | PATH="$BIN:$PATH" GH_TOKEN=gh-secret GITHUB_TOKEN=gha-secret \
        CAF_TARGET_DIR="$t" bash "$SCRIPT" make "$out" 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
}

# 使い方: run_apply <フォルダ> <差分> <SHA-256>。RC OUT ERR に結果を入れる
run_apply() {
    OUT=$(cd "$WORK" && CAF_TARGET_DIR="$1" bash "$SCRIPT" apply "$2" "$3" 2>"$WORK/err")
    RC=$?
    ERR=$(cat "$WORK/err")
}

sha_of() { sha256sum <"$1" | cut -d' ' -f1; }

# 使い方: move_patch <rename か copy> <元のパス> <先のパス>。内容を変えずに名前を変えるかコピーする差分を標準出力に書く
move_patch() {
    printf 'diff --git a/%s b/%s\nsimilarity index 100%%\n%s from %s\n%s to %s\n' "$2" "$3" "$1" "$2" "$1" "$3"
}

# 使い方: state_of <フォルダ>。index と作業のフォルダの状態を1つの文字列にする
state_of() {
    {
        git -C "$1" diff --cached --binary
        echo "--- worktree"
        git -C "$1" diff --binary
        echo "--- untracked"
        git -C "$1" ls-files --others --exclude-standard
    }
}

if want make_changed; then
    T="$WORK/t"
    run_make "$T" changed
    expect_eq "0 で終わる" "$RC" 0
    expect_eq "標準出力に SHA-256 と state を書く" "$OUT" "$(printf 'sha256=%s\nstate=changed' "$(sha_of "$WORK/gen.patch")")"
    expect_eq "install と generate:api をこの順に1回ずつ動かす" "$(cat "$CAP/calls")" $'install --frozen-lockfile\nrun generate:api'
    paths=$(git -C "$T" apply --numstat "$WORK/gen.patch" | cut -f3- | sort | tr '\n' ' ')
    expect_eq "差分は作り直したフォルダの変更・消去・新しいファイルだけを含む" "$paths" "$GEN/a.ts $GEN/b.ts $GEN/users/c.ts "
    if grep -q "base 2" "$WORK/gen.patch"; then ng "差分に base.patch の分が入っています"; else ok "差分に base.patch の分が入らない"; fi
    C="$WORK/c"
    new_target "$C"
    run_apply "$C" "$WORK/gen.patch" "$(sha_of "$WORK/gen.patch")"
    expect_eq "edit ジョブと同じ作業のフォルダに当てられる" "$RC" 0
    expect_eq "当てたあとの作り直したフォルダが make のときと同じ" "$(cd "$C" && find "$GEN" -type f | sort | xargs cat)" \
        "$(cd "$T" && find "$GEN" -type f | sort | xargs cat)"
fi

if want make_unchanged; then
    run_make "$WORK/t" unchanged
    expect_eq "0 で終わる" "$RC" 0
    expect_eq "変わりが無ければ空の差分の SHA-256 と unchanged を書く" "$OUT" "$(printf 'sha256=%s\nstate=unchanged' "$EMPTY_SHA")"
    expect_eq "差分のファイルは空" "$(wc -c <"$WORK/gen.patch" | tr -d ' ')" 0
fi

if want make_outside; then
    run_make "$WORK/t" outside
    expect_eq "0 で終わる" "$RC" 0
    if grep -q "other.ts" "$WORK/gen.patch"; then ng "作り直したフォルダの外の変更が差分に入っています"; else ok "作り直したフォルダの外の変更は差分に入らない"; fi
    if grep -q "a.ts" "$WORK/gen.patch"; then ok "作り直したフォルダの変更は差分に入る"; else ng "作り直したフォルダの変更が差分にありません"; fi
fi

if want make_tool_fail; then
    run_make "$WORK/t" install-fail
    expect_eq "install が失敗すると 1 で終わる" "$RC" 1
    expect_eq "install が失敗すると generate:api を動かさない" "$(cat "$CAP/calls")" "install --frozen-lockfile"
    expect_eq "install が失敗すると標準出力に何も書かない" "$OUT" ""
    case "$ERR" in *"::error::"*"pnpm install"*) ok "install の失敗を標準エラーに書く" ;; *) ng "install の失敗が標準エラーにありません: $ERR" ;; esac
    run_make "$WORK/t" generate-fail
    expect_eq "generate:api が失敗すると 1 で終わる" "$RC" 1
    expect_eq "generate:api が失敗すると標準出力に何も書かない" "$OUT" ""
    case "$ERR" in *"::error::"*"orval"*) ok "generate:api の失敗を標準エラーに書く" ;; *) ng "generate:api の失敗が標準エラーにありません: $ERR" ;; esac
    case "$ERR" in *"orval failed"*) ok "道具の出力を標準エラーに出す" ;; *) ng "道具の出力が標準エラーにありません" ;; esac
fi

if want make_no_frontend; then
    T="$WORK/t"
    new_target "$T"
    echo changed >"$CAP/mode"
    rm -f "$T/frontend/package.json"
    OUT=$(PATH="$BIN:$PATH" CAF_TARGET_DIR="$T" bash "$SCRIPT" make "$WORK/gen.patch" 2>/dev/null)
    RC=$?
    expect_eq "frontend/package.json が無いと 1 で終わる" "$RC" 1
    expect_eq "frontend/package.json が無いと道具を動かさない" "$([ -e "$CAP/calls" ] && echo called || echo none)" none
fi

if want make_env; then
    run_make "$WORK/t" changed
    expect_eq "道具を frontend で動かす" "$(cat "$CAP/pwd")" "$WORK/t/frontend"
    if grep -qE '^(GH_TOKEN|GITHUB_TOKEN)=' "$CAP/env"; then ng "道具に GitHub のトークンが渡っています"; else ok "道具に GitHub のトークンを渡さない"; fi
    expect_eq "道具の標準入力を閉じる" "$(cat "$CAP/stdin")" ""
    case "$OUT" in *gh-secret* | *gha-secret*) ng "標準出力にトークンがあります" ;; *) ok "標準出力にトークンが無い" ;; esac
fi

if want apply_ok; then
    run_make "$WORK/t" changed
    C="$WORK/c"
    new_target "$C"
    before_index=$(git -C "$C" diff --cached --binary)
    run_apply "$C" "$WORK/gen.patch" "$(sha_of "$WORK/gen.patch")"
    expect_eq "0 で終わる" "$RC" 0
    expect_eq "標準出力に何も書かない" "$OUT" ""
    expect_eq "index を変えない" "$(git -C "$C" diff --cached --binary)" "$before_index"
    expect_eq "変えたファイルは作業のフォルダだけが変わる" "$(cat "$C/$GEN/a.ts")" "export const a = 2;"
    expect_eq "消したファイルは作業のフォルダから消える" "$([ -e "$C/$GEN/b.ts" ] && echo exists || echo gone)" gone
    expect_eq "新しいファイルは追っていないファイルになる" "$(git -C "$C" ls-files --others --exclude-standard)" "$GEN/users/c.ts"
    # claude-auto-fix-run-claude.sh と同じ取り方で、index と作業のフォルダの差に作り直した分が入る
    git -C "$C" add --intent-to-add -- "$GEN/users/c.ts"
    paths=$(git -C "$C" diff --name-only | sort | tr '\n' ' ')
    expect_eq "index と作業のフォルダの差が作り直した分になる" "$paths" "$GEN/a.ts $GEN/b.ts $GEN/users/c.ts "
fi

if want apply_rename; then
    C="$WORK/c"
    new_target "$C"
    before_index=$(git -C "$C" diff --cached --binary)
    move_patch rename "$GEN/a.ts" "$GEN/z.ts" >"$WORK/rename.patch"
    run_apply "$C" "$WORK/rename.patch" "$(sha_of "$WORK/rename.patch")"
    expect_eq "作り直したフォルダの中での名前の変更は 0 で終わる" "$RC" 0
    expect_eq "元のファイルは作業のフォルダから消える" "$([ -e "$C/$GEN/a.ts" ] && echo exists || echo gone)" gone
    expect_eq "先のファイルが元の内容になる" "$(cat "$C/$GEN/z.ts")" "export const a = 1;"
    expect_eq "index を変えない" "$(git -C "$C" diff --cached --binary)" "$before_index"
fi

if want apply_empty; then
    C="$WORK/c"
    new_target "$C"
    : >"$WORK/empty.patch"
    before=$(state_of "$C")
    run_apply "$C" "$WORK/empty.patch" "$EMPTY_SHA"
    expect_eq "空の差分は 0 で終わる" "$RC" 0
    expect_eq "空の差分では何も変えない" "$(state_of "$C")" "$before"
fi

if want apply_sha; then
    run_make "$WORK/t" changed
    C="$WORK/c"
    new_target "$C"
    before=$(state_of "$C")
    run_apply "$C" "$WORK/gen.patch" "$EMPTY_SHA"
    expect_eq "SHA-256 が違うと 1 で終わる" "$RC" 1
    expect_eq "SHA-256 が違うと何も変えない" "$(state_of "$C")" "$before"
    run_apply "$C" "$WORK/gen.patch" "XYZ"
    expect_eq "SHA-256 の形が違うと 2 で終わる" "$RC" 2
    run_apply "$C" "$WORK/missing.patch" "$EMPTY_SHA"
    expect_eq "差分が無いと 2 で終わる" "$RC" 2
    expect_eq "失敗しても何も変えない" "$(state_of "$C")" "$before"
fi

if want apply_outside; then
    T="$WORK/t"
    C="$WORK/c"
    # 作り直したフォルダの外のファイルを変える差分
    new_target "$T"
    echo "export const o = 9;" >"$T/frontend/src/other.ts"
    git -C "$T" diff --binary -- frontend/src/other.ts >"$WORK/out.patch"
    # 作り直したフォルダの中と外の両方を変える差分
    echo "export const a = 9;" >"$T/$GEN/a.ts"
    git -C "$T" diff --binary -- frontend/src/other.ts "$GEN/a.ts" >"$WORK/mixed.patch"
    # 作り直したフォルダから .. で外に出るパスの差分
    sed "s|frontend/src/other.ts|$GEN/../../../other.ts|g" "$WORK/out.patch" >"$WORK/dotdot.patch"
    # .github/ のファイルを変える差分
    sed "s|frontend/src/other.ts|.github/x.sh|g" "$WORK/out.patch" >"$WORK/gh.patch"
    for p in out mixed dotdot gh; do
        new_target "$C"
        before=$(state_of "$C")
        run_apply "$C" "$WORK/$p.patch" "$(sha_of "$WORK/$p.patch")"
        expect_eq "$p: 作り直したフォルダの外を変える差分は 1 で終わる" "$RC" 1
        expect_eq "$p: 作り直したフォルダの外を変える差分では何も変えない" "$(state_of "$C")" "$before"
    done
fi

if want apply_rename_outside; then
    C="$WORK/c"
    move_patch rename frontend/src/other.ts "$GEN/z.ts" >"$WORK/into.patch"
    move_patch rename "$GEN/a.ts" frontend/src/z.ts >"$WORK/away.patch"
    move_patch copy "$GEN/a.ts" frontend/src/z.ts >"$WORK/copy.patch"
    # 作り直したフォルダの中の変更に、外から中への名前の変更を混ぜた差分
    new_target "$C"
    echo "export const a = 9;" >"$C/$GEN/a.ts"
    { git -C "$C" diff --binary -- "$GEN/a.ts"; cat "$WORK/into.patch"; } >"$WORK/both.patch"
    for p in into away copy both; do
        new_target "$C"
        before=$(state_of "$C")
        run_apply "$C" "$WORK/$p.patch" "$(sha_of "$WORK/$p.patch")"
        expect_eq "$p: 作り直したフォルダの外のパスを含む名前の変更かコピーは 1 で終わる" "$RC" 1
        case "$ERR" in *"の外のファイルを変えます"*) ok "$p: 外のファイルを変えることを標準エラーに書く" ;; *) ng "$p: 理由が標準エラーにありません: $ERR" ;; esac
        expect_eq "$p: 何も変えない" "$(state_of "$C")" "$before"
    done
fi

if want usage; then
    T="$WORK/t"
    new_target "$T"
    for args in "" "other" "make" "make a b" "apply x" "apply x y z"; do
        # shellcheck disable=SC2086 # 引数を空白で分けて渡す
        (CAF_TARGET_DIR="$T" bash "$SCRIPT" $args >/dev/null 2>&1)
        expect_eq "引数 [$args] は 2 で終わる" "$?" 2
    done
    (CAF_TARGET_DIR="$T" bash "$SCRIPT" make "" >/dev/null 2>&1)
    expect_eq "差分の出力先が空だと 2 で終わる" "$?" 2
    (CAF_TARGET_DIR="$WORK/none" bash "$SCRIPT" make "$WORK/x.patch" >/dev/null 2>&1)
    expect_eq "作業のフォルダが無いと 2 で終わる" "$?" 2
    mkdir -p "$WORK/plain"
    (CAF_TARGET_DIR="$WORK/plain" bash "$SCRIPT" make "$WORK/x.patch" >/dev/null 2>&1)
    expect_eq "作業のフォルダが Git のリポジトリでないと 2 で終わる" "$?" 2
fi

finish_tests
