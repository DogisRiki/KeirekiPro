#!/bin/bash
# =====================================================================
# check-oidc.sh(Google と GitHub のログインの登録を確かめるスクリプト)のテスト
#
# 実行: bash .claude/scripts/parallel/tests/test-check-oidc.sh
# curl と docker は偽物(PATH の先頭に置く)に差し替える。通信はしない。
# 偽物の curl は、Google と GitHub が実際に返した答えのうち、見分けに使う部分を返す。
#   FAKE_GOOGLE FAKE_GOOGLE_PAGE FAKE_GITHUB  それぞれの答え。down なら通信の失敗にする
#   FAKE_LOADED  localstack が持つ値のファイル。無ければ localstack につながらないことにする
#   FAKE_BACKEND_STATUS  dev-server.sh が書いた状態のファイル。無ければ状態を返さない。backend を起動し直すと FAKE_STATUS_AFTER_RESTART を書く
#   FAKE_DOCKER_LOG  docker の引数を書くファイル
#   FAKE_SQL  管理者を作るときに db に渡した SQL を書くファイル
#   FAKE_SQL_ERROR  管理者を作るときのデータベースのエラー。空なら成功にする
# =====================================================================
set -u

CHECK="$(cd "$(dirname "$0")/.." && pwd)/check-oidc.sh"
START_DEV="$(cd "$(dirname "$0")/../../../.." && pwd)/start-dev.sh"
ADMIN_SQL="$(dirname "$START_DEV")/docker/db/dev-admin.sql"
WORK=$(mktemp -d)
WORK=$(cd "$WORK" && { pwd -W 2>/dev/null || pwd; })
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"

