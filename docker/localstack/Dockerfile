# S3・Secrets Manager・SES のローカルエミュレータ。
#
# compose.yaml に image: を直書きせずDockerfileに置いているのは、Dependabotの
# dockerレーンが docker/*/Dockerfile を対象にしており、直書きのままでは
# 更新経路が存在しないため。ベースイメージを差し替えるだけで中身は追加しない。
#
# 2026.3.0 でコミュニティ版とPro版のイメージが統合され、起動に認証トークンが
# 必要になった。非商用利用は無料枠(Hobby)の対象で費用はかからないが、
# LOCALSTACK_AUTH_TOKEN を docker/localstack/.env.local に設定しないと
# 起動時に exit 55 で終了する。取得手順は初期セットアップ手順を参照。
FROM localstack/localstack:2026.11.3@sha256:e6b9e018ef4198d00bb9e49cdf53a9caa407fd9d0a584bb7bc54fb73a8d21698
