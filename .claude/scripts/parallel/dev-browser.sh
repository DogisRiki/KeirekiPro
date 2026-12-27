#!/bin/bash
# =====================================================================
# この worktree の開発サーバの画面を、コンテナの中のブラウザで操作するための共通の関数(dev-browser.sh)
#
# record-ui.sh と user-test.sh が読み込む。単独では実行しない。
# 関数は、失敗したときに0でない終了コードを返す。エラーの文は、呼ぶ側が表示する。
# =====================================================================

DEV_BROWSER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=.claude/scripts/parallel/ui.sh
. "$DEV_BROWSER_DIR/ui.sh"

DEV_BROWSER_IMAGE=kp-record-ui:local
# docker/db/dev-admin.sql の管理者のパスワード。作成するアカウントにも同じハッシュを設定する
DEV_LOGIN_VALUE='Passw0rd!'

# docker に渡せる絶対のパス(Windows ではドライブ文字の形)
dev_host_path() {
    (cd "$1" && { pwd -W 2>/dev/null || pwd; })
}

# 起動している開発サーバの番号を slot に、worktree のデータベースの名前を dev_db に入れ、worktree の最上位に移動する。
# 開発サーバが起動していないと、slot は空になる
dev_server_find() {
    local folder key
    folder=$(kp_folder) && key=$(kp_folder_key) && cd "$folder" || return 1
    dev_db="kp_$key"
    slot=$(_kp_ui_my_slots "$key" | head -n 1)
}

dev_psql() {
    docker compose -p keirekipro exec -T db psql -U postgres -d "$dev_db" -v ON_ERROR_STOP=1 "$@"
}

# 開発環境の管理者と、引数のメールアドレスの一般ユーザーを作成する
dev_accounts_create() { # <メールアドレス>...
    local values
    values=$(printf "('%s')," "$@")
    {
        cat docker/db/dev-admin.sql
        cat <<SQL
WITH created AS (
    INSERT INTO users (id, email, password, username, two_factor_auth_enabled, created_at, updated_at, email_verified_at)
    SELECT gen_random_uuid(), added.email, admin.password, '画面確認用', FALSE, NOW(), NOW(), NOW()
    FROM users AS admin CROSS JOIN (VALUES ${values%,}) AS added (email)
    WHERE admin.email = 'admin@example.com'
    RETURNING id
), roled AS (
    INSERT INTO user_roles (user_id, role_id, created_at)
    SELECT created.id, roles.id, NOW() FROM created CROSS JOIN roles WHERE roles.name = 'USER'
)
INSERT INTO user_token_versions (user_id, token_version, updated_at)
SELECT id, 0, NOW() FROM created;
SQL
    } | dev_psql -q >/dev/null
}

# 失敗したときは、docker の出力を表示する
dev_browser_build() {
    docker build -q -t "$DEV_BROWSER_IMAGE" "$(dev_host_path "$DEV_BROWSER_DIR/record-ui")" 2>&1
}

# record-ui/ のプログラムを、ブラウザの入ったコンテナで実行する。
# 作成したファイルの所有者を、Linux でも実行した開発者にするため、実行した開発者の ID で起動する
dev_browser_run() { # <docker run の引数>... -- <プログラムのファイル名> <引数>...
    local options=()
    while [ "$1" != -- ]; do
        options+=("$1")
        shift
    done
    shift
    docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp --add-host=host.docker.internal:host-gateway \
        -e "RECORD_WEB_PORT=$((25173 + ${slot:-0}))" -e "RECORD_API_PORT=$((18080 + ${slot:-0}))" \
        -e "RECORD_LOGIN_VALUE=$DEV_LOGIN_VALUE" -v "$(dev_host_path "$DEV_BROWSER_DIR/record-ui"):/record:ro" \
        "${options[@]}" --entrypoint node "$DEV_BROWSER_IMAGE" "/record/$1" "${@:2}"
}
