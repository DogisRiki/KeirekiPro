# shellcheck shell=bash
# =====================================================================
# Issue と PR のコメントの一覧を返し、コメントを受け取る gh のスタブ
#
# test-lib-notice-comment.sh と test-record-cooldown-exception.sh が、lib-test.sh を読み込んだあとに読み込む。
#
# 読み込むと、次のものができる。
#   $WORK/bin/gh : gh のスタブ。テストは $WORK/bin を PATH の先頭に置いて、対象のスクリプトを実行する
#   STUB_CALLS   : 呼び出しを1行1件で記録するファイル。テストが場合ごとに空にする
#   STUB_COMMENTS: コメントの一覧のファイル。テストが場合ごとに書く
#   STUB_BODIES  : コメントの本文を「記録の行番号.txt」に写すフォルダ
#   comment      : コメント1件の JSON を出す関数
#
# スタブが応える呼び出しの種類(STUB_FAIL_ON に指定すると、その種類だけ失敗させる):
#   list  api --paginate repos/…/issues/<N>/comments          → $STUB_COMMENTS の中身を返す
#   post  api -X POST repos/…/issues/<N>/comments -F body=@…  → 本文を $STUB_BODIES に写し、
#         github-actions[bot] のコメントとして $STUB_COMMENTS に追加する
# 想定していない呼び出し(コメントを消す API など)は、記録したうえで失敗させる。
# =====================================================================

export STUB_CALLS="$WORK/calls.log" STUB_COMMENTS="$WORK/comments.json" STUB_BODIES="$WORK/bodies"
mkdir -p "$WORK/bin" "$STUB_BODIES"
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
n=$(wc -l <"$STUB_CALLS" | tr -d ' ')
kind=""
case " $* " in
    " api --paginate repos/"*"/issues/"*"/comments ") kind=list ;;
    " api -X POST repos/"*"/issues/"*"/comments -F body=@"*) kind=post ;;
esac
if [ -z "$kind" ]; then
    echo "stub: unexpected call: $*" >&2
    exit 1
fi
if [ "${STUB_FAIL_ON:-}" = "$kind" ]; then
    echo "gh: 失敗をシミュレート" >&2
    exit 1
fi
case "$kind" in
    list) cat "${STUB_COMMENTS:?}" ;;
    post)
        body_file=""
        for a in "$@"; do
            case "$a" in body=@*) body_file="${a#body=@}" ;; esac
        done
        cp "$body_file" "${STUB_BODIES:?}/${n}.txt" || exit 1
        # 作成日時の秒をコメントの数にし、あとに付けたコメントほど新しくする
        at="2026-11-02T00:00:$(printf '%02d' "$(jq length "$STUB_COMMENTS")")Z"
        jq --rawfile b "$body_file" --arg at "$at" \
            '. + [{id: (length + 1), user: {login: "github-actions[bot]"}, created_at: $at, body: $b}]' \
            "$STUB_COMMENTS" >"$STUB_COMMENTS.new" && mv "$STUB_COMMENTS.new" "$STUB_COMMENTS" || exit 1
        printf '{"id": 999, "user": {"login": "github-actions[bot]"}}\n'
        ;;
esac
exit 0
STUB
chmod +x "$WORK/bin/gh"

# 使い方: comment <id> <作成者> <作成日時> <本文>
# REST の Issue コメントの一覧の1件の形(使う項目だけ)を出す。
comment() {
    jq -cn --argjson id "$1" --arg login "$2" --arg at "$3" --arg body "$4" \
        '{id: $id, user: {login: $login}, created_at: $at, body: $body}'
}
