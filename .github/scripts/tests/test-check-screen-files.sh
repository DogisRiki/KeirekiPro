#!/usr/bin/env bash
# =====================================================================
# check-screen-files.sh の自動テスト(guardrails.yaml の Test scripts and hooks から実行)
#
# gh をスタブにし、終了コードと標準出力と標準エラーを確かめる。
#   0 = 判定できた(標準出力に true か false) / 2 = 判定不能
#
# 外部への問い合わせを行わないため、実行にネットワークを必要としない。
# 実行には jq が要る(Linux のコンテナか CI で流す)。
# 環境変数 KP_TEST_CASE に場合の名前を入れると、その場合だけを流す。
# =====================================================================
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-screen-files.sh"
# shellcheck source=.github/scripts/tests/lib-test.sh
. "$(dirname "$0")/lib-test.sh"
# shellcheck source=.github/scripts/tests/lib-test-pr-reviews.sh
. "$(dirname "$0")/lib-test-pr-reviews.sh"
CASE_HOOK=show_case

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
