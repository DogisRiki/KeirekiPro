#!/usr/bin/env bash
# ローカル動作確認用。
# 止まっているコンテナを起動し、backend / frontend を起動して、それぞれ応答を返すまで待機する。
# 起動したあと、Google と GitHub のログインの登録を確かめ、誤りがあれば直す場所を出す。登録が正しければ何も出さない。
# backend を起動できなかったときも確かめる。
# 最後に、管理者がいなければ作り、ログインに使うメールアドレスとパスワードを出す。
# 起動: リポジトリの最上位のフォルダで、次のコマンドを打つ
#   Windows 11 の PowerShell 7: bash start-dev.sh
#   Mac のターミナル: bash start-dev.sh
#   Linux のターミナル: bash start-dev.sh
# Windows では、先に、/setup のスキルの案内で bot の PAT を入力しておく(PowerShell 7 で bash を使う設定も、このときに書かれる)
# 確認URL: http://localhost:5173
# backend: http://localhost:8080
# API の説明画面: http://localhost:8082(仕様書 backend/api/openapi.yaml から作る)
# 停止: docker compose restart frontend backend
# backend は、コンテナを起動すると動き出し、コードが変わると自動で組み立て直して起動し直す(docker/backend/dev-server.sh)

set -euo pipefail

export MSYS_NO_PATHCONV=1

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

# 起動プロセスの出力先(コンテナ内のパス)。
# frontendコンテナのメインプロセスはnodeのため、
# exec で起動したプロセスの出力は docker compose logs には流れない。
# 起動失敗時の調査にはこのファイルを使う
VITE_LOG=/tmp/vite.log

# start-dev.sh が最後に入れた部品の記録(frontendコンテナ内のパス)。1行目は INSTALLED_LOCK の sha256sum の出力、2行目は部品の版を表す値
DEPS_HASH_FILE=node_modules/.start-dev-deps-hash
# pnpm が、実際に入れた部品の一覧を書くファイル(frontendコンテナ内のパス)
INSTALLED_LOCK=node_modules/.pnpm/lock.yaml

# backend の状態を docker/backend/dev-server.sh が書くファイル(backendコンテナ内のパス)
BACKEND_STATUS_FILE=/tmp/dev-server/status

# backendの待機上限。1周あたり約1.5秒(exec往復 + sleep 1)かかる。
# モジュールと組み立てのキャッシュが空の状態から、部品の取り込みと組み立てで実測12秒、起動して受け口を開くまで1秒未満のため、
# 取り込みの通信が遅いときの余裕を持たせて120周(約3分)待つ
BACKEND_RETRY_MAX=120

# frontendの待機上限。1周あたり約1.3秒で、Viteが待ち受けを開始するまで数秒のため
# 60周(約80秒)で足りる
FRONTEND_RETRY_MAX=60

# db と localstack の待機上限。1周あたり約1.5秒。localstack は、起動してから秘密の値を作り終えるまで実測11秒かかる
BACKING_RETRY_MAX=60

ensure_containers() {
    local stopped="" service
    for service in "$@"; do
        if [ -z "$(docker compose ps --status running -q "$service")" ]; then
            stopped="$stopped $service"
        fi
    done
    if [ -n "$stopped" ]; then
        echo "[containers] starting:${stopped}"
        # shellcheck disable=SC2086
        if ! docker compose up -d $stopped; then
            echo "[containers] failed to start:${stopped}"
            exit 1
        fi
    fi
}

# 動いているコンテナは、compose.yaml の設定が変わっても古い設定のまま動き続ける。
# up は、止まっているコンテナを起動し、設定が変わっているときだけコンテナを作り直す
update_container() {
    if ! docker compose --progress quiet up -d --no-deps "$1"; then
        echo "[containers] failed to update: $1"
        exit 1
    fi
}

# db は、最初の起動の途中だけ動く仮のサーバを使えると判定しないよう、TCP で確かめる。
# localstack は、秘密の値を作るスクリプトが終わったかで確かめる
backing_services_ready() {
    docker compose exec -T db pg_isready -q -U postgres -h 127.0.0.1 >/dev/null 2>&1 || return 1
    docker compose exec -T localstack sh -c \
        'curl -s --max-time 2 http://localhost:4566/_localstack/init/ready | grep -q "\"completed\": true"' >/dev/null 2>&1
}

