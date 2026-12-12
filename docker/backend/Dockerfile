# Go 版の backend の開発環境と品質チェックのイメージ。
#
# compose のサービス backend と、run-check.sh の領域 backend がこのイメージを使う。
# 入れるもの:
#   - golangci-lint: 静的な検査と書式の検査。版は .github/workflows/ci.yaml の backend-go の仕事と
#     そろえる(版を上げるときは2か所を同じ PR で上げる)
#   - Docker の CLI: 結合テストが使う dind の Docker を、コンテナの中から docker の命令で調べる
#   - chromium と fonts-noto-cjk: PDF を作る部品の単体テストと、開発サーバの PDF の出力
#   - Noto の4つのフォントのファイル: 経歴書の PDF のテンプレートは、フォントを
#     Noto Sans JP と Noto Serif JP の名前で指定する。fonts-noto-cjk のフォントは Noto Sans CJK JP と
#     Noto Serif CJK JP の名前なので、4つのファイルが無いと、開発サーバの PDF が明朝系を選んでも明朝系にならない。
#     本番のイメージ(Dockerfile.prod)と同じファイルを置く
# Go のモジュールとビルドのキャッシュは /cache に置き、compose のボリューム backend-cache を差し込む。
FROM docker:29-cli@sha256:4e60c31615e83523afbb59773b25d055c0da9edcd5f80a4c6a6eebad49de1a25 AS docker-cli

FROM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        chromium \
        fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/*

COPY backend/assets/fonts/NotoSansJP-Regular.ttf \
     backend/assets/fonts/NotoSansJP-Bold.ttf \
     backend/assets/fonts/NotoSerifJP-Regular.ttf \
     backend/assets/fonts/NotoSerifJP-Bold.ttf \
     /usr/share/fonts/keirekipro/
RUN fc-cache -f

COPY --from=docker-cli /usr/local/bin/docker /usr/local/bin/docker

# golangci-lint は、公式が勧める、版を固定した実行ファイルで入れる(go tool では入れない)。
# 配布物は、公式の checksums.txt に載った SHA-256 と照らしてから入れる。
ARG GOLANGCI_LINT_VERSION=2.15.0
RUN set -eux; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
        amd64) sum=9b7fe6a6bf6334b98decf8d86b11415ea7889afdabdd1959fdce23af2a9ebcea ;; \
        arm64) sum=b4d8f17068b35ee6060cc2f69a16fb48740d706fbba81661c318649c114a6998 ;; \
        *) echo "golangci-lint の配布物が無い CPU: $arch" >&2; exit 1 ;; \
    esac; \
    name="golangci-lint-${GOLANGCI_LINT_VERSION}-linux-${arch}"; \
    curl -fsSLo /tmp/golangci-lint.tar.gz \
        "https://github.com/golangci/golangci-lint/releases/download/v${GOLANGCI_LINT_VERSION}/${name}.tar.gz"; \
    echo "${sum}  /tmp/golangci-lint.tar.gz" | sha256sum -c -; \
    tar -xzf /tmp/golangci-lint.tar.gz -C /tmp; \
    install -m 0755 "/tmp/${name}/golangci-lint" /usr/local/bin/golangci-lint; \
    rm -rf /tmp/golangci-lint.tar.gz "/tmp/${name}"

ENV GOMODCACHE=/cache/mod \
    GOCACHE=/cache/build \
    GOLANGCI_LINT_CACHE=/cache/golangci-lint

WORKDIR /app
