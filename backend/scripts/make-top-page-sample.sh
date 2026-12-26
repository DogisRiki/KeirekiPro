#!/usr/bin/env bash
# =====================================================================
# トップページに表示する職務経歴書のサンプル(PDF とページごとの画像)を作り直す
#
# PDF のひな形(internal/resume/templates/resume.html.tmpl)か、サンプルの経歴
# (internal/resume/toppagesample_test.go)を変えたときに、リポジトリの最上位で実行し、
# 変わったファイルを同じ PR に含める。
#   bash backend/scripts/make-top-page-sample.sh
#
# 書くファイル: frontend/src/assets/sample/ の resume-sample.pdf と resume-sample-1.png と resume-sample-2.png
#
# 画像に変える道具(poppler-utils と pngquant)は、開発のイメージに入れず、1回きりのコンテナに入れて使う。
# サンプルを作り直すときにしか使わないためである。
#
# 終了コード:
#   0 = 作り直した
#   それ以外 = 作り直せなかった(frontend のファイルは変えていない)
# =====================================================================
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# コンテナには backend/ だけが見えるので、backend/ の下に書いてから frontend/ に写す
work=$(mktemp -d backend/top-page-sample.XXXXXX)
trap 'rm -f "$work"/*; rmdir "$work"' EXIT
name=$(basename "$work")

bash .claude/scripts/parallel/run-check.sh --wait backend bash -euc '
    out="/app/$1"
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends poppler-utils pngquant >/dev/null
    go test -count=1 -run "^TestTopPageSample$" ./internal/resume -top-page-sample-out "$out/resume-sample.pdf"
    pages=$(pdfinfo "$out/resume-sample.pdf" | awk "/^Pages:/ { print \$2 }")
    if [ "$pages" != 2 ]; then
        echo "サンプルが ${pages} ページになった。トップページは2ページで表示するので、経歴の量を直す" >&2
        exit 1
    fi
    pdftoppm -png -scale-to-x 1240 -scale-to-y -1 "$out/resume-sample.pdf" "$out/resume-sample"
    pngquant --force --ext .png --strip "$out"/resume-sample-?.png
    chmod a+r "$out"/*
' make-top-page-sample "$name"

mkdir -p frontend/src/assets/sample
cp "$work"/resume-sample.pdf "$work"/resume-sample-1.png "$work"/resume-sample-2.png frontend/src/assets/sample/
echo "frontend/src/assets/sample/ のサンプルを作り直した"