# backend は、db か localstack につながらないと、起動をやめてコンテナごと止まる。
# そのため、backend のコンテナを起動する前に、両方が使えるようになるまで待つ。
# db か localstack のコンテナが止まったら、待っても使えるようにならないので、ログを出して終わる
wait_backing_services() {
    local i service
    for i in $(seq 1 "$BACKING_RETRY_MAX"); do
        backing_services_ready && return 0
        [ "$i" -eq 1 ] && echo "[containers] waiting for db and localstack..."
        for service in db localstack; do
            [ -n "$(docker compose ps --status running -q "$service")" ] || break 2
        done
        sleep 1
    done
    echo "[containers] db or localstack did not become ready"
    docker compose logs --no-color --tail 60 db localstack || true
    exit 1
}

# backend の /healthz のHTTPステータスを返す。到達不能なら 000
backend_health_status() {
    docker compose exec -T backend sh -c \
        "curl -s -o /dev/null -w '%{http_code}' http://localhost:8080/healthz || true" 2>/dev/null || true
}

# docker/backend/dev-server.sh が書いた状態を返す(starting、running、failed)。読めなければ空を返す
backend_dev_status() {
    docker compose exec -T backend cat "$BACKEND_STATUS_FILE" 2>/dev/null || true
}

# frontendの5173番が待ち受けていれば open、そうでなければ closed を返す。
# frontendコンテナにはcurlもwgetも無いためnodeを使う。
# HTTPリクエストではなくTCP接続で判定するのは、Viteが最初のHTTPリクエストで
# 依存の事前バンドルを行い、応答までに実測1分以上かかることがあるため
frontend_listening() {
    docker compose exec -T frontend node -e \
        'const s=require("net").connect(5173,"127.0.0.1");s.setTimeout(2000);const done=r=>{console.log(r);s.destroy()};s.on("connect",()=>done("open"));s.on("error",()=>done("closed"));s.on("timeout",()=>done("closed"))' || true
}

frontend_deps_hash() {
    docker compose exec -T -u node -w /home/node/app frontend sh -c \
        'set -e; h=$(sha256sum package.json pnpm-lock.yaml pnpm-workspace.yaml); printf %s "$h" | sha256sum | cut -d " " -f 1' || true
}

# 最後に入れた部品の版を表す値を返す。記録が無いか、記録のあとに start-dev.sh のほかの操作(コンテナの中で打った pnpm install など)で
# 部品が入れ替わっていれば、空を返す
frontend_installed_hash() {
    docker compose exec -T -u node -w /home/node/app frontend sh -c \
        "head -n 1 ${DEPS_HASH_FILE} 2>/dev/null | sha256sum -c --status 2>/dev/null && tail -n 1 ${DEPS_HASH_FILE}" || true
}

# 画面のファイルを1回ずつ読み、Docker にファイルの中身を覚えさせる。
# Windows のフォルダはコンテナから読むのが遅く、先に読んでおかないと、最初の画面が出るまでに10秒を超えることがある。
# 失敗しても画面は開けるので、起動の失敗にはしない
warm_up_frontend() {
    docker compose exec -T -u node -w /home/node/app frontend sh -c \
        'find index.html src -type f ! -path "*/__tests__/*" ! -name "*.test.*" -print0 | xargs -0 -n 20 -P 16 cat > /dev/null' ||
        echo "[frontend] warm-up did not finish; the first page may take longer to open"
}

# 登録の誤りがあっても、メールアドレスのログインとほかの画面は使えるので、起動は成功として終わる
check_oidc() {
    bash .claude/scripts/parallel/check-oidc.sh "$ROOT_DIR/docker/localstack/.env.local" 8080 || true
}

# 管理者を作れなくても、一般の利用者の画面は使えるので、起動は成功として終わる
ensure_admin() {
    local out
    if out=$(docker compose exec -T db psql -U postgres -d keireki_pro -q -v ON_ERROR_STOP=1 <docker/db/dev-admin.sql 2>&1); then
        echo "[admin] 管理者のメールアドレス: admin@example.com"
        echo "[admin] 管理者の初めのパスワード: Passw0rd!"
    else
        echo "[admin] 管理者を作れなかった: $out"
    fi
}

# backend は db・redis・localstack につながらないと起動できない。
# api-docs は API の説明画面で、ほかのサービスにつながらずに起動する。
# dind と terraform は開発サーバに使わないため起動しない
ensure_containers api-docs frontend db redis localstack
update_container frontend
wait_backing_services
update_container backend

# backend は、コンテナの主のプロセスの dev-server.sh が組み立てて起動するので、ここでは /healthz が 200 を返すまで待つだけにする。
# dev-server.sh は、起動に失敗すると、コードが変わるまで待つ。秘密の値や db のようにコードのほかが原因だったときは、
# 直っても起動し直さないので、前に失敗したまま止まっていれば、コンテナを起動し直す
if [ "$(backend_dev_status)" = "failed" ]; then
    echo "[backend] previous start failed: restarting..."
    docker compose exec -T backend rm -f "$BACKEND_STATUS_FILE" || true
    docker compose restart backend
