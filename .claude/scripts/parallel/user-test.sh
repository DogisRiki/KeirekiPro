#!/bin/bash
# =====================================================================
# 考えられるユーザーごとに、実際の画面を最初から最後まで操作するスクリプト(user-test.sh)
#
# 使い方: bash .claude/scripts/parallel/user-test.sh list <操作のファイル>
#         bash .claude/scripts/parallel/user-test.sh run <操作のファイル> <出力フォルダ> [--only <番号>,<番号>...]
# list は、ユーザーの一覧を、状況と確認する内容を付けた Markdown の表で出力する。
# run は、ユーザーごとに新しいアカウントを作成して画面を操作し、結果の表と、不合格の内容を出力する。
# run の前に ui.sh start で、この worktree の開発サーバを起動しておく。
#
# 出力フォルダに作成するファイル: <番号>-<名前>.pdf などの、操作の中で保存したファイルと、
#   操作に失敗したときの画面 <番号>-failed.png
#
# 操作のファイル(拡張子は .cjs)の書き方:
#   module.exports = {
#     users: [{
#       name: "独立した直後の元会社員",
#       situation: "同じ会社に、会社員と業務委託の両方で関わった", // ユーザーの状況
#       confirm: "2つの職歴が、別の見出しで書類に表示される",       // 確認する内容
#       device: "pc",                                              // pc(省略したとき)か phone
#       run: async (u) => {
#         await u.createResume("応募用");
#         await u.addCareer({ company: "株式会社サンプル", from: "2022/4" });
#         u.includes("プレビュー", await u.previewText(), "株式会社サンプル");
#       },
#     }],
#   };
# u で使える操作と確認の関数は、record-ui/resume-user.cjs にある。u.page は Playwright のページである。
#
# 変更の前からデータがあるユーザーは、操作のファイルと同じフォルダの seed.sql で作成する。
# アカウントを作成したあとに実行され、番号が3のユーザーのメールアドレスは
# 'usertest-' || :'run' || '-3@example.com' で参照できる。
#
# 終了コード: 0(run では、すべてのユーザーが合格)、1(不合格のユーザーがいる)、64(使い方か操作のファイルの間違い)、
#             69(開発サーバが起動していない、アカウントかイメージを作成できない)
# 前提: ui.sh と同じ
# テスト: .claude/scripts/parallel/tests/test-user-test.sh
# =====================================================================
set -u

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=.claude/scripts/parallel/dev-browser.sh
. "$HERE/dev-browser.sh"

usage() {
    printf '[user-test] 使い方: user-test.sh list <操作のファイル> / user-test.sh run <操作のファイル> <出力フォルダ> [--only <番号>,...]\n' >&2
    exit 64
}

fail() {
    printf '[user-test] %s\n' "$*" >&2
    exit 69
}

mode=${1:-}
ops=${2:-}
only=
case "$mode:$#" in
    list:2 | run:3) ;;
    run:5) [ "$4" = --only ] && [[ "$5" =~ ^[1-9][0-9]*(,[1-9][0-9]*)*$ ]] || usage; only=$5 ;;
    *) usage ;;
esac
if [ ! -f "$ops" ]; then
    printf '[user-test] 操作のファイルが無い: %s\n' "$ops" >&2
    exit 64
fi
ops_dir=$(dev_host_path "$(dirname "$ops")") || fail "操作のファイルのフォルダを読めない"
ops_name=$(basename "$ops")

if [ "$mode" = run ]; then
    mkdir -p "$3" || fail "出力フォルダを作成できない: $3"
    out_dir=$(dev_host_path "$3") || fail "出力フォルダを読めない"
    dev_server_find || fail "worktree を確認できない"
    [ -n "$slot" ] || fail "この worktree の開発サーバが起動していない。先に ui.sh start を実行する"
fi

built=$(dev_browser_build) || fail "ブラウザのイメージをビルドできない: $built"

read_ops() { # <list か count>
    dev_browser_run -v "$ops_dir:/ops:ro" -- user-test.cjs "$1" "$ops_name"
    case "$?" in
        0) ;;
        125 | 126 | 127) fail "ブラウザのコンテナを起動できない" ;;
        *) exit 64 ;;
    esac
}

if [ "$mode" = list ]; then
    read_ops list
    exit 0
fi

count=$(read_ops count) || exit "$?"
run="$(date +%s)-$$"
# mapfile は macOS の bash 3.2 に無いので使わない
emails=()
for ((n = 1; n <= count; n++)); do
    emails+=("usertest-$run-$n@example.com")
done
dev_accounts_create "${emails[@]}" || fail "テストに使うアカウントを作成できない"
if [ -f "$ops_dir/seed.sql" ]; then
    dev_psql -q -v "run=$run" <"$ops_dir/seed.sql" >/dev/null || fail "seed.sql を実行できない"
fi
# 前の実行の書類と画面を、今回の結果と間違えないようにする。--only のときは、操作しないユーザーのファイルを残す
if [ -z "$only" ]; then
    rm -f "$out_dir"/[0-9]*-*
else
    for n in ${only//,/ }; do
        rm -f "$out_dir/$n"-*
    done
fi

dev_browser_run -e "USER_TEST_RUN=$run" -e "USER_TEST_ONLY=$only" \
    -v "$ops_dir:/ops:ro" -v "$out_dir:/out" -- user-test.cjs run "$ops_name"
case "$?" in
    0) ;;
    1) exit 1 ;;
    125 | 126 | 127) fail "ブラウザのコンテナを起動できない" ;;
    *) exit 64 ;;
esac
