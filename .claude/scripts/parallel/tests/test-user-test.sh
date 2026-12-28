#!/bin/bash
# =====================================================================
# user-test.sh(ユーザーごとに画面を操作するスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-user-test.sh
# docker はダミーに差し替えるので、ブラウザでの操作は確認しない。
# node がある環境では、操作のファイルの検査と一覧の表も確認する。
# 前提: bash・perl(JSON::PP)・git
# =====================================================================
set -u

HERE=$(cd "$(dirname "$0")/.." && pwd)
USER_TEST="$HERE/user-test.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })
export WORK
# macOS の bash 3.2 に無い組み込みのコマンドを、呼び出す bash でも使えなくする
echo 'enable -n mapfile readarray 2>/dev/null' >"$TMP_ROOT/bash32.sh"
export BASH_ENV="$TMP_ROOT/bash32.sh"

mkdir "$WORK/bin"
cat >"$WORK/bin/docker" <<'EOF'
#!/bin/bash
case "$1" in
    build) exit "${FAKE_BUILD_RC:-0}" ;;
    compose)
        printf '%s\n' "$@" >>"$WORK/psql.args"
        cat >>"$WORK/psql.sql"
        exit "${FAKE_PSQL_RC:-0}"
        ;;
    run)
        printf '%s\n' "$@" >"$WORK/run.args"
        case " $* " in
            *' user-test.cjs count '* | *'/user-test.cjs count '*) echo "${FAKE_COUNT:-2}"; exit "${FAKE_COUNT_RC:-0}" ;;
        esac
        exit "${FAKE_RUN_RC:-0}"
        ;;
esac
EOF
chmod +x "$WORK/bin/docker"
# PATH は : で区切るので、C: を含まない形のパスを先頭に置く
export PATH="$TMP_ROOT/bin:$PATH"

git init -q "$WORK/repo" && cd "$WORK/repo" || exit 1
mkdir -p docker/db ops
echo '-- 管理者を作成する SQL' >docker/db/dev-admin.sql
echo 'module.exports = {};' >ops/users.cjs
TOP=$(git rev-parse --show-toplevel)
[ "$(git config --get core.ignorecase)" = true ] && TOP=$(printf '%s' "$TOP" | tr '[:upper:]' '[:lower:]')
KEY=$(printf '%s' "$TOP" | git hash-object --stdin | cut -c1-12)

pass=0
fail=0
ok() {
    local name=$1
    shift
    if "$@"; then
        pass=$((pass + 1))
        printf 'ok   %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL %s\n%s\n' "$name" "$(cat "$WORK/out.txt")"
    fi
}
user_test() {
    rm -f "$WORK"/{psql,run}.args "$WORK/psql.sql"
    bash "$USER_TEST" "$@" >"$WORK/out.txt" 2>&1
    rc=$?
}
has() { grep -qxF -- "$2" "$WORK/$1"; }
says() { grep -qF -- "$1" "$WORK/out.txt"; }

user_test
ok "引数が無いと、使い方を表示して終了コード64" [ "$rc" = 64 ]
user_test run ops/users.cjs
ok "run に出力フォルダを指定しないと、終了コード64" [ "$rc" = 64 ]
user_test run ops/users.cjs out --only 1,a
ok "--only に番号でない値を指定すると、終了コード64" [ "$rc" = 64 ]
user_test list ops/none.cjs
ok "操作のファイルが無いと、終了コード64" [ "$rc" = 64 ]

