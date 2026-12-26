#!/bin/bash
# =====================================================================
# record-ui.sh(画面の操作を録画するスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-record-ui.sh
# 一時的な git のリポジトリの中で record-ui.sh を呼ぶ。docker はダミー(PATH の先頭に置く)に
# 差し替えるので、録画と MP4 への変換は確認しない。ダミーの docker は、引数を1行に1つずつ書き出す。
#   FAKE_BUILD_RC  docker build の終了コード(既定0)
#   FAKE_PSQL_RC   docker compose exec の終了コード(既定0)
#   FAKE_RUN_RC    docker run の終了コード(既定0)
# 前提: bash・perl(JSON::PP)・git
# =====================================================================
set -u

RECORD="$(cd "$(dirname "$0")/.." && pwd)/record-ui.sh"
TMP_ROOT=$(mktemp -d)
trap 'rm -rf "$TMP_ROOT"' EXIT
WORK=$(cd "$TMP_ROOT" && { pwd -W 2>/dev/null || pwd; })
export WORK

mkdir "$WORK/bin"
cat >"$WORK/bin/docker" <<'EOF'
#!/bin/bash
case "$1" in
    build) printf '%s\n' "$@" >"$WORK/build.args"; exit "${FAKE_BUILD_RC:-0}" ;;
    compose) printf '%s\n' "$@" >"$WORK/psql.args"; cat >"$WORK/psql.sql"; exit "${FAKE_PSQL_RC:-0}" ;;
    run) printf '%s\n' "$@" >"$WORK/run.args"; exit "${FAKE_RUN_RC:-0}" ;;
esac
EOF
chmod +x "$WORK/bin/docker"
# PATH は : で区切るので、C: を含まない形のパスを先頭に置く
export PATH="$TMP_ROOT/bin:$PATH"

git init -q "$WORK/repo" && cd "$WORK/repo" || exit 1
mkdir -p docker/db ops
echo '-- 管理者を作成する SQL' >docker/db/dev-admin.sql
echo 'module.exports = {};' >ops/check.cjs
TOP=$(git rev-parse --show-toplevel)
[ "$(git config --get core.ignorecase)" = true ] && TOP=$(printf '%s' "$TOP" | tr '[:upper:]' '[:lower:]')
KEY=$(printf '%s' "$TOP" | git hash-object --stdin | cut -c1-12)

pass=0
fail=0
ok() { # <名前> <確認するコマンド>...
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
record() {
    rm -f "$WORK"/{build,psql,run}.args "$WORK/psql.sql"
    bash "$RECORD" "$@" >"$WORK/out.txt" 2>&1
    rc=$?
}
has() { grep -qxF -- "$2" "$WORK/$1"; }
says() { grep -qF -- "$1" "$WORK/out.txt"; }
slot() { # <番号> <種類> <worktree を表す値>
    mkdir -p ".git/keirekipro-parallel/slots/$1"
    printf '{"kind":"%s","folder_key":"%s"}\n' "$2" "$3" >".git/keirekipro-parallel/slots/$1/owner.json"
}

record ops/check.cjs
ok "出力フォルダを指定しないと、使い方を表示して終了コード64" [ "$rc" = 64 ]
record ops/check.cjs out --only tablet
ok "--only に pc と phone のほかを指定すると、終了コード64" [ "$rc" = 64 ]
mkdir -p out
touch out/{pc,phone}.mp4
record ops/none.cjs out
ok "操作のファイルが無いと、終了コード64" [ "$rc" = 64 ]
ok "操作のファイルが無いときも、前の録画の動画を残さない" [ -z "$(ls out)" ]

slot 1 check "$KEY"
slot 3 ui 000000000000
record ops/check.cjs out
ok "この worktree の開発サーバが起動していないと、終了コード69" [ "$rc" = 69 ]
ok "起動していないときは、先に実行するコマンドを表示する" says 'ui.sh start'
ok "起動していないときは、アカウントを作成しない" [ ! -e "$WORK/psql.args" ]

slot 2 ui "$KEY"
touch out/{pc,phone}.mp4 out/{pc,phone}-sheet.png out/failed.png out/memo.txt
record ops/check.cjs out
ok "録画に成功すると、終了コード0" [ "$rc" = 0 ]
ok "前の録画のファイルを削除し、ほかのファイルを残す" [ "$(ls out)" = memo.txt ]
ok "この worktree の開発サーバの frontend のポートを渡す" has run.args RECORD_WEB_PORT=25175
ok "この worktree の開発サーバの backend のポートを渡す" has run.args RECORD_API_PORT=18082
ok "この worktree の DB にアカウントを作成する" has psql.args "kp_$KEY"
ok "開発環境の管理者を作成する" has psql.sql '-- 管理者を作成する SQL'
email=$(sed -n 's/^RECORD_USER_EMAIL=//p' "$WORK/run.args")
ok "作成した一般ユーザーで録画する" grep -qF "'$email'" "$WORK/psql.sql"
ok "録画に使った一般ユーザーを表示する" says "$email"
ok "操作のファイルを録画のプログラムに渡す" [ "$(tail -n 2 "$WORK/run.args")" = "/record/record.cjs
check.cjs" ]
ok "--only を付けないと、両方の幅を録画する" has run.args RECORD_ONLY=

touch out/{pc,phone}.mp4 out/{pc,phone}-sheet.png
record ops/check.cjs out --only phone
ok "--only phone を付けると、パソコンの幅の動画を残す" [ "$(echo out/*)" = "out/memo.txt out/pc-sheet.png out/pc.mp4" ]
ok "--only phone を付けると、スマホの幅だけを録画する" has run.args RECORD_ONLY=phone

FAKE_RUN_RC=1 record ops/check.cjs out
ok "録画に失敗すると、終了コード1" [ "$rc" = 1 ]
FAKE_RUN_RC=125 record ops/check.cjs out
ok "コンテナを起動できないと、終了コード69" [ "$rc" = 69 ]
FAKE_BUILD_RC=1 record ops/check.cjs out
ok "イメージをビルドできないと、終了コード69" [ "$rc" = 69 ]
ok "イメージをビルドできないときは、録画しない" [ ! -e "$WORK/run.args" ]
FAKE_PSQL_RC=1 record ops/check.cjs out
ok "アカウントを作成できないと、終了コード69" [ "$rc" = 69 ]
ok "アカウントを作成できないときは、録画しない" [ ! -e "$WORK/run.args" ]

printf '\n結果: 成功 %s / 失敗 %s\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
