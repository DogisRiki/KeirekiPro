#!/bin/bash
# =====================================================================
# 開発用の Google と GitHub のログインの登録が正しいかを確かめるスクリプト(check-oidc.sh)
#
# 使い方: bash .claude/scripts/parallel/check-oidc.sh <.env.local のパス> <backend のポート>
#         start-dev.sh と ui.sh が、開発サーバを起動したあとと、backend を起動できなかったときに呼ぶ
#
# でたらめな認可コードを Google と GitHub に送り、断られた理由から次の誤りを見分ける。
# サインインは要らない。
#   - クライアントIDかクライアントシークレットが誤っている
#   - http://localhost:<ポート>/api/auth/oidc/callback が登録されていない
#     (GitHub はポートだけが違う localhost を断らないことがあるので、GitHub のポートの漏れは見つからない)
#   - .env.local の値を、動いている localstack が読み込んでいない
#
# クライアントシークレットは、画面に出さず、コマンドの引数にも書かない(ほかのプログラムから引数が見えるため)。
#
# 終了コード: 0(誤りは無い)、1(誤りがある)、2(通信の失敗などで確かめられない)、64(使い方の誤り)
#
# macOS の bash 3.2 でも動く書き方にする。前提: bash・curl・sed・grep・docker
# テスト: .claude/scripts/parallel/tests/test-check-oidc.sh
# =====================================================================
set -u

GOOGLE_CONSOLE="https://console.cloud.google.com/auth/clients"
GITHUB_CONSOLE="https://github.com/settings/developers"

if [ $# -ne 2 ] || [ -z "$1" ]; then
    echo "使い方: check-oidc.sh <.env.local のパス> <backend のポート>" >&2
    exit 64
fi
case "$2" in
    '' | *[!0-9]*)
        echo "check-oidc.sh: ポートが数字ではない: $2" >&2
        exit 64
        ;;
esac
ENV_FILE=$1
# Git Bash の /c/… の形は、PowerShell とエクスプローラーでは開けない
if command -v cygpath >/dev/null 2>&1; then
    ENV_FILE=$(cygpath -m "$ENV_FILE")
fi
REDIRECT_URI="http://localhost:$2/api/auth/oidc/callback"

found=0
unclear=0
reload=0

report() { # <誤りの内容> <直す場所>
    found=1
    printf '[oidc] 誤り: %s\n' "$1"
    printf '[oidc]   直す場所: %s\n' "$2"
}

report_empty() { # <名前>
    report "$1 が書かれていない" "$ENV_FILE の $1"
    reload=1
}

report_unclear() { # <確かめられなかったこと>
    unclear=1
    printf '[oidc] 確かめられなかった: %s\n' "$1"
}

# compose と同じ値に読む。同じ名前の行が2つあれば後ろの行を使い、行の頭の export と、引用符と、
# 値のうしろの「空白と #」から先の注釈を外す。値が違うと、正しい登録を誤りと出してしまう
env_value() { # <名前>
    sed -n -e 's/^[[:space:]]*//' -e 's/^export[[:space:]][[:space:]]*//' \
        -e "s/^$1[[:space:]]*=[[:space:]]*//p" "$ENV_FILE" | tail -n 1 | tr -d '\r' \
        | sed -e 's/^"\([^"]*\)".*/\1/' -e t -e "s/^'\([^']*\)'.*/\1/" -e t -e 's/ #.*//' -e 's/[[:space:]]*$//'
}

# <名前=値>... を curl の設定の形で標準入力から渡し、URL を開く
request() { # <URL> <curl の引数の数> <curl の引数>... <名前=値>...
    local url="$1" count="$2"
    shift 2
    local options=()
    while [ "$count" -gt 0 ]; do
        options+=("$1")
        shift
        count=$((count - 1))
    done
    printf '%s\n' "$@" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/.*/data-urlencode = "&"/' \
        | curl -sS --connect-timeout 5 --max-time 15 ${options[@]+"${options[@]}"} -K - "$url" 2>/dev/null
}

