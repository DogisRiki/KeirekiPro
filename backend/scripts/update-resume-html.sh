#!/usr/bin/env bash
# =====================================================================
# PDF にする HTML の正解のファイル(backend/internal/resume/testdata/export/html/*.html)を書き直す
#
# PDF のひな形(backend/internal/resume/templates/resume.html.tmpl)か、同じフォルダの
# *.resume.json か settings.json を変えたときに、リポジトリの最上位で実行し、変わったファイルを同じ PR に含める。
#   bash backend/scripts/update-resume-html.sh
#
# 終了コード:
#   0 = 書き直した
#   それ以外 = 書き直せなかった
# =====================================================================
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# Go のテストは、書いた利用者だけが読める権限でファイルを作る。frontend のコンテナの別の利用者も読めるようにする
bash .claude/scripts/parallel/run-check.sh --wait backend bash -euc '
    go test -count=1 -run "^TestRenderPDFHTML_Files$" ./internal/resume -update-resume-html
    chmod a+r internal/resume/testdata/export/html/*.html
'
