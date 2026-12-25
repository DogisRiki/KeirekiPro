#!/bin/bash
# =====================================================================
# 開発環境の backend を動かし、コードが変わると組み立て直して起動し直すスクリプト
#
# compose.yaml の backend の command が、コンテナの主のプロセスとして、backend のフォルダで動かす。
# Windows で保存した変更の知らせはコンテナに届かないので、ファイルの更新時刻と大きさを繰り返し見て、変わったかを決める。
#
# 組み立てか、マイグレーションの適用か、起動に失敗したときは、backend を止めたまま、次にファイルが変わるのを待つ。
# 古いコードで動かし続けると、新しい画面と食い違い、理由の分からない誤りが画面に出るためである。
# 適用済みのマイグレーションのファイルが、書き換わるか、ブランチを移って無くなると、適用に失敗する。元の中身に戻すと動き出す。
# 書きかけのマイグレーションも、保存すると適用される。書き直すときは、適用された変更と、表 flyway_schema_history のその版の行を、
# 開発環境のデータベースから消してから保存する。
#
# 今の状態を $DEV_SERVER_DIR/status に書く。start-dev.sh が読む。
#   starting  組み立てているか、起動している
#   running   backend のプロセスを起動した
#   failed    失敗して止まっていて、ファイルが変わるのを待っている
#
# このファイルを変えたときは、docker compose restart backend で読み込ませる。
#
# 環境変数: DEV_SERVER_DIR(実行ファイルと状態を置くフォルダ。既定 /tmp/dev-server)、
#           DEV_SERVER_POLL_SECONDS(ファイルを見る間隔の秒数。既定2)
# 終了コード: TERM か INT で止められたときは0
# =====================================================================
set -uo pipefail

WORK_DIR=${DEV_SERVER_DIR:-/tmp/dev-server}
POLL_SECONDS=${DEV_SERVER_POLL_SECONDS:-2}
BIN="$WORK_DIR/keirekipro"
APP_PID=

say() {
    printf '[dev-server] %s\n' "$*"
}

set_status() {
    printf '%s\n' "$1" >"$WORK_DIR/status"
}

# bash は、前面のコマンドが終わるまで TERM を処理しない。組み立ての途中でもコンテナをすぐ止められるように、裏で動かして待つ
run() {
    "$@" &
    wait "$!"
}

# テストのコードは実行ファイルに入らないので見ない
fingerprint() {
    find . -type f ! -name '*_test.go' -printf '%p %T@ %s\n' 2>/dev/null | LC_ALL=C sort | sha256sum
}

stop_app() {
    [ -n "$APP_PID" ] || return 0
    kill -TERM "$APP_PID" 2>/dev/null
    wait "$APP_PID"
    APP_PID=
}

fail() {
    stop_app
    set_status failed
    say "$1 backend を止めた。直して保存すると、組み立て直す"
}

rebuild() {
    set_status starting
    if ! run go build -o "$BIN.next" ./cmd/keirekipro; then
        fail "コードを組み立てられない。"
        return
    fi
    if [ -n "$APP_PID" ] && cmp -s "$BIN.next" "$BIN"; then
        set_status running
        return
    fi
    stop_app
    mv -f "$BIN.next" "$BIN"
    # マイグレーションを管理者の利用者で適用してから、アプリ用の利用者でつなぐアプリを動かす
    if ! run "$BIN" migrate; then
        fail "マイグレーションを適用できない。適用済みのファイルを変えたか消したときの直し方は、docker/backend/dev-server.sh の冒頭にある。"
        return
    fi
    "$BIN" &
    APP_PID=$!
    set_status running
    say "backend を起動した"
}

# 動いている途中でこのファイルが書き換わっても、bash が続きを読み違えないように、全体を関数にして先に読み込ませる
main() {
    local seen now
    mkdir -p "$WORK_DIR"
    trap 'stop_app; exit 0' TERM INT
    seen=$(fingerprint)
    rebuild
    while :; do
        run sleep "$POLL_SECONDS"
        if [ -n "$APP_PID" ] && ! kill -0 "$APP_PID" 2>/dev/null; then
            fail "backend のプロセスが終わった。"
        fi
        now=$(fingerprint)
        [ "$now" != "$seen" ] || continue
        # git pull がファイルを書いている途中で組み立てないように、変更が1秒止まるのを待つ
        run sleep 1
        [ "$(fingerprint)" = "$now" ] || continue
        seen=$now
        say "ファイルが変わったので、組み立て直す"
        rebuild
    done
}

main
exit
