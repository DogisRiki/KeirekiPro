#!/usr/bin/env bash
# =====================================================================
# check-screen-files.sh の自動テスト(guardrails.yaml の Test scripts and hooks から実行)
#
# gh をスタブにし、終了コードと標準出力と標準エラーを確かめる。
#   0 = 判定できた(標準出力に true か false) / 2 = 判定不能
#
# gh のスタブは、本物の API の形の変えたファイルのページを、--slurp のときの gh と同じく
# ページの配列の配列にして返す。スクリプトの jq の式は本物の jq で当たる。
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 実行には jq が要る(Linux のコンテナか CI で流す)。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-screen-files.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
CASE_HOOK=show_case

mkdir -p "$WORK/bin"

# 呼び出しの引数を $STUB_CALLS に1行ずつ記録する。
# $STUB_DIR/page1.json、page2.json … を、名前の順に1つの配列にまとめて返す
# (--paginate と --slurp を併せたときの gh と同じ形)。
# STUB_FAIL が 1 なら失敗する。raw.txt があれば、その中身をそのまま返す。
# PR の問い合わせには、changed_files が STUB_TOTAL の PR を返す。STUB_TOTAL が空なら、ページのファイルの数にする。
# STUB_TOTAL が fail なら、PR の問い合わせだけ失敗する。
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_CALLS:?}"
if [ "${STUB_FAIL:-}" = 1 ]; then
    echo "gh: Server Error (HTTP 500)" >&2
    exit 1
fi
if [[ "$2" =~ /pulls/[0-9]+$ ]]; then
    if [ "${STUB_TOTAL:-}" = fail ]; then
        echo "gh: Server Error (HTTP 500)" >&2
        exit 1
    fi
    total="${STUB_TOTAL:-$(jq -s 'map(length) | add' "${STUB_DIR:?}"/page*.json)}"
    jq -n --argjson total "$total" '{number: 42, changed_files: $total}' | jq -r "$4"
    exit 0
fi
if [ -f "${STUB_DIR:?}/raw.txt" ]; then
    cat "${STUB_DIR}/raw.txt"
    exit 0
fi
jq -s . "${STUB_DIR}"/page*.json
STUB
chmod +x "$WORK/bin/gh"

export PATH="$WORK/bin:$PATH"
export STUB_DIR="$WORK/stub"
export STUB_CALLS="$WORK/calls.txt"
export GITHUB_REPOSITORY="owner/repo"
PR=42

# 本物の API の形の変えたファイルを1件作る。
# 引数: パス [変える前のパス]
file() {
    if [ -n "${2:-}" ]; then
        printf '{"sha":"0","filename":"%s","status":"renamed","previous_filename":"%s","additions":0,"deletions":0,"changes":0}' "$1" "$2"
    else
        printf '{"sha":"0","filename":"%s","status":"modified","additions":1,"deletions":0,"changes":1}' "$1"
    fi
}

# 引数: ページの番号 ファイル…(ファイルが無ければ空のページ)
page() {
    local n="$1" body
    shift
    body=$(
        IFS=,
        echo "$*"
    )
    printf '[%s]\n' "$body" >"$STUB_DIR/page${n}.json"
}

reset_all() {
    mkdir -p "$STUB_DIR"
    find "$STUB_DIR" -mindepth 1 -delete
    page 1
    : >"$STUB_CALLS"
    STUB_FAIL=""
    STUB_TOTAL=""
    export STUB_FAIL STUB_TOTAL
}

run() {
    bash "$SCRIPT" "$@" >"$WORK/out.txt" 2>"$WORK/err.txt"
    RC=$?
    OUT=$(cat "$WORK/out.txt")
    ERR=$(cat "$WORK/err.txt")
}

# 引数: 期待する標準出力 期待する標準エラー
expect_verdict() {
    expect_eq "終了コード" "$RC" 0
    expect_eq "標準出力" "$OUT" "$1"
    expect_eq "標準エラー" "$ERR" "$2"
}

expect_unknown() {
    expect_eq "終了コード" "$RC" 2
    expect_eq "標準出力が空" "$OUT" ""
}

if want page-file; then
    reset_all
    page 1 "$(file README.md)" "$(file frontend/src/pages/AdminAnnouncementList.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/pages/AdminAnnouncementList.tsx"
    expect_eq "gh に渡す引数" "$(cat "$STUB_CALLS")" "api repos/owner/repo/pulls/42/files --paginate --slurp"