fi
if [ "$(backend_health_status)" = "200" ]; then
    echo "[backend] already running: /healthz HTTP 200"
else
    echo "[backend] waiting for health..."
    for i in $(seq 1 "$BACKEND_RETRY_MAX"); do
        if [ "$(backend_health_status)" = "200" ]; then
            echo "[backend] ready: /healthz HTTP 200 (http://localhost:8080)"
            break
        fi

        if [ "$(backend_dev_status)" = "failed" ] || [ -z "$(docker compose ps --status running -q backend)" ] || [ "$i" -eq "$BACKEND_RETRY_MAX" ]; then
            echo "[backend] failed to start"
            docker compose logs --no-color --tail 120 backend || true
            # backend は、クライアントIDかシークレットが空だと起動できない
            check_oidc
            exit 1
        fi

        sleep 1
    done
fi

deps_hash="$(frontend_deps_hash)"
frontend_state="$(frontend_listening)"
if [ "$frontend_state" = "open" ] && [ -n "$deps_hash" ] && [ "$(frontend_installed_hash)" = "$deps_hash" ]; then
    echo "[frontend] already running: http://localhost:5173"
else
    if [ "$frontend_state" = "open" ]; then
        echo "[frontend] dependencies changed: restarting dev server..."
    fi

    # 前回の失敗で残ったViteを停止する。残したまま起動すると5173番が埋まっていて5174番にずれる。
    # frontendコンテナには ps も pkill も無いため /proc を直接走査する。
    # パターンを [X] で囲むのは、この処理を実行するシェル自身にマッチさせないため。
    # ViteのプロセスはTERMで終了しないことがあるため、TERMの後にKILLを送る
    echo "[frontend] cleaning up leftover dev server..."
    docker compose exec -T frontend sh -lc '
        scan_kill() {
            for d in /proc/[0-9]*; do
                [ -r "$d/cmdline" ] || continue
                case "$(tr "\0" " " < "$d/cmdline")" in
                    *[v]ite*|*[p]npm*) kill "$1" "${d#/proc/}" 2>/dev/null || true ;;
                esac
            done
        }
        scan_kill -TERM
        sleep 3
        scan_kill -KILL
    ' || true
    sleep 1

    # 依存の入れ直しを開発サーバの起動の前に済ませる。node_modules がlockfileより古いと、
    # pnpm は pnpm run dev の中で入れ直しを始める(verifyDepsBeforeRun の既定 install)。
    # 入れ直しは1分を超えることがあり、待機の上限に数えられて起動の失敗と判定されるため、
    # ここで出力を見せながら終わるまで待つ。最新なら数秒で終わる
    echo "[frontend] installing dependencies..."
    # Docker は新しいボリュームを root の持ち物で作るため、pnpm を動かす node が書けるようにする
    if ! docker compose exec -T -u root frontend chown node:node /pnpm-store; then
        echo "[frontend] failed to prepare /pnpm-store"
        exit 1
    fi
    if ! docker compose exec -T -u node -w /home/node/app frontend pnpm install --frozen-lockfile; then
        echo "[frontend] failed to install dependencies"
        exit 1
    fi
    if ! docker compose exec -T -u node -w /home/node/app frontend sh -c \
        "sha256sum ${INSTALLED_LOCK} > ${DEPS_HASH_FILE} && echo '${deps_hash}' >> ${DEPS_HASH_FILE}"; then
        echo "[frontend] failed to record installed dependencies"
        exit 1
    fi

    echo "[frontend] starting..."
    docker compose exec -d -u node -w /home/node/app frontend sh -lc \
        "pnpm run dev > ${VITE_LOG} 2>&1"

    echo "[frontend] waiting for dev server..."
    for i in $(seq 1 "$FRONTEND_RETRY_MAX"); do
        if [ "$(frontend_listening)" = "open" ]; then
            echo "[frontend] reading source files..."
            warm_up_frontend
            echo "[frontend] ready: http://localhost:5173"
            break
        fi

        if [ "$i" -eq "$FRONTEND_RETRY_MAX" ]; then
            echo "[frontend] failed to start"
            docker compose exec -T frontend sh -lc "tail -n 120 ${VITE_LOG}" || true
            exit 1
        fi

        sleep 1
    done
fi

check_oidc
ensure_admin
