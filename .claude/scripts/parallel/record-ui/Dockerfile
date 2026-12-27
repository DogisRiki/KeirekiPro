# 画面を操作するブラウザと、録画に使う ffmpeg の入ったコンテナのイメージ。record-ui.sh と user-test.sh がビルドする。
#
# FROM は .mcp.json の Playwright MCP と同じ書き方にする。開発者の PC にダウンロード済みの
# イメージを使い、約1GBのイメージをもう1つダウンロードしないためである。
FROM mcr.microsoft.com/playwright/mcp

# Playwright に付属する ffmpeg は VP8 だけに対応し、スマホで再生できる H.264 の MP4 を作成できない
USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg fonts-ipafont-gothic \
    && rm -rf /var/lib/apt/lists/*

# アプリの画面の1つ目のフォント(frontend/src/config/theme.ts)を、Windows に付属するものと同じにする。
# 入れないと、動画の文字が中国語のフォントで表示される。Debian の fonts-noto-cjk は、フォントの名前が
# Noto Sans CJK JP で、アプリの指定と一致しない。
# ライセンスは SIL Open Font License 1.1 で、録画した動画への使用に制限は無い
ADD --chmod=644 --checksum=sha256:c2f3b4d463500a2ddcd3849cded1fceeb9fd6d1c32e6cbecd568453ba50fc68f \
    https://raw.githubusercontent.com/google/fonts/66a36c8c94b1a5d992ee4e7f392fccfe4945767c/ofl/notosansjp/NotoSansJP%5Bwght%5D.ttf \
    /usr/local/share/fonts/NotoSansJP.ttf
RUN fc-cache -f

# 設定しないと、Chromium が、日本語の名前でダウンロードしたファイルの名前を「download」にする
ENV LANG=C.UTF-8
