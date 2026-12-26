# 画面の操作を録画するコンテナのイメージ。record-ui.sh がビルドする。
#
# FROM は .mcp.json の Playwright MCP と同じ書き方にする。開発者の PC にダウンロード済みの
# イメージを使い、約1GBのイメージをもう1つダウンロードしないためである。
FROM mcr.microsoft.com/playwright/mcp

# Playwright に付属する ffmpeg は VP8 だけに対応し、スマホで再生できる H.264 の MP4 を作成できない
USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg fonts-ipafont-gothic \
    && rm -rf /var/lib/apt/lists/*
