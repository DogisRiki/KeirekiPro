#!/bin/bash
# =====================================================================
# 画面の操作を録画し、所有者に送る動画を作成するスクリプト(record-ui.sh)
#
# 使い方: bash .claude/scripts/parallel/record-ui.sh <操作のファイル> <出力フォルダ> [--only pc|phone]
# 先に ui.sh start で、この worktree の開発サーバを起動しておく。
# --only を付けると、パソコンの幅(pc)とスマホの幅(phone)の片方だけを録画する。
#
# 出力フォルダに作成するファイル:
#   pc.mp4、phone.mp4              所有者に送る動画
#   pc-sheet.png、phone-sheet.png  説明文ごとの場面を並べた静止画。Claude が動画の内容を確認する
#   failed.png                     操作に失敗したときの画面
#
# 操作のファイル(拡張子は .cjs)の書き方:
#   module.exports = {
#     // 省略できる。録画の前に、一般ユーザーでログインした画面でテストデータを作成する
#     prepare: async ({ page }) => { await page.goto("/resume/new"); },
#     scenes: [{
#       name: "複製",
#       path: "/resume/list",             // 録画を開始する画面
#       ready: (page) => page.getByRole("button", { name: "複製" }), // 省略できる。録画の前に表示を待つ要素
#       devices: ["pc", "phone"],         // 省略すると両方
#       login: "user",                    // user(省略したとき)、admin、none
#       run: async ({ page, phone, say, press, type, scrollTo, wait }) => {
#         await say("「複製」を押します"); // 画面の上に説明文を表示する
#         await press(page.getByRole("button", { name: "複製" }));
#       },
#     }],
#   };
# 1つの場面は、1つのタブの操作だけを録画する。別のタブで開く画面は、別の場面として書く。
#
# 録画には、開発環境の管理者(docker/db/dev-admin.sql)と、実行のたびに作成する一般ユーザーを使う。
# 前の録画で変更したデータが、次の録画に表示されないようにするためである。
#
# 終了コード: 0、1(操作か変換に失敗した)、64(使い方の間違い)、
#             69(開発サーバが起動していない、アカウントかイメージを作成できない)
# 前提: ui.sh と同じ
# テスト: .claude/scripts/parallel/tests/test-record-ui.sh
# =====================================================================
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=.claude/scripts/parallel/dev-browser.sh
. "$HERE/dev-browser.sh"

usage() {
    printf '[record] 使い方: record-ui.sh <操作のファイル> <出力フォルダ> [--only pc|phone]\n' >&2
    exit 64
}

fail() {
    printf '[record] %s\n' "$*" >&2
    exit 69
}

[ $# -ge 2 ] || usage
ops=$1
out=$2
shift 2
only=
while [ $# -gt 0 ]; do
    case "$1 ${2:-}" in
        '--only pc' | '--only phone') only=$2; shift 2 ;;
        *) usage ;;
    esac
done
mkdir -p "$out" || fail "出力フォルダを作成できない: $out"
out_dir=$(dev_host_path "$out") || fail "出力フォルダを読めない"
# 前の録画のファイルを、今回の録画と間違えて所有者に送らないようにする
for name in ${only:-pc phone}; do
    rm -f "$out_dir/$name.mp4" "$out_dir/$name-sheet.png" || fail "前の録画のファイルを削除できない"
done
rm -f "$out_dir/failed.png"

if [ ! -f "$ops" ]; then
    printf '[record] 操作のファイルが無い: %s\n' "$ops" >&2
    exit 64
fi
ops_dir=$(dev_host_path "$(dirname "$ops")") || fail "操作のファイルのフォルダを読めない"

dev_server_find || fail "worktree を確認できない"
[ -n "$slot" ] || fail "この worktree の開発サーバが起動していない。先に ui.sh start を実行する"

email="record-$(date +%s)-$$@example.com"
dev_accounts_create "$email" || fail "録画に使うアカウントを作成できない"

built=$(dev_browser_build) || fail "録画のイメージをビルドできない: $built"

dev_browser_run -e "RECORD_ONLY=$only" -e "RECORD_USER_EMAIL=$email" -e RECORD_ADMIN_EMAIL=admin@example.com \
    -v "$ops_dir:/ops:ro" -v "$out_dir:/out" -- record.cjs "$(basename "$ops")"
case "$?" in
    0) printf '[record] 録画に使った一般ユーザー: %s\n' "$email" ;;
    125 | 126 | 127) fail "録画のコンテナを起動できない" ;;
    *) exit 1 ;;
esac