cat >"$WORK/bin/curl" <<'EOS'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_ARGS"
{ printf '# %s\n' "${*: -1}"; cat; } >>"$FAKE_STDIN"
case "$*" in
    *oauth2.googleapis.com/token) answer=$FAKE_GOOGLE ;;
    *accounts.google.com/*) answer=$FAKE_GOOGLE_PAGE ;;
    *github.com/login/oauth/access_token) answer=$FAKE_GITHUB ;;
    *) exit 3 ;;
esac
[ "$answer" != down ] || exit 7
printf '%s\n' "$answer"
EOS
cat >"$WORK/bin/docker" <<'EOS'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DOCKER_LOG"
case "$*" in
    "compose ps "*" backend")
        # 1回目に見たときは動いていて、2回目に見たときは止まっていることにする
        [ -n "${FAKE_BACKEND_DOWN:-}" ] && [ -f "$FAKE_PS_SEEN" ] && exit 0
        : >"$FAKE_PS_SEEN"
        echo id
        exit 0
        ;;
    "compose ps "*) echo id; exit 0 ;;
    *" backend cat "*) cat "$FAKE_BACKEND_STATUS" 2>/dev/null; exit 0 ;;
    "compose restart backend") printf '%s\n' "$FAKE_STATUS_AFTER_RESTART" >"$FAKE_BACKEND_STATUS"; exit 0 ;;
    *healthz*) { [ -n "${FAKE_BACKEND_DOWN:-}" ] || grep -qs failed "$FAKE_BACKEND_STATUS"; } && echo 000 || echo 200; exit 0 ;;
    *" frontend node "*) echo open; exit 0 ;;
    "compose exec -T db psql "*)
        cat >"$FAKE_SQL"
        [ -z "${FAKE_SQL_ERROR:-}" ] && exit 0
        printf "%s\n" "$FAKE_SQL_ERROR" >&2
        exit 3
        ;;
    compose*) exit 0 ;;
esac
[ -f "$FAKE_LOADED" ] || exit 1
# macOS の sed は、置き換える文字列の \r を r と書き出すので、awk を使う
awk '{ printf "%s\r\n", $0 }' "$FAKE_LOADED"
EOS
chmod +x "$WORK/bin/curl" "$WORK/bin/docker"
# PATH は : 区切りなので、C: を含まない形のパスで先頭に置く
PATH="$(cd "$WORK/bin" && pwd):$PATH"
export PATH
export FAKE_ARGS="$WORK/args" FAKE_STDIN="$WORK/stdin" FAKE_LOADED="$WORK/loaded" FAKE_PS_SEEN="$WORK/ps-seen" FAKE_SQL="$WORK/sql" FAKE_BACKEND_STATUS="$WORK/backend-status" FAKE_DOCKER_LOG="$WORK/docker-log"

GOOGLE_OK='{"error": "invalid_grant", "error_description": "Malformed auth code."}'
PAGE_OK='https://accounts.google.com/v3/signin/identifier?x=1'
GITHUB_OK='{"error":"bad_verification_code"}'
mkdir -p "$WORK/docker/localstack"
ENV_FILE="$WORK/docker/localstack/.env.local"

reset_state() {
    export FAKE_GOOGLE=$GOOGLE_OK FAKE_GOOGLE_PAGE=$PAGE_OK FAKE_GITHUB=$GITHUB_OK
    : >"$FAKE_ARGS"
    : >"$FAKE_STDIN"
    rm -f "$FAKE_PS_SEEN" "$FAKE_SQL" "$FAKE_BACKEND_STATUS" "$FAKE_DOCKER_LOG"
    export FAKE_STATUS_AFTER_RESTART=running
    unset FAKE_BACKEND_DOWN FAKE_SQL_ERROR
    printf '%s\n' GOOGLE_CLIENT_ID=g-id GOOGLE_CLIENT_SECRET=g-secret GITHUB_CLIENT_ID=h-id GITHUB_CLIENT_SECRET=h-secret >"$ENV_FILE"
    printf '%s\n' g-id g-secret h-id h-secret >"$FAKE_LOADED"
}

check() {
    OUT=$(bash "$CHECK" "$ENV_FILE" "${1:-8080}" 2>&1)
    RC=$?
}

die() {
    printf '%s\n' "$*"
    exit 1
}
expect_rc() { [ "$RC" = "$1" ] || die "終了コード 期待 $1 / 実際 $RC: $OUT"; }
expect_out() { case "$OUT" in *"$1"*) ;; *) die "「$1」が出ていない: $OUT" ;; esac; }
reject_out() { case "$OUT" in *"$1"*) die "「$1」が出ている: $OUT" ;; esac; }

pass=0
fail=0
run_test() {
    local name="$1" fn="$2" out
    reset_state
    if out=$("$fn" 2>&1); then
        pass=$((pass + 1))
        printf 'ok: %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL: %s\n' "$name"
        printf '%s\n' "$out" | sed 's/^/    /'
    fi
}

t_all_correct() {
    check
    expect_rc 0
    [ -z "$OUT" ] || die "登録が正しいのに文を出した: $OUT"
}

t_google_secret() {
    export FAKE_GOOGLE='{"error": "invalid_client", "error_description": "The provided client secret is invalid."}'
    check
    expect_rc 1
    expect_out "Google のクライアントシークレットが誤っている"
    expect_out "$ENV_FILE の GOOGLE_CLIENT_SECRET"
    expect_out "$WORK で次のコマンドを打って"
    expect_out "--force-recreate localstack"
    reject_out "GitHub のクライアント"
}

t_google_id() {
    export FAKE_GOOGLE='{"error": "invalid_client", "error_description": "The OAuth client was not found."}'
    check
    expect_rc 1
    expect_out "Google のクライアントIDが誤っている"
    reject_out "Google のクライアントシークレットが誤っている"
}

t_google_redirect() {
    export FAKE_GOOGLE_PAGE='<p>redirect_uri_mismatch</p> https://accounts.google.com/signin/oauth/error?x=1'
    check 18082
    expect_rc 1
    expect_out "http://localhost:18082/api/auth/oidc/callback が Google に登録されていない"
    expect_out "承認済みのリダイレクト URI"
    reject_out "--force-recreate localstack"
}

t_github_secret() {
    export FAKE_GITHUB='{"error":"incorrect_client_credentials"}'
    check
    expect_rc 1
    expect_out "GitHub のクライアントシークレットが誤っている"
    expect_out "$ENV_FILE の GITHUB_CLIENT_SECRET"
    reject_out "Google のクライアント"
}

t_github_id() {
    export FAKE_GITHUB='{"error":"Not Found"}'
    check
    expect_rc 1
    expect_out "GitHub のクライアントIDが誤っている"
}

t_github_redirect() {
    export FAKE_GITHUB='{"error":"redirect_uri_mismatch"}'
    check
    expect_rc 1
    expect_out "http://localhost:8080/api/auth/oidc/callback が GitHub に登録されていない"
}

t_not_loaded() {
    printf '%s\n' g-id old-secret h-id h-secret >"$FAKE_LOADED"
    check
    expect_rc 1
    expect_out "読み込んでいない"
    expect_out "--force-recreate localstack"
}

t_missing() {
    sed -i.bak 's/^GOOGLE_CLIENT_SECRET=.*/GOOGLE_CLIENT_SECRET=/; /^GITHUB_CLIENT_ID=/d' "$ENV_FILE"
    check
    expect_rc 1
    expect_out "GOOGLE_CLIENT_SECRET が書かれていない"
    expect_out "GITHUB_CLIENT_ID が書かれていない"
    reject_out "GITHUB_CLIENT_SECRET が書かれていない"
    [ ! -s "$FAKE_ARGS" ] || die "値が無いのに通信した: $(cat "$FAKE_ARGS")"
    rm -f "$ENV_FILE"
    check
    expect_rc 1
    expect_out "$ENV_FILE が無い"
}