fi

if want shared-component; then
    reset_all
    page 1 "$(file frontend/src/components/ui/MainMenu.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/components/ui/MainMenu.tsx"
fi

if want route-file; then
    reset_all
    page 1 "$(file frontend/src/routes/router.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/routes/router.tsx"
fi

if want feature-component; then
    reset_all
    page 1 "$(file frontend/src/features/admin/components/TemplateListContainer.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/features/admin/components/TemplateListContainer.tsx"
fi

if want feature-non-component; then
    reset_all
    page 1 "$(file frontend/src/features/admin/hooks/useTemplates.ts)" "$(file frontend/src/features/admin/utils/announcementInput.ts)" \
        "$(file frontend/src/config/paths.ts)" "$(file backend/internal/admin/handler.go)"
    run "$PR"
    expect_verdict false ""
fi

if want tests-only; then
    reset_all
    page 1 "$(file frontend/src/features/admin/components/__tests__/TemplateSaveDialog.test.tsx)" \
        "$(file frontend/src/components/ui/Button.test.tsx)" "$(file frontend/src/components/ui/Button.stories.tsx)"
    run "$PR"
    expect_verdict false ""
fi

if want several-screen-files; then
    reset_all
    page 1 "$(file frontend/src/pages/A.tsx)" "$(file frontend/src/pages/__tests__/A.test.tsx)" "$(file frontend/src/components/B.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/pages/A.tsx
Screen file: frontend/src/components/B.tsx"
fi

if want renamed-out-of-screen; then
    reset_all
    page 1 "$(file frontend/src/lib/Old.tsx frontend/src/pages/Old.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/pages/Old.tsx"
fi

if want screen-file-on-second-page; then
    reset_all
    page 1 "$(file README.md)"
    page 2 "$(file frontend/src/pages/Second.tsx)"
    run "$PR"
    expect_verdict true "Screen file: frontend/src/pages/Second.tsx"
fi

if want similar-path-outside-frontend; then
    reset_all
    page 1 "$(file doc/frontend/src/pages/A.tsx)" "$(file frontend/src/pagesX/A.tsx)" "$(file frontend/src/features/admin/componentsX/A.tsx)"
    run "$PR"
    expect_verdict false ""
fi

if want no-files; then
    reset_all
    run "$PR"
    expect_verdict false ""
fi

if want truncated-list; then
    reset_all
    page 1 "$(file README.md)"
    page 2 "$(file backend/go.mod)"
    STUB_TOTAL=3 run "$PR"
    expect_verdict true "Incomplete file list: 2 of 3"
    expect_eq "gh に渡す引数" "$(cat "$STUB_CALLS")" "api repos/owner/repo/pulls/42/files --paginate --slurp
api repos/owner/repo/pulls/42 --jq .changed_files"
fi

if want truncated-list-with-screen-file; then
    reset_all
    page 1 "$(file frontend/src/pages/A.tsx)"
    STUB_TOTAL=3 run "$PR"
    expect_verdict true "Screen file: frontend/src/pages/A.tsx"
fi

if want renamed-counted-once; then
    reset_all
    page 1 "$(file doc/new.md doc/old.md)"
    STUB_TOTAL=2 run "$PR"
    expect_verdict true "Incomplete file list: 1 of 2"
fi

if want count-fails; then
    reset_all
    page 1 "$(file README.md)"
    STUB_TOTAL=fail run "$PR"
    expect_unknown
fi

if want broken-count; then
    reset_all
    page 1 "$(file README.md)"
    STUB_TOTAL=null run "$PR"
    expect_unknown
fi

if want gh-fails; then
    reset_all
    STUB_FAIL=1
    export STUB_FAIL
    run "$PR"
    expect_unknown
fi

if want broken-response; then
    reset_all
    echo "<html>not json</html>" >"$STUB_DIR/raw.txt"
    run "$PR"
    expect_unknown
fi

if want missing-args; then
    reset_all
    run
    expect_unknown
    run abc
    expect_unknown
    run 0
    expect_unknown
    expect_eq "gh を呼ばない" "$(cat "$STUB_CALLS")" ""
fi

if want missing-env; then
    reset_all
    GITHUB_REPOSITORY="" run "$PR"
    expect_unknown
    expect_eq "gh を呼ばない" "$(cat "$STUB_CALLS")" ""
fi

finish_tests
