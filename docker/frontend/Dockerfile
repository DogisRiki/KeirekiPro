FROM node:26.15.1-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214

# pnpm の版は frontend/package.json の packageManager の1か所に書き、ここには書かない。
# Node.js の 26 のイメージには Corepack が無いので、packageManager の値を読んで npm で入れる
COPY frontend/package.json /tmp/frontend-package.json
# 値が読めないときと pnpm@<版> の形でないときは、別の名前の部品を入れずに組み立てを止める
RUN pm="$(node -p "require('/tmp/frontend-package.json').packageManager")" \
    && case "$pm" in \
        pnpm@[0-9]*) ;; \
        *) echo "frontend/package.json の packageManager が pnpm@<版> の形ではありません: $pm" >&2; exit 1 ;; \
    esac \
    && npm install -g --ignore-scripts "$pm" \
    && rm /tmp/frontend-package.json

USER node
WORKDIR /home/node/app

RUN mkdir node_modules