t_offline() {
    export FAKE_GOOGLE=down FAKE_GOOGLE_PAGE=down FAKE_GITHUB=down
    check
    expect_rc 2
    expect_out 確かめられなかった
    reject_out 誤り
    reset_state
    rm -f "$FAKE_LOADED"
    check
    expect_rc 2
    reject_out 誤り
}

t_secret_hidden() {
    export FAKE_GOOGLE='{"error": "invalid_client"}' FAKE_GITHUB='{"error":"incorrect_client_credentials"}'
    check
    reject_out g-secret
    reject_out h-secret
    if grep -qe g-secret -e h-secret "$FAKE_ARGS"; then
        die "シークレットを curl の引数に書いている: $(cat "$FAKE_ARGS")"
    fi
    grep -qxF 'data-urlencode = "client_secret=g-secret"' "$FAKE_STDIN" || die "Google にシークレットを渡していない: $(cat "$FAKE_STDIN")"
    grep -qxF 'data-urlencode = "client_secret=h-secret"' "$FAKE_STDIN" || die "GitHub にシークレットを渡していない: $(cat "$FAKE_STDIN")"
    if sed -n '/^# .*accounts.google.com/,/^# /p' "$FAKE_STDIN" | grep -q client_secret; then
        die "画面を開く URL にシークレットを渡している: $(cat "$FAKE_STDIN")"
    fi
}

t_env_format() {
    printf 'GOOGLE_CLIENT_ID=old\r\nGOOGLE_CLIENT_ID="g-id"\r\nGOOGLE_CLIENT_SECRET=a"b\\c \r\nGITHUB_CLIENT_ID=h-id\r\nGITHUB_CLIENT_SECRET=%s\r\n' "'h-secret'" >"$ENV_FILE"
    printf '%s\n' g-id 'a"b\c' h-id h-secret >"$FAKE_LOADED"
    check
    expect_rc 0
    grep -qxF 'data-urlencode = "client_id=g-id"' "$FAKE_STDIN" || die "後ろの行の値を、引用符を外して使っていない: $(cat "$FAKE_STDIN")"
    grep -qxF 'data-urlencode = "client_secret=a\"b\\c"' "$FAKE_STDIN" || die "curl の設定の形に直していない: $(cat "$FAKE_STDIN")"
}

t_usage() {
    OUT=$(bash "$CHECK" "$ENV_FILE" 2>&1)
    RC=$?
    expect_rc 64
    check 80a
    expect_rc 64
}

t_env_comment() {
    printf '%s\n' 'GOOGLE_CLIENT_ID=g-id # 開発用' 'GOOGLE_CLIENT_SECRET="g-secret" # 開発用' 'export GITHUB_CLIENT_ID = h-id' "GITHUB_CLIENT_SECRET='h #s'" >"$ENV_FILE"
    printf '%s\n' g-id g-secret h-id 'h #s' >"$FAKE_LOADED"
    check
    expect_rc 0
    grep -qxF 'data-urlencode = "client_secret=g-secret"' "$FAKE_STDIN" || die "注釈を値に含めている: $(cat "$FAKE_STDIN")"
}

# start-dev.sh は自分のあるフォルダを最上位とみなすので、写しを一時のフォルダで動かす
start_dev() {
    mkdir -p "$WORK/.claude/scripts/parallel" "$WORK/docker/db"
    cp "$CHECK" "$WORK/.claude/scripts/parallel/"
    cp "$START_DEV" "$WORK/"
    cp "$ADMIN_SQL" "$WORK/docker/db/"
    OUT=$(bash "$WORK/start-dev.sh" 2>&1)
    RC=$?
}

t_start_dev() {
    start_dev
    expect_rc 0
    reject_out "[oidc]"
    export FAKE_GOOGLE='{"error": "invalid_client"}' FAKE_GOOGLE_PAGE=redirect_uri_mismatch
    start_dev
    expect_rc 0
    expect_out "Google のクライアントシークレットが誤っている"
    expect_out "http://localhost:8080/api/auth/oidc/callback が Google に登録されていない"
}