check_google() {
    local id secret body
    id=$(env_value GOOGLE_CLIENT_ID)
    secret=$(env_value GOOGLE_CLIENT_SECRET)
    [ -n "$id" ] || report_empty GOOGLE_CLIENT_ID
    [ -n "$secret" ] || report_empty GOOGLE_CLIENT_SECRET
    if [ -z "$id" ] || [ -z "$secret" ]; then
        return
    fi

    body=$(request https://oauth2.googleapis.com/token 0 \
        "client_id=$id" "client_secret=$secret" "code=check" "grant_type=authorization_code" "redirect_uri=$REDIRECT_URI")
    case "$body" in
        *invalid_grant*) ;;
        *"client was not found"* | *deleted_client*)
            report "Google のクライアントIDが誤っている" \
                "$ENV_FILE の GOOGLE_CLIENT_ID。正しい値は $GOOGLE_CONSOLE の開発用のクライアントで見る"
            reload=1
            return
            ;;
        *invalid_client*)
            report "Google のクライアントシークレットが誤っている" \
                "$ENV_FILE の GOOGLE_CLIENT_SECRET。正しい値が分からないときは $GOOGLE_CONSOLE の開発用のクライアントで新しく作る"
            reload=1
            ;;
        *) report_unclear "Google のクライアントシークレットが正しいか" ;;
    esac

    body=$(request https://accounts.google.com/o/oauth2/v2/auth 4 -L -G -w '\n%{url_effective}' \
        "client_id=$id" "response_type=code" "scope=openid" "redirect_uri=$REDIRECT_URI")
    case "$body" in
        *redirect_uri_mismatch*)
            report "戻り先の URL $REDIRECT_URI が Google に登録されていない" \
                "$GOOGLE_CONSOLE の開発用のクライアントの「承認済みのリダイレクト URI」。登録が効くまで数分から数時間かかることがある"
            ;;
        *accounts.google.com/*/signin/identifier*) ;;
        *) report_unclear "戻り先の URL $REDIRECT_URI が Google に登録されているか" ;;
    esac
}

check_github() {
    local id secret body
    id=$(env_value GITHUB_CLIENT_ID)
    secret=$(env_value GITHUB_CLIENT_SECRET)
    [ -n "$id" ] || report_empty GITHUB_CLIENT_ID
    [ -n "$secret" ] || report_empty GITHUB_CLIENT_SECRET
    if [ -z "$id" ] || [ -z "$secret" ]; then
        return
    fi

    body=$(request https://github.com/login/oauth/access_token 2 -H 'Accept: application/json' \
        "client_id=$id" "client_secret=$secret" "code=check" "redirect_uri=$REDIRECT_URI")
    case "$body" in
        *bad_verification_code*) ;;
        *incorrect_client_credentials*)
            report "GitHub のクライアントシークレットが誤っている" \
                "$ENV_FILE の GITHUB_CLIENT_SECRET。正しい値が分からないときは $GITHUB_CONSOLE の開発用のアプリで新しく作る"
            reload=1
            ;;
        *'"Not Found"'*)
            report "GitHub のクライアントIDが誤っている" \
                "$ENV_FILE の GITHUB_CLIENT_ID。正しい値は $GITHUB_CONSOLE の開発用のアプリで見る"
            reload=1
            ;;
        *redirect_uri_mismatch*)
            report "戻り先の URL $REDIRECT_URI が GitHub に登録されていない" \
                "$GITHUB_CONSOLE の開発用のアプリの「Redirect URIs」"
            ;;
        *) report_unclear "GitHub のクライアントシークレットが正しいか" ;;
    esac
}

# localstack は、コンテナを作ったときの .env.local の値を持ち続ける
check_loaded() {
    local loaded written
    # shellcheck disable=SC2016 # コンテナの中のシェルが展開する
    loaded=$(docker exec localstack sh -c \
        'printf "%s\n" "$GOOGLE_CLIENT_ID" "$GOOGLE_CLIENT_SECRET" "$GITHUB_CLIENT_ID" "$GITHUB_CLIENT_SECRET"' 2>/dev/null </dev/null) \
        || loaded=
    loaded=$(printf '%s' "$loaded" | tr -d '\r')
    if [ -z "$loaded" ]; then
        report_unclear "動いている localstack が $ENV_FILE の値を読み込んでいるか"
        return
    fi
    written=$(for name in GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET GITHUB_CLIENT_ID GITHUB_CLIENT_SECRET; do env_value "$name"; done)
    if [ "$loaded" != "$written" ]; then
        found=1
        reload=1
        printf '[oidc] 誤り: 動いている localstack が、%s の今の値を読み込んでいない\n' "$ENV_FILE"
    fi
}

if [ ! -r "$ENV_FILE" ]; then
    report "$ENV_FILE が無い" "docker/README.md の「2. \`.env.local\` ファイルの作成」のとおりに作る"
    reload=1
else
    check_google
    check_github
    # 値が誤っているときは、下の案内のコマンドで読み込みも直るので、重ねて出さない
    [ "$reload" = 1 ] || check_loaded
fi

if [ "$reload" = 1 ]; then
    printf '[oidc] 値を直したら、%s で次のコマンドを打って読み込ませる:\n' "${ENV_FILE%/docker/localstack/.env.local}"
    printf '[oidc]   docker compose up -d --force-recreate localstack && docker compose restart backend\n'
fi
[ "$found" = 0 ] || exit 1
[ "$unclear" = 0 ] || exit 2
printf '[oidc] Google と GitHub のログインの登録は正しい\n'