user_test list ops/users.cjs
ok "開発サーバが起動していなくても、一覧を出力する" [ "$rc" = 0 ]
ok "一覧の出力では、アカウントを作成しない" [ ! -e "$WORK/psql.args" ]
ok "一覧の出力を、プログラムに指定する" [ "$(tail -n 3 "$WORK/run.args")" = "/record/user-test.cjs
list
users.cjs" ]
FAKE_RUN_RC=2 user_test list ops/users.cjs
ok "操作のファイルの書き方が間違っていると、終了コード64" [ "$rc" = 64 ]

user_test run ops/users.cjs out
ok "この worktree の開発サーバが起動していないと、終了コード69" [ "$rc" = 69 ]
ok "起動していないときは、先に実行するコマンドを表示する" says 'ui.sh start'
ok "起動していないときは、アカウントを作成しない" [ ! -e "$WORK/psql.args" ]

mkdir -p .git/keirekipro-parallel/slots/2
printf '{"kind":"ui","folder_key":"%s"}\n' "$KEY" >.git/keirekipro-parallel/slots/2/owner.json
touch out/1-failed.png out/12-resume.pdf out/memo.txt
FAKE_COUNT=3 user_test run ops/users.cjs out
ok "すべてのユーザーが合格すると、終了コード0" [ "$rc" = 0 ]
ok "前の実行の書類と画面を削除し、ほかのファイルを残す" [ "$(ls out)" = memo.txt ]
ok "この worktree の開発サーバの frontend のポートを渡す" has run.args RECORD_WEB_PORT=25175
ok "この worktree の開発サーバの backend のポートを渡す" has run.args RECORD_API_PORT=18082
ok "この worktree の DB にアカウントを作成する" has psql.args "kp_$KEY"
ok "開発環境の管理者を作成する" has psql.sql '-- 管理者を作成する SQL'
run=$(sed -n 's/^USER_TEST_RUN=//p' "$WORK/run.args")
ok "ユーザーの数だけアカウントを作成する" [ "$(grep -o "'usertest-$run-[0-9]*@example.com'" "$WORK/psql.sql" | tr -d "'")" = "usertest-$run-1@example.com
usertest-$run-2@example.com
usertest-$run-3@example.com" ]
ok "--only を付けないと、すべてのユーザーを操作する" has run.args USER_TEST_ONLY=
touch out/{1,2,3,23}-resume.pdf
user_test run ops/users.cjs out --only 2,3
ok "--only を付けると、操作しないユーザーの書類を残す" [ "$(echo out/*)" = "out/1-resume.pdf out/23-resume.pdf out/memo.txt" ]
ok "--only の番号をプログラムに渡す" has run.args USER_TEST_ONLY=2,3

echo '-- 以前からのデータ' >ops/seed.sql
user_test run ops/users.cjs out
ok "seed.sql を、アカウントを作成したあとに実行する" [ "$(tail -n 1 "$WORK/psql.sql")" = '-- 以前からのデータ' ]
ok "seed.sql に、実行の番号を渡す" has psql.args "run=$(sed -n 's/^USER_TEST_RUN=//p' "$WORK/run.args")"

FAKE_RUN_RC=1 user_test run ops/users.cjs out
ok "不合格のユーザーがいると、終了コード1" [ "$rc" = 1 ]
FAKE_RUN_RC=2 user_test run ops/users.cjs out
ok "操作のファイルを読めないと、終了コード64" [ "$rc" = 64 ]
FAKE_RUN_RC=125 user_test run ops/users.cjs out
ok "コンテナを起動できないと、終了コード69" [ "$rc" = 69 ]
FAKE_COUNT_RC=2 user_test run ops/users.cjs out
ok "ユーザーの数を読めないと、アカウントを作成せずに終了コード64" [ "$rc:$(ls "$WORK/psql.args" 2>/dev/null)" = 64: ]
FAKE_BUILD_RC=1 user_test run ops/users.cjs out
ok "イメージをビルドできないと、終了コード69" [ "$rc" = 69 ]
FAKE_PSQL_RC=1 user_test run ops/users.cjs out
ok "アカウントを作成できないと、終了コード69" [ "$rc" = 69 ]
ok "アカウントを作成できないときは、画面を操作しない" [ "$(tail -n 2 "$WORK/run.args" | head -n 1)" = count ]

if command -v node >/dev/null; then
    # プログラムは、操作のファイルを /ops から読む。コンテナの外では、/ops を ops フォルダに置き換えて実行する
    ops_path=$(cd ops && { pwd -W 2>/dev/null || pwd; })
    sed "s#\"/ops\"#\"$ops_path\"#" "$HERE/record-ui/user-test.cjs" >"$WORK/user-test.cjs"
    program() {
        printf 'module.exports = { users: [%s] };\n' "$2" >ops/case.cjs
        node "$WORK/user-test.cjs" "$1" case.cjs >"$WORK/out.txt" 2>&1
        rc=$?
    }
    user='{ name: "A|B", situation: "状況", confirm: "内容", run() {} }'
    program list "$user"
    ok "一覧に、番号、名前、状況、確認する内容を出力する" says '| 1 | A\|B | 状況 | 内容 |'
    program count "$user, { ...$user, name: \"C\" }"
    ok "ユーザーの数を出力する" [ "$(cat "$WORK/out.txt")" = 2 ]
    program list ''
    ok "ユーザーが1人もいないと、終了コード2" [ "$rc" = 2 ]
    program list "$user, $user"
    ok "同じ名前のユーザーが2人いると、終了コード2" [ "$rc" = 2 ]
    program list "{ ...$user, situation: \"\" }"
    ok "状況が空だと、終了コード2" [ "$rc" = 2 ]
    program list "{ ...$user, confirm: undefined }"
    ok "確認する内容が無いと、終了コード2" [ "$rc" = 2 ]
    program list "{ ...$user, run: undefined }"
    ok "操作が無いと、終了コード2" [ "$rc" = 2 ]
fi

printf '\n結果: 成功 %s / 失敗 %s\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
