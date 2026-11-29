# 開発環境の API の説明画面(http://localhost:8082)。
#
# compose のサービス api-docs がこのイメージを使い、backend/api/openapi.yaml を読み取りだけで差し込んで、
# 環境変数 SWAGGER_JSON で表示する。本番のイメージには入れない。
#
# compose.yaml に image: を直書きせず Dockerfile に置いているのは、Dependabot の
# docker の項目が docker/*/Dockerfile を対象にしており、直書きのままでは
# 更新の経路が無いため。土台のイメージを差し替えるだけで中身は足さない。
FROM swaggerapi/swagger-ui:v5.36.0@sha256:a6c9dae9b7bf7aa691ad8cf76574d0a9c3c8ce6e0d3946d6bb55acc36f24c4e5