t_start_dev_empty() {
    export FAKE_BACKEND_DOWN=1
    printf '%s\n' GOOGLE_CLIENT_ID=g-id GOOGLE_CLIENT_SECRET= GITHUB_CLIENT_ID=h-id GITHUB_CLIENT_SECRET= >"$ENV_FILE"
    start_dev
    expect_rc 1
    expect_out "GOOGLE_CLIENT_SECRET が書かれていない"
    expect_out "GITHUB_CLIENT_SECRET が書かれていない"
    expect_out "直す場所: $ENV_FILE"
}

t_start_dev_admin() {
    start_dev
    expect_rc 0
    cmp -s "$ADMIN_SQL" "$FAKE_SQL" || die "管理者を作る SQL を db に渡していない"
    expect_out "管理者のメールアドレス: admin@example.com"
    expect_out "管理者の初めのパスワード: "
    case "${OUT##*$'\n'}" in "[admin] "*) ;; *) die "管理者の行が最後に出ていない: $OUT" ;; esac
    export FAKE_SQL_ERROR="ERROR: relation does not exist"
    start_dev
    expect_rc 0
    expect_out "管理者を作れなかった: ERROR: relation does not exist"
    reject_out "管理者の初めのパスワード"
}

t_start_dev_backend_failed() {
    echo failed >"$FAKE_BACKEND_STATUS"
    start_dev
    expect_rc 0
    expect_out "[backend] already running"
    grep -qx "compose restart backend" "$FAKE_DOCKER_LOG" || die "失敗して止まっている backend を起動し直していない: $(cat "$FAKE_DOCKER_LOG")"

    echo failed >"$FAKE_BACKEND_STATUS"
    export FAKE_STATUS_AFTER_RESTART=failed
    start_dev
    expect_rc 1
    expect_out "[backend] failed to start"
    grep -q "^compose logs .*backend" "$FAKE_DOCKER_LOG" || die "backend のログを出していない: $(cat "$FAKE_DOCKER_LOG")"
}

t_start_dev_backend_config() {
    start_dev
    expect_rc 0
    grep -q "^compose .*up -d --no-deps backend$" "$FAKE_DOCKER_LOG" || die "設定が変わった backend のコンテナを作り直す up を呼んでいない: $(cat "$FAKE_DOCKER_LOG")"
    ! grep -qx "compose restart backend" "$FAKE_DOCKER_LOG" || die "動いている backend を起動し直した"
}

run_test "登録がすべて正しければ、何も出さずに終了コード0" t_all_correct
run_test "Google のシークレットの誤りと直す場所を出す" t_google_secret
run_test "Google のクライアントIDの誤りを、シークレットの誤りと分けて出す" t_google_id
run_test "Google に登録の無い戻り先の URL と登録する場所を出す" t_google_redirect
run_test "GitHub のシークレットの誤りと直す場所を出す" t_github_secret
run_test "GitHub のクライアントIDの誤りを出す" t_github_id
run_test "GitHub に登録の無い戻り先の URL を出す" t_github_redirect
run_test "localstack が .env.local の今の値を読み込んでいなければ、読み込ませるコマンドを出す" t_not_loaded
run_test "値かファイルが無ければ、通信せずに誤りを出す" t_missing
run_test "通信できないか localstack につながらなければ、誤りとは言わずに終了コード2" t_offline
run_test "シークレットを画面にも curl の引数にも出さない" t_secret_hidden
run_test "改行が CRLF の行、引用符、同じ名前の行、記号の入った値を読める" t_env_format
run_test "引数が足りないかポートが数字でなければ終了コード64" t_usage
run_test "注釈の付いた行を、compose と同じ値に読む" t_env_comment
run_test "start-dev.sh は、ポート 8080 で確かめ、登録が正しければ何も出さず、誤りがあっても起動を失敗にしない" t_start_dev
run_test "start-dev.sh は、シークレットが空で backend を起動できないときも、直す場所を出す" t_start_dev_empty
run_test "start-dev.sh は、管理者を作ってログインに使う値を最後に出し、作れなくても起動を失敗にしない" t_start_dev_admin
run_test "start-dev.sh は、失敗して止まっている backend を起動し直し、また失敗したら、待ち続けずにログを出して終わる" t_start_dev_backend_failed
run_test "start-dev.sh は、動いている backend のコンテナにも compose.yaml の変更を反映し、起動し直さない" t_start_dev_backend_config

echo
echo "結果: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
