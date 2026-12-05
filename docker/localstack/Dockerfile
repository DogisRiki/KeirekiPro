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
FROM localstack/localstack:2026.11.2@sha256:6d30142d1c8ed9af2dd91f37f6fff21fda8bbd53919483026bb955c084509d20
